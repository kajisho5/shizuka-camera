"""Blender でインクの粒のしるしを描く。
blender -b -P render.py -- light|dark out.png [size]
粒は少し盛り上がったつやのあるインクの滴、紙はうっすら目のある白（暗い方は黒い紙）。"""
import bpy, json, math, sys, os
argv = sys.argv[sys.argv.index('--') + 1:]
mode, out = argv[0], argv[1]
size = int(argv[2]) if len(argv) > 2 else 1024
here = os.path.dirname(os.path.abspath(__file__))
pts = json.load(open(os.path.join(here, 'points.json')))

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = int(os.environ.get("SAMPLES", "128"))
sc.cycles.use_denoising = False
sc.render.resolution_x = sc.render.resolution_y = size
sc.render.film_transparent = False
sc.view_settings.view_transform = 'Standard'
sc.view_settings.look = 'None'

dark = mode == 'dark'
inks = ([(92, 52, 70), (150, 70, 95), (60, 58, 72)] if not dark
        else [(240, 205, 215), (250, 170, 190), (225, 225, 235)])

def srgb(c):
    def f(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1)

def ink_mat(name, col):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = srgb(col)
    b.inputs['Roughness'].default_value = 0.32
    b.inputs['Coat Weight'].default_value = 0.6
    b.inputs['Coat Roughness'].default_value = 0.08
    return m

# 粒：上から見て丸く、少し盛り上がった滴（つぶした球）
W = 10.0  # 正方形 1 辺の大きさ
# 1 つの滴の形を先に作り、位置と大きさだけ変えて並べる（bmesh の操作を繰り返すと遅いため）
U, V = 14, 6
unit_v = [(0.0, 0.0, 0.38)]
for j in range(1, V + 1):
    t = (math.pi / 2) * j / V
    for i in range(U):
        a = 2 * math.pi * i / U
        unit_v.append((math.cos(a) * math.sin(t), math.sin(a) * math.sin(t), 0.38 * math.cos(t)))
unit_f = [(0, 1 + i, 1 + (i + 1) % U) for i in range(U)]
for j in range(V - 1):
    r0, r1 = 1 + j * U, 1 + (j + 1) * U
    for i in range(U):
        unit_f.append((r0 + i, r1 + i, r1 + (i + 1) % U, r0 + (i + 1) % U))
verts, faces, mats = [], [], []
for x, y, r, k in pts:
    rr = r * W; base = len(verts)
    cx, cy = (x - 0.5) * W, (0.5 - y) * W
    verts += [(cx + vx * rr, cy + vy * rr, vz * rr) for vx, vy, vz in unit_v]
    faces += [tuple(base + q for q in f) for f in unit_f]
    mats += [k] * len(unit_f)
me = bpy.data.meshes.new('dots')
me.from_pydata(verts, [], faces)
me.polygons.foreach_set('material_index', mats)
me.shade_smooth()
me.update()
ob = bpy.data.objects.new('dots', me); sc.collection.objects.link(ob)
for i, c in enumerate(inks):
    me.materials.append(ink_mat(f'ink{i}', c))

# 紙：細かい目の凹凸だけ
bpy.ops.mesh.primitive_plane_add(size=W * 1.6)
paper = bpy.context.active_object
pm = bpy.data.materials.new('paper'); pm.use_nodes = True
nt = pm.node_tree; b = nt.nodes['Principled BSDF']
b.inputs['Base Color'].default_value = (0.012, 0.012, 0.014, 1) if dark else (0.93, 0.92, 0.905, 1)
b.inputs['Roughness'].default_value = 0.85
noise = nt.nodes.new('ShaderNodeTexNoise'); noise.inputs['Scale'].default_value = 320
bump = nt.nodes.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = 0.025
nt.links.new(noise.outputs['Fac'], bump.inputs['Height'])
nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
paper.data.materials.append(pm)

# 光：左上からのやわらかい面の光と、弱い全体の光
bpy.ops.object.light_add(type='AREA', location=(-6, 6, 9))
L = bpy.context.active_object; L.data.size = 16; L.data.energy = 2600 if not dark else 900
L.rotation_euler = (math.radians(35), 0, math.radians(-135))
L.rotation_mode = 'QUATERNION'
direction = -L.location.normalized()
L.rotation_quaternion = direction.to_track_quat('-Z', 'Y')
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.55 if not dark else 0.12

# 真上から（正射影）
bpy.ops.object.camera_add(location=(0, 0, 20))
cam = bpy.context.active_object; cam.data.type = 'ORTHO'; cam.data.ortho_scale = W * 1.0
sc.camera = cam
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
