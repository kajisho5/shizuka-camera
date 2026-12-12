"""Blender で Sotto のしるしを、正面から見たカメラのレンズとして描く。
blender -b -P render_lens.py -- light|dark out.png [size]
外の輪＝ローレットのある鏡筒、内の輪＝名前の輪（「Sotto」を刻む）、中＝コーティングのあるガラス、左上の弧＝ガラスの照り返し。"""
import bpy, math, sys, os
argv = sys.argv[sys.argv.index('--') + 1:]
mode, out = argv[0], argv[1]
size = int(argv[2]) if len(argv) > 2 else 1024
dark = mode == 'dark'
FONT = os.environ.get('FONT', '/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc')

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'
sc.cycles.samples = int(os.environ.get('SAMPLES', '128')); sc.cycles.use_denoising = False
sc.render.resolution_x = sc.render.resolution_y = size
sc.view_settings.view_transform = 'Standard'
W = 10.0

def srgb(c):
    f = lambda v: (v / 255) / 12.92 if v / 255 <= 0.04045 else (((v / 255) + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1)

def pmat(name, col, rough=0.3, metal=0.0, coat=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = srgb(col)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Coat Weight'].default_value = coat
    return m, b

def knurl(m, b, count=180, strength=0.35):
    # 鏡筒のぎざぎざ：角度に沿った細かい縞を凹凸にする
    nt = m.node_tree
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ'); nt.links.new(tc.outputs['Object'], sep.inputs[0])
    at = nt.nodes.new('ShaderNodeMath'); at.operation = 'ARCTAN2'
    nt.links.new(sep.outputs['Y'], at.inputs[0]); nt.links.new(sep.outputs['X'], at.inputs[1])
    mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = count
    nt.links.new(at.outputs[0], mul.inputs[0])
    sn = nt.nodes.new('ShaderNodeMath'); sn.operation = 'SINE'; nt.links.new(mul.outputs[0], sn.inputs[0])
    bump = nt.nodes.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = strength
    nt.links.new(sn.outputs[0], bump.inputs['Height']); nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])

def lathe(name, prof, m, seg=256):
    # 断面（半径, 高さ）を回して輪を作る
    verts, faces = [], []
    P = len(prof)
    for i in range(seg):
        a = 2 * math.pi * i / seg
        for r, z in prof:
            verts.append((math.cos(a) * r * W, math.sin(a) * r * W, z * W))
    for i in range(seg):
        j = (i + 1) % seg
        for k in range(P - 1):
            faces.append((i * P + k, j * P + k, j * P + k + 1, i * P + k + 1))
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.shade_smooth(); me.update()
    ob = bpy.data.objects.new(name, me); sc.collection.objects.link(ob); me.materials.append(m)
    return ob

# 色：明るい方は白い鏡筒（アプリのアイコンと同じ）、暗い方は黒い鏡筒
barrel_col = (238, 236, 232) if not dark else (26, 26, 30)
ring_col = (22, 22, 26)
ink = (92, 52, 70) if not dark else (240, 205, 215)
accent = (150, 70, 95) if not dark else (250, 170, 190)

# 外の鏡筒（ローレット）
m, b = pmat('barrel', barrel_col, rough=0.42, metal=0.0 if not dark else 0.6, coat=0.3)
knurl(m, b)
lathe('barrel', [(0.470, 0.00), (0.470, 0.060), (0.462, 0.072), (0.425, 0.074), (0.418, 0.066)], m)
# 鏡筒の内側の段（つやのある金属の縁）
m2, _ = pmat('lip', (200, 200, 205), rough=0.18, metal=1.0)
lathe('lip', [(0.418, 0.066), (0.410, 0.060), (0.404, 0.058)], m2)
# 名前の輪（つや消しの黒）
m3, _ = pmat('namering', ring_col, rough=0.55)
lathe('namering', [(0.404, 0.058), (0.330, 0.052), (0.326, 0.046)], m3)
# 内の細い輪（色のある線）
m4, _ = pmat('inkline', ink, rough=0.25, coat=0.6)
lathe('inkline', [(0.326, 0.046), (0.322, 0.049), (0.318, 0.046)], m4)

# 鏡筒の奥（ガラスの下の暗い筒）
m5, _ = pmat('inside', (8, 8, 10), rough=0.6)
lathe('inside', [(0.318, 0.046), (0.30, 0.010), (0.0, 0.010)], m5)
# ガラス（ふくらんだ前玉）：ガラスとコーティングのつや
bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=1)
g = bpy.context.active_object
g.scale = (W * 0.318, W * 0.318, W * 0.05); g.location = (0, 0, W * 0.030)
bpy.ops.object.shade_smooth()
gm = bpy.data.materials.new('glass'); gm.use_nodes = True
gb = gm.node_tree.nodes['Principled BSDF']
gb.inputs['Base Color'].default_value = (0.9, 0.9, 1.0, 1)
gb.inputs['Roughness'].default_value = 0.0
gb.inputs['Transmission Weight'].default_value = 1.0
gb.inputs['IOR'].default_value = 1.52
gb.inputs['Coat Weight'].default_value = 1.0
gb.inputs['Coat Tint'].default_value = srgb((200, 150, 255))
g.data.materials.append(gm)

# 名前の輪に刻む文字（上に「Sotto」、下に小さく「SILENT」）
lettering_m, _ = pmat('lettering', ink if dark else (245, 242, 240), rough=0.4)
def arc_text(txt, radius, size_, center_deg, spacing_deg, flip=False, mat=lettering_m):
    n = len(txt)
    for i, ch in enumerate(txt):
        off = (i - (n - 1) / 2) * spacing_deg
        ang = math.radians(center_deg - off if not flip else center_deg + off)
        bpy.ops.object.text_add()
        t = bpy.context.active_object
        t.data.body = ch
        try:
            t.data.font = bpy.data.fonts.load(FONT, check_existing=True)
        except Exception as e:
            print('font', e)
        t.data.align_x = 'CENTER'; t.data.align_y = 'CENTER'
        t.data.size = W * size_; t.data.extrude = W * 0.0008
        t.location = (math.cos(ang) * radius * W, math.sin(ang) * radius * W, W * 0.056)
        t.rotation_euler = (0, 0, ang - math.pi / 2 + (math.pi if flip else 0))
        t.data.materials.append(mat)
arc_text('Sotto', 0.364, 0.105, 90, 6.2)
arc_text('SILENT', 0.366, 0.042, 270, 3.4, flip=True)

# 背景（紙）
bpy.ops.mesh.primitive_plane_add(size=W * 1.6)
paper = bpy.context.active_object
pm = bpy.data.materials.new('paper'); pm.use_nodes = True
pb = pm.node_tree.nodes['Principled BSDF']
pb.inputs['Base Color'].default_value = (0.012, 0.012, 0.014, 1) if dark else (0.93, 0.92, 0.905, 1)
pb.inputs['Roughness'].default_value = 0.85
paper.data.materials.append(pm)

# 光：左上の大きな光（ガラスに弧の照り返しを作る）、右下に弱い色の光（コーティングの色）
def area(loc, size_, energy, col=(1, 1, 1), shape='RECTANGLE', sy=None):
    bpy.ops.object.light_add(type='AREA', location=loc)
    L = bpy.context.active_object; L.data.size = size_; L.data.energy = energy; L.data.color = col
    if sy:
        L.data.shape = shape; L.data.size_y = sy
    L.rotation_mode = 'QUATERNION'; L.rotation_quaternion = (-L.location.normalized()).to_track_quat('-Z', 'Y')
area((-6, 6, 9), 16, 2400 if not dark else 1300)
area((4, -4, 6), 3, 200, col=(0.75, 0.55, 1.0), shape='DISK', sy=3)
area((5, 2, 5), 2, 120, col=(0.5, 1.0, 0.7), shape='DISK', sy=2)
# ガラスに映る弧（しるしの左上の弧）：カメラには写らない光る弧を上に置く
arc_v, arc_f = [], []
seg = 64
for i in range(seg + 1):
    a = math.radians(110 + 50 * i / seg)
    for r in (0.92, 1.0):
        arc_v.append((math.cos(a) * r * W * 0.55, math.sin(a) * r * W * 0.55, W * 0.9))
for i in range(seg):
    arc_f.append((i * 2, i * 2 + 2, i * 2 + 3, i * 2 + 1))
ame = bpy.data.meshes.new('arc'); ame.from_pydata(arc_v, [], arc_f); ame.update()
aob = bpy.data.objects.new('arc', ame); sc.collection.objects.link(aob)
am = bpy.data.materials.new('arcl'); am.use_nodes = True
nt = am.node_tree; nt.nodes.remove(nt.nodes['Principled BSDF'])
em = nt.nodes.new('ShaderNodeEmission'); em.inputs['Strength'].default_value = 25
nt.links.new(em.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
ame.materials.append(am)
aob.visible_camera = False
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.5 if not dark else 0.12

bpy.ops.object.camera_add(location=(0, 0, 40))
cam = bpy.context.active_object; cam.data.type = 'ORTHO'; cam.data.ortho_scale = W
sc.camera = cam; sc.render.filepath = out
bpy.ops.render.render(write_still=True)
