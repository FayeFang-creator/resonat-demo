"""Builds the hand-made Ambient Home objects and exports USDZ into the app's Models3D folder.

run: /Applications/Blender.app/Contents/MacOS/Blender -b --python blender/build_models.py -- [names…]

Named parts are animated by the app ("state is the explanation"):
  dial → turns (spin)   tulip_i → sways in the breeze   petal_i_k → falls while playing
  plush → sways (dance)
"""
import math, sys, pathlib
import bpy, bmesh
from mathutils import Matrix, Vector

OUT = pathlib.Path(__file__).resolve().parent.parent / "AmbientHome" / "AmbientHome" / "Models3D"
SRC = pathlib.Path(__file__).resolve().parent / "out"


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, hex_, rough=0.5, metal=0.0, sheen=0.0, tex=None):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    if tex:   # a painted glaze: image on the lathe's UVs
        node = m.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(tex), check_existing=False)
        m.node_tree.links.new(node.outputs["Color"], b.inputs["Base Color"])
    h = hex_.lstrip("#")
    rgb = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    b.inputs["Base Color"].default_value = (*lin, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def finish(obj, m, bevel=0.0, subsurf=0, smooth=True):
    obj.data.materials.append(m)
    if bevel:
        mod = obj.modifiers.new("bevel", "BEVEL"); mod.width = bevel; mod.segments = 3
    if subsurf:
        mod = obj.modifiers.new("sub", "SUBSURF"); mod.levels = subsurf; mod.render_levels = subsurf
    if smooth:
        bpy.ops.object.select_all(action="DESELECT"); obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.shade_smooth()
    return obj


def cyl(name, r, h, loc, m, verts=48, **kw):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=h, location=loc)
    o = bpy.context.object; o.name = name
    return finish(o, m, **kw)


def sphere(name, r, loc, m, scale=(1, 1, 1), **kw):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=40, ring_count=20, radius=r, location=loc)
    o = bpy.context.object; o.name = name; o.scale = scale
    return finish(o, m, **kw)


def box(name, size, loc, m, rot=(0, 0, 0), **kw):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name; o.scale = size
    return finish(o, m, smooth=False, **kw)


def arc(name, R, r, start, end, loc, m, rot=(0, 0, 0)):
    """A partial torus (a smile)."""
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=48, minor_segments=10,
                                     location=loc, rotation=rot)
    o = bpy.context.object; o.name = name
    bm = bmesh.new(); bm.from_mesh(o.data)
    kill = [v for v in bm.verts if not (start <= (math.atan2(v.co.y, v.co.x) % (2 * math.pi)) <= end)]
    bmesh.ops.delete(bm, geom=kill, context="VERTS"); bm.to_mesh(o.data); bm.free()
    return finish(o, m)


def group(name, children, origin=(0, 0, 0)):
    bpy.ops.object.empty_add(location=origin); g = bpy.context.object; g.name = name
    for c in children:
        mw = c.matrix_world.copy(); c.parent = g; c.matrix_world = mw
    return g


def export(name):
    OUT.mkdir(parents=True, exist_ok=True); SRC.mkdir(exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(SRC / f"{name}.blend"))
    bpy.ops.wm.usd_export(filepath=str(OUT / f"{name}.usdz"), export_materials=True,
                          convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
                          export_global_up_selection="Y", generate_preview_surface=True,
                          export_textures_mode="NEW", overwrite_textures=True)
    print("exported", OUT / f"{name}.usdz")


# ---------------------------------------------------------------- objects

def mesh_obj(name, bm, m, smooth=True):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    return finish(o, m, smooth=smooth)


def lathe(name, profile, m, segs=72):
    """Revolve (r, z) points around Z. The last ring is capped (the inside floor of the neck)."""
    bm = bmesh.new()
    rings = [[bm.verts.new((r * math.cos(i / segs * 2 * math.pi), r * math.sin(i / segs * 2 * math.pi), z))
              for i in range(segs)] for r, z in profile]
    for lo, hi in zip(rings, rings[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    # UVs: u goes once around, v climbs the profile by arc length (for painted patterns)
    acc = [0.0]
    for (r0, z0), (r1, z1) in zip(profile, profile[1:]):
        acc.append(acc[-1] + math.hypot(r1 - r0, z1 - z0))
    uv = bm.loops.layers.uv.new("UVMap")
    faces = [f for f in bm.faces]
    k = 0
    for ring_i in range(len(rings) - 1):
        for i in range(segs):
            f = faces[k]; k += 1
            us = [i / segs, (i + 1) / segs, (i + 1) / segs, i / segs]
            vs = [acc[ring_i], acc[ring_i], acc[ring_i + 1], acc[ring_i + 1]]
            for loop, u_, v_ in zip(f.loops, us, vs):
                loop[uv].uv = (u_, v_ / acc[-1])
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    return mesh_obj(name, bm, m)


def bezier(p0, p1, p2, p3, t):
    u = 1 - t
    return p0 * u ** 3 + p1 * 3 * u * u * t + p2 * 3 * u * t * t + p3 * t ** 3


def tube(name, pts, r0, r1, m, sides=8):
    """A tapered tube along a polyline (stems)."""
    bm = bmesh.new()
    t0 = (pts[1] - pts[0]).normalized()
    n = t0.cross(Vector((0, 0, 1)) if abs(t0.z) < 0.9 else Vector((1, 0, 0))).normalized()
    rings = []
    for k, c in enumerate(pts):
        t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        n = (n - t * n.dot(t)).normalized(); b = t.cross(n)
        r = r0 + (r1 - r0) * k / (len(pts) - 1)
        rings.append([bm.verts.new(c + (n * math.cos(a) + b * math.sin(a)) * r)
                      for a in (i / sides * 2 * math.pi for i in range(sides))])
    for lo, hi in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    return mesh_obj(name, bm, m)


def leaf(name, start, ctrl, end, width, m, rows=14):
    """A long folded tulip leaf along a curve, slightly thickened so it reads from both sides."""
    bm = bmesh.new(); grid = []
    up = Vector((0, 0, 1))
    for k in range(rows + 1):
        s = k / rows
        c = start * (1 - s) ** 2 + ctrl * 2 * (1 - s) * s + end * s * s
        tan = (ctrl - start) * 2 * (1 - s) + (end - ctrl) * 2 * s
        side = tan.cross(up).normalized(); nrm = side.cross(tan).normalized()
        w = width * (math.sin(math.pi * min(s * 1.15, 1)) ** 0.7) + 0.0008
        fold = nrm * w * 0.35
        grid.append([bm.verts.new(c + side * w + fold), bm.verts.new(c), bm.verts.new(c - side * w + fold)])
    for lo, hi in zip(grid, grid[1:]):
        for i in range(2):
            bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    o = mesh_obj(name, bm, m)
    mod = o.modifiers.new("thick", "SOLIDIFY"); mod.thickness = 0.0012; mod.offset = 0
    return o


def vase():
    """Red glazed vase with a big armful of tulips drooping over the rim (after the user's photo).
    Each tulip_i swings in the breeze from its stem base; petal_i_k drop off one by one while it plays."""
    reset()
    import random
    rnd = random.Random(7)
    glaze = mat("glaze_red", "#A1261B", rough=0.08)
    dark = mat("vase_inside", "#3A0D08", rough=0.9)
    stem_m = mat("stem", "#93A85E", rough=0.55)
    leaf_m = mat("leaf", "#5F8A52", rough=0.5)
    outer_p = mat("petal_outer", "#B8361E", rough=0.45)
    inner_p = mat("petal_inner", "#CC4A26", rough=0.45)
    base_m = mat("receptacle", "#B9B45A", rough=0.6)
    profile = [(0.060, 0.0), (0.068, 0.006), (0.079, 0.035), (0.088, 0.085), (0.090, 0.135), (0.087, 0.175),
               (0.078, 0.205), (0.062, 0.228), (0.047, 0.246), (0.039, 0.268), (0.036, 0.300), (0.038, 0.322),
               (0.044, 0.336), (0.047, 0.342), (0.043, 0.346), (0.035, 0.336), (0.032, 0.300), (0.032, 0.280)]
    lathe("vase_body", profile, glaze)
    cyl("vase_shadow", 0.031, 0.001, (0, 0, 0.29), dark, smooth=False)
    mouth = Vector((0, 0, 0.30))
    n = 22
    for i in range(n):
        upright = i < 4
        az = (i / n) * 2 * math.pi + rnd.uniform(-0.2, 0.2)
        out = Vector((math.cos(az), math.sin(az), 0))
        p0 = mouth + out * rnd.uniform(0, 0.02)
        if upright:
            p1 = p0 + Vector((0, 0, 0.12)) + out * 0.01
            p2 = p0 + Vector((0, 0, 0.21)) + out * rnd.uniform(0.02, 0.05)
            p3 = p0 + Vector((0, 0, rnd.uniform(0.23, 0.29))) + out * rnd.uniform(0.04, 0.08)
        else:
            reach = rnd.uniform(0.13, 0.24); drop = rnd.uniform(-0.09, 0.06)   # heads stay above the table
            p1 = p0 + Vector((0, 0, rnd.uniform(0.08, 0.14))) + out * 0.02
            p2 = p0 + Vector((0, 0, rnd.uniform(0.12, 0.18))) + out * reach * 0.75
            p3 = p0 + Vector((0, 0, drop)) + out * reach
        pts = [bezier(p0, p1, p2, p3, k / 20) for k in range(21)]
        parts = [tube(f"stem_{i}", pts, 0.0034, 0.0026, stem_m)]
        # head: cup of 3 outer + 3 inner petals around the stem's end direction
        d = (pts[-1] - pts[-2]).normalized()
        head = Matrix.Translation(pts[-1]) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        size = rnd.uniform(0.9, 1.15)
        parts.append(sphere(f"receptacle_{i}", 0.0055 * size, pts[-1], base_m))
        for k in range(6):
            inner = k >= 3
            a = (k % 3) * 2 * math.pi / 3 + (math.pi / 3 if inner else 0) + rnd.uniform(-0.15, 0.15)
            w, th, ln = (0.019, 0.006, 0.036) if inner else (0.023, 0.007, 0.040)
            off = 0.008 if inner else 0.013
            bpy.ops.mesh.primitive_uv_sphere_add(segments=14, ring_count=8, radius=1)
            pt = bpy.context.object; pt.name = f"petal_{i}_{k}"
            pt.matrix_world = (head @ Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((0, off * size, ln * 0.8 * size))
                               @ Matrix.Rotation(-0.22, 4, "X") @ Matrix.Diagonal((w * size, th * size, ln * size, 1)))
            finish(pt, inner_p if inner else outer_p)
            parts.append(pt)
        for j in range(2):
            s0 = pts[rnd.randint(3, 8)]
            la = az + rnd.uniform(-0.7, 0.7)
            lo = Vector((math.cos(la), math.sin(la), 0))
            ln = rnd.uniform(0.11, 0.17)
            parts.append(leaf(f"leaf_{i}_{j}", s0, s0 + Vector((0, 0, 0.07)) + lo * 0.03,
                              s0 + lo * ln + Vector((0, 0, rnd.uniform(-0.06, 0.03))), rnd.uniform(0.024, 0.032), leaf_m))
        group(f"tulip_{i}", parts, origin=p0)
    export("vase")


def plush():
    """Fluffy cream plush after the user's photo: an egg of fur on two stubby feet, arms tucked at
    the sides, two pin eyes and a brown nose. Real hair can't render on Vision Pro, so the fur is
    thousands of little tufts combed slightly down."""
    reset()
    import random
    rnd = random.Random(3)
    skin = mat("plush_skin", "#E2CBA5", rough=0.95)
    fur_m = mat("plush_fur", "#EBD7B3", rough=0.9)
    ink = mat("eye", "#141210", rough=0.2)
    nose_m = mat("nose", "#7E4E35", rough=0.35)
    # body: egg, a little narrower towards the head
    body = sphere("plush_body", 1, (0, 0, 0.088), skin, scale=(0.056, 0.050, 0.074))
    bpy.ops.object.select_all(action="DESELECT"); body.select_set(True); bpy.context.view_layer.objects.active = body
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for v in body.data.vertices:
        k = 1 - 0.18 * max(0, v.co.z / 0.074)
        v.co.x *= k; v.co.y *= k
    arms = [sphere("plush_arm", 1, (sx * 0.044, 0.004, 0.066), skin, scale=(0.017, 0.02, 0.044)) for sx in (-1, 1)]
    for a, sx in zip(arms, (-1, 1)):
        a.rotation_euler = (0, sx * 0.08, 0)
    feet = [sphere("plush_foot", 1, (sx * 0.021, -0.004, 0.013), skin, scale=(0.017, 0.02, 0.016)) for sx in (-1, 1)]
    eye_z, eye_y = 0.128, -0.0395
    face = [sphere("plush_eye", 0.0021, (sx * 0.0055, eye_y, eye_z), ink) for sx in (-1, 1)]
    face.append(sphere("plush_nose", 1, (0, eye_y - 0.002, eye_z - 0.009), nose_m, scale=(0.0075, 0.0045, 0.005)))
    # fur: tufts scattered over every surface, area-weighted, combed down, kept off the face
    dg = bpy.context.evaluated_depsgraph_get()
    faces = []
    for o in [body, *arms, *feet]:
        me = o.evaluated_get(dg).to_mesh()
        for f in me.polygons:
            vs = [o.matrix_world @ me.vertices[i].co for i in f.vertices]
            nrm = (o.matrix_world.to_3x3() @ f.normal).normalized()
            area = (vs[1] - vs[0]).cross(vs[2] - vs[0]).length / 2 * (len(vs) - 2)
            faces.append((vs, nrm, area))
    total = sum(a for _, _, a in faces)
    bm = bmesh.new()
    face_pts = [Vector((sx * 0.0055, eye_y, eye_z)) for sx in (-1, 1)] + [Vector((0, eye_y, eye_z - 0.009))]
    tufts = 16000
    for vs, nrm, area in faces:
        for _ in range(int(tufts * area / total + rnd.random())):
            u, v = rnd.random(), rnd.random()
            if u + v > 1: u, v = 1 - u, 1 - v
            base = vs[0] + (vs[1] - vs[0]) * u + (vs[2] - vs[0]) * v
            near = min((base - q).length for q in face_pts)
            if near < 0.007: continue
            ln = rnd.uniform(0.005, 0.010) * (0.5 if near < 0.014 else 1)
            down = Vector((0, 0, -1)); down = down - nrm * down.dot(nrm)   # combed down along the surface
            jit = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * 0.3
            d = (nrm * 0.55 + (down.normalized() if down.length > 1e-4 else nrm) + jit).normalized()
            side = d.cross(Vector((0.3, 0.7, 0.1))).normalized(); side2 = d.cross(side)
            r = 0.0016
            ring = [bm.verts.new(base + (side * math.cos(t) + side2 * math.sin(t)) * r) for t in (0, 2.1, 4.2)]
            tip = bm.verts.new(base + d * ln)
            for a_, b_ in ((0, 1), (1, 2), (2, 0)):
                bm.faces.new((ring[a_], ring[b_], tip))
    fur = mesh_obj("plush_fur", bm, fur_m)
    group("plush", [body, *arms, *feet, *face, fur])
    export("plush")


# ---------------------------------------------------------------- painted glazes
# Painted on a canvas that wraps once around the vase (u) and climbs its profile (v). Shapes are
# given in belly-metres so a circle stays round where the vase is widest.

class Canvas:
    def __init__(self, ground, circ, height, w=2048, h=1024):
        import numpy as np
        self.np = np
        self.w, self.h, self.circ, self.height = w, h, circ, height
        self.px = np.zeros((h, w, 3), np.float32) + np.array(srgb(ground), np.float32)

    def _xy(self, x, y):   # metres → pixels
        return x / self.circ * self.w, y / self.height * self.h

    def ellipse(self, x, y, rx, ry, colour, angle=0.0, ring=0.0):
        """Filled (or, with ring > 0, outlined) rotated ellipse; wraps around the vase."""
        np = self.np
        cx, cy = self._xy(x, y); sx, sy = self.w / self.circ, self.h / self.height
        R = max(rx, ry) * max(sx, sy) + 2
        y0, y1 = int(max(cy - R, 0)), int(min(cy + R + 1, self.h))
        if y0 >= y1: return
        for shift in (-self.w, 0, self.w):
            x0, x1 = int(max(cx + shift - R, 0)), int(min(cx + shift + R + 1, self.w))
            if x0 >= x1: continue
            yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
            dx = (xx - cx - shift) / sx; dy = (yy - cy) / sy
            c, s_ = math.cos(angle), math.sin(angle)
            u = (dx * c + dy * s_) / rx; v = (-dx * s_ + dy * c) / ry
            d = u * u + v * v
            mask = (d <= 1) & (d >= (1 - ring) ** 2 if ring else True)
            self.px[y0:y1, x0:x1][mask] = srgb(colour)

    def band(self, y, thick, colour):
        cy0, cy1 = int(self._xy(0, y - thick / 2)[1]), int(self._xy(0, y + thick / 2)[1]) + 1
        self.px[max(cy0, 0):min(cy1, self.h)] = srgb(colour)

    def line(self, pts, width, colour):
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = max(2, int(math.hypot(x1 - x0, y1 - y0) / (width * 0.4)))
            for t in range(n):
                self.ellipse(x0 + (x1 - x0) * t / n, y0 + (y1 - y0) * t / n, width / 2, width / 2, colour)

    def save(self, name):
        np = self.np
        k = np.ones(3, np.float32) / 3   # soften edges a touch: brush, not vector
        px = self.px
        for axis in (0, 1):
            px = sum(np.roll(px, sh, axis=axis) * k[i] for i, sh in enumerate((-1, 0, 1)))
        img = bpy.data.images.new(name, self.w, self.h)
        # row 0 is the bottom in Blender, and so is v = 0 (the foot)
        rgba = np.concatenate([px, np.ones((self.h, self.w, 1), np.float32)], axis=2)
        img.pixels[:] = rgba.ravel()
        path = SRC / f"{name}.png"
        img.filepath_raw = str(path); img.file_format = "PNG"; img.save()
        return path


def srgb(hex_):
    h = hex_.lstrip("#")
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def lin(hex_):
    h = hex_.lstrip("#")
    return [(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
            for c in (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))]


def profile_length(profile):
    return sum(math.hypot(r1 - r0, z1 - z0) for (r0, z0), (r1, z1) in zip(profile, profile[1:]))


def v_at(profile, z):
    """Arc length up the profile to height z (outer wall only)."""
    acc = 0.0
    for (r0, z0), (r1, z1) in zip(profile, profile[1:]):
        if z1 < z0: break
        seg = math.hypot(r1 - r0, z1 - z0)
        if z <= z1:
            return acc + seg * (z - z0) / max(z1 - z0, 1e-9)
        acc += seg
    return acc


def blue_white_glaze(profile, rnd):
    """Blue-and-white porcelain: cobalt bands at lip, shoulder and foot, a lotus-petal panel
    round the foot, and a scrolling peony vine round the belly."""
    L = profile_length(profile); circ = 2 * math.pi * max(r for r, _ in profile)
    cv = Canvas("#F4F2EC", circ, L)
    cobalt, wash = "#1E3A8A", "#5B7BC4"
    for z, t in ((0.006, 0.006), (0.024, 0.002), (0.205, 0.003), (0.215, 0.0015)):
        cv.band(v_at(profile, z), t, cobalt)
    cv.band(L * 0.985, 0.006, cobalt)
    cv.band(v_at(profile, 0.255), 0.002, cobalt)
    # lotus panels round the foot
    n = 16
    for i in range(n):
        x = (i + 0.5) / n * circ
        cv.ellipse(x, v_at(profile, 0.045), circ / n * 0.38, 0.018, cobalt)
        cv.ellipse(x, v_at(profile, 0.045), circ / n * 0.25, 0.012, wash)
    # peony vine
    y0 = v_at(profile, 0.12)
    amp, waves = 0.03, 3
    wave = lambda x: y0 + amp * math.sin(x / circ * waves * 2 * math.pi)
    cv.line([(x, wave(x)) for x in [circ * k / 300 for k in range(301)]], 0.004, cobalt)
    for k in range(waves * 2):   # leaves on every crest
        x = (k + 0.5) / (waves * 2) * circ
        for j, (dx, dy, a) in enumerate(((-0.02, 0.012, 0.5), (0.02, 0.012, -0.5), (0, -0.016, 1.6))):
            cv.ellipse(x + dx, wave(x) + dy, 0.016, 0.007, cobalt, angle=a)
            cv.ellipse(x + dx, wave(x) + dy, 0.010, 0.0035, wash, angle=a)
    for k in range(waves * 2):   # a big peony on every node
        x = k / (waves * 2) * circ; y = wave(x)
        for ring_r, n_, pw, ph in ((0.026, 10, 0.016, 0.010), (0.016, 8, 0.011, 0.007)):
            for a in range(n_):
                ang = a / n_ * 2 * math.pi + ring_r * 20
                cv.ellipse(x + math.cos(ang) * ring_r, y + math.sin(ang) * ring_r, pw, ph, cobalt, angle=ang)
                cv.ellipse(x + math.cos(ang) * ring_r, y + math.sin(ang) * ring_r, pw * 0.6, ph * 0.5, wash, angle=ang)
        cv.ellipse(x, y, 0.010, 0.010, cobalt); cv.ellipse(x, y, 0.005, 0.005, "#F4F2EC")
    for k in range(12):   # cloud scrolls on the shoulder
        x = (k + 0.5) / 12 * circ; y = v_at(profile, 0.19)
        cv.ellipse(x, y, 0.012, 0.007, cobalt, ring=0.35); cv.ellipse(x + 0.01, y + 0.003, 0.006, 0.004, cobalt, ring=0.45)
    return cv.save("glaze_blue_white")


def folk_glaze(profile, rnd):
    """Cream glaze hand-painted with big bright flowers, leaves and dots (after the user's photo)."""
    L = profile_length(profile); circ = 2 * math.pi * max(r for r, _ in profile)
    cv = Canvas("#EFE5CF", circ, L)
    ochre, teal, leafc = "#C9832B", "#2E8B8B", "#4F8A3C"
    for z, t, c in ((0.008, 0.008, teal), (0.02, 0.003, ochre), (0.19, 0.003, ochre), (0.2, 0.006, teal)):
        cv.band(v_at(profile, z), t, c)
    cv.band(L * 0.98, 0.008, teal)
    for i in range(36):   # dot border above the foot
        cv.ellipse((i + 0.5) / 36 * circ, v_at(profile, 0.032), 0.0028, 0.0028, "#C2452D")
    palette = [("#D9452B", "#F2B134"), ("#E57FA0", "#FBE3A1"), ("#3E6FB5", "#F2B134"), ("#F2B134", "#C2452D")]
    yc = v_at(profile, 0.11)
    spots = [((k + 0.5 * (row % 2)) / 5 * circ, yc + (row - 0.5) * 0.06) for row in range(2) for k in range(5)]
    for k, (x, y) in enumerate(spots):
        x += rnd.uniform(-0.01, 0.01); y += rnd.uniform(-0.008, 0.008)
        petal, heart = palette[k % 4]
        for j in range(3):   # leaves first, under the flower
            ang = rnd.uniform(0, 2 * math.pi)
            cv.ellipse(x + math.cos(ang) * 0.036, y + math.sin(ang) * 0.036, 0.022, 0.009, leafc, angle=ang)
        np_ = rnd.choice((5, 6, 8)); r = rnd.uniform(0.022, 0.03)
        for a in range(np_):
            ang = a / np_ * 2 * math.pi
            cv.ellipse(x + math.cos(ang) * r * 0.75, y + math.sin(ang) * r * 0.75, r * 0.7, r * 0.42, petal, angle=ang)
        cv.ellipse(x, y, r * 0.38, r * 0.38, heart)
        cv.ellipse(x, y, r * 0.16, r * 0.16, "#3B2416")
    for _ in range(40):   # little sprigs of dots
        cv.ellipse(rnd.uniform(0, circ), yc + rnd.uniform(-0.05, 0.05), 0.002, 0.002, teal)
    return cv.save("glaze_folk")


# ---------------------------------------------------------------- flowers for the other vases

def stem_curve(p0, out, rnd, upright):
    if upright:
        h = rnd.uniform(0.17, 0.27)
        p1 = p0 + Vector((0, 0, h * 0.45)); p2 = p0 + Vector((0, 0, h * 0.8)) + out * 0.02
        p3 = p0 + Vector((0, 0, h)) + out * rnd.uniform(0.03, 0.06)
    else:
        reach = rnd.uniform(0.1, 0.17); h = rnd.uniform(0.07, 0.15)
        p1 = p0 + Vector((0, 0, h * 0.7)) + out * 0.02
        p2 = p0 + Vector((0, 0, h)) + out * reach * 0.6
        p3 = p0 + Vector((0, 0, h * 0.85)) + out * reach
    return [bezier(p0, p1, p2, p3, k / 20) for k in range(21)]


def petal_strip(name, start, ctrl, end, width, m, around, rows=10):
    """A long pointed petal (lily tepal) curving outwards; `around` is the head axis."""
    bm = bmesh.new(); grid = []
    for k in range(rows + 1):
        s = k / rows
        c = start * (1 - s) ** 2 + ctrl * 2 * (1 - s) * s + end * s * s
        tan = (ctrl - start) * 2 * (1 - s) + (end - ctrl) * 2 * s
        side = tan.cross(around).normalized()
        nrm = side.cross(tan).normalized()
        w = width * math.sin(math.pi * min(s * 1.05, 1)) ** 0.8 + 0.0005
        grid.append([bm.verts.new(c + side * w - nrm * w * 0.3), bm.verts.new(c), bm.verts.new(c - side * w - nrm * w * 0.3)])
    for lo, hi in zip(grid, grid[1:]):
        for i in range(2):
            bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    o = mesh_obj(name, bm, m)
    mod = o.modifiers.new("thick", "SOLIDIFY"); mod.thickness = 0.001; mod.offset = 0
    return o


def lily(i, pts, rnd, mats):
    """Six recurved tepals, stamens with rust anthers, and a green style."""
    d = (pts[-1] - pts[-2]).normalized()
    c = pts[-1]
    tm = mats["lily_white"] if rnd.random() < 0.55 else mats["lily_pink"]
    parts = []
    ref = Vector((1, 0, 0)) if abs(d.x) < 0.9 else Vector((0, 1, 0))
    e1 = d.cross(ref).normalized(); e2 = d.cross(e1)
    for k in range(6):
        a = k / 6 * 2 * math.pi + (0.2 if k % 2 else 0)
        rad = e1 * math.cos(a) + e2 * math.sin(a)
        L = rnd.uniform(0.05, 0.06)
        parts.append(petal_strip(f"petal_{i}_{k}", c, c + d * L * 0.55 + rad * L * 0.25,
                                 c + d * L * 0.6 + rad * L * 0.85, 0.009 if k % 2 else 0.011, tm, d))
    for k in range(6):
        a = k / 6 * 2 * math.pi
        rad = e1 * math.cos(a) + e2 * math.sin(a)
        tip = c + d * 0.045 + rad * 0.012
        parts.append(tube(f"stamen_{i}_{k}", [c, c + d * 0.025 + rad * 0.004, tip], 0.0007, 0.0006, mats["stem"], sides=5))
        parts.append(sphere(f"anther_{i}_{k}", 1, tip, mats["anther"], scale=(0.0028, 0.0028, 0.0028)))
    parts.append(tube(f"style_{i}", [c, c + d * 0.05], 0.0011, 0.0011, mats["stem"], sides=6))
    return parts


def peony(i, pts, rnd, mats):
    """A big round double peony: layers of cupped petals, the inner ones tighter."""
    d = (pts[-1] - pts[-2]).normalized()
    head = Matrix.Translation(pts[-1]) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    outer, inner = rnd.choice([(mats["peony_pink"], mats["peony_blush"]), (mats["peony_coral"], mats["peony_pink"]),
                               (mats["peony_blush"], mats["peony_white"])])
    size = rnd.uniform(0.85, 1.15)
    parts = [sphere(f"receptacle_{i}", 0.008 * size, pts[-1], mats["sepal"])]
    k = 0
    for layer, (n, rr, tilt, w, ln, m) in enumerate(((9, 0.020, 0.95, 0.022, 0.026, outer),
                                                   (8, 0.015, 0.55, 0.018, 0.024, outer),
                                                   (7, 0.009, 0.25, 0.014, 0.020, inner),
                                                   (5, 0.004, 0.05, 0.010, 0.016, inner))):
        for j in range(n):
            a = j / n * 2 * math.pi + layer * 0.4 + rnd.uniform(-0.12, 0.12)
            bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=1)
            pt = bpy.context.object; pt.name = f"petal_{i}_{k}"; k += 1
            pt.matrix_world = (head @ Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((0, rr * size, 0.012 * size))
                               @ Matrix.Rotation(-tilt, 4, "X") @ Matrix.Translation((0, 0, ln * 0.5 * size))
                               @ Matrix.Diagonal((w * size, 0.004 * size, ln * size, 1)))
            finish(pt, m)
            parts.append(pt)
    return parts


def bud(i, pts, rnd, mats, colour):
    d = (pts[-1] - pts[-2]).normalized()
    o = sphere(f"bud_{i}", 1, pts[-1] + d * 0.012, colour, scale=(0.009, 0.009, 0.02))
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return [o]


def vase_variant(name, profile, glaze_tex, flower, n_stems, upright_ratio, leaf_w, mats, seed):
    reset()
    import random
    rnd = random.Random(seed)
    m = {k: mat(k, *v) if isinstance(v, tuple) else mat(k, v) for k, v in mats.items()}
    tex = glaze_tex(profile, rnd)
    glaze = mat("glaze", "#FFFFFF", rough=0.07, tex=tex)
    lathe("vase_body", profile, glaze)
    top = max(z for _, z in profile)
    neck = min(r for r, z in profile if z > top - 0.03)
    cyl("vase_shadow", neck * 0.9, 0.001, (0, 0, top - 0.012), mat("vase_inside", "#1E1A16", rough=0.9), smooth=False)
    mouth = Vector((0, 0, top - 0.01))
    for i in range(n_stems):
        az = i / n_stems * 2 * math.pi + rnd.uniform(-0.25, 0.25)
        out = Vector((math.cos(az), math.sin(az), 0))
        p0 = mouth + out * rnd.uniform(0, neck * 0.5)
        pts = stem_curve(p0, out, rnd, rnd.random() < upright_ratio)
        parts = [tube(f"stem_{i}", pts, 0.0032, 0.0026, m["stem"])]
        if rnd.random() < 0.2:
            parts += bud(i, pts, rnd, m, m["bud"])
        else:
            parts += flower(i, pts, rnd, m)
        for j in range(rnd.randint(2, 3)):
            s0 = pts[rnd.randint(4, 12)]
            la = az + rnd.uniform(-1.2, 1.2)
            lo = Vector((math.cos(la), math.sin(la), 0))
            ln = rnd.uniform(0.05, 0.09)
            parts.append(leaf(f"leaf_{i}_{j}", s0, s0 + lo * ln * 0.5 + Vector((0, 0, 0.03)),
                              s0 + lo * ln + Vector((0, 0, rnd.uniform(-0.03, 0.01))), leaf_w * rnd.uniform(0.8, 1.2), m["leaf"]))
        group(f"flower_{i}", parts, origin=p0)
    export(name)


def vase_blue():
    """Blue-and-white meiping with an armful of pink peonies."""
    profile = [(0.055, 0.0), (0.060, 0.004), (0.068, 0.03), (0.082, 0.08), (0.093, 0.14), (0.094, 0.18),
               (0.086, 0.21), (0.066, 0.235), (0.045, 0.25), (0.036, 0.262), (0.037, 0.282), (0.042, 0.29),
               (0.040, 0.294), (0.033, 0.287), (0.031, 0.27)]
    vase_variant("vase_blue", profile, blue_white_glaze, peony, 11, 0.6, 0.03, {
        "stem": ("#6E8B4E", 0.55), "leaf": ("#4E7A45", 0.5), "sepal": ("#7C9150", 0.6),
        "bud": ("#C98A8F", 0.5), "peony_pink": ("#E59AAE", 0.5), "peony_blush": ("#F4CCD2", 0.5),
        "peony_coral": ("#E77B72", 0.5), "peony_white": ("#F7EEE6", 0.5)}, seed=11)


def vase_folk():
    """Round cream vase hand-painted with bright flowers, holding white and pink lilies."""
    profile = [(0.058, 0.0), (0.064, 0.005), (0.085, 0.035), (0.100, 0.085), (0.098, 0.13), (0.083, 0.175),
               (0.060, 0.205), (0.046, 0.23), (0.045, 0.26), (0.054, 0.29), (0.066, 0.31), (0.063, 0.314),
               (0.050, 0.30), (0.041, 0.27), (0.040, 0.25)]
    vase_variant("vase_folk", profile, folk_glaze, lily, 12, 0.7, 0.012, {
        "stem": ("#6F9150", 0.55), "leaf": ("#4F8A48", 0.5), "anther": ("#8E3A1C", 0.6),
        "bud": ("#D8E3B4", 0.5), "lily_white": ("#F7F3EA", 0.45), "lily_pink": ("#E57A9B", 0.45)}, seed=5)


# ---------------------------------------------------------------- plush variants

def fur(name, objs, m, count, ln=(0.005, 0.010), avoid=(), comb=1.0, fluff=0.3, seed=1, r=0.0016):
    """Tufts scattered over the surfaces of `objs` (area-weighted), combed down, kept off `avoid`."""
    import random
    rnd = random.Random(seed)
    dg = bpy.context.evaluated_depsgraph_get()
    faces = []
    for o in objs:
        me = o.evaluated_get(dg).to_mesh()
        for f in me.polygons:
            vs = [o.matrix_world @ me.vertices[i].co for i in f.vertices]
            nrm = (o.matrix_world.to_3x3() @ f.normal).normalized()
            area = (vs[1] - vs[0]).cross(vs[2] - vs[0]).length / 2 * (len(vs) - 2)
            faces.append((vs, nrm, area))
    total = sum(a for _, _, a in faces)
    bm = bmesh.new()
    for vs, nrm, area in faces:
        for _ in range(int(count * area / total + rnd.random())):
            u, v = rnd.random(), rnd.random()
            if u + v > 1: u, v = 1 - u, 1 - v
            base = vs[0] + (vs[1] - vs[0]) * u + (vs[2] - vs[0]) * v
            near = min([(base - q).length - rad for q, rad in avoid] or [1])
            if near < 0: continue
            L = rnd.uniform(*ln) * (0.5 if near < 0.006 else 1)
            down = Vector((0, 0, -1)); down = down - nrm * down.dot(nrm)
            jit = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * fluff
            d = (nrm * 0.55 + (down.normalized() if down.length > 1e-4 else nrm) * comb + jit).normalized()
            side = d.cross(Vector((0.3, 0.7, 0.1))).normalized(); side2 = d.cross(side)
            ring = [bm.verts.new(base + (side * math.cos(t) + side2 * math.sin(t)) * r) for t in (0, 2.1, 4.2)]
            tip = bm.verts.new(base + d * L)
            for a_, b_ in ((0, 1), (1, 2), (2, 0)):
                bm.faces.new((ring[a_], ring[b_], tip))
    return mesh_obj(name, bm, m)


def front_point(o, x, z):
    """Where a ray from the front (−y) at (x, z) meets object o (transforms applied)."""
    hit, loc, nrm, _ = o.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))
    return (loc, nrm) if hit else (Vector((x, -0.05, z)), Vector((0, -1, 0)))


def applied(o):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return o


def plush_monster():
    """Blue fluffy monster waving hello (after the user's photo): a pear of fur on stubby legs,
    one arm up (group "wave", it waves), little black eyes and glossy pink lips."""
    reset()
    skin = mat("monster_skin", "#1C55C8", rough=0.95)
    fur_m = mat("monster_fur", "#2468E0", rough=0.9)
    ink = mat("eye", "#101010", rough=0.2)
    lips_m = mat("lips", "#F07AAE", rough=0.25)
    body = applied(sphere("monster_body", 1, (0, 0, 0.115), skin, scale=(0.078, 0.066, 0.098)))
    for v in body.data.vertices:   # pear: fuller low down
        k = 1 - 0.16 * max(0, (v.co.z - 0.115) / 0.098)
        v.co.x = v.co.x * k; v.co.y = v.co.y * k
    bpy.context.view_layer.update()
    legs = [applied(sphere("monster_leg", 1, (sx * 0.032, 0, 0.02), skin, scale=(0.024, 0.026, 0.03))) for sx in (-1, 1)]
    arm_down = sphere("monster_arm", 1, (0.072, 0.004, 0.10), skin, scale=(0.02, 0.022, 0.045))
    arm_down.rotation_euler = (0, -0.12, 0); applied(arm_down)
    shoulder = Vector((-0.058, 0, 0.16))
    arm_up = sphere("monster_arm_up", 1, (-0.085, 0, 0.205), skin, scale=(0.021, 0.022, 0.05))
    arm_up.rotation_euler = (0, -0.5, 0); applied(arm_up)
    hand = applied(sphere("monster_hand", 1, (-0.108, 0, 0.255), skin, scale=(0.026, 0.02, 0.024)))
    fingers = [applied(sphere("monster_finger", 1, (-0.108 + dx, 0, 0.274 + dz), skin, scale=(0.009, 0.01, 0.011)))
               for dx, dz in ((-0.014, -0.004), (-0.002, 0.003), (0.011, 0.0))]
    eyes = []
    for sx in (-1, 1):
        p, n = front_point(body, 0.012 + sx * 0.007, 0.175)
        eyes.append(sphere("monster_eye", 0.0032, p + n * 0.004, ink))
    lp = []
    for k in range(9):
        t = (k / 8 - 0.5)
        p, n = front_point(body, 0.018 + t * 0.03, 0.158 - 0.006 * (1 - (2 * t) ** 2) + 0.004 * t)
        lp.append(p + n * 0.007)
    lips = [tube("monster_lips", lp, 0.0055, 0.0055, lips_m, sides=12),
            sphere("lip_end", 0.0055, lp[0], lips_m), sphere("lip_end", 0.0055, lp[-1], lips_m)]
    avoid = [(e.location, 0.007) for e in eyes] + [(q, 0.012) for q in lp]
    f_body = fur("monster_fur", [body, *legs, arm_down], fur_m, 22000, ln=(0.007, 0.013), avoid=avoid, comb=0.5, fluff=0.5, seed=4)
    f_arm = fur("monster_fur_arm", [arm_up, hand, *fingers], fur_m, 5000, ln=(0.006, 0.011), comb=0.4, fluff=0.5, seed=5)
    wave = group("wave", [arm_up, hand, *fingers, f_arm], origin=shoulder)
    group("plush", [body, *legs, arm_down, *eyes, *lips, f_body, wave])
    export("plush_monster")


def plush_dog():
    """Toffee spaniel plush (after the user's photo): long column legs, big lumpy ears hanging
    down, a black button nose and a tail held high (group "tail", it wags)."""
    reset()
    skin = mat("dog_skin", "#A65A26", rough=0.95)
    fur_m = mat("dog_fur", "#B86A31", rough=0.9)
    chest_m = mat("dog_chest", "#D59A5E", rough=0.9)
    ink = mat("eye", "#101010", rough=0.2)
    nose_m = mat("nose", "#121110", rough=0.12)
    legs = [applied(sphere("dog_leg", 1, (x, y, 0.06), skin, scale=(0.022, 0.024, 0.062)))
            for x, y in ((-0.024, -0.03), (0.024, -0.03), (-0.036, 0.04), (0.036, 0.04))]
    body = applied(sphere("dog_body", 1, (0, 0.01, 0.125), skin, scale=(0.05, 0.068, 0.042)))
    chest = applied(sphere("dog_chest", 1, (0, -0.038, 0.115), chest_m, scale=(0.03, 0.022, 0.045)))
    head = applied(sphere("dog_head", 1, (0, -0.035, 0.195), skin, scale=(0.04, 0.037, 0.042)))
    muzzle = applied(sphere("dog_muzzle", 1, (0, -0.066, 0.18), skin, scale=(0.025, 0.022, 0.02)))
    nose = sphere("dog_nose", 1, (0, -0.087, 0.184), nose_m, scale=(0.012, 0.008, 0.009))
    eyes = []
    for sx in (-1, 1):
        p, n = front_point(head, sx * 0.014, 0.207)
        eyes.append(sphere("dog_eye", 0.0028, p + n * 0.002, ink))
    ears = []
    for sx in (-1, 1):
        for k, (dy, z, r) in enumerate(((-0.028, 0.19, 0.02), (-0.032, 0.158, 0.025), (-0.036, 0.123, 0.027), (-0.038, 0.092, 0.023))):
            ears.append(applied(sphere("dog_ear", 1, (sx * (0.048 + 0.004 * k), dy, z), skin, scale=(r * 0.8, r * 0.75, r))))
    tail_pts = [Vector((0, 0.07, 0.14)), Vector((0, 0.085, 0.175)), Vector((0, 0.088, 0.21)), Vector((0, 0.08, 0.235))]
    tail = tube("dog_tail", tail_pts, 0.011, 0.014, skin, sides=12)
    tail_tip = sphere("dog_tail_tip", 0.014, tail_pts[-1], skin)
    avoid = [(e.location, 0.005) for e in eyes] + [(nose.location, 0.013)]
    f_body = fur("dog_fur", [*legs, body, head, muzzle, *ears], fur_m, 26000, ln=(0.003, 0.006), avoid=avoid, comb=1.0, fluff=0.2, seed=6, r=0.0013)
    f_chest = fur("dog_fur_chest", [chest], chest_m, 2500, ln=(0.003, 0.006), comb=1.0, fluff=0.2, seed=7, r=0.0013)
    f_tail = fur("dog_fur_tail", [tail, tail_tip], fur_m, 2500, ln=(0.004, 0.007), comb=0.3, fluff=0.4, seed=8, r=0.0013)
    wag = group("tail", [tail, tail_tip, f_tail], origin=tail_pts[0])
    group("plush", [*legs, body, chest, head, muzzle, nose, *eyes, *ears, f_body, f_chest, wag])
    export("plush_dog")


def scarf():
    """A knitted scarf in pink / cream stripes, laid in a soft S. Merged with the yarn ball later."""
    reset()
    pink = mat("wool_pink", "#E46B9A", rough=0.95)
    cream = mat("wool_cream", "#EFE6D6", rough=0.95)
    W, T, L, N = 0.15, 0.008, 0.62, 14
    for k in range(N):
        y = 0.12 + k * L / N
        z = T / 2 + 0.012 * (1 + math.sin(k * 0.9))
        seg = box(f"stripe{k}", (W, L / N * 1.02, T), (0.05 * math.sin(k * 0.45), y, z), pink if (k // 2) % 2 == 0 else cream,
                  rot=(0.06 * math.cos(k * 0.9), 0, 0.12 * math.cos(k * 0.45)), bevel=0.003)
        # knit ribs
        for i in range(7):
            x = -W / 2 + (i + 0.5) * W / 7
            rib = cyl("rib", 0.0035, L / N, (seg.location.x + x, y, z + T / 2), seg.data.materials[0], verts=8)
            rib.rotation_euler = (math.pi / 2, 0, seg.rotation_euler.z)
    for i in range(8):  # fringe
        x = -W / 2 + (i + 0.5) * W / 8
        cyl("fringe", 0.002, 0.04, (x, 0.12 + L + 0.02, 0.004), cream, verts=6).rotation_euler = (math.pi / 2, 0, 0)
    export("scarf")


BUILDERS = {"vase": vase, "vase_blue": vase_blue, "vase_folk": vase_folk,
            "scarf": scarf, "plush": plush, "plush_monster": plush_monster, "plush_dog": plush_dog}
names = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(BUILDERS)
for n in names:
    BUILDERS[n]()
