"""Render a quick turntable-style preview of a built .blend: Blender -b out/<name>.blend --python preview.py -- out.png"""
import sys, math, bpy, mathutils
out = sys.argv[sys.argv.index("--") + 1]
sc = bpy.context.scene
objs = [o for o in sc.objects if o.type == "MESH"]
mn = mathutils.Vector((1e9,) * 3); mx = -mn
for o in objs:
    for c in o.bound_box:
        w = o.matrix_world @ mathutils.Vector(c); mn = mathutils.Vector(map(min, mn, w)); mx = mathutils.Vector(map(max, mx, w))
ctr = (mn + mx) / 2; size = max(mx - mn)
bpy.ops.mesh.primitive_plane_add(size=size * 20, location=(ctr.x, ctr.y, mn.z))
floor = bpy.context.object; m = bpy.data.materials.new("floor"); m.use_nodes = True
m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.82, 0.78, 0.72, 1); floor.data.materials.append(m)
cam_d = size * 2.6
bpy.ops.object.camera_add(location=(ctr.x + cam_d * 0.35, ctr.y - cam_d, ctr.z + cam_d * 0.45))
cam = bpy.context.object; sc.camera = cam
d = ctr - cam.location; cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
bpy.ops.object.light_add(type="AREA", location=(ctr.x - size, ctr.y - size * 1.5, ctr.z + size * 2.5))
L = bpy.context.object; L.data.energy = 60 * size * size * 40; L.data.size = size * 2
L.rotation_euler = (ctr - L.location).to_track_quat("-Z", "Y").to_euler()
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.9, 0.88, 0.85, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
sc.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE_NEXT"
sc.render.resolution_x = 700; sc.render.resolution_y = 700; sc.render.filepath = out
bpy.ops.render.render(write_still=True)
