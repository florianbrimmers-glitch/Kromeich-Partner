"""Oberflaechen auf die Kreaturen bringen (It. 110). Blender-Python, wird von
gen_creatures.py und gen_anim.py benutzt.

Drei Dinge je Figur:
  1. MATERIAL: jede Farbe aus figures_units.py bekommt eine Art (SURFACE_OF).
     Das Material heisst danach "<art>_<farbe>"; Scene3D legt beim Laden das
     passende Bilderpaar aus assets/textures/skin/ darauf. So steckt kein Bild
     in den glb-Dateien.
  2. UV aus der Ruhelage, je Bauteil: lange Teile (Speer, Arm, Feder) laufen
     mit der Maserung, alles andere haengt senkrecht. Deshalb klebt die
     Struktur an der Haut und wandert nicht, wenn die Figur sich bewegt.
  3. ECKENSCHATTEN als Punktfarbe: wo Teile aneinanderstossen, wird es dunkel.

Ohne Eintrag in SURFACE_OF bleibt eine Farbe glatt ("plain") - Augen, Glut.
"""
import math

import bpy
import mathutils
from mathutils.bvhtree import BVHTree

import blender_kit as bk

SURFACE_OF = {
    "plate": "a7aeb6 4c5058 34353c 22232a 2a2b31 d9c48a",
    "steel": "c9d2db",
    "chain": "8c9096",
    "gold": "c9a24a",
    "cloth": "5b3a8a 3f6b2e 3d2f52 8a2f26 4a1c24 7a1f2a 141216 1e1a22 2a2430 3a3340 4a3a4e "
             "4a5a7a 4d5a2e 5d6b3a 6b5a3e 8a6e52 e8e2d6 e8e4da f2eee4 a6d8b6 5a4e3e 6b6450 8fd6a8 c96a5a",
    "leather": "6b4a2e 4a3320 5a4630 3a3228",
    "skin": "d6a582 e2bf9c c99672 c9c4c8 c8e8d0",
    "hide": "9a8a62 b88c6a 6d7f45 7f9a3e 7c8564 8a8078",
    "fur": "6e6660 5e5852 6e6a64 5a5650 4a4642 b08850 e6e0d4 ece8e0 f2efe8 d0c8b8 dcd4c4 e8e0f0 "
           "8a5a32 a8342c c9a86a d9a24a 8fb85a 5a8fc9 8a6ab0 6b625a 1c1820",
    "feather": "573c25 8a6238 5a3c24 c8c5bf dcd6ca f4f1ea d8d2c6 ece6d8 d8c8a0",
    "bone": "ddd5bf c8bea4 d9d0b6 e8dcc0 e8e0c8 8a8478 a8a29a c9b98a 4a4440 d9a83a",
    "scales": "b0803a e8d8a0",
    "wood": "7a5a34",
    "bark": "82623f 735638",
    "rock": "8a857a",        # der Brocken des Zyklopen
    "leaf": "2f5a20 3f6b26 4f7a2e 5a7a2a 5f8a36 6f8a3a 8a7a2e",
}
_ART = {h: art for art, hs in SURFACE_OF.items() for h in hs.split()}
# Dieselbe Farbe, anderes Ding.
EXCEPT = {
    ("elf_goldwyrm", "c9a24a"): "scales", ("elf_goldwyrm", "b0803a"): "leather",
    ("men_griffin", "6b4a2e"): "feather_soft", ("ork_roc", "6b4a2e"): "feather_soft",
    ("ork_roc", "d8c8a0"): "feather_soft", ("men_griffin", "ece6d8"): "feather_soft",
    ("nec_blackknight", "8a8478"): "plate", ("nec_wight", "a6d8b6"): "cloth",
}
# Diese Arten richten sich nach der Laengsachse ihres Bauteils.
LONG = {"wood", "feather", "plate", "steel", "leather", "fur", "bone", "chain", "cloth", "bark"}


def hex_of(mat):
    for (h, _r), m in bk._mat_cache.items():
        if m == mat:
            return h.lstrip("#").lower()
    return ""


def art_of(uid, h):
    return EXCEPT.get((uid, h), _ART.get(h, "plain"))


_dressed = {}


def _material(art, h, old):
    name = "%s_%s" % (art, h)
    m = _dressed.get(name)
    if m is None:
        m = old.copy()
        m.name = name
        _dressed[name] = m
    return m


def reset():
    _dressed.clear()


def dress_parts(uid, parts):
    """VOR dem Verschmelzen: Material und UV je Bauteil."""
    for ob in parts:
        me = ob.data
        arts = []
        for i, old in enumerate(me.materials):
            h = hex_of(old)
            art = art_of(uid, h)
            arts.append(art)
            if h:
                me.materials[i] = _material(art, h, old)
        _unwrap(ob, arts[0] if arts else "plain")


def _axis(ob):
    """Laengsachse eines gestreckten Bauteils, sonst None."""
    pts = [v.co for v in ob.data.vertices]
    mid = sum(pts, mathutils.Vector()) / len(pts)
    far = max(pts, key=lambda p: (p - mid).length_squared)
    d = (far - mid)
    if d.length < 1e-5:
        return None, mid
    d.normalize()
    along = max(abs((p - mid).dot(d)) for p in pts)
    wide = max(((p - mid) - d * (p - mid).dot(d)).length for p in pts)
    if along < 1.9 * wide:
        return None, mid
    return (d if d.z >= 0 else -d), mid


def _unwrap(ob, art):
    me = ob.data
    uv = me.uv_layers.new(name="UVMap") if not me.uv_layers else me.uv_layers.active
    uv.name = "UVMap"
    up = mathutils.Vector((0, 0, 1))
    d, mid = _axis(ob) if art in LONG else (None, mathutils.Vector())
    if art == "feather" and d is not None:
        # Eine Feder je Kachel: auf ihre eigene Laenge gezogen. Negativ
        # markiert - fit_uv laesst diese Flaechen in Ruhe.
        pts = [(v.co - mid) for v in me.vertices]
        n = sum((p.normal for p in me.polygons), mathutils.Vector())
        side = d.cross(n if n.length > 1e-6 else up)
        side = side.normalized() if side.length > 1e-6 else d.orthogonal().normalized()
        along = max(abs(p.dot(d)) for p in pts) * 2
        wide = max(1e-5, max(abs(p.dot(side)) for p in pts) * 2)
        for lp in me.loops:
            p = pts[lp.vertex_index]
            uv.data[lp.index].uv = (p.dot(side) / wide * 0.9 + 0.5 - 100.0, p.dot(d) / along + 0.5)
        return
    if d is not None:
        a = d.orthogonal().normalized()
        b = d.cross(a)
    for poly in me.polygons:
        n = poly.normal
        if d is not None:
            # Quer zur Achse: die Seite, auf die die Flaeche schaut.
            t = d.cross(n)
            t = a if t.length < 0.3 else (a if abs(t.dot(a)) > abs(t.dot(b)) else b)
            v = d if d.cross(n).length >= 0.3 else b
        elif abs(n.z) > 0.75:
            t, v = mathutils.Vector((1, 0, 0)), mathutils.Vector((0, 1, 0))
        elif abs(n.x) > abs(n.y):
            t, v = mathutils.Vector((0, 1, 0)), up
        else:
            t, v = mathutils.Vector((1, 0, 0)), up
        for li in poly.loop_indices:
            p = me.vertices[me.loops[li].vertex_index].co
            uv.data[li].uv = (p.dot(t), p.dot(v))


def finish(ob, k=1.0):
    """NACH dem Verschmelzen. k: Massstab der fertigen Figur gegenueber den
    Punkten jetzt - damit ein Kettenring auf jeder Figur gleich gross ist."""
    me = ob.data
    for d in me.uv_layers.active.data:
        u, v = d.uv
        d.uv = (u + 100.0, v) if u < -50 else (u * k, v * k)
    _corner_shade(ob, k)


_RAYS = []
for _i in range(28):
    _z = (_i + 0.5) / 28
    _a = _i * 2.39996
    _r = math.sqrt(1 - _z * _z)
    _RAYS.append((math.cos(_a) * _r, math.sin(_a) * _r, _z))


def _corner_shade(ob, k, strength=0.82, foot_low=0.72):
    me = ob.data
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons])
    col = me.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
    me.color_attributes.active_color = col
    far = 0.34 / k
    # Zubehoer traegt Deckkraft 0.5: fuer das Auge folgenlos (die Materialien
    # sind undurchsichtig), aber Scene3D.body_aabb misst daran den Koerper.
    at = me.attributes.get("extra")
    extra = [d.value > 0.5 for d in at.data] if at else None
    low = min(v.co.z for v in me.vertices)
    for i, v in enumerate(me.vertices):
        n = v.normal
        q = mathutils.Vector((0, 0, 1)).rotation_difference(n)
        start = v.co + n * (0.006 / k)
        hit = 0.0
        for r in _RAYS:
            loc, _n, _f, dist = tree.ray_cast(start, q @ mathutils.Vector(r), far)
            if loc is not None:
                hit += 1.0 - 0.6 * dist / far
        # Der Boden nimmt von unten Licht weg.
        foot = min(1.0, (v.co.z - low) * k / 0.45)
        s = (1.0 - strength * (hit / len(_RAYS)) ** 0.85) * (foot_low + (1 - foot_low) * foot)
        col.data[i].color = (s, s, s, 0.5 if extra and extra[i] else 1.0)


# ------------------------------------------------- Bauten und Natur (starr)
#
# Dieselben Bilder fuer alles, was nicht lebt: Stadt, Kartenobjekte, Baeume,
# Felsen. Die Farbe entscheidet, hier mit eigener Tabelle - Braun ist an einem
# Haus Holz und an einem Ork Leder. Unbekannte Farben behalten ihr Material
# (und damit das alte Rauschen aus Scene3D).

ROLE = {"wall": "masonry", "wall_dark": "masonry", "plaster": "plaster", "timber": "wood",
        "roof": "shingle", "rows": "shingle", "spire": "shingle", "ridge": "wood", "thatch": "thatch",
        "door": "planks", "frame": "stone", "banner": "cloth", "trim": "gold", "wood": "planks"}
STATIC_OF = {
    "masonry": "b3aa98 7d7566 6b665f 9a9282 6a6672 9a94a8 6b6359 4e483f",
    "stone": "5a5650 6a6055 8a8478",
    "rock": "7a7468 5a5048 b8a040 6a6a78",
    "shingle": "8a3a2e 5a2a20",
    "planks": "6b4f30 6a4c2e 7a5a34 9a7a44 b79a63 6b5330 a8302a 2e5fb0",
    "wood": "4a3624 5a4026 5a4128 a8843f 8a6a3a 5a3a20",
    "plaster": "d6cbb2",
    "leaf": "4f7a2e 3f6b26 5f8a36 2f5a24 3f7030 4a7a34",
    "bone": "ddd5bf",
    "thatch": "c9a85a",
    "cloth": "5b3a8a 8a2f26 6a4a8a",
    "gold": "d8b44a c9a24a",
}
_STATIC = {h: a for a, hs in STATIC_OF.items() for h in hs.split()}
# Rund gebaute Teile dieser Arten werden abgewickelt.
ROUND = {"masonry", "shingle", "planks", "plaster", "thatch", "bark", "wood", "stone"}
unknown = {}


def add_static(art, colours):
    """Eigene Farben eines Generators - sie gehen der Tabelle oben vor."""
    for c in colours:
        _STATIC[c.lstrip("#").lower()] = art


def add_palette(pal):
    for role, c in pal.items():
        if role in ROLE and isinstance(c, str) and c.lstrip("#") not in _STATIC:
            add_static(ROLE[role], [c])


def merge_static(name, objs, shade=0.55):
    """Wie bk.merge, aber mit Material, UV und Eckenschatten."""
    for ob in objs:
        me = ob.data
        art = "plain"
        for i, old in enumerate(me.materials):
            h = hex_of(old)
            a = _STATIC.get(h)
            if a is None:
                unknown[h] = unknown.get(h, 0.0) + sum(p.area for p in me.polygons)
                continue
            me.materials[i] = _material(a, h, old)
            art = a
        _unwrap_static(ob, art)
    ob = bk.merge(name, objs)
    _corner_shade(ob, 1.0, strength=shade, foot_low=0.80)
    return ob


def _unwrap_static(ob, art):
    me = ob.data
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    uv = me.uv_layers.new(name="UVMap")
    up = mathutils.Vector((0, 0, 1))
    if art in ("leaf", "rock", "bone", "gold", "cloth", "plain"):
        for poly in me.polygons:
            n = poly.normal
            ax = max(range(3), key=lambda k: abs(n[k]))
            for li in poly.loop_indices:
                p = me.vertices[me.loops[li].vertex_index].co
                uv.data[li].uv = ((p.y, p.z), (p.x, p.z), (p.x, p.y))[ax]
        return
    if art == "foliage" and len(me.polygons) > 60:
        # Laubballen wie eine Landkarte vom Gipfel aus: die Kamera schaut von
        # oben, und dort gibt es so weder Naht noch Pol. Einmal rundum
        # gewickelt lief das Laub am Gipfel zu einem Stern zusammen.
        pts = [v.co for v in me.vertices]
        mid = sum(pts, mathutils.Vector()) / len(pts)
        r = sum((p - mid).length for p in pts) / len(pts)
        for lp in me.loops:
            p = pts[lp.vertex_index] - mid
            flat = math.hypot(p.x, p.y)
            k = r * math.atan2(flat, p.z) / max(flat, 1e-6)
            uv.data[lp.index].uv = (p.x * k + mid.x, p.y * k + mid.y)
        return
    d, mid = _axis(ob) if art in ("wood", "bark", "planks") else (None, None)
    if d is not None and abs(d.z) < 0.95:
        # Balken und Aeste: Maserung laengs.
        a = d.orthogonal().normalized()
        b = d.cross(a)
        for poly in me.polygons:
            t = a if abs(poly.normal.dot(b)) > abs(poly.normal.dot(a)) else b
            for li in poly.loop_indices:
                p = me.vertices[me.loops[li].vertex_index].co - mid
                uv.data[li].uv = (p.dot(t), p.dot(d))
        return
    sides = {round(math.atan2(p.normal.y, p.normal.x), 1) for p in me.polygons
             if abs(p.normal.z) < 0.97 and p.area > 1e-5}
    if art in ROUND and len(sides) >= 9 and len(me.polygons) < 400:
        xs = [v.co.x for v in me.vertices]
        ys = [v.co.y for v in me.vertices]
        cx, cy = (max(xs) + min(xs)) * 0.5, (max(ys) + min(ys)) * 0.5
        r = max(max(xs) - cx, max(ys) - cy)
        for poly in me.polygons:
            n = poly.normal
            flat = abs(n.z) > 0.97
            lean = max(0.35, math.hypot(n.x, n.y))
            c = poly.center
            mid_a = math.atan2(c.x - cx, -(c.y - cy))
            for li in poly.loop_indices:
                p = me.vertices[me.loops[li].vertex_index].co
                if flat:
                    uv.data[li].uv = (p.x, p.y)
                    continue
                dx, dy = p.x - cx, p.y - cy
                a = mid_a if math.hypot(dx, dy) < 1e-4 else math.atan2(dx, -dy)
                # Naht hinten: Ecken auf die Seite der Flaeche holen.
                if a - mid_a > math.pi:
                    a -= 2 * math.pi
                elif mid_a - a > math.pi:
                    a += 2 * math.pi
                uv.data[li].uv = (a * r, p.z / lean)
        return
    for poly in me.polygons:
        n = poly.normal
        if abs(n.z) > 0.97:
            t, v = mathutils.Vector((1, 0, 0)), mathutils.Vector((0, 1, 0))
        else:
            t = up.cross(n).normalized()
            v = n.cross(t)
        for li in poly.loop_indices:
            p = me.vertices[me.loops[li].vertex_index].co
            uv.data[li].uv = (p.dot(t), p.dot(v))


def report():
    rest = sorted(unknown.items(), key=lambda x: -x[1])[:25]
    print("OHNE ART: " + ", ".join("%s %.1f" % r for r in rest))
