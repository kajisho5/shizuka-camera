"""Blender で Sotto のしるしを、正面から見た本物らしいカメラのレンズとして描く。
blender -b -P render_lens.py -- light|dark out.png [size]
作り（外から内へ）：
  鏡筒（明るい方は白い陶器、暗い方は黒のアルマイト）→ 磨いた金属の細い輪 → 名前の輪（「Sotto」「SILENT」を刻む）
  → フィルターのねじの段 → 前玉（ふくらんだガラス、コーティングの色）→ 奥の暗い筒・2 枚目のガラス・9 枚の絞りの羽根。
光は撮影用のソフトボックス（カメラには写らない光る板）で当て、ガラスに四角い照り返しと弧の照り返しを作る。"""
import bpy, bmesh, math, sys, os
from mathutils import Vector
argv = sys.argv[sys.argv.index('--') + 1:]
mode, out = argv[0], argv[1]
size = int(argv[2]) if len(argv) > 2 else 1024
dark = mode == 'dark'
FONT = os.environ.get('FONT', '/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc')
SANS = os.environ.get('SANS', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf')

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'
sc.cycles.samples = int(os.environ.get('SAMPLES', '256')); sc.cycles.use_denoising = False
sc.cycles.max_bounces = 16; sc.cycles.transmission_bounces = 16; sc.cycles.glossy_bounces = 8
sc.cycles.caustics_reflective = False; sc.cycles.caustics_refractive = False
sc.cycles.sample_clamp_indirect = 4; sc.cycles.sample_clamp_direct = 30
sc.render.resolution_x = sc.render.resolution_y = size
sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'

def lin(c):
    f = lambda v: (v / 255) / 12.92 if v / 255 <= 0.04045 else (((v / 255) + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1)

def pmat(name, col, rough=0.4, metal=0.0, coat=0.0, coat_rough=0.05):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = lin(col)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Coat Weight'].default_value = coat
    b.inputs['Coat Roughness'].default_value = coat_rough
    return m, b

def link(ob):
    sc.collection.objects.link(ob); return ob

def lathe(name, prof, m, seg=384, smooth=True):
    """断面 [(半径, 高さ)] を回して作る。断面の向きは外→内でも内→外でもよい。"""
    bm = bmesh.new(); P = len(prof)
    rows = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        rows.append([bm.verts.new((math.cos(a) * r, math.sin(a) * r, z)) for r, z in prof])
    for i in range(seg):
        j = (i + 1) % seg
        for k in range(P - 1):
            f = bm.faces.new((rows[i][k], rows[j][k], rows[j][k + 1], rows[i][k + 1]))
            f.smooth = smooth
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    me.materials.append(m)
    ob = link(bpy.data.objects.new(name, me))
    return ob

def rounded(r0, r1, z, h, steps=6, inner_drop=0.0):
    """上の角を丸めた帯の断面（外の縁 r0 から内の縁 r1 へ）"""
    rad = min(abs(r0 - r1) * 0.35, h * 0.9)
    pts = [(r0, z - h)]
    for s in range(steps + 1):
        t = (math.pi / 2) * s / steps
        pts.append((r0 - rad + math.cos(t) * rad, z - rad + math.sin(t) * rad))
    for s in range(steps + 1):
        t = (math.pi / 2) * (1 - s / steps)
        pts.append((r1 + rad - math.cos(t) * rad, z - inner_drop - rad + math.sin(t) * rad))
    pts.append((r1, z - h))
    return pts

# ---- 材料 ----
if dark:
    barrel_m, bb = pmat('barrel', (22, 22, 25), rough=0.3, metal=0.85)   # 黒のアルマイト
else:
    barrel_m, bb = pmat('barrel', (236, 233, 227), rough=0.42, coat=0.35, coat_rough=0.25)  # 白い陶器
chrome_m, _ = pmat('chrome', (230, 230, 234), rough=0.07, metal=1.0)
satin_m, _ = pmat('satin', (12, 12, 14), rough=0.5, metal=0.3)
paint_m, _ = pmat('paint', (4, 4, 5), rough=0.85)
thread_m, _ = pmat('thread', (20, 20, 23), rough=0.32, metal=0.7)
ink_col = (110, 58, 82) if not dark else (232, 172, 192)
ink_m, _ = pmat('ink', ink_col, rough=0.3, coat=0.8)
letter_m, _ = pmat('letter', (246, 244, 240), rough=0.45)
blade_m, _ = pmat('blade', (10, 10, 12), rough=0.28, metal=0.6)

def glass_mat(name, tint=(0.75, 0.45, 1.0), edge=(0.35, 1.0, 0.55)):
    """ガラス：透けるガラスに、正面は紫・縁は緑に色づく反射（多層コーティングの見え方）を重ねる"""
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    out_ = nt.nodes.new('ShaderNodeOutputMaterial')
    gl = nt.nodes.new('ShaderNodeBsdfGlass'); gl.inputs['IOR'].default_value = 1.52
    gl.inputs['Roughness'].default_value = 0.0; gl.inputs['Color'].default_value = (0.96, 0.97, 1.0, 1)
    lw = nt.nodes.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.35
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color = (*tint, 1)
    ramp.color_ramp.elements[1].color = (*edge, 1)
    nt.links.new(lw.outputs['Facing'], ramp.inputs['Fac'])
    gloss = nt.nodes.new('ShaderNodeBsdfGlossy'); gloss.inputs['Roughness'].default_value = 0.0
    nt.links.new(ramp.outputs['Color'], gloss.inputs['Color'])
    fr = nt.nodes.new('ShaderNodeFresnel'); fr.inputs['IOR'].default_value = 1.9
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(fr.outputs[0], mix.inputs[0])
    nt.links.new(gl.outputs[0], mix.inputs[1]); nt.links.new(gloss.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out_.inputs['Surface'])
    return m

# ---- 形（半径 1 のレンズ、前を +Z に向ける）----
# 鏡筒の前面（外の太い輪）とその側面
lathe('barrel', [(1.0, -0.6)] + rounded(1.0, 0.875, 0.0, 0.6, inner_drop=0.004), barrel_m)
# 鏡筒の側面のローレット（細い溝。少し斜めから見たときの縁に効く）
for i in range(240):
    a = 2 * math.pi * i / 240
    bpy.ops.mesh.primitive_cube_add(size=1, location=(math.cos(a) * 1.0, math.sin(a) * 1.0, -0.33))
    c = bpy.context.active_object
    c.scale = (0.012, 0.007, 0.36); c.rotation_euler = (0, 0, a)
    c.data.materials.append(barrel_m)
# 磨いた金属の細い輪
lathe('chrome', rounded(0.875, 0.858, 0.012, 0.05, steps=5), chrome_m)
# 名前の輪（内へ少し下る面）
lathe('namering', [(0.858, -0.03), (0.858, 0.004), (0.70, -0.022), (0.69, -0.03)], satin_m)
# 色の細い線（しるしの内の輪）
lathe('inkline', rounded(0.690, 0.680, -0.018, 0.02, steps=4), ink_m)
# フィルターのねじの段（細かい同心の溝）
prof = []
r = 0.680; z = -0.03
while r > 0.640:
    prof += [(r, z), (r - 0.0025, z - 0.006)]
    r -= 0.005
prof += [(0.640, -0.07), (0.630, -0.075)]
lathe('thread', prof, thread_m)
# 前玉の押さえ（黒い塗り）
lathe('retainer', [(0.630, -0.075), (0.630, -0.11), (0.585, -0.115)], paint_m)

# 前玉：ふくらんだ厚みのあるガラス（球の一部 2 面でふさぐ）
def lens_element(name, radius, z_front, sag_front, z_back, sag_back, m):
    seg, rings = 256, 48
    bm = bmesh.new()
    def cap(z0, sag, sign):
        rows = []
        for k in range(rings + 1):
            rr = radius * k / rings
            zz = z0 + sign * sag * (1 - (rr / radius) ** 2)
            if k == 0:
                rows.append([bm.verts.new((0, 0, zz))])
            else:
                rows.append([bm.verts.new((math.cos(2 * math.pi * i / seg) * rr, math.sin(2 * math.pi * i / seg) * rr, zz)) for i in range(seg)])
        return rows
    fr = cap(z_front, sag_front, 1); bk = cap(z_back, sag_back, -1)
    def faces(rows, flip):
        for i in range(seg):
            j = (i + 1) % seg
            q = (rows[0][0], rows[1][i], rows[1][j])
            f = bm.faces.new(q if not flip else q[::-1]); f.smooth = True
        for k in range(1, rings):
            for i in range(seg):
                j = (i + 1) % seg
                q = (rows[k][i], rows[k + 1][i], rows[k + 1][j], rows[k][j])
                f = bm.faces.new(q if not flip else q[::-1]); f.smooth = True
    faces(fr, False); faces(bk, True)
    for i in range(seg):
        j = (i + 1) % seg
        bm.faces.new((fr[rings][j], fr[rings][i], bk[rings][i], bk[rings][j]))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.materials.append(m)
    return link(bpy.data.objects.new(name, me))

lens_element('front', 0.60, -0.085, 0.085, -0.17, 0.02, glass_mat('glass1'))
# 奥の暗い筒
lathe('tube', [(0.59, -0.12), (0.56, -0.20), (0.48, -0.32), (0.44, -0.55)], paint_m)
lens_element('second', 0.46, -0.34, 0.05, -0.40, 0.04, glass_mat('glass2', tint=(0.55, 0.5, 1.0), edge=(1.0, 0.55, 0.85)))
# 9 枚の絞りの羽根（9 角形の穴、羽根の重なりの線つき）
N = 9; hole = 0.20; outer = 0.47; zb = -0.46
for i in range(N):
    a0 = 2 * math.pi * i / N; a1 = 2 * math.pi * (i + 1) / N
    bm = bmesh.new()
    p_in0 = (math.cos(a0) * hole, math.sin(a0) * hole); p_in1 = (math.cos(a1) * hole, math.sin(a1) * hole)
    # 羽根は内の辺から外へ、少しねじれて広がる
    tw = 0.55
    p_out1 = (math.cos(a1 + tw) * outer, math.sin(a1 + tw) * outer); p_out0 = (math.cos(a0 + tw) * outer, math.sin(a0 + tw) * outer)
    zz = zb + 0.004 * i
    vs = [bm.verts.new((x, y, zz)) for x, y in (p_in0, p_in1, p_out1, p_out0)]
    bm.faces.new(vs)
    me = bpy.data.meshes.new(f'blade{i}'); bm.to_mesh(me); bm.free(); me.materials.append(blade_m)
    link(bpy.data.objects.new(f'blade{i}', me))
lathe('back', [(0.5, -0.5), (0.0, -0.5)], paint_m)

# ---- 名前の輪の文字（字の幅を測って、弧の上に詰めて並べる）----
def place_arc(txt, font_path, radius, size_, center_deg, track=0.0, flip=False, z=-0.004):
    """字の中心の位置は、先頭からその字までを 1 つの文字列として測った幅で決める（字の詰めをそのまま生かす）"""
    font = bpy.data.fonts.load(font_path, check_existing=True)
    def width(s_):
        if not s_:
            return 0.0
        bpy.ops.object.text_add(); t = bpy.context.active_object
        t.data.body = s_; t.data.font = font; t.data.size = size_; t.data.align_x = 'LEFT'
        bpy.context.view_layer.update()
        w = t.dimensions.x
        bpy.data.objects.remove(t, do_unlink=True)
        return w
    total = width(txt) + track * (len(txt) - 1)
    for i, ch in enumerate(txt):
        left = width(txt[:i]) if i else 0.0
        right = width(txt[:i + 1])
        # 字の中心：前までの幅と、この字までの幅のあいだ（字の幅の真ん中）
        wch = width(ch)
        mid = right - wch / 2 + track * i - total / 2
        ang = math.radians(center_deg) + (mid / radius) * (1 if flip else -1)
        bpy.ops.object.text_add(); t = bpy.context.active_object
        t.data.body = ch; t.data.font = font; t.data.size = size_
        t.data.align_x = 'CENTER'; t.data.align_y = 'CENTER'; t.data.extrude = 0.0012
        t.data.materials.append(letter_m)
        t.location = (math.cos(ang) * radius, math.sin(ang) * radius, z)
        t.rotation_euler = (0, 0, ang - math.pi / 2 + (math.pi if flip else 0))
# NOTEXT=1 のときは刻印を入れない（アプリのアイコン用。アイコンに文字は入れない）
if os.environ.get('NOTEXT') != '1':
    place_arc('Sotto', FONT, 0.772, 0.24, 90, track=0.006)
    place_arc('SILENT', SANS, 0.782, 0.075, 270, track=0.022, flip=True)

# ---- 置き台（紙）と影 ----
bpy.ops.mesh.primitive_plane_add(size=12, location=(0, 0, -0.6))
paper = bpy.context.active_object
pm, pb = pmat('paper', (236, 234, 230) if not dark else (14, 14, 16), rough=0.9)
paper.data.materials.append(pm)
# TRANSPARENT=1 のときは背景を抜き、置き台は影だけを残す（アプリと LP に重ねるため）
TRANSPARENT = os.environ.get('TRANSPARENT') == '1'
# NOPAPER=1 のときは置き台も影も描かない（アイコンの影は iOS が付ける）
if os.environ.get('NOPAPER') == '1':
    paper.hide_render = True
if TRANSPARENT:
    paper.is_shadow_catcher = True
    sc.render.film_transparent = True
    sc.render.image_settings.color_mode = 'RGBA'

# ---- 光（カメラには写らない光る板）----
def softbox(name, loc, sx, sy, strength, col=(1, 1, 1)):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc)
    o = bpy.context.active_object; o.name = name; o.scale = (sx, sy, 1)
    d = (-Vector(loc)).normalized()
    o.rotation_mode = 'QUATERNION'; o.rotation_quaternion = d.to_track_quat('-Z', 'Y')
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    e = nt.nodes.new('ShaderNodeEmission'); e.inputs['Strength'].default_value = strength; e.inputs['Color'].default_value = (*col, 1)
    o_ = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(e.outputs[0], o_.inputs['Surface'])
    o.data.materials.append(m)
    o.visible_camera = False
    return o
key = 22 if not dark else 20
softbox('key', (-3.2, 3.6, 6.0), 3.2, 2.2, key)          # 左上の大きな光（ガラスに四角い照り返し）
softbox('strip', (4.6, 0.6, 4.2), 0.45, 4.2, key * 0.9)   # 右の細長い光（縁を立てる）
softbox('fill', (0.0, -5.0, 4.0), 5.0, 1.2, key * 0.18)   # 下からの弱い光
# 左上の弧の照り返し（しるしの弧）
bm = bmesh.new(); seg = 96; R0, R1, zA = 2.15, 2.35, 4.2
rows = []
for i in range(seg + 1):
    a = math.radians(108 + 54 * i / seg)
    rows.append((bm.verts.new((math.cos(a) * R0, math.sin(a) * R0, zA)), bm.verts.new((math.cos(a) * R1, math.sin(a) * R1, zA))))
for i in range(seg):
    bm.faces.new((rows[i][0], rows[i + 1][0], rows[i + 1][1], rows[i][1]))
me = bpy.data.meshes.new('arc'); bm.to_mesh(me); bm.free()
arc = link(bpy.data.objects.new('arc', me))
am = bpy.data.materials.new('arc'); am.use_nodes = True; nt = am.node_tree; nt.nodes.clear()
e = nt.nodes.new('ShaderNodeEmission'); e.inputs['Strength'].default_value = 40
o_ = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(e.outputs[0], o_.inputs['Surface'])
me.materials.append(am); arc.visible_camera = False

world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (1, 1, 1, 1)
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.07 if not dark else 0.02

# ---- カメラ（真正面、望遠で奥行きを少しだけ見せる）----
bpy.ops.object.camera_add(location=(0, 0, 14))
cam = bpy.context.active_object; cam.data.lens = 200; cam.data.sensor_width = 36
cam.data.lens = 36 * 14 / 2.35   # 正方形の画面に直径 2 がほどよく収まる
sc.camera = cam; sc.render.filepath = out
bpy.ops.render.render(write_still=True)
