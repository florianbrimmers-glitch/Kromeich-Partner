#!/usr/bin/env python3
"""Animierte Kreaturen (It. 107): Knochen und Bewegungen fuer den 3D-Kampf.

    blender -b --factory-startup -noaudio --python tools/gen_anim.py -- \
        assets/models/anim men_spearman men_griffin

Schreibt je Einheit <ziel>/<id>.glb mit Skelett und den Bewegungen
idle, walk, attack, hit, die. Danach `godot --headless --import`.

DIE FORM KOMMT WEITER AUS figures_units.py. Hier werden die Bausteine nur
BELAUSCHT (siehe Tap): wer biped(), weapon() oder feather_wing() ruft, dessen
Teile bekommen den passenden Knochen. Eine zweite Bauanleitung je Kreatur
liefe der ersten davon.

BEWEGT WIRD UEBER ZIELPUNKTE, nicht ueber Winkel: "rechte Hand 0.3 nach vorn,
linker Fuss bleibt stehen". Ellbogen und Knie rechnet ik() aus. So rutscht
kein Fuss, und dieselben Bewegungen passen auf Zwerg und Oger.

Masse in Koerperhoehen H bzw. Rumpfdicken G. -y ist VORN, z oben.
Der Schlag sitzt bei attack IMMER in der Mitte (0.5): dort kommt im Spiel der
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


def along(p, a, b):
    d = b - a
    return (p - a).dot(d) / max(d.length_squared, 1e-9)


class Tap:
    """Belauscht die Bausteine, waehrend figures_units die Figur baut."""

    def __init__(self):
        self.calls = {}
        self._undo = []
        for name in ("biped", "tabard", "cape", "helm", "weapon", "shield",
                     "quadruped", "feather_wing"):
            self._wrap(name)

    def _wrap(self, name):
        inner = getattr(fg, name)

        def spy(*a, **k):
            out = inner(*a, **k)
            parts = out[0] if name in ("biped", "quadruped") else out
            self.calls.setdefault(name, []).append((list(parts), a, out))
            return out
        for mod in (fg, fu):
            if hasattr(mod, name):
                self._undo.append((mod, name, getattr(mod, name)))
                setattr(mod, name, spy)

    def done(self):
        for mod, name, old in self._undo:
            setattr(mod, name, old)
        return self.calls


# ------------------------------------------------------------- Zweibeiner

class Biped:
    def __init__(self, calls):
        parts, args, (_p, pts) = calls["biped"][0]
        self.H = args[1].H
        self.p = {k: V(v) for k, v in pts.items() if isinstance(v, tuple)}
        self._weights(parts, calls)

    def _weights(self, parts, calls):
        p = self.p
        kind = [ob.name.split(".")[0].rsplit("_", 1)[-1] for ob in parts]
        legs = [o for o, k in zip(parts, kind) if k == "leg"]
        arms = [o for o, k in zip(parts, kind) if k == "arm"]
        for ob, s in zip(legs, "LR"):
            hip, knee, ank = p["hip" + s], p["knee" + s], p["foot" + s]

            def leg(q, hip=hip, knee=knee, ank=ank, s=s):
                k = smooth(-0.18, 0.18, along(q, knee, ank) if along(q, hip, knee) > 0.8
                           else along(q, hip, knee) - 1.0)
                root = 1.0 - smooth(-0.15, 0.15, along(q, hip, knee))
                return {"hips": root, "thigh" + s: (1 - root) * (1 - k), "shin" + s: (1 - root) * k}
            weigh(ob, leg)
        for ob, k in zip(parts, kind):
            if k in ("boot", "foot"):
                mid = sum((v.co for v in ob.data.vertices), V()) / len(ob.data.vertices)
                s = "L" if (mid - p["footL"]).length < (mid - p["footR"]).length else "R"
                rigid([ob], ("foot" if k == "foot" else "shin") + s)
            elif k == "torso":
                weigh(ob, self._trunk)
        for ob, s in zip(arms, "LR"):
            sh, el, ha = p["sh" + s], p["el" + s], p["hand" + s]

            def arm(q, sh=sh, el=el, ha=ha, s=s):
                k = smooth(-0.2, 0.2, along(q, el, ha) if along(q, sh, el) > 0.8
                           else along(q, sh, el) - 1.0)
                root = 1.0 - smooth(-0.35, 0.10, along(q, sh, el))
                return {"chest": root, "arm" + s: (1 - root) * (1 - k), "fore" + s: (1 - root) * k}
            weigh(ob, arm)
        # Nach den Armen kommen: Hand L, Hand R, Kopf, Kinn, Nase.
        rest = parts[parts.index(arms[-1]) + 1:]
        rigid(rest[0:1], "foreL")
        rigid(rest[1:2], "foreR")
        rigid(rest[2:], "head")
        for ps, _a, _o in calls.get("helm", []):
            rigid(ps, "head")
        for ps, _a, _o in calls.get("shield", []):
            rigid(ps, "foreL")
        for ps, _a, _o in calls.get("weapon", []):
            rigid(ps, "weapon")
        for name in ("tabard", "cape"):
            for ps, _a, _o in calls.get(name, []):
                for ob in ps:
                    weigh(ob, self._trunk)

    def _trunk(self, q):
        """Becken - Taille - Brust, weich ineinander."""
        p = self.p
        a = smooth(p["pelvis"].z, p["waist"].z + 0.02 * self.H, q.z)
        b = smooth(p["waist"].z, p["chest"].z, q.z)
        return {"hips": 1 - a, "spine": a * (1 - b), "chest": a * b}

    def bones(self):
        p, H = self.p, self.H
        out = [("hips", None, p["pelvis"], p["waist"]), ("spine", "hips", p["waist"], p["chest"]),
               ("chest", "spine", p["chest"], p["neck"]),
               ("head", "chest", p["neck"], p["head"])]
        for s in "LR":
            out += [("arm" + s, "chest", p["sh" + s], p["el" + s]),
                    ("fore" + s, "arm" + s, p["el" + s], p["hand" + s]),
                    ("thigh" + s, "hips", p["hip" + s], p["knee" + s]),
                    ("shin" + s, "thigh" + s, p["knee" + s], p["foot" + s]),
                    ("foot" + s, "shin" + s, p["foot" + s], p["foot" + s] + V((0, -0.08 * H, 0)))]
        out.append(("weapon", "foreR", p["handR"], p["handR"] + V((0, -0.2 * H, 0))))
        return out

    def pose(self, hips=(0, 0, 0), turn=(0, 0, 0), spine=(0, 0, 0), chest=(0, 0, 0),
             head=(0, 0, 0), handR=(0, 0, 0), handL=(0, 0, 0), wpn=(0, 0, 0),
             footL=(0, 0, 0), footR=(0, 0, 0), toeL=0.0, toeR=0.0, limp=0.0, drop=0.0):
        """Versatz in H, Drehung in Grad (vorn, seitlich, links). limp: Beine
        haengen am Becken statt am Boden. drop: Waffe faellt zu Boden."""
        p, H = self.p, self.H
        D = {}
        D["hips"] = Matrix.Translation(V(hips) * H) @ about(p["pelvis"], rot(*turn))
        D["spine"] = D["hips"] @ about(p["waist"], rot(*spine))
        D["chest"] = D["spine"] @ about(p["chest"], rot(*chest))
        D["head"] = D["chest"] @ about(p["neck"], rot(*head))
        for s, hand in (("L", handL), ("R", handR)):
            goal = D["chest"] @ p["hand" + s] + V(hand) * H
            D["arm" + s], D["fore" + s], tip = ik(
                p["sh" + s], p["el" + s], p["hand" + s], D["chest"] @ p["sh" + s], goal,
                D["chest"].to_3x3())
            if s == "R":
                # Die Waffe behaelt ihre Richtung, sie schlackert nicht mit dem Arm.
                tip = tip.lerp(V((tip.x, tip.y, 0.03 * H)), drop)
                D["weapon"] = Matrix.Translation(tip) @ rot(*wpn) @ Matrix.Translation(-p["handR"])
        for s, off, toe in (("L", footL, toeL), ("R", footR, toeR)):
            goal = (p["foot" + s] + V(off) * H).lerp(D["hips"] @ p["foot" + s] + V(off) * H, limp)
            D["thigh" + s], D["shin" + s], tip = ik(
                p["hip" + s], p["knee" + s], p["foot" + s], D["hips"] @ p["hip" + s], goal,
                D["hips"].to_3x3().lerp(Matrix.Identity(3), 1 - limp))
            foot = Quaternion().slerp(D["hips"].to_quaternion(), limp).to_matrix().to_4x4()
            D["foot" + s] = Matrix.Translation(tip) @ foot @ rot(toe) \
                @ Matrix.Translation(-p["foot" + s])
        return D

    # ---- Bewegungen: (Dauer in s, Schleife, t -> Haltung)

    def clips(self):
        return {"idle": (2.4, True, self.idle), "walk": (0.72, True, self.walk),
                "attack": (0.60, False, self.stab), "hit": (0.36, False, self.hit),
                "die": (0.90, False, self.die)}

    def idle(self, t):
        a = math.sin(t * math.tau)
        b = math.sin(t * math.tau + 0.9)
        return self.pose(hips=(0.004 * a, 0, -0.007 - 0.007 * b), chest=(1.5 * b, 0, 1.2 * a),
                         spine=(1.0 * b, 0, 0), head=(-1.5 * b, 0, 5 * a),
                         handR=(0, 0, 0.006 * b), handL=(0, 0, 0.008 * b), wpn=(0.8 * a, 0, 0))

    def _step(self, ph):
        """Fuss ueber einen Gangzyklus: 60 % am Boden nach hinten, dann vor."""
        ph %= 1.0
        s = 0.17
        if ph < 0.58:
            return -s + 2 * s * ph / 0.58, 0.0, 0.0
        k = (ph - 0.58) / 0.42
        return s - 2 * s * ease(k), 0.085 * math.sin(k * math.pi), 32 * math.sin(k * math.pi * 1.2)

    def walk(self, t):
        p, H = self.p, self.H
        yl, zl, tl = self._step(t)
        yr, zr, tr = self._step(t + 0.5)
        sw = math.sin(t * math.tau)
        bob = math.cos(2 * t * math.tau)
        # Fuesse laufen unter dem Becken, nicht in der Grundstellung.
        return self.pose(
            hips=(0.008 * sw, 0, -0.022 + 0.012 * -bob), turn=(4, 1.5 * sw, -6 * sw),
            spine=(3, 0, 4 * sw), chest=(1, 0, 6 * sw), head=(-5, 0, -4 * sw),
            handR=(0, 0.02 * sw, 0.01 * bob), handL=(0, -0.03 * sw, 0.01 * bob), wpn=(1.5 * bob, 0, 0),
            footL=(0, yl - p["footL"].y / H - 0.01, zl), footR=(0, yr - p["footR"].y / H - 0.01, zr),
            toeL=tl, toeR=tr)

    def stab(self, t):
        # Ausholen, Ausfallschritt mit Stoss genau in der Mitte, zurueck.
        def k(back, hit, hold=None):
            return keys(t, (0, 0), (0.30, back), (0.50, hit),
                        (0.62, hit if hold is None else hold), (1.0, 0))
        lift = 0.05 * math.sin(math.pi * min(1, max(0, (t - 0.28) / 0.22)))
        return self.pose(
            hips=(0, k(0.05, -0.13), k(-0.03, -0.075)), turn=(k(-4, 10), 0, k(-10, 12)),
            spine=(k(-4, 10), 0, k(-10, 10)), chest=(k(-3, 6), 0, k(-14, 16)),
            head=(k(4, -16), 0, k(24, -26)),
            handR=(0, k(0.13, -0.17), k(0.05, 0.10)), handL=(k(0, 0.05), k(-0.03, 0.10), k(0.03, -0.02)),
            wpn=(k(-3, 7), 0, 0), footL=(0, k(0, -0.15), lift), toeR=k(0, 26))

    def hit(self, t):
        k = keys(t, (0, 0), (0.28, 1), (1, 0))
        return self.pose(hips=(0, 0.05 * k, -0.02 * k), turn=(-6 * k, 0, 0), spine=(-10 * k, 0, 6 * k),
                         chest=(-9 * k, 0, 8 * k), head=(14 * k, 0, -10 * k),
                         handR=(-0.04 * k, 0.05 * k, 0.05 * k), handL=(0.05 * k, 0.02 * k, 0.07 * k),
                         wpn=(-12 * k, 0, 0))

    def die(self, t):
        # Knie geben nach, dann faellt er auf den Ruecken.
        a = keys(t, (0, 0), (0.30, 1))
        f = keys(t, (0.18, 0), (0.80, 1))
        f = f * f
        z = -0.16 * a * (1 - f) - (self.p["pelvis"].z / self.H - 0.075) * f
        return self.pose(hips=(0, 0.10 * a + 0.10 * f, z), turn=(-88 * f, 0, 8 * f),
                         spine=(8 * a * (1 - f), 0, 0), chest=(10 * a * (1 - f) + 2 * f, 0, 0),
                         head=(18 * a * (1 - f) - 6 * f, 0, 25 * f),
                         handR=(-0.16 * f, 0.02 * a, 0.0), handL=(0.18 * f, 0.10 * f, -0.02 * f),
                         wpn=(0, 0, 40 * f), limp=f, drop=f, footL=(0.05 * f, 0, 0), footR=(-0.05 * f, 0, 0))


# ------------------------------------------------ Vierbeiner mit Fluegeln

class Winged:
    LEG = ("FR", "BR", "FL", "BL")    # Reihenfolge aus figures.quadruped

    def __init__(self, calls):
        parts, args, (_p, pts) = calls["quadruped"][0]
        self.G = args[1].girth
        G = self.G
        self.p = p = {k: V(v) for k, v in pts.items() if isinstance(v, tuple)}
        d = (p["neck"] - p["neck0"]).normalized()
        p["brow"] = p["neck"] + V((0, -0.35, 1.0)) * G
        p["tailtip"] = p["tail"] + V((0, 2.2 * G, -1.4 * G))
        p["neckdir"] = d
        for name, (_in, top, j1, _j2, foot) in zip(self.LEG, pts["limbs"]):
            p["top" + name], p["mid" + name], p["foot" + name] = V(top), V(j1), V(foot)
        self._weights(parts, calls)

    def _weights(self, parts, calls):
        p = self.p
        n0, n2 = p["neck0"], p["neck"]

        def body(q):
            k = smooth(0.15, 0.75, along(q, n0, n2)) if q.y < n0.y + 0.5 * self.G and q.z > n0.z else 0.0
            return {"body": 1 - k, "neck": k}
        weigh(parts[0], body)
        for ob, n in zip(parts[1:5], self.LEG):
            a, b, c = p["top" + n], p["mid" + n], p["foot" + n]

            def leg(q, a=a, b=b, c=c, n=n):
                r = 1.0 - smooth(-0.3, 0.25, along(q, a, b))
                k = smooth(-0.15, 0.25, along(q, b, c)) if along(q, a, b) > 0.6 else 0.0
                return {"body": r, "up" + n: (1 - r) * (1 - k), "low" + n: (1 - r) * k}
            weigh(ob, leg)
        for ob, n in zip(parts[5:9], self.LEG):
            rigid([ob], "low" + n)
        for ps, args, _o in calls.get("feather_wing", []):
            root, sx, span = V(args[0]), args[1], args[2]
            s = "L" if sx > 0 else "R"
            # Dieselben Punkte wie in figures.feather_wing.
            lift, spread = 0.6, 0.45
            wr = root + V((sx * spread * 0.75, 0.24, lift * 0.85)) * span
            p["wing" + s], p["wrist" + s] = root, wr
            p["wtip" + s] = root + V((sx * spread, 0.50, lift)) * span
            for i, ob in enumerate(ps):
                if i == 0:
                    weigh(ob, lambda q: {"wing" + s: 1 - smooth(0.85, 1.1, along(q, root, wr)),
                                         "wtip" + s: smooth(0.85, 1.1, along(q, root, wr))})
                    continue
                # Jede Feder haengt starr an ihrem Kiel: Punkt 0 der Flaeche.
                base = ob.data.vertices[0].co
                k = 1.0 if i <= 7 else smooth(0.75, 1.15, along(base, root, wr))
                weigh(ob, lambda q: {"wing" + s: 1 - k, "wtip" + s: k})

    def bones(self):
        p = self.p
        out = [("body", None, p["rump"], p["chest"]), ("neck", "body", p["neck0"], p["neck"]),
               ("head", "neck", p["neck"], p["brow"]), ("tail", "body", p["tail"], p["tailtip"])]
        for n in self.LEG:
            out += [("up" + n, "body", p["top" + n], p["mid" + n]),
                    ("low" + n, "up" + n, p["mid" + n], p["foot" + n])]
        for s in "LR":
            out += [("wing" + s, "body", p["wing" + s], p["wrist" + s]),
                    ("wtip" + s, "wing" + s, p["wrist" + s], p["wtip" + s])]
        return out

    def pose(self, move=(0, 0, 0), turn=(0, 0, 0), pivot="mid", neck=(0, 0, 0), head=(0, 0, 0),
             tail=(0, 0, 0), flap=0.0, tip=0.0, sweep=0.0, feet=None, limp=0.0):
        """flap/tip: Fluegel in Grad, > 0 nach unten. sweep: nach hinten.
        feet: {Bein: Versatz in G}."""
        p, G = self.p, self.G
        D = {}
        B = Matrix.Translation(V(move) * G) @ about(p[pivot], rot(*turn))
        D["body"] = B
        D["neck"] = B @ about(p["neck0"], rot(*neck))
        D["head"] = D["neck"] @ about(p["neck"], rot(*head))
        D["tail"] = B @ about(p["tail"], rot(*tail))
        for s, sg in (("L", 1), ("R", -1)):
            D["wing" + s] = B @ about(p["wing" + s], rot(0, sg * flap, sg * sweep))
            D["wtip" + s] = D["wing" + s] @ about(p["wrist" + s], rot(0, sg * tip, 0))
        for n in self.LEG:
            off = V((feet or {}).get(n, (0, 0, 0))) * G
            goal = (p["foot" + n] + off).lerp(B @ p["foot" + n] + B.to_3x3() @ off, limp)
            D["up" + n], D["low" + n], _tip = ik(
                p["top" + n], p["mid" + n], p["foot" + n], B @ p["top" + n], goal, B.to_3x3())
        return D

    def clips(self):
        return {"idle": (2.8, True, self.idle), "walk": (0.48, True, self.fly),
                "attack": (0.68, False, self.pounce), "hit": (0.38, False, self.hit),
                "die": (0.95, False, self.die)}

    def idle(self, t):
        a, b = math.sin(t * math.tau), math.sin(t * math.tau + 1.1)
        return self.pose(move=(0, 0, -0.05 - 0.05 * b), neck=(2 * b, 0, 5 * a), head=(-2 * b, 0, 10 * a),
                         tail=(4 * b, 0, 14 * a), flap=3 + 4 * b, tip=3 + 3 * a, sweep=2 * b)

    TUCK = {"FL": (0, 1.3, 1.5), "FR": (0, 1.0, 1.3), "BL": (0, 1.9, 1.0), "BR": (0, 2.2, 0.8)}

    def fly(self, t):
        # Abschlag schneller als Aufschlag, die Spitze kommt spaeter.
        ph = t * math.tau
        beat = math.cos(ph) - 0.25 * math.sin(2 * ph)
        lag = math.cos(ph - 0.9)
        return self.pose(move=(0, 0, 0.35 * -beat), turn=(3, 0, 0), neck=(6 + 3 * beat, 0, 0),
                         head=(-6 - 3 * beat, 0, 0), tail=(-14 + 8 * lag, 0, 0),
                         flap=34 - 40 * beat, tip=6 - 26 * lag, sweep=-8 + 8 * lag,
                         feet=self.TUCK, limp=1.0)

    def pounce(self, t):
        # Aufbaeumen mit Fluegeln hoch, dann Pranken und Schnabel nach vorn.
        def k(up, hit, hold=None):
            return keys(t, (0, 0), (0.32, up), (0.50, hit), (0.60, hit if hold is None else hold), (1, 0))
        claw = {"FL": (0, k(-1.6, -2.6), k(2.9, 0.9)), "FR": (0, k(-1.2, -2.2), k(2.4, 0.5)),
                "BL": (0, k(0, 0.2), 0), "BR": (0, k(0, 0.2), 0)}
        return self.pose(move=(0, k(0.5, -1.3), k(0.35, -0.1)), turn=(k(-30, 8), 0, 0), pivot="rump",
                         neck=(k(14, 16), 0, 0), head=(k(10, 14), 0, 0), tail=(k(-18, 14), 0, 0),
                         flap=k(-12, 52, 40), tip=k(-14, 24), sweep=k(0, -12), feet=claw)

    def hit(self, t):
        k = keys(t, (0, 0), (0.28, 1), (1, 0))
        return self.pose(move=(0, 0.5 * k, 0.05 * k), turn=(-9 * k, 0, 5 * k), neck=(-16 * k, 0, 10 * k),
                         head=(-8 * k, 0, 8 * k), tail=(20 * k, 0, 0), flap=-14 * k, tip=18 * k)

    def die(self, t):
        # Vorderbeine knicken ein, der Koerper kippt auf die Seite.
        a = keys(t, (0, 0), (0.35, 1))
        f = keys(t, (0.25, 0), (0.85, 1)) ** 2
        low = self.p["zb"] if "zb" in self.p else self.p["mid"].z
        z = -1.0 * a * (1 - f) - (low / self.G - 1.05) * f
        return self.pose(move=(0, -0.3 * a, z), turn=(10 * a * (1 - f), 82 * f, 0),
                         neck=(18 * a, 0, 20 * f), head=(16 * a, 0, 0), tail=(10 * f, 0, 20 * f),
                         flap=-20 * a * (1 - f) + 38 * f, tip=24 * f, sweep=24 * f, limp=f,
                         feet={n: (0, (0.5 if n[0] == "F" else -0.4) * f, 0.5 * f) for n in self.LEG})


# -------------------------------------------------------------- Zusammenbau

def one_material_per_colour(ob):
    """Jedes Material ist im Spiel ein Zeichenaufruf je Figur. Die Bausteine
    legen gleiche Farben mehrfach an - zusammenfassen."""
    me = ob.data
    first, to, keep = {}, {}, []
    for i, m in enumerate(me.materials):
        b = m.node_tree.nodes.get("Principled BSDF")
        key = tuple(round(c, 3) for c in b.inputs["Base Color"].default_value)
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


def nearest(bones, q):
    def dist(a, b):
        t = min(1.0, max(0.0, along(q, a, b)))
        return (q - a.lerp(b, t)).length
    return min(bones, key=lambda n: dist(n[2], n[3]))[0]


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
    bpy.context.scene.render.fps = FPS
    uid = unit["id"]
    tap = Tap()
    parts = fu.BUILD[uid](unit)
    calls = tap.done()
    rig = Winged(calls) if "quadruped" in calls else Biped(calls)
    bones = rig.bones()
    for ob in parts:
        # Was kein Baustein war (Schnabel, Augen, Koecher): naechster Knochen.
        if not ob.vertex_groups:
            mid = sum((v.co for v in ob.data.vertices), V()) / len(ob.data.vertices)
            rigid([ob], nearest(bones, mid))
    mesh = bk.merge(uid, parts)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    one_material_per_colour(mesh)
    k, base = fit_factor(mesh, unit)
    S = Matrix.Scale(k, 4) @ Matrix.Translation((0, 0, -base))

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
                loc, q, _s = (frame.inverted() @ world[pb.name]).decompose()
                if pb.name in last and last[pb.name].dot(q) < 0:
                    q.negate()
                last[pb.name] = q.copy()
                pb.rotation_mode = "QUATERNION"
                pb.location, pb.rotation_quaternion = loc, q
                pb.keyframe_insert("location", frame=f)
                pb.keyframe_insert("rotation_quaternion", frame=f)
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
                              export_def_bones=False)
    print("ANIM %s: %d Knochen, %d Flaechen, %d KB" % (
        uid, len(bones), len(mesh.data.polygons), os.path.getsize(out) // 1024))


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    units = {u["id"]: u for u in json.load(open(gc.UNITS, encoding="utf-8"))["units"]}
    for uid in args[1:]:
        build(units[uid], args[0])


if __name__ == "__main__":
    main()
