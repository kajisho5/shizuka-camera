"""Blender で Sotto のしるしを粒ではなく、つやのあるかたまりで描く。
blender -b -P render_solid.py -- light|dark out.png [size]
形は粒のしるしと同じ：外の太い輪・内の細い輪・左上の光の弧・「Sotto」の文字。"""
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

def srgb(c):
    f = lambda v: (v / 255) / 12.92 if v / 255 <= 0.04045 else (((v / 255) + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1)

def mat(name, col, rough=0.28, coat=0.7):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = srgb(col)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Coat Weight'].default_value = coat
    b.inputs['Coat Roughness'].default_value = 0.06
    return m

ink = mat('ink', (240, 205, 215) if dark else (92, 52, 70))
accent = mat('accent', (250, 170, 190) if dark else (150, 70, 95))

W = 10.0
def annulus(r0, r1, h, m, a0=0, a1=360, name='ring'):
    # 輪（または弧）を、上が丸い帯として作る
    seg = 256
    verts, faces = [], []
    prof = [(r0, 0), (r0 + (r1 - r0) * 0.12, h * 0.75), ((r0 + r1) / 2, h), (r1 - (r1 - r0) * 0.12, h * 0.75), (r1, 0)]
    full = (a1 - a0) >= 360
    n = seg if full else seg // 4
    for i in range(n + (0 if full else 1)):
        a = math.radians(a0 + (a1 - a0) * i / n)
        for r, z in prof:
            verts.append((math.cos(a) * r * W, math.sin(a) * r * W, z * W))
    P = len(prof)
    rows = n if full else n
    for i in range(rows):
        j = (i + 1) % n if full else i + 1
        for k in range(P - 1):
            faces.append((i * P + k, j * P + k, j * P + k + 1, i * P + k + 1))
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.shade_smooth(); me.update()
    ob = bpy.data.objects.new(name, me); sc.collection.objects.link(ob); me.materials.append(m)

annulus(0.425, 0.455, 0.010, ink, name='outer')
annulus(0.360, 0.368, 0.005, ink, name='inner')
# 光の弧は画像の左上（Blender の座標では x<0, y>0 → 角度 90〜180 の側）
annulus(0.315, 0.321, 0.004, accent, a0=106, a1=162, name='arc')

# 文字
bpy.ops.object.text_add(location=(0, 0, 0))
t = bpy.context.active_object
t.data.body = 'Sotto'
try:
    t.data.font = bpy.data.fonts.load(FONT)
except Exception as e:
    print('font', e)
t.data.align_x = 'CENTER'; t.data.align_y = 'CENTER'
t.data.size = W * 0.205
t.data.extrude = W * 0.004
t.data.bevel_depth = W * 0.0008; t.data.bevel_resolution = 2
t.location.z = W * 0.006
t.data.materials.append(ink)
# 幅を輪の内側の 6 割ほどにそろえる
bpy.context.view_layer.update()
k = (W * 0.50) / max(t.dimensions.x, 1e-6)
t.scale = (k, k, 1)

# 紙
bpy.ops.mesh.primitive_plane_add(size=W * 1.6)
paper = bpy.context.active_object
pm = bpy.data.materials.new('paper'); pm.use_nodes = True
nt = pm.node_tree; b = nt.nodes['Principled BSDF']
b.inputs['Base Color'].default_value = (0.012, 0.012, 0.014, 1) if dark else (0.93, 0.92, 0.905, 1)
b.inputs['Roughness'].default_value = 0.85
noise = nt.nodes.new('ShaderNodeTexNoise'); noise.inputs['Scale'].default_value = 320
bump = nt.nodes.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = 0.025
nt.links.new(noise.outputs['Fac'], bump.inputs['Height']); nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
paper.data.materials.append(pm)

bpy.ops.object.light_add(type='AREA', location=(-6, 6, 9))
L = bpy.context.active_object; L.data.size = 16; L.data.energy = 2600 if not dark else 1100
L.rotation_mode = 'QUATERNION'; L.rotation_quaternion = (-L.location.normalized()).to_track_quat('-Z', 'Y')
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.55 if not dark else 0.15

bpy.ops.object.camera_add(location=(0, 0, 20))
cam = bpy.context.active_object; cam.data.type = 'ORTHO'; cam.data.ortho_scale = W
sc.camera = cam; sc.render.filepath = out
bpy.ops.render.render(write_still=True)
