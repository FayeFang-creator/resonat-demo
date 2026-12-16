"""Turns the Sketchfab downloads (blender/src/*.usdz) into app-ready models in Models3D.

run: /Applications/Blender.app/Contents/MacOS/Blender -b --python blender/prepare_downloads.py -- [moka chess snowman yarn]

  moka    → moka_pot.usdz      body red enamel, handle + knob black
  chess   → chess.usdz         maple and walnut; pieces split out as piece_* so each can hop
  snowman → snowman.usdz       goes inside the code-built snow globe
  yarn    → yarn.usdz          wrapped in a "ball" pivot at its centre so it can roll
Credits: see visionos/CREDITS.md (all CC BY 4.0).
"""
import sys, pathlib, collections
import bpy, bmesh, mathutils
import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
SRC = HERE / "src"
OUT = HERE.parent / "AmbientHome" / "AmbientHome" / "Models3D"


def load(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=str(SRC / name))
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def mat(name, hex_, rough, metal=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    h = hex_.lstrip("#"); rgb = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    b.inputs["Base Color"].default_value = (*[(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for c in rgb], 1)
    b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal
    return m


def bounds(objs):
    mn = mathutils.Vector((1e9,) * 3); mx = -mn
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ mathutils.Vector(c)
            mn = mathutils.Vector(map(min, mn, w)); mx = mathutils.Vector(map(max, mx, w))
    return mn, mx


def bake_transforms(objs):
    """Apply all parent transforms so every mesh sits in world space, then drop the import hierarchy."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw; o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH": bpy.data.objects.remove(o)


def ground(objs):
    """Base centre at the origin."""
    mn, mx = bounds(objs)
    off = mathutils.Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
    for o in objs:
        o.location -= off


def export(name):
    OUT.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "out" / f"{name}.blend"))
    bpy.ops.wm.usd_export(filepath=str(OUT / f"{name}.usdz"), export_materials=True,
                          convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
                          export_global_up_selection="Y", generate_preview_surface=True,
                          export_textures_mode="NEW", overwrite_textures=True)
    print("exported", name)


def moka():
    objs = load("Moka_Coffee_Pot.usdz")
    alu = mat("aluminium", "#B8BBBE", rough=0.32, metal=1.0)
    black = mat("bakelite", "#1B1A19", rough=0.45)
    steel = mat("valve", "#C9C3B8", rough=0.25, metal=1.0)
    role = {o.name: (o.parent.name if o.parent else o.name) for o in objs}
    bake_transforms(objs)
    for o in objs:
        part = role[o.name]
        m = black if part.startswith(("handle", "lid_bolt")) else steel if part.startswith("valve") else alu
        o.data.materials.clear(); o.data.materials.append(m)
        o.name = part
    ground(objs)
    # "spout": the tip of the pouring lip (the upper chamber's point furthest from the pot's axis,
    # high up). The app lets the coffee bubbles rise from here.
    upper = next(o for o in objs if o.name.startswith("upper_part"))
    mn, mx = bounds(objs)
    pts = [upper.matrix_world @ v.co for v in upper.data.vertices]
    top = [p for p in pts if p.z > mn.z + (mx.z - mn.z) * 0.6]
    tip = max(top, key=lambda p: p.xy.length)
    bpy.ops.object.empty_add(location=tip); bpy.context.object.name = "spout"
    print("moka spout at", tuple(round(c, 3) for c in tip), "height", round(mx.z - mn.z, 3))
    export("moka_pot")


def recolour_chess_texture(img):
    """Keep the original grain and give each band a separate warm wood finish."""
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    # Blender reads the four atlas bands from the bottom up.
    colours = [(0.90, 0.785, 0.64),  # maple squares
               (0.445, 0.298, 0.222),  # walnut squares
               (0.46, 0.265, 0.18),  # dark pieces
               (0.965, 0.855, 0.685)]  # light pieces
    for band, colour in zip(np.split(px, 4), colours):
        rgb = band[:, :, :3]
        lum = rgb.mean(axis=2, keepdims=True)
        grain = (lum - lum.mean()) / max(lum.std(), 1e-4)
        rgb[:] = np.clip(np.array(colour) * (1 + 0.068 * grain.clip(-3, 3)), 0, 1)
    img.pixels[:] = px.ravel()
    img.scale(1536, 1536)
    path = HERE / "out" / "chess_baseColor.png"
    img.filepath_raw = str(path); img.file_format = "PNG"; img.save()
    # The source image is packed inside the downloaded USDZ, which the exporter can't copy
    # once edited: hand it a plain image loaded from the PNG on disk instead.
    fresh = bpy.data.images.load(str(path), check_existing=False)
    fresh.name = "chess_wood"
    return fresh


def chess():
    objs = load("Bauhaus_Chess_Set_Model_XVI.usdz")
    bake_transforms(objs)
    for m in bpy.data.materials:
        if not m.use_nodes: continue
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and "baseColor" in n.image.name:
                n.image = recolour_chess_texture(n.image)
            if n.type == "BSDF_PRINCIPLED":
                # A satin oil finish keeps the grain visible under bright room reflections.
                rough = n.inputs["Roughness"]
                for link in list(rough.links):
                    m.node_tree.links.remove(link)
                rough.default_value = 0.56
    # The download stores every face unwelded. Weld first so each solid becomes one island:
    # the two board slabs, a flat plinth per piece, and the piece's body (1–3 blocks) on top.
    board = objs[0]
    bpy.ops.object.select_all(action="DESELECT"); board.select_set(True)
    bpy.context.view_layer.objects.active = board
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-4)
    bpy.ops.mesh.separate(type="LOOSE"); bpy.ops.object.mode_set(mode="OBJECT")
    parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mn, mx = bounds(parts)
    size = max(mx.x - mn.x, mx.y - mn.y)
    box = {p: bounds([p]) for p in parts}
    board_parts = [p for p in parts if max(box[p][1].x - box[p][0].x, box[p][1].y - box[p][0].y) > size * 0.5]
    rest = [p for p in parts if p not in board_parts]
    # Islands stacked on the same spot (plinth, body, cap) are one piece. Pieces stand ~1.5
    # squares-widths apart, so centres closer than a third of a square belong together.
    def centre(p): return (box[p][0] + box[p][1]) / 2
    pieces = []
    for p in rest:
        c = centre(p)
        group = next((g for g in pieces if (centre(g[0]).xy - c.xy).length < size / 8 / 3), None)
        if group: group.append(p)
        else: pieces.append([p])
    def join(group, name):
        bpy.ops.object.select_all(action="DESELECT")
        for o in group: o.select_set(True)
        bpy.context.view_layer.objects.active = group[0]
        if len(group) > 1: bpy.ops.object.join()
        o = bpy.context.view_layer.objects.active; o.name = name
        bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
        return o
    join(board_parts, "board")
    for i, group in enumerate(pieces):
        join(group, f"piece_{i}")
    print("chess: board parts", len(board_parts), "pieces", len(pieces))
    ground([o for o in bpy.context.scene.objects if o.type == "MESH"])
    export("chess")


def snowman():
    objs = load("Snowman.usdz")
    bake_transforms(objs); ground(objs)
    export("snowman")


def yarn():
    objs = load("Ball_Of_Yarn.usdz")
    bake_transforms(objs); ground(objs)
    mn, mx = bounds(objs)
    bpy.ops.object.empty_add(location=(mn + mx) / 2); pivot = bpy.context.object; pivot.name = "ball"
    for o in objs:
        mw = o.matrix_world.copy(); o.parent = pivot; o.matrix_world = mw
    export("yarn")


JOBS = {"moka": moka, "chess": chess, "snowman": snowman, "yarn": yarn}
(HERE / "out").mkdir(exist_ok=True)
for job in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else JOBS):
    JOBS[job]()
