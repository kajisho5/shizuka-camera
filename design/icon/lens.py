# blender -b -P lens.py -- <style A|B> <out.png> [layer all|bg|ring|glass]
import bpy, sys, math
argv = sys.argv[sys.argv.index("--")+1:]
style, out = argv[0], argv[1]
layer = argv[2] if len(argv) > 2 else "all"

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = 256
sc.cycles.use_denoising = False
sc.render.resolution_x = sc.render.resolution_y = 1024
sc.render.film_transparent = layer != "all"
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'None'

def mat(name, color, metal=0.0, rough=0.4, coat=0.0, emit=None, strength=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    n = m.node_tree.nodes; p = n["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    p.inputs["Coat Weight"].default_value = coat
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1)
        p.inputs["Emission Strength"].default_value = strength
    return m

def cyl(r, depth, z, m, verts=256, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=(0, 0, z - depth/2))
    o = bpy.context.object; o.data.materials.append(m)
    bpy.ops.object.shade_smooth()
    if bevel:
        b = o.modifiers.new("b", 'BEVEL'); b.width = bevel; b.segments = 4; b.limit_method = 'ANGLE'
    return o

def ring(r_out, r_in, depth, z, m, bevel=0.006):
    o = cyl(r_out, depth, z, m, bevel=bevel)
    bpy.ops.mesh.primitive_cylinder_add(vertices=256, radius=r_in, depth=depth*3, location=(0, 0, z))
    cut = bpy.context.object
    bo = o.modifiers.new("cut", 'BOOLEAN'); bo.object = cut; bo.operation = 'DIFFERENCE'
    o.modifiers.move(len(o.modifiers)-1, 0)
    cut.hide_render = True; cut.hide_viewport = True
    return o

show_bg = layer in ("all", "bg")
show_ring = layer in ("all", "ring")
show_glass = layer in ("all", "glass")

# 背景
if show_bg:
    bpy.ops.mesh.primitive_plane_add(size=2.4, location=(0, 0, -0.6))
    bg = bpy.context.object
    if style == "A":
        m = mat("bg", (0.012, 0.012, 0.014), rough=0.9)
    else:
        m = mat("bg", (0.86, 0.85, 0.82), rough=1.0)
    bg.data.materials.append(m)

if style == "A":
    black = mat("anod", (0.02, 0.02, 0.022), metal=1.0, rough=0.38)
    satin = mat("satin", (0.015, 0.015, 0.017), metal=0.6, rough=0.55)
    silver = mat("silver", (0.75, 0.75, 0.76), metal=1.0, rough=0.18)
    glass = mat("glass", (0.003, 0.004, 0.009), rough=0.05, coat=1.0)
    glass.node_tree.nodes["Principled BSDF"].inputs["Coat Tint"].default_value = (0.55, 0.35, 1.0, 1)
    inner = mat("inner", (0.006, 0.01, 0.02), rough=0.08, coat=1.0)
else:
    black = mat("ceramic", (0.88, 0.87, 0.84), metal=0.0, rough=0.55)   # 白い陶器のような鏡筒
    satin = mat("gap", (0.03, 0.03, 0.035), metal=0.0, rough=0.5)
    silver = mat("accent", (0.95, 0.35, 0.12), metal=0.0, rough=0.4)     # 細い朱色の線（アクセント）
    glass = mat("glass", (0.004, 0.008, 0.02), rough=0.04, coat=1.0)
    inner = mat("inner", (0.008, 0.016, 0.04), rough=0.06, coat=1.0)

if show_ring:
    ring(0.80, 0.70, 0.22, 0.0, black)                 # 鏡筒
    if style == "A":
        # ローレット（細い溝）
        for i in range(120):
            a = 2*math.pi*i/120
            bpy.ops.mesh.primitive_cube_add(size=1, location=(0.775*math.cos(a), 0.775*math.sin(a), -0.02), rotation=(0, 0, a))
            c = bpy.context.object; c.scale = (0.03, 0.008, 0.08); c.data.materials.append(satin)
    ring(0.705, 0.685, 0.20, 0.012, silver, bevel=0.003)  # 銀の細い輪
    ring(0.685, 0.56, 0.30, -0.04, satin)               # 内側の黒い段
if show_glass:
    bpy.ops.mesh.primitive_uv_sphere_add(segments=128, ring_count=64, radius=0.56, location=(0, 0, -0.16))
    g = bpy.context.object; g.scale = (1, 1, 0.42); g.data.materials.append(glass); bpy.ops.object.shade_smooth()
    if True:
        bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=0.22, location=(0.0, 0.0, 0.03))
        g2 = bpy.context.object; g2.scale = (1, 1, 0.35); g2.data.materials.append(inner); bpy.ops.object.shade_smooth()

# 光（ガラスに映り込む色の光を含む）
def area(loc, size, energy, color, rot):
    bpy.ops.object.light_add(type='AREA', location=loc, rotation=rot)
    l = bpy.context.object; l.data.size = size; l.data.energy = energy; l.data.color = color
    l.visible_glossy = False  # 光の形（四角）はガラスに映さない
    return l
def emitter(loc, rot, sx, sy, color, strength):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
    p = bpy.context.object; p.scale = (sx, sy, 1)
    p.data.materials.append(mat("e", (0, 0, 0), emit=color, strength=strength))
    p.visible_camera = False
    return p

area((-1.2, 1.4, 2.2), 1.6, 220 if style == "A" else 120, (1, 1, 1), (math.radians(-35), math.radians(-30), 0))
area((1.6, -1.0, 1.4), 1.0, 40, (1, 1, 1), (math.radians(40), math.radians(45), 0))
def glow(loc, rot, size, color, strength):
    """中心が明るく、外へ向かって暗くなる光の板（ガラスにやわらかい色の映り込みを作る）"""
    bpy.ops.mesh.primitive_plane_add(size=size, location=loc, rotation=rot)
    p = bpy.context.object; p.visible_camera = False
    m = bpy.data.materials.new("g"); m.use_nodes = True
    nt = m.node_tree; n = nt.nodes; n.clear()
    tc = n.new("ShaderNodeTexCoord"); gr = n.new("ShaderNodeTexGradient"); gr.gradient_type = 'SPHERICAL'
    mp = n.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (2/size, 2/size, 2/size)
    cr = n.new("ShaderNodeValToRGB")
    cr.color_ramp.elements[0].position = 0.0; cr.color_ramp.elements[0].color = (0, 0, 0, 1)
    cr.color_ramp.elements[1].position = 1.0; cr.color_ramp.elements[1].color = (*color, 1)
    em = n.new("ShaderNodeEmission"); em.inputs["Strength"].default_value = strength
    out = n.new("ShaderNodeOutputMaterial")
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], gr.inputs["Vector"])
    nt.links.new(gr.outputs["Fac"], cr.inputs["Fac"]); nt.links.new(cr.outputs["Color"], em.inputs["Color"])
    tr = n.new("ShaderNodeBsdfTransparent"); ad = n.new("ShaderNodeAddShader")
    nt.links.new(tr.outputs["BSDF"], ad.inputs[0]); nt.links.new(em.outputs["Emission"], ad.inputs[1])
    nt.links.new(ad.outputs["Shader"], out.inputs["Surface"])  # 光るだけで、後ろを隠さない
    p.data.materials.append(m)
    return p
if style == "A":
    # マルチコートの紫（左上）と緑（右下）、小さな白いきらめき
    glow((-0.9, 0.9, 1.5), (math.radians(-30), math.radians(-30), 0), 2.2, (0.55, 0.3, 1.0), 5)
    glow((1.0, -0.8, 1.4), (math.radians(30), math.radians(32), 0), 1.6, (0.15, 0.85, 0.7), 4)
    glow((-0.55, 0.65, 2.2), (math.radians(-14), math.radians(-14), 0), 0.35, (1, 1, 1), 40)
else:
    glow((-0.9, 0.9, 1.5), (math.radians(-30), math.radians(-30), 0), 2.0, (0.75, 0.85, 1.0), 4)
    glow((1.0, -0.8, 1.4), (math.radians(30), math.radians(32), 0), 1.4, (1.0, 0.55, 0.3), 2.5)
    glow((-0.55, 0.65, 2.2), (math.radians(-14), math.radians(-14), 0), 0.35, (1, 1, 1), 40)

w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.02, 0.022, 1) if style == "A" else (0.35, 0.35, 0.35, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 1.0

bpy.ops.object.camera_add(location=(0, 0, 6), rotation=(0, 0, 0))
cam = bpy.context.object; cam.data.type = 'ORTHO'; cam.data.ortho_scale = 2.0
sc.camera = cam
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
