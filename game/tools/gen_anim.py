#!/usr/bin/env python3
"""Animierte Kreaturen (It. 107): Knochen und Bewegungen fuer den 3D-Kampf.

    blender -b --factory-startup -noaudio --python tools/gen_anim.py -- \
        assets/models/anim [einheit ...]

Ohne Einheit werden alle 28 gebaut. Schreibt je Einheit <ziel>/<id>.glb mit
Skelett und den Bewegungen idle, walk, attack, hit, die; Schuetzen auch shoot. Danach `godot --headless --import`.

DIE FORM KOMMT WEITER AUS figures_units.py. Hier werden die Bausteine nur
BELAUSCHT (siehe Tap): wer biped(), weapon() oder feather_wing() ruft, dessen
Teile bekommen den passenden Knochen. Eine zweite Bauanleitung je Kreatur
liefe der ersten davon.

BEWEGT WIRD UEBER ZIELPUNKTE, nicht ueber Winkel: "rechte Hand 0.3 nach vorn,
linker Fuss bleibt stehen". Ellbogen und Knie rechnet ik() aus. So rutscht
kein Fuss, und dieselben Bewegungen passen auf Zwerg und Oger.

Masse in Koerperhoehen H bzw. Rumpfdicken G. -y ist VORN, z oben.
Der Schlag sitzt bei attack und shoot IMMER in der Mitte (0.5): dort kommt im Spiel der
Treffer an (BattleVfx.lunge_delay).
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import blender_kit as bk  # noqa: E402
import figures as fg  # noqa: E402
import figures_units as fu  # noqa: E402
import gen_creatures as gc  # noqa: E402
import surfaces  # noqa: E402

FPS = 30
V = Vector


# ------------------------------------------------------------ kleine Helfer

def ease(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def keys(t, *pts):
    """Weicher Verlauf durch Stuetzstellen (zeit, wert)."""
    if t <= pts[0][0]:
        return pts[0][1]
    for (a, x), (b, y) in zip(pts, pts[1:]):
        if t <= b:
            return x + (y - x) * ease((t - a) / (b - a))
    return pts[-1][1]


def rot(x=0.0, y=0.0, z=0.0):
    """Drehung in Grad. x > 0 neigt nach VORN, z > 0 dreht nach links."""
    return (Matrix.Rotation(math.radians(z), 4, "Z")
            @ Matrix.Rotation(math.radians(y), 4, "Y")
            @ Matrix.Rotation(math.radians(x), 4, "X"))


def about(p, m):
    return Matrix.Translation(p) @ m @ Matrix.Translation(-p)


def smooth(a, b, x):
    return ease((x - a) / (b - a)) if b != a else float(x > a)


def ik(a, b, c, root, goal, turn):
    """Zwei Glieder a-b-c (Ruhelage), Wurzel nach root, Spitze nach goal.
    Gibt die Verformungen beider Glieder zurueck."""
    l1, l2 = (b - a).length, (c - b).length
    d = goal - root
    dist = min(max(d.length, abs(l1 - l2) * 1.05 + 1e-4), (l1 + l2) * 0.998)
    d = d.normalized()
    # Wohin das Gelenk knickt: wie in der Ruhelage.
    pole = turn @ (b - (a + c) * 0.5)
    pole -= d * pole.dot(d)
    pole = pole.normalized() if pole.length > 1e-5 else V((0, -1, 0))
    x = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    h = math.sqrt(max(0.0, l1 * l1 - x * x))
    joint = root + d * x + pole * h
    tip = root + d * dist

    def align(p, q, p2, q2):
        u = turn @ (q - p)
        r = u.rotation_difference(q2 - p2).to_matrix() @ turn
        return Matrix.Translation(p2) @ r.to_4x4() @ Matrix.Translation(-p)
    return align(a, b, root, joint), align(b, c, joint, tip), tip


# ------------------------------------------------- Teile und ihre Knochen

def weigh(ob, fn):
    """fn(punkt) -> {knochen: gewicht}"""
    for v in ob.data.vertices:
        for name, w in fn(v.co).items():
            if w > 0.001:
                g = ob.vertex_groups.get(name) or ob.vertex_groups.new(name=name)
                g.add([v.index], w, "REPLACE")


def rigid(parts, name):
    for ob in parts:
        weigh(ob, lambda p: {name: 1.0})


def middle(ob):
    return sum((v.co for v in ob.data.vertices), V()) / len(ob.data.vertices)


def along(p, a, b):
    d = b - a
    return (p - a).dot(d) / max(d.length_squared, 1e-9)


def reach(q, a, b):
    """Abstand eines Punkts von der Strecke a-b."""
    return (q - a.lerp(b, min(1.0, max(0.0, along(q, a, b))))).length


class Tap:
    """Belauscht die Bausteine, waehrend figures_units die Figur baut."""
    NAMES = ("biped", "tabard", "cape", "helm", "weapon", "shield", "quadruped", "feather_wing",
             "membrane_wing", "horse_head", "caparison", "robe", "lathe", "tube", "tree_body", "move")

    def __init__(self):
        self.calls = {n: [] for n in self.NAMES}
        self._undo = []
        for name in self.NAMES:
            self._wrap(name)

    def _wrap(self, name):
        inner = getattr(fg, name)

        def spy(*a, **k):
            out = inner(*a, **k)
            parts = out[0] if isinstance(out, tuple) else out
            parts = list(parts) if isinstance(parts, list) else [parts]
            self.calls[name].append((parts, a, out, k))
            return out
        for mod in (fg, fu):
            if hasattr(mod, name):
                self._undo.append((mod, name, getattr(mod, name)))
                setattr(mod, name, spy)

    def done(self):
        for mod, name, old in self._undo:
            setattr(mod, name, old)
        return self.calls


def swing(t, back, hit, hold=None, a=0.30, b=0.50, c=0.62):
    """Ausholen - Treffer genau in der Mitte - zurueck."""
    return keys(t, (0, 0), (a, back), (b, hit), (c, hit if hold is None else hold), (1, 0))


def mix(a, b, k):
    return tuple(x + (y - x) * k for x, y in zip(a, b))


class Wings:
    """Fluegelpaar an einem Traegerknochen (Federn oder Flughaut)."""

    def __init__(self, calls, p, carrier):
        self.on = bool(calls["feather_wing"] or calls["membrane_wing"])
        self.p, self.carrier = p, carrier
        for kind in ("feather_wing", "membrane_wing"):
            for ps, args, _o, kw in calls[kind]:
                self._one(kind, ps, args, kw)

    def _one(self, kind, ps, args, kw):
        root, sx, span = V(args[0]), args[1], args[2]
        s = "L" if sx > 0 else "R"
        # Dieselben Punkte wie in figures.feather_wing / membrane_wing.
        lift = kw.get("lift", 0.6 if kind == "feather_wing" else 0.5)
        spread = kw.get("spread", 0.45)
        if kind == "feather_wing":
            wr = root + V((sx * spread * 0.75, 0.24, lift * 0.85)) * span
            tip = root + V((sx * spread, 0.50, lift)) * span
        else:
            wr = root + V((sx * 0.42, 0.32, 0.80 * lift)) * span
            tip = wr + V((sx * 0.20, 0.45, 0.05)) * span
        self.p["wing" + s], self.p["wrist" + s], self.p["wtip" + s] = root, wr, tip

        def blend(lo, hi):
            return lambda q: {"wing" + s: 1 - smooth(lo, hi, along(q, root, wr)),
                              "wtip" + s: smooth(lo, hi, along(q, root, wr))}
        for i, ob in enumerate(ps):
            if i == 0:
                weigh(ob, blend(0.85, 1.1))
            elif kind == "membrane_wing":
                if ob.name.startswith("membrane"):
                    weigh(ob, blend(0.55, 1.1))
                else:
                    rigid([ob], "wtip" + s)
            else:
                # Jede Feder haengt starr an ihrem Kiel: Punkt 0 der Flaeche.
                k = 1.0 if i <= 7 else smooth(0.75, 1.15, along(ob.data.vertices[0].co, root, wr))
                weigh(ob, lambda q, k=k: {"wing" + s: 1 - k, "wtip" + s: k})

    def bones(self):
        p = self.p
        return [b for s in "LR" for b in (
            ("wing" + s, self.carrier, p["wing" + s], p["wrist" + s]),
            ("wtip" + s, "wing" + s, p["wrist" + s], p["wtip" + s]))] if self.on else []

    def pose(self, D, flap, tip, sweep):
        """flap/tip in Grad, > 0 nach unten. sweep: nach hinten."""
        if not self.on:
            return
        for s, sg in (("L", 1), ("R", -1)):
            D["wing" + s] = D[self.carrier] @ about(self.p["wing" + s], rot(0, sg * flap, sg * sweep))
            D["wtip" + s] = D["wing" + s] @ about(self.p["wrist" + s], rot(0, sg * tip, 0))


def beat(t, up=-6.0, down=74.0):
    """Ein Fluegelschlag: (Auftrieb -1..1, Fluegel, Spitze, Schwung).
    Der Abschlag ist schneller als der Aufschlag, die Spitze kommt spaeter."""
    ph = t * math.tau
    b = math.cos(ph) - 0.25 * math.sin(2 * ph)
    lag = math.cos(ph - 0.9)
    m, r = (up + down) / 2, (down - up) / 2
    return b, m - r * b, 6 - 26 * lag, -8 + 8 * lag


# ------------------------------------------------------------- Zweibeiner

class Biped:
    """Zweibeiner, Gewandtraeger, Gespenst, Baumwesen und Reiter."""
    legs = True
    hem = False
    seat = None       # Reiter: Funktion -> Verformung des Reittiers

    def __init__(self, calls, style):
        self.style, self.p = style, {}
        self._joints(calls)
        self.wings = Wings(calls, self.p, "chest")
        self._gear(calls)

    # ---- Gelenke und Gewichte

    def _joints(self, calls):
        parts, args, (_p, pts), _k = calls["biped"][0]
        self.H = args[1].H
        d = V(calls["move"][0][1][1]) if calls["quadruped"] else V()
        self.p.update({k: V(v) + d for k, v in pts.items() if isinstance(v, tuple)})
        p = self.p
        kind = [ob.name.split(".")[0].rsplit("_", 1)[-1] for ob in parts]
        legs = [o for o, k in zip(parts, kind) if k == "leg"]
        arms = [o for o, k in zip(parts, kind) if k == "arm"]
        for ob, s in zip(legs, "LR"):
            weigh(ob, self._limb("hips", "thigh" + s, "shin" + s, p["hip" + s], p["knee" + s],
                                 p["foot" + s], -0.15, 0.15))
        for ob, k in zip(parts, kind):
            if k in ("boot", "foot"):
                m = middle(ob)
                s = "L" if (m - p["footL"]).length < (m - p["footR"]).length else "R"
                rigid([ob], ("foot" if k == "foot" else "shin") + s)
            elif k == "torso":
                weigh(ob, self._trunk)
        for ob, s in zip(arms, "LR"):
            self._arm(ob, s)
        # Nach den Armen kommen: Hand L, Hand R, Kopf, Kinn, Nase.
        rest = parts[parts.index(arms[-1]) + 1:]
        rigid(rest[0:1], "foreL")
        rigid(rest[1:2], "foreR")
        rigid(rest[2:], "head")

    @staticmethod
    def _limb(base, upper, lower, a, b, c, r0, r1):
        def fn(q):
            k = smooth(-0.18, 0.18, along(q, b, c) if along(q, a, b) > 0.8 else along(q, a, b) - 1.0)
            r = 1.0 - smooth(r0, r1, along(q, a, b))
            return {base: r, upper: (1 - r) * (1 - k), lower: (1 - r) * k}
        return fn

    def _arm(self, ob, s):
        p = self.p
        weigh(ob, self._limb("chest", "arm" + s, "fore" + s, p["sh" + s], p["el" + s],
                             p["hand" + s], -0.35, 0.10))

    def _gear(self, calls):
        for ps, *_ in calls["helm"]:
            rigid(ps, "head")
        for ps, *_ in calls["shield"]:
            rigid(ps, "foreL")
        self.grip, self.second = "R", False
        for ps, args, *_ in calls["weapon"]:
            if "bow" in args[0] and args[0] != "crossbow":
                # Bogen in der linken Hand, Koecher am Ruecken. Die Mitte der
                # Sehne ist ein eigener Knochen, den die rechte Hand zieht.
                self.grip = "L"
                rigid(ps[:1], "weapon")
                lo = min(v.co.x for v in ps[1].data.vertices)
                hi = max(v.co.x for v in ps[1].data.vertices)
                cx = self.p["handL"].x
                weigh(ps[1], lambda q: (lambda k: {"nock": k, "weapon": 1 - k})(
                    1 - min(1.0, abs(q.x - cx) / max(1e-6, (hi - cx) if q.x > cx else (cx - lo)))))
                rigid(ps[2:], "chest")
                self.p["nock"] = self.p["handL"] + V((0, 0.04, 0.04)) * self.H
            elif args[0] == "twin_swords":
                self.second = True
                rigid(ps[:2], "weapon")
                rigid(ps[2:], "weapon2")
            else:
                rigid(ps, "weapon")
        self.armed = bool(calls["weapon"])
        for ps, *_ in calls["tabard"]:
            for ob in ps:
                weigh(ob, self._trunk)
        self.cloak = bool(calls["cape"])
        top, low = self.p["neck"].z, 0.2 * self.H
        for ps, *_ in calls["cape"]:
            for ob in ps:
                weigh(ob, lambda q: (lambda k: {"cape": k, "chest": 1 - k})(
                    smooth(0.0, 0.45, (top - q.z) / (top - low))))

    def _trunk(self, q):
        """Becken - Taille - Brust, weich ineinander; Gewaender mit Saum."""
        p = self.p
        a = smooth(p["pelvis"].z, p["waist"].z + 0.02 * self.H, q.z)
        b = smooth(p["waist"].z, p["chest"].z, q.z)
        out = {"hips": 1 - a, "spine": a * (1 - b), "chest": a * b}
        if self.hem:
            k = 1 - smooth(0.10 * self.H, p["pelvis"].z, q.z)
            out = {n: w * (1 - k) for n, w in out.items()}
            out["hem"] = k
        return out

    def adopt(self, ob):
        """Teil ohne Baustein (Rippen, Hoerner, Krallen): naechster Knochen."""
        m = middle(ob)
        n = min(self.bones(), key=lambda b: reach(m, b[2], b[3]))[0]
        if n in ("hips", "spine", "chest", "cape", "hem"):
            weigh(ob, self._trunk)
        else:
            rigid([ob], {"weapon": "fore" + self.grip, "nock": "foreL", "weapon2": "foreL"}.get(n, n))

    def bones(self):
        p, H = self.p, self.H
        fwd = V((0, -0.2 * H, 0))
        out = [("hips", None, p["pelvis"], p["waist"]), ("spine", "hips", p["waist"], p["chest"]),
               ("chest", "spine", p["chest"], p["neck"]), ("head", "chest", p["neck"], p["head"])]
        for s in "LR":
            out += [("arm" + s, "chest", p["sh" + s], p["el" + s]),
                    ("fore" + s, "arm" + s, p["el" + s], p["hand" + s])]
            if self.legs:
                out += [("thigh" + s, "hips", p["hip" + s], p["knee" + s]),
                        ("shin" + s, "thigh" + s, p["knee" + s], p["foot" + s]),
                        ("foot" + s, "shin" + s, p["foot" + s], p["foot" + s] + fwd * 0.4)]
        if self.armed:
            h = p["hand" + self.grip]
            out.append(("weapon", "fore" + self.grip, h, h + fwd))
        if self.second:
            out.append(("weapon2", "foreL", p["handL"], p["handL"] + fwd))
        if self.grip == "L":
            out.append(("nock", "weapon", p["nock"], p["nock"] - fwd * 0.5))
        if self.cloak:
            out.append(("cape", "chest", V((0, 0.06 * H, p["neck"].z)), V((0, 0.1 * H, 0.3 * H))))
        if self.hem:
            out.append(("hem", "hips", p["pelvis"], V((0, 0.02 * H, 0.05 * H))))
        return out + self.wings.bones()

    # ---- Haltung

    def pose(self, hips=(0, 0, 0), turn=(0, 0, 0), spine=(0, 0, 0), chest=(0, 0, 0),
             head=(0, 0, 0), handR=(0, 0, 0), handL=(0, 0, 0), wpn=(0, 0, 0), wpn2=(0, 0, 0),
             footL=(0, 0, 0), footR=(0, 0, 0), toeL=0.0, toeR=0.0, limp=0.0, drop=0.0,
             draw=0.0, grow=1.0, cape=0.0, hem=(0, 0, 0), flap=0.0, tip=0.0, sweep=0.0):
        """Versatz in H, Drehung in Grad (vorn, seitlich, links). limp: Beine
        haengen am Becken statt am Boden. drop: Waffe faellt zu Boden. draw:
        Bogensehne gespannt. grow: Groesse der Waffe (geworfener Fels).
        cape, hem: Stoff, < 0 weht nach hinten."""
        p, H = self.p, self.H
        D = {}
        base = self.seat() if self.seat else Matrix.Identity(4)
        D["hips"] = base @ Matrix.Translation(V(hips) * H) @ about(p["pelvis"], rot(*turn))
        D["spine"] = D["hips"] @ about(p["waist"], rot(*spine))
        D["chest"] = D["spine"] @ about(p["chest"], rot(*chest))
        D["head"] = D["chest"] @ about(p["neck"], rot(*head))
        level = base.to_3x3().to_4x4()

        def held(name, s, tip, r, size=1.0):
            # Die Waffe behaelt ihre Richtung, sie schlackert nicht mit dem Arm.
            at = tip.lerp(V((tip.x, tip.y, 0.03 * H)), drop)
            D[name] = Matrix.Translation(at) @ level @ rot(*r) @ Matrix.Scale(size, 4) \
                @ Matrix.Translation(-p["hand" + s])
        for s, hand in (("L", handL), ("R", handR)):
            goal = D["chest"] @ p["hand" + s] + level.to_3x3() @ V(hand) * H
            if s == "R" and self.grip == "L" and draw > 0:
                back = D["weapon"] @ p["nock"] + V((0, 0.30 * H * max(0.0, draw - 0.35) / 0.65, 0))
                goal = goal.lerp(back, min(1.0, draw / 0.35))
            D["arm" + s], D["fore" + s], tip_ = ik(
                p["sh" + s], p["el" + s], p["hand" + s], D["chest"] @ p["sh" + s], goal,
                D["chest"].to_3x3())
            if self.armed and s == self.grip:
                held("weapon", s, tip_, wpn, grow)
                if self.grip == "L":
                    D["nock"] = D["weapon"]
            if self.second and s == "L":
                held("weapon2", "L", tip_, wpn2)
            if s == "R" and self.grip == "L" and draw > 0.35:
                D["nock"] = Matrix.Translation(tip_ - D["weapon"] @ p["nock"]) @ D["weapon"]
        if self.legs:
            for s, off, toe in (("L", footL, toeL), ("R", footR, toeR)):
                goal = (p["foot" + s] + V(off) * H).lerp(D["hips"] @ p["foot" + s] + V(off) * H, limp)
                D["thigh" + s], D["shin" + s], tip_ = ik(
                    p["hip" + s], p["knee" + s], p["foot" + s], D["hips"] @ p["hip" + s], goal,
                    D["hips"].to_3x3().lerp(Matrix.Identity(3), 1 - limp))
                foot = Quaternion().slerp(D["hips"].to_quaternion(), limp).to_matrix().to_4x4()
                D["foot" + s] = Matrix.Translation(tip_) @ foot @ rot(toe) \
                    @ Matrix.Translation(-p["foot" + s])
        if self.cloak:
            D["cape"] = D["chest"] @ about(V((0, 0.06 * H, p["neck"].z)), rot(-cape))
        if self.hem:
            D["hem"] = D["hips"] @ about(p["pelvis"], rot(-hem[0], hem[1], hem[2]))
        self.wings.pose(D, flap, tip, sweep)
        return D

    # ---- Bewegungen: (Dauer in s, Schleife, t -> Haltung)

    def clips(self):
        st = self.style
        out = {"idle": (st.get("calm", 2.4), True, self.idle),
               "walk": (st.get("pace", 0.72), True, getattr(self, st.get("walk", "march"))),
               "attack": (0.60, False, getattr(self, st["attack"])),
               "hit": (0.36, False, self.hit), "die": (0.90, False, self.die)}
        if "shoot" in st:
            out["shoot"] = (0.60, False, getattr(self, st["shoot"]))
        return out

    def idle(self, t):
        a = math.sin(t * math.tau)
        b = math.sin(t * math.tau + 0.9)
        k = self.style.get("sway", 1.0)
        return self.pose(hips=(0.004 * a * k, 0, -0.007 - 0.007 * b), chest=(1.5 * b * k, 0, 1.2 * a * k),
                         spine=(1.0 * b * k, 0, 0), head=(-1.5 * b, 0, 5 * a),
                         handR=(0, 0, 0.006 * b), handL=(0, 0, 0.008 * b), wpn=(0.8 * a, 0, 0),
                         wpn2=(-0.8 * a, 0, 0), cape=-2 - 2 * b, hem=(-2 * b, 2 * a, 0),
                         flap=4 + 4 * b, tip=3 + 3 * a, sweep=2 * b)

    def _step(self, ph, s, lift):
        """Fuss ueber einen Gangzyklus: 58 % am Boden nach hinten, dann vor."""
        ph %= 1.0
        if ph < 0.58:
            return -s + 2 * s * ph / 0.58, 0.0, 0.0
        k = (ph - 0.58) / 0.42
        return s - 2 * s * ease(k), lift * math.sin(k * math.pi), 32 * math.sin(k * math.pi * 1.2)

    def march(self, t):
        p, H, st = self.p, self.H, self.style
        # Schrittweite nach Beinlaenge: Zwerg und Oger machen ihre eigene.
        leg = p["pelvis"].z / H
        s, big = 0.32 * leg * st.get("stride", 1.0), st.get("heavy", 1.0)
        yl, zl, tl = self._step(t, s, 0.16 * leg)
        yr, zr, tr = self._step(t + 0.5, s, 0.16 * leg * st.get("drag", 1.0))
        sw = math.sin(t * math.tau)
        bob = math.cos(2 * t * math.tau)
        # Fuesse laufen unter dem Becken, nicht in der Grundstellung.
        return self.pose(
            hips=(0.008 * sw * big, 0, -0.022 - 0.012 * bob), turn=(4, 1.5 * sw * big, -6 * sw),
            spine=(3, 1.5 * sw * (big - 1), 4 * sw), chest=(1, 0, 6 * sw), head=(-5, 0, -4 * sw),
            handR=(0, 0.02 * sw, 0.01 * bob), handL=(0, -0.03 * sw, 0.01 * bob),
            wpn=(1.5 * bob, 0, 0), wpn2=(-1.5 * bob, 0, 0), cape=-11 - 4 * bob,
            footL=(0, yl - p["footL"].y / H - 0.01, zl), footR=(0, yr - p["footR"].y / H - 0.01, zr),
            toeL=tl, toeR=tr)

    def glide(self, t):
        """Gewaender und Gespenster: kein Bein zu sehen, der Saum schleppt nach."""
        sw, bob = math.sin(t * math.tau), math.cos(2 * t * math.tau)
        g = self.style.get("ghost", 0.0)
        return self.pose(hips=(0.01 * sw, 0, 0.008 * bob), turn=(6 + 8 * g, 2.5 * sw, -5 * sw),
                         spine=(2, 0, 3 * sw), chest=(1, 0, 4 * sw), head=(-7 - 6 * g, 0, -3 * sw),
                         handR=(0, 0.02 * sw, 0.008 * bob), handL=(0, -0.02 * sw, 0.01 * bob),
                         hem=(-10 - 16 * g + 3 * bob, -3 * sw, 0), cape=-10 - 3 * bob,
                         footL=(0, 0.04 * sw, 0), footR=(0, -0.04 * sw, 0))

    def soar(self, t):
        """Engel: nach vorn geneigt, die Beine haengen nach."""
        b, fl, tp, sw = beat(t, -8, 62)
        return self.pose(hips=(0, 0, 0.10 - 0.03 * b), turn=(24, 0, 0), chest=(-8, 0, 0), head=(-14, 0, 0),
                         footL=(0, 0.06, 0.02), footR=(0, 0.16, 0.05), toeL=30, toeR=35, limp=1.0,
                         flap=fl, tip=tp, sweep=sw, cape=-25)

    def _body(self, t, power=1.0, wing=0.0):
        """Koerperarbeit eines Schlags, gemeinsam fuer alle Waffen."""
        k = lambda *v, **kw: swing(t, *v, **kw) * power          # noqa: E731
        lift = 0.05 * math.sin(math.pi * min(1, max(0, (t - 0.28) / 0.22)))
        return dict(
            hips=(0, k(0.05, -0.13), k(-0.03, -0.07)), turn=(k(-4, 10), 0, k(-10, 12)),
            spine=(k(-5, 11), 0, k(-10, 10)), chest=(k(-4, 8), 0, k(-14, 16)),
            head=(k(5, -18), 0, k(24, -26)), footL=(0, k(0, -0.15), lift), toeR=max(0, k(0, 26)),
            cape=k(6, -14), hem=(k(4, -14), 0, 0),
            flap=k(-14, 40), tip=k(-12, 20), sweep=k(0, -10))

    def stab(self, t):
        k = lambda *v: swing(t, *v)                              # noqa: E731
        return self.pose(**self._body(t, self.style.get("power", 1.0)),
                         handR=(0, k(0.13, -0.17), k(0.05, 0.10)),
                         handL=(k(0, 0.05), k(-0.03, 0.10), k(0.03, -0.02)), wpn=(k(-3, 7), 0, 0))

    def slash(self, t):
        """Hieb von oben. 'high': die Waffe ist in Ruhe schon erhoben."""
        high = self.style.get("high", 0.0)
        k = lambda *v: swing(t, *v)                              # noqa: E731
        up = mix((-0.03, 0.10, 0.36), (-0.02, 0.10, 0.08), high)
        down = mix((0.07, -0.19, 0.02), (0.08, -0.26, -0.34), high)
        arc = self.style.get("arc", (-75, 58))
        return self.pose(**self._body(t, self.style.get("power", 1.0)),
                         handR=tuple(k(a, b) for a, b in zip(up, down)),
                         handL=(k(0.02, 0.06), k(-0.04, 0.10), k(0.04, 0.0)),
                         wpn=(k(*arc), 0, k(0, 12)))

    def dual(self, t):
        """Kreuzritter: beide Klingen, die linke einen Wimpernschlag spaeter."""
        k = lambda *v: swing(t, *v)                              # noqa: E731
        j = lambda *v: swing(t, *v, a=0.36, b=0.54, c=0.66)      # noqa: E731
        return self.pose(**self._body(t, 1.1),
                         handR=(k(-0.05, 0.07), k(0.10, -0.19), k(0.36, 0.0)), wpn=(k(-75, 60), 0, k(0, 14)),
                         handL=(j(0.05, -0.07), j(0.12, -0.16), j(0.38, 0.03)), wpn2=(j(-45, 82), 0, j(0, -14)))

    def claws(self, t):
        """Beide Haende hoch, dann hinunter und nach vorn."""
        k = lambda *v: swing(t, *v)                              # noqa: E731
        h, f, d = self.style.get("claw", (0.22, -0.10, -0.12))
        return self.pose(**self._body(t, self.style.get("power", 1.0)),
                         handR=(k(-0.04, 0.05), k(0.08, f), k(h, d)),
                         handL=(k(0.04, -0.05), k(0.06, f), k(h * 0.85, d)))

    def shove(self, t):
        """Schuetzen im Nahkampf: mit der Waffe zustossen."""
        k = lambda *v: swing(t, *v)                              # noqa: E731
        return self.pose(**self._body(t, 0.9), handR=(0, k(0.08, -0.14), k(0.08, 0.10)),
                         handL=(0, k(0.06, -0.16), k(0.08, 0.10)), wpn=(k(-20, 10), 0, 0))

    # Schuetzen: der Schuss loest sich in der Mitte.

    def crossbow(self, t):
        up = keys(t, (0, 0), (0.34, 1), (0.66, 1), (1, 0))
        kick = keys(t, (0.48, 0), (0.55, 1), (0.75, 0))
        return self.pose(hips=(0, 0.02 * kick, -0.01 * up), spine=(2 * up - 5 * kick, 0, 0),
                         chest=(1 * up - 4 * kick, 0, 6 * up), head=(5 * up, 6 * up, 0),
                         handR=(0.02 * up, 0.05 * kick, 0.165 * up + 0.01 * kick),
                         handL=(-0.05 * up, -0.03 * up + 0.05 * kick, 0.15 * up), wpn=(-9 * kick, 0, 0))

    def longbow(self, t):
        up = keys(t, (0, 0), (0.24, 1), (0.66, 1), (1, 0))
        pull = keys(t, (0.10, 0), (0.24, 0.35), (0.46, 1))
        pull = pull if t < 0.5 else 0.0
        free = keys(t, (0.50, 1), (0.95, 0)) if t >= 0.5 else 0.0
        return self.pose(hips=(0, 0, -0.01 * up), chest=(0, 0, -14 * up), spine=(0, 0, -8 * up),
                         head=(0, 0, 20 * up), handL=(0, -0.13 * up, 0.17 * up), wpn=(0, 78 * up, 0),
                         draw=pull, handR=(-0.10 * free, 0.20 * free, 0.20 * free), cape=-4 * up)

    def cast(self, t):
        k = lambda *v, **kw: swing(t, *v, **kw)                  # noqa: E731
        return self.pose(hips=(0, k(0.02, -0.03), k(0.01, -0.02)), spine=(k(-6, 8), 0, 0),
                         chest=(k(-6, 6), 0, 0), head=(k(-8, 2), 0, 0),
                         handR=(k(-0.02, 0), k(0.02, -0.10), k(0.20, 0.10)), wpn=(k(-12, 24), 0, 0),
                         handL=(k(0.05, 0), k(0.02, -0.14), k(0.20, 0.12)), hem=(k(3, -6), 0, 0))

    def hurl(self, t):
        """Zyklop: der Fels verlaesst die Hand und waechst nach."""
        k = lambda *v: swing(t, *v)                              # noqa: E731
        size = 1.0 if t < 0.50 else 0.01 if t < 0.72 else 0.01 + 0.99 * ease((t - 0.72) / 0.28)
        return self.pose(**self._body(t, 0.8), handR=(0, k(0.16, -0.26), k(0.05, -0.04)),
                         handL=(k(0, 0.05), k(-0.12, 0.10), k(0.10, 0)), grow=size)

    def hit(self, t):
        k = keys(t, (0, 0), (0.28, 1), (1, 0))
        return self.pose(hips=(0, 0.05 * k, -0.02 * k), turn=(-6 * k, 0, 0), spine=(-10 * k, 0, 6 * k),
                         chest=(-9 * k, 0, 8 * k), head=(14 * k, 0, -10 * k),
                         handR=(-0.04 * k, 0.05 * k, 0.05 * k), handL=(0.05 * k, 0.02 * k, 0.07 * k),
                         wpn=(-12 * k, 0, 0), wpn2=(-12 * k, 0, 0), cape=10 * k, hem=(8 * k, 0, 0),
                         flap=-16 * k, tip=18 * k)

    def die(self, t):
        # Knie geben nach, dann faellt er auf den Ruecken.
        a = keys(t, (0, 0), (0.30, 1))
        f = keys(t, (0.18, 0), (0.80, 1)) ** 2
        z = -0.16 * a * (1 - f) - (self.p["pelvis"].z / self.H - 0.075 * self.style.get("girth", 1.0)) * f
        return self.pose(hips=(0, 0.10 * a + 0.10 * f, z), turn=(-88 * f, 0, 8 * f),
                         spine=(8 * a * (1 - f), 0, 0), chest=(10 * a * (1 - f) + 2 * f, 0, 0),
                         head=(18 * a * (1 - f) - 6 * f, 0, 25 * f),
                         handR=(-0.16 * f, 0.02 * a, 0.0), handL=(0.18 * f, 0.10 * f, -0.02 * f),
                         wpn=(0, 0, 40 * f), wpn2=(0, 0, -30 * f), limp=f, drop=f,
                         footL=(0.05 * f, 0, 0), footR=(-0.05 * f, 0, 0), cape=4 * f,
                         flap=30 * f, tip=10 * f)


class Robed(Biped):
    """Kutte oder Schleier: Arme wie ein Zweibeiner, unten ein Saum."""
    legs, hem = False, True

    def _joints(self, calls):
        p = self.p
        _ps, args, *_ = calls["helm"][0]
        self.H = H = args[1].H
        pts = args[2]
        z = pts["top"]
        p.update(head=V(pts["head"]), pelvis=V((0, 0, 0.42 * H)), waist=V((0, 0, 0.56 * H)),
                 chest=V((0, 0, z - 0.08 * H)), neck=V((0, 0, z + 0.04 * H)))
        for ps, args, *_ in calls["tube"]:
            if args[0] in ("sleeve", "garm"):
                s = "L" if args[1][0][0] > 0 else "R"
                p["sh" + s], p["el" + s], p["hand" + s] = (V(q) for q in args[1])
                self._arm(ps[0], s)
        for ps, *_ in calls["lathe"]:
            for ob in ps:
                weigh(ob, self._trunk)

    def die(self, t):
        if not self.style.get("ghost"):
            return super().die(t)
        # Ein Gespenst faellt nicht, es vergeht: aufbaeumen, dann zusammensinken.
        a = keys(t, (0, 0), (0.35, 1), (1, 0.4))
        f = keys(t, (0.35, 0), (1, 1))
        return self.pose(hips=(0, 0.08 * f, 0.10 * a - 0.42 * f), turn=(-14 * a - 40 * f, 10 * f, 0),
                         head=(-16 * a, 0, 0), handR=(-0.10 * a, 0.08 * a, 0.20 * a),
                         handL=(0.10 * a, 0.08 * a, 0.20 * a), hem=(30 * f, 0, 0))


class Tree(Biped):
    """Baumwesen: Wurzelbeine und Astarme, alles eine Haut."""

    def _joints(self, calls):
        parts, args, (_p, pts), _k = calls["tree_body"][0]
        self.H = H = args[1]
        p = self.p
        st = [V(q) for q in pts["stem"]]
        p.update(pelvis=st[0], waist=st[1], chest=st[2], neck=st[3], head=st[3] + V((0, 0, 0.2 * H)))
        for s, (knee, foot, el, ha) in zip("RL", pts["limbs"]):
            p["knee" + s], p["foot" + s], p["el" + s], p["hand" + s] = V(knee), V(foot), V(el), V(ha)
            p["hip" + s] = st[0].lerp(V(knee), 0.45)
            p["sh" + s] = st[2].lerp(V(el), 0.35)
        self.armed = self.second = self.cloak = False
        self.grip, self.wings = "R", Wings(calls, p, "chest")
        seg = self.bones()

        def bark(q):
            d = sorted((max(reach(q, a, b), 1e-4), n) for n, _p2, a, b in seg if n != "head")[:3]
            w = [(1.0 / x ** 4, n) for x, n in d]
            total = sum(x for x, _n in w)
            return {n: x / total for x, n in w}
        for ob in parts:
            weigh(ob, bark)

    def adopt(self, ob):
        m = middle(ob)
        if m.z > self.p["neck"].z - 0.05 * self.H:
            rigid([ob], "head")       # Laub
        else:
            weigh(ob, self._trunk)    # Gesicht, Moos


# ------------------------------------------- Vierbeiner, Drachen, Vogel

class Beast:
    """Alles, was auf vier Beinen oder Krallen steht, mit oder ohne Fluegel,
    mit oder ohne Reiter."""
    LEG = ("FR", "BR", "FL", "BL")    # Reihenfolge aus figures.quadruped
    TUCK = {"FL": (0, 1.3, 1.5), "FR": (0, 1.0, 1.3), "BL": (0, 1.9, 1.0), "BR": (0, 2.2, 0.8)}

    def __init__(self, calls, style):
        self.style, self.p = style, {}
        self._joints(calls)
        self.wings = Wings(calls, self.p, "body")
        for ps, *_ in calls["horse_head"]:
            rigid(ps, "qhead")
        for ps, *_ in calls["caparison"]:
            rigid(ps, "body")
        self.rider = None
        if calls["biped"]:
            self.rider = Biped(calls, style["rider"])
            self.rider.seat = lambda: self._body
        self._body = Matrix.Identity(4)

    def _joints(self, calls):
        parts, args, (_p, pts), _k = calls["quadruped"][0]
        Q, p = args[1], self.p
        # Masseinheit der Bewegungen: beim Greif genau seine Rumpfdicke.
        self.G, self.girth = Q.leg / 3.33, max(Q.girth, 0.11)
        p.update({k: V(v) for k, v in pts.items() if isinstance(v, tuple)})
        p["brow"] = p["neck"] + V((0, -0.30, 0.55)) * self.G
        p["tailtip"] = p["tail"] + V((0, 2.2, -1.4)) * self.G
        for name, (_in, top, j1, _j2, foot) in zip(self.LEG, pts["limbs"]):
            p["top" + name], p["mid" + name], p["foot" + name] = V(top), V(j1), V(foot)
        n0, n2 = p["neck0"], p["neck"]

        def body(q):
            k = smooth(0.15, 0.75, along(q, n0, n2)) if q.y < n0.y + 0.5 * Q.girth and q.z > n0.z - 0.3 * Q.girth else 0.0
            return {"body": 1 - k, "neck": k}
        self.trunk = body
        weigh(parts[0], body)
        for ob, n in zip(parts[1:5], self.LEG):
            weigh(ob, self._leg(n))
        for ob, n in zip(parts[5:9], self.LEG):
            rigid([ob], "low" + n)

    def _leg(self, n):
        a, b, c = self.p["top" + n], self.p["mid" + n], self.p["foot" + n]

        def fn(q):
            r = 1.0 - smooth(-0.3, 0.25, along(q, a, b))
            k = smooth(-0.15, 0.25, along(q, b, c)) if along(q, a, b) > 0.6 else 0.0
            return {"body": r, "up" + n: (1 - r) * (1 - k), "low" + n: (1 - r) * k}
        return fn

    def adopt(self, ob):
        m, p = middle(ob), self.p
        if self.rider:
            near = min(self.bones(), key=lambda b: reach(m, b[2], b[3]))[0]
            if near in {b[0] for b in self.rider.bones()}:
                self.rider.adopt(ob)
                return
        if along(m, p["neck0"], p["neck"]) > 0.95 and m.y < p["neck0"].y:
            rigid([ob], "qhead")
        elif max(v.co.y for v in ob.data.vertices) > p["tail"].y + 0.5 * self.G:
            rigid([ob], "tail")
        else:
            # Maehne und Nackenfell gehen mit dem Hals, alles andere am Rumpf.
            k = self.trunk(m)["neck"]
            weigh(ob, lambda q: {"body": 1 - k, "neck": k})

    def bones(self):
        p = self.p
        out = [("body", None, p["rump"], p["chest"]), ("neck", "body", p["neck0"], p["neck"]),
               ("qhead", "neck", p["neck"], p["brow"]), ("tail", "body", p["tail"], p["tailtip"])]
        for n in self.LEG:
            out += [("up" + n, "body", p["top" + n], p["mid" + n]),
                    ("low" + n, "up" + n, p["mid" + n], p["foot" + n])]
        out += self.wings.bones()
        if self.rider:
            out += [(n, par or "body", a, b) for n, par, a, b in self.rider.bones()]
        return out

    def pose(self, move=(0, 0, 0), turn=(0, 0, 0), pivot="mid", neck=(0, 0, 0), head=(0, 0, 0),
             tail=(0, 0, 0), flap=0.0, tip=0.0, sweep=0.0, feet=None, limp=0.0, rider=None):
        """Versatz in G, Drehung in Grad. feet: {Bein: Versatz in G}.
        rider: Haltung des Reiters (Angaben wie Biped.pose)."""
        p, G = self.p, self.G
        D = {}
        B = Matrix.Translation(V(move) * G) @ about(p[pivot], rot(*turn))
        self._body = D["body"] = B
        D["neck"] = B @ about(p["neck0"], rot(*neck))
        D["qhead"] = D["neck"] @ about(p["neck"], rot(*head))
        D["tail"] = B @ about(p["tail"], rot(*tail))
        self.wings.pose(D, flap, tip, sweep)
        for n in self.LEG:
            off = V((feet or {}).get(n, (0, 0, 0))) * G
            goal = (p["foot" + n] + off).lerp(B @ p["foot" + n] + B.to_3x3() @ off, limp)
            D["up" + n], D["low" + n], _tip = ik(
                p["top" + n], p["mid" + n], p["foot" + n], B @ p["top" + n], goal, B.to_3x3())
        if self.rider:
            D.update(self.rider.pose(limp=1.0, **(rider or {})))
        return D

    def clips(self):
        st = self.style
        return {"idle": (st.get("calm", 2.8), True, self.idle),
                "walk": (st.get("pace", 0.48 if self.wings.on else 0.62), True,
                         self.fly if self.wings.on else self.run),
                "attack": (0.68, False, getattr(self, st["attack"])), "hit": (0.38, False, self.hit),
                "die": (0.95, False, self.die)}

    def idle(self, t):
        a, b = math.sin(t * math.tau), math.sin(t * math.tau + 1.1)
        return self.pose(move=(0, 0, -0.05 - 0.05 * b), neck=(2 * b, 0, 5 * a), head=(-2 * b, 0, 10 * a),
                         tail=(4 * b, 0, 14 * a), flap=3 + 4 * b, tip=3 + 3 * a, sweep=2 * b,
                         rider=dict(chest=(1.5 * b, 0, 2 * a), head=(0, 0, 8 * a), wpn=(1.5 * b, 0, 0)))

    def fly(self, t):
        b, fl, tp, sw = beat(t, *self.style.get("beat", (-6, 74)))
        lag = math.cos(t * math.tau - 0.9)
        return self.pose(move=(0, 0, -0.35 * b), turn=(3, 0, 0), neck=(6 + 3 * b, 0, 0),
                         head=(-6 - 3 * b, 0, 0), tail=(-14 + 8 * lag, 0, 0), flap=fl, tip=tp, sweep=sw,
                         feet=self.TUCK, limp=1.0)

    def run(self, t):
        """Galopp: Hinterhand drueckt ab, Vorderhand faengt auf."""
        p, G = self.p, self.G
        leg = p["topFL"].z / G
        s = 0.34 * leg
        feet = {}
        for n, ph in (("BL", 0.0), ("BR", 0.12), ("FL", 0.48), ("FR", 0.60)):
            u = (t + ph) % 1.0
            if u < 0.42:
                y, z = -s + 2 * s * u / 0.42, 0.0
            else:
                k = (u - 0.42) / 0.58
                y, z = s - 2 * s * ease(k), 0.30 * leg * math.sin(k * math.pi)
            rest = p["foot" + n].y - p["top" + n].y
            feet[n] = (0, y - rest / G, z)
        a, c = math.sin(t * math.tau), math.cos(t * math.tau)
        return self.pose(move=(0, 0, -0.25 + 0.32 * c), turn=(7 * a, 0, 0), neck=(6 - 9 * a, 0, 0),
                         head=(-4 + 6 * a, 0, 0), tail=(-32 + 10 * c, 0, 6 * a), feet=feet,
                         rider=dict(turn=(8 - 5 * a, 0, 0), chest=(4 - 4 * a, 0, 0), head=(-8 + 6 * a, 0, 0),
                                    hips=(0, 0, 0.015 * c), wpn=(6 * a, 0, 0),
                                    handR=(0, 0, 0.02 * c), cape=-20))

    def pounce(self, t):
        # Aufbaeumen mit Fluegeln hoch, dann Pranken und Kopf nach vorn.
        k = lambda *v: swing(t, *v, a=0.32, c=0.60)              # noqa: E731
        up = self.style.get("rear", 1.0)
        claw = {"FL": (0, k(-1.6, -2.6), k(2.9 * up, 0.9)), "FR": (0, k(-1.2, -2.2), k(2.4 * up, 0.5)),
                "BL": (0, k(0, 0.2), 0), "BR": (0, k(0, 0.2), 0)}
        return self.pose(move=(0, k(0.5, -1.3), k(0.35, -0.1)), turn=(k(-30 * up, 8), 0, 0), pivot="rump",
                         neck=(k(14, 16), 0, 0), head=(k(10, 14), 0, 0), tail=(k(-18, 14), 0, 0),
                         flap=k(-12, 52, 40), tip=k(-14, 24), sweep=k(0, -12), feet=claw)

    def snap(self, t):
        """Drache: Hals zurueck, Fluegel auf, dann schnellt der Kopf vor."""
        k = lambda *v: swing(t, *v, a=0.34, c=0.60)              # noqa: E731
        claw = {"FL": (0, k(0, -2.2), k(0.4, 0.3)), "FR": (0, k(0, -1.4), 0),
                "BL": (0, k(0, 0.8), 0), "BR": (0, k(0, 0.8), 0)}
        return self.pose(move=(0, k(1.6, -3.2), k(0.3, -0.5)), turn=(k(-16, 9), 0, 0), pivot="rump",
                         neck=(k(-34, 44), 0, 0), head=(k(30, -34), 0, 0), tail=(k(-10, 14), 0, k(16, -12)),
                         flap=k(-16, 46, 36), tip=k(-16, 22), sweep=k(4, -12), feet=claw)

    def gore(self, t):
        """Einhorn: Kopf senken, Horn voran."""
        k = lambda *v: swing(t, *v, a=0.32, c=0.62)              # noqa: E731
        st = {"FL": (0, k(0, -2.0), k(0.5, 0)), "FR": (0, k(0, -1.0), 0),
              "BL": (0, k(0, 0.9), 0), "BR": (0, k(0, 0.6), 0)}
        return self.pose(move=(0, k(1.0, -2.0), k(0.1, -0.45)), turn=(k(-10, 7), 0, 0), pivot="rump",
                         neck=(k(-10, 46), 0, 0), head=(k(-6, 4), 0, 0), tail=(k(-20, -40), 0, 0), feet=st)

    def charge(self, t):
        """Kavalier: das Pferd setzt an, die Lanze senkt sich in den Stoss."""
        k = lambda *v: swing(t, *v, a=0.32, c=0.62)              # noqa: E731
        st = {"FL": (0, k(-0.6, -2.2), k(1.2, 0)), "FR": (0, k(-0.3, -1.2), k(0.6, 0)),
              "BL": (0, k(0, 0.9), 0), "BR": (0, k(0, 0.6), 0)}
        return self.pose(move=(0, k(0.7, -1.8), k(0.1, -0.35)), turn=(k(-12, 6), 0, 0), pivot="rump",
                         neck=(k(-4, 16), 0, 0), head=(k(8, 0), 0, 0), tail=(k(-20, -36), 0, 0), feet=st,
                         rider=dict(turn=(k(4, 8), 0, k(-10, 8)), chest=(k(-4, 10), 0, k(-12, 14)),
                                    head=(0, 0, k(14, -16)), handR=(0, k(0.10, -0.14), k(0.10, 0.02)),
                                    wpn=(k(40, 84, 84), 0, 0)))

    def bite(self, t):
        """Wolfsreiter: der Wolf schnappt, der Goblin sticht."""
        k = lambda *v: swing(t, *v, a=0.32, c=0.60)              # noqa: E731
        st = {"FL": (0, k(-0.4, -2.0), k(0.9, 0)), "FR": (0, k(-0.2, -1.2), k(0.4, 0)),
              "BL": (0, k(0, 0.8), 0), "BR": (0, k(0, 0.5), 0)}
        return self.pose(move=(0, k(0.8, -1.7), k(-0.3, -0.2)), turn=(k(-8, 8), 0, 0), pivot="rump",
                         neck=(k(-16, 20), 0, 0), head=(k(-10, 16), 0, 0), tail=(k(10, -24), 0, 0), feet=st,
                         rider=dict(turn=(k(-4, 12), 0, k(-8, 8)), chest=(k(-4, 12), 0, k(-14, 16)),
                                    handR=(0, k(0.14, -0.18), k(0.10, 0.10)), wpn=(k(-4, 10), 0, 0)))

    def hit(self, t):
        k = keys(t, (0, 0), (0.28, 1), (1, 0))
        return self.pose(move=(0, 0.5 * k, 0.05 * k), turn=(-9 * k, 0, 5 * k), neck=(-16 * k, 0, 10 * k),
                         head=(-8 * k, 0, 8 * k), tail=(20 * k, 0, 0), flap=-14 * k, tip=18 * k,
                         rider=dict(chest=(-12 * k, 0, 10 * k), head=(12 * k, 0, 0),
                                    handR=(-0.03 * k, 0.04 * k, 0.05 * k), wpn=(-10 * k, 0, 0)))

    def die(self, t):
        # Vorderbeine knicken ein, der Koerper kippt auf die Seite.
        a = keys(t, (0, 0), (0.35, 1))
        f = keys(t, (0.25, 0), (0.85, 1)) ** 2
        z = -1.0 * a * (1 - f) - (self.p["mid"].z - self.girth * 1.05) / self.G * f
        return self.pose(move=(0, -0.3 * a, z), turn=(10 * a * (1 - f), 82 * f, 0),
                         neck=(18 * a, 0, 20 * f), head=(16 * a, 0, 0), tail=(10 * f, 0, 20 * f),
                         flap=-20 * a * (1 - f) + 38 * f, tip=24 * f, sweep=24 * f, limp=f,
                         feet={n: (0, (0.5 if n[0] == "F" else -0.4) * f, 0.5 * f) for n in self.LEG},
                         rider=dict(turn=(14 * a, 0, 0), chest=(10 * a, 0, 0), head=(20 * a, 0, 0),
                                    handR=(-0.08 * f, -0.05 * f, 0.05 * f), wpn=(30 * f, 0, 30 * f)))


class Bird(Beast):
    """Roc: zwei Krallen, der Rest wie ein Greif."""
    LEG = ("L", "R")
    TUCK = {"L": (0, 2.0, 1.4), "R": (0, 2.3, 1.2)}

    def _joints(self, calls):
        p = self.p
        legs = [(ps, a[1]) for ps, a, *_ in calls["tube"] if a[0] == "rleg"]
        H = legs[0][1][0][2] / 0.42
        self.G, self.girth = 0.42 * H / 3.33, 0.14 * H
        p.update(rump=V((0, 0.15, 0.50)) * H, mid=V((0, 0.04, 0.52)) * H, chest=V((0, -0.05, 0.54)) * H,
                 tail=V((0, 0.34, 0.52)) * H, tailtip=V((0, 0.55, 0.46)) * H,
                 neck0=V((0, -0.08, 0.57)) * H, neck=V((0, -0.20, 0.78)) * H, brow=V((0, -0.26, 0.90)) * H)
        n0, n2 = p["neck0"], p["neck"]

        def body(q):
            k = smooth(0.15, 0.8, along(q, n0, n2)) if q.y < 0.02 * H else 0.0
            return {"body": 1 - k, "neck": k}
        self.trunk = body
        for ps, pts in legs:
            n = "L" if pts[0][0] > 0 else "R"
            p["top" + n], p["mid" + n], p["foot" + n] = (V(q) for q in pts)
            weigh(ps[0], self._leg(n))
        for ps, a, *_ in calls["tube"]:
            if a[0] == "talon":
                rigid(ps, "lowL" if a[1][0][0] > 0 else "lowR")
            elif a[0] == "tailf":
                rigid(ps, "tail")
        self.skin_name = "_body"

    def adopt(self, ob):
        if "_body" in ob.name:
            weigh(ob, self.trunk)
        else:
            rigid([ob], "qhead")      # Kopf, Schnabel, Augen

    def run(self, t):
        raise NotImplementedError

    def pounce(self, t):
        """Hochflattern, Krallen voran, dann der Schnabel."""
        k = lambda *v: swing(t, *v, a=0.32, c=0.60)              # noqa: E731
        return self.pose(move=(0, k(0.6, -2.0), k(1.9, 0.9)), turn=(k(-34, -12), 0, 0),
                         neck=(k(20, 40), 0, 0), head=(k(12, 10), 0, 0), tail=(k(24, 20), 0, 0),
                         flap=k(-14, 56, 44), tip=k(-16, 24), sweep=k(0, -10), limp=abs(k(1, 1)),
                         feet={"L": (0, k(-0.8, -2.4), k(0.6, 1.0)), "R": (0, k(-0.5, -2.0), k(0.4, 0.7))})


# Wer sich wie bewegt. Ohne Eintrag bricht build() ab: eine Kreatur mit
# erratener Bewegung faellt im Kampf mehr auf als eine starre.
RIDER = dict(attack="stab")
STYLE = {
    "men_spearman": dict(attack="stab"),
    "men_archer": dict(attack="shove", shoot="crossbow"),
    "men_griffin": dict(attack="pounce"),
    "men_crusader": dict(attack="dual", stride=0.95),
    "men_monk": dict(attack="slash", shoot="cast", walk="glide", arc=(-40, 62), girth=1.5),
    "men_cavalier": dict(attack="charge", rider=RIDER),
    "men_angel": dict(attack="slash", walk="soar", pace=0.56, high=1.0, arc=(-35, 75)),
    "elf_dwarf": dict(attack="slash", arc=(-55, 88), heavy=1.5, pace=0.66),
    "elf_archer": dict(attack="shove", shoot="longbow"),
    "elf_pegasus": dict(attack="pounce", rear=0.8),
    "elf_treant": dict(attack="claws", claw=(0.26, -0.06, -0.16), heavy=3.0, pace=0.95, calm=3.4, girth=1.6),
    "elf_unicorn": dict(attack="gore"),
    "elf_treefather": dict(attack="claws", claw=(0.28, -0.06, -0.18), heavy=3.0, pace=1.0, calm=3.8, girth=1.9),
    "elf_goldwyrm": dict(attack="snap", pace=0.66, beat=(-14, 58), calm=3.4),
    "nec_skeleton": dict(attack="slash", sway=1.6),
    "nec_zombie": dict(attack="claws", claw=(0.16, -0.03, -0.16), stride=0.6, drag=0.25, heavy=2.6, pace=1.0, sway=2.2),
    "nec_wight": dict(attack="claws", claw=(0.20, -0.02, -0.14), walk="glide", ghost=1.0, sway=2.4, calm=3.0),
    "nec_vampire": dict(attack="claws", claw=(0.26, -0.16, 0.10), walk="glide", power=1.2),
    "nec_lich": dict(attack="slash", shoot="cast", walk="glide", arc=(-40, 62), girth=1.5),
    "nec_blackknight": dict(attack="slash", high=1.0, arc=(-35, 78), power=1.1, heavy=1.3),
    "nec_bonedragon": dict(attack="snap", pace=0.62, beat=(-14, 58), calm=3.2),
    "ork_goblin": dict(attack="stab", power=1.2, pace=0.62, sway=1.6),
    "ork_wolfrider": dict(attack="bite", pace=0.56, rider=RIDER),
    "ork_orc": dict(attack="shove", shoot="crossbow", heavy=1.5),
    "ork_ogre": dict(attack="slash", arc=(-50, 82), heavy=2.2, pace=0.86, girth=1.5),
    "ork_roc": dict(attack="pounce", pace=0.58),
    "ork_cyclops": dict(attack="slash", shoot="hurl", high=1.0, arc=(0, 0), heavy=2.2, pace=0.88, girth=1.5),
    "ork_behemoth": dict(attack="claws", claw=(0.52, -0.06, 0.02), heavy=2.6, pace=0.92, girth=1.7),
}


def rig_for(uid, calls):
    st = STYLE[uid]
    if calls["quadruped"]:
        return Beast(calls, st)
    if calls["biped"]:
        return Biped(calls, st)
    if calls["tree_body"]:
        return Tree(calls, st)
    if calls["robe"] or calls["lathe"]:
        return Robed(calls, st)
    return Bird(calls, st)


# -------------------------------------------------------------- Zusammenbau

def one_material_per_colour(ob):
    """Jedes Material ist im Spiel ein Zeichenaufruf je Figur. Die Bausteine
    legen gleiche Farben mehrfach an - zusammenfassen."""
    me = ob.data
    first, to, keep = {}, {}, []
    for i, m in enumerate(me.materials):
        b = m.node_tree.nodes.get("Principled BSDF")
        key = (m.name.split(".")[0],) if "_" in m.name else tuple(
            round(c, 3) for c in b.inputs["Base Color"].default_value)
        if key not in first:
            first[key] = len(keep)
            keep.append(m)
        to[i] = first[key]
    idx = [to[p.material_index] for p in me.polygons]
    me.materials.clear()
    for m in keep:
        me.materials.append(m)
    for p, i in zip(me.polygons, idx):
        p.material_index = i


def fit_factor(mesh_ob, unit):
    """Denselben Massstab wie das stehende Modell: an einer Kopie gemessen."""
    me = mesh_ob.data.copy()
    ob = bpy.data.objects.new("mass", me)
    bpy.context.collection.objects.link(ob)
    fg._activate(ob)
    ob.rotation_euler = (0, 0, math.radians(gc.yaw_for(unit["id"])))
    bpy.ops.object.transform_apply(rotation=True)
    before = max(v.co.z for v in me.vertices) - min(v.co.z for v in me.vertices)
    base = min(v.co.z for v in me.vertices)
    gc.fit_to_tier(ob, int(unit["tier"]))
    k = (max(v.co.z for v in me.vertices) - min(v.co.z for v in me.vertices)) / before
    bpy.data.objects.remove(ob)
    return k, base


def build(unit, path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bk._mat_cache.clear()     # gehoerte zur vorigen Szene
    surfaces.reset()
    bpy.context.scene.render.fps = FPS
    uid = unit["id"]
    tap = Tap()
    parts = fu.BUILD[uid](unit)
    calls = tap.done()
    rig = rig_for(uid, calls)
    bones = rig.bones()
    for ob in parts:
        # Was kein Baustein war (Schnabel, Rippen, Hoerner).
        if "bone" in ob and ob["bone"] in {b[0] for b in bones}:
            ob.vertex_groups.clear()
            rigid([ob], ob["bone"])
        elif not ob.vertex_groups:
            rig.adopt(ob)
    surfaces.dress_parts(uid, parts)
    mesh = bk.merge(uid, parts)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    one_material_per_colour(mesh)
    k, base = fit_factor(mesh, unit)
    surfaces.finish(mesh, k)
    S = Matrix.Scale(k, 4) @ Matrix.Translation((0, 0, -base))
    if uid == "nec_wight":
        # Schwebt wie in gen_creatures.build.
        S = Matrix.Translation((0, 0, 0.09)) @ S

    arm = bpy.data.armatures.new("rig")
    rob = bpy.data.objects.new("rig", arm)
    bpy.context.collection.objects.link(rob)
    fg._activate(rob)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, parent, a, b in bones:
        eb = arm.edit_bones.new(name)
        eb.head, eb.tail = S @ a, S @ b
        if parent:
            eb.parent = arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh.data.transform(S)
    mesh.parent = rob
    mesh.modifiers.new("rig", "ARMATURE").object = rob

    rest = {b.name: b.matrix_local.copy() for b in arm.bones}
    Si = S.inverted()
    # Die Grundstellung dreht das Spiel beim Laufen und Schlagen heraus
    # (BattleField3D liest sie hier ab), sonst ginge die Figur schraeg.
    rob.rotation_euler = (0, 0, math.radians(gc.yaw_for(uid)))
    rob.animation_data_create()
    for clip, (sec, loop, fn) in rig.clips().items():
        act = bpy.data.actions.new(clip)
        rob.animation_data.action = act
        n = max(2, round(sec * FPS))
        last = {}
        for f in range(n + 1):
            D = fn((f / n) % 1.0 if loop else f / n)
            world = {b: S @ D[b] @ Si @ rest[b] for b in rest}
            for pb in rob.pose.bones:
                par = pb.parent
                frame = world[par.name] @ rest[par.name].inverted() @ rest[pb.name] if par \
                    else rest[pb.name]
                loc, q, size = (frame.inverted() @ world[pb.name]).decompose()
                if pb.name in last and last[pb.name].dot(q) < 0:
                    q.negate()
                last[pb.name] = q.copy()
                pb.rotation_mode = "QUATERNION"
                pb.location, pb.rotation_quaternion = loc, q
                pb.keyframe_insert("location", frame=f)
                pb.keyframe_insert("rotation_quaternion", frame=f)
                if pb.name == "weapon" and clip == "shoot":
                    pb.scale = size
                    pb.keyframe_insert("scale", frame=f)
        rob.animation_data.action = None
        tr = rob.animation_data.nla_tracks.new()
        tr.name = clip
        tr.strips.new(clip, 0, act)
    for pb in rob.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    os.makedirs(path, exist_ok=True)
    out = os.path.join(path, uid + ".glb")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True,
                              export_animations=True, export_animation_mode="NLA_TRACKS",
                              export_force_sampling=True, export_optimize_animation_size=True,
                              export_def_bones=False,
                              export_vertex_color="ACTIVE")
    print("ANIM %s: %d Knochen, %d Flaechen, %d KB" % (
        uid, len(bones), len(mesh.data.polygons), os.path.getsize(out) // 1024))


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    units = {u["id"]: u for u in json.load(open(gc.UNITS, encoding="utf-8"))["units"]}
    for uid in args[1:] or units.keys():
        build(units[uid], args[0])


if __name__ == "__main__":
    main()
