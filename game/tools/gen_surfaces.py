#!/usr/bin/env python3
"""Oberflaechen fuer alle 3D-Modelle (It. 110): Farbe und Relief.

    python3 tools/gen_surfaces.py        # schreibt assets/textures/skin/*.png
    godot --headless --path . --import

Je Material zwei kachelbare Bilder: <name>_a (Helligkeit, wird auf die Farbe
des Modells multipliziert) und <name>_n (Normalen). Deshalb reicht EIN
Kettenhemd fuer jede Farbe. Welche Flaeche welches Material traegt, steht in
figures.SURFACE_OF; wie gross es aufliegt, in Scene3D.SURFACES.

Alles selbst gerechnet (numpy), nichts geladen.
"""
import os

import numpy as np
from PIL import Image

N = 256
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "textures", "skin")
Y, X = np.mgrid[0:N, 0:N] / N


def noise(seed, lo, hi, ax=1.0, ay=1.0, slope=1.0):
    """Kachelbares Rauschen: Zufallsphasen in einem Frequenzband.
    ax/ay > 1 streckt entlang x bzw. y."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(N) * N
    fy, fx = np.meshgrid(f, f, indexing="ij")
    r = np.hypot(fx * ax, fy * ay)
    amp = np.where((r >= lo) & (r <= hi), 1.0 / np.maximum(r, 1) ** slope, 0)
    z = np.fft.ifft2(amp * np.exp(2j * np.pi * rng.random((N, N)))).real
    return norm(z)


def norm(z):
    return (z - z.min()) / max(1e-9, z.max() - z.min())


def cells(seed, n, jitter=0.9):
    """Kachelbares Worley: (Abstand zum naechsten, zum zweiten, Kennung)."""
    rng = np.random.default_rng(seed)
    pts = (np.stack(np.meshgrid(np.arange(n), np.arange(n)), -1).reshape(-1, 2)
           + 0.5 + (rng.random((n * n, 2)) - 0.5) * jitter) / n
    d = np.full((len(pts), N, N), 9.0)
    for i, (px, py) in enumerate(pts):
        dx = np.abs(X - px)
        dy = np.abs(Y - py)
        d[i] = np.hypot(np.minimum(dx, 1 - dx), np.minimum(dy, 1 - dy))
    o = np.argsort(d, axis=0)
    a = np.take_along_axis(d, o[:2], 0) * n
    return a[0], a[1], o[0]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def save(name, height, shade, depth):
    """height 0..1 -> Normalen, shade 0..1 -> Helligkeit."""
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * depth
    # Bildzeilen laufen nach unten, V nach oben.
    gy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * depth
    n = np.stack([-gx, -gy, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255).round().astype(np.uint8)).save(
        os.path.join(OUT, name + "_n.png"), optimize=True)
    s = (np.clip(shade, 0, 1) * 255).round().astype(np.uint8)
    Image.fromarray(np.stack([s] * 3, -1)).save(os.path.join(OUT, name + "_a.png"), optimize=True)


# ------------------------------------------------------------- Ruestung

def chain():
    """Kettenhemd: versetzte Ringreihen, jeder Ring greift in den naechsten."""
    n = 14
    h = np.zeros((N, N))
    for row in range(-1, n * 2 + 1):
        cy = (row + 0.5) / (n * 2)
        off = 0.5 if row % 2 else 0.0
        u = ((X * n + off) % 1.0 - 0.5)
        v = (Y - cy) * n
        r = np.hypot(u, v * 1.15)
        ring = np.exp(-((r - 0.36) / 0.10) ** 2)
        # Vorn liegt der untere Bogen obenauf.
        ring *= 0.75 + 0.25 * np.clip(v * 2.5, -1, 1)
        h = np.maximum(h, ring)
    save("chain", h, 0.30 + 0.70 * h ** 0.8, 3.0)


def plate():
    """Geschiebe: uebereinandergreifende Schienen mit Nieten und Kratzern."""
    n = 4
    t = (Y * n) % 1.0
    lame = smooth(0.0, 0.10, t) * (1 - 0.25 * smooth(0.55, 1.0, t))
    u = (X * 8) % 1.0 - 0.5
    rivet = np.exp(-((u * u + ((t - 0.20) * 2.0) ** 2) / 0.012))
    scratch = noise(3, 20, 100, ax=0.15, ay=1.0) ** 3
    dirt = noise(4, 2, 9)
    h = 0.7 * lame + 0.35 * rivet + 0.10 * scratch
    save("plate", h, 0.48 + 0.40 * lame + 0.25 * rivet - 0.22 * scratch + 0.14 * (dirt - 0.5), 5.0)


def steel():
    """Klinge: laengs geschliffen, mit Scharten."""
    brush = noise(6, 10, 110, ax=1.0, ay=16.0, slope=0.5)
    dirt = noise(7, 2, 8)
    save("steel", 0.5 * brush, 0.66 + 0.22 * brush + 0.14 * dirt, 1.2)


def gold():
    """Zierrat: gehaemmert, mit getriebenem Rand."""
    a, b, _ = cells(8, 9)
    dimple = smooth(0.0, 0.8, a)
    save("gold", dimple, 0.62 + 0.38 * dimple, 2.5)


# ------------------------------------------------------------- Stoff, Leder

def cloth():
    """Gewebe mit weichen Falten, die nach unten laufen."""
    k = 64
    warp = 0.5 + 0.5 * np.sin(2 * np.pi * k * X)
    weft = 0.5 + 0.5 * np.sin(2 * np.pi * k * Y)
    over = ((np.floor(X * k) + np.floor(Y * k)) % 2)
    thread = np.where(over > 0, warp, weft)
    fold = noise(11, 2, 9, ax=1.0, ay=4.0)
    save("cloth", 0.90 * fold + 0.035 * thread, 0.46 + 0.50 * fold + 0.05 * thread, 5.5)


def leather():
    """Narben, Knicke und eine Naht."""
    a, b, _ = cells(21, 34)
    grain = smooth(0.0, 0.35, b - a)
    crease = np.abs(noise(22, 2, 10) - 0.5) * 2
    crease = smooth(0.0, 0.16, crease)
    seam = np.exp(-(((Y - 0.5) * N) / 2.5) ** 2)
    stitch = np.exp(-(((Y - 0.5) * N) / 1.8) ** 2) * (np.sin(2 * np.pi * 14 * X) > 0)
    h = 0.35 * grain + 0.45 * crease - 0.35 * seam + 0.5 * stitch
    save("leather", norm(h), 0.60 + 0.06 * grain + 0.24 * crease - 0.20 * seam + 0.36 * stitch, 2.4)


# ------------------------------------------------------------- Koerper

def skin_():
    """Haut: nur ein Hauch - Menschen sind keine Echsen."""
    blotch = noise(31, 2, 8)
    pore = noise(32, 30, 90)
    save("skin", 0.6 * blotch + 0.2 * pore, 0.82 + 0.16 * blotch + 0.04 * pore, 1.4)


def hide():
    """Dicke Haut (Oger, Ork, Zyklop): Falten, Warzen, Flecken."""
    a, b, _ = cells(41, 15)
    # Falten statt geschlossener Zellen: geschlossene Linien lasen sich als
    # Pflastersteine.
    fold = smooth(0.0, 0.22, np.abs(noise(44, 3, 14, ax=0.6) - 0.5) * 2)
    wrinkle = 0.75 * fold + 0.25 * smooth(0.0, 0.5, b - a)
    c, _d, _e = cells(42, 6, 1.0)
    wart = np.exp(-(c / 0.10) ** 2)
    blotch = noise(43, 2, 7)
    save("hide", 0.55 * wrinkle + 0.55 * wart + 0.3 * blotch,
         0.58 + 0.16 * wrinkle + 0.24 * blotch + 0.08 * wart, 2.6)


def fur():
    """Straehnen, in Bueschen uebereinander."""
    strand = noise(51, 18, 110, ax=1.0, ay=9.0, slope=0.6)
    bend = noise(52, 2, 6)
    idx = (np.arange(N)[None, :] + (bend * 22).astype(int)) % N
    strand = np.take_along_axis(strand, idx, 1)
    tuft = 0.0
    for k, s in ((9, 0.0), (9, 0.5)):
        u = (X * k + s + 0.35 * bend) % 1.0 - 0.5
        t = (Y * 5 + s + 0.6 * np.floor(X * k + s) * 0.37) % 1.0
        tuft = np.maximum(tuft, smooth(0.5, 0.0, np.abs(u) + 0.25 * t) * t)
    save("fur", norm(0.9 * strand + 0.6 * tuft), 0.36 + 0.44 * strand + 0.26 * tuft, 4.5)


def scales():
    """Schuppen: Reihen mit rundem Saum, jede deckt die naechste."""
    n = 8
    h = np.zeros((N, N))
    s = np.zeros((N, N))
    tone = np.random.default_rng(61).random((n * 2, n))
    for row in range(2 * n + 1, -3, -1):
        u = ((X * n + (0.5 if row % 2 else 0.0)) % 1.0 - 0.5) * 2
        c = np.floor(X * n + (0.5 if row % 2 else 0.0)).astype(int) % n
        v = Y * 2 * n - row
        low = 2.05 * np.sqrt(np.clip(1 - (0.94 * u) ** 2, 0, 1))
        inside = (v >= 0) & (v < low)
        t = np.clip(v / np.maximum(low, 1e-3), 0, 1)
        keel = np.exp(-(u / 0.16) ** 2)
        h = np.where(inside, 0.25 + 0.55 * t + 0.20 * keel, h)
        s = np.where(inside, 0.34 + 0.34 * smooth(0.25, 0.95, t) + 0.14 * keel
                     + 0.22 * tone[row % (2 * n)][c] - 0.30 * smooth(0.93, 1.0, t), s)
    save("scales", h, s, 5.0)


def bone():
    """Alter Knochen: Risse, Poren, Flecken."""
    a, b, _ = cells(71, 5, 1.0)
    crack = smooth(0.0, 0.05, b - a + 0.10 * noise(72, 8, 40))
    pit = smooth(0.25, 0.45, noise(73, 14, 60))
    stain = noise(74, 2, 8)
    save("bone", 0.5 * crack + 0.4 * pit, 0.48 + 0.20 * crack + 0.16 * pit + 0.20 * stain, 3.0)


def feather():
    """EINE Feder je Kachel: Kiel in der Mitte, Fahnen schraeg, Spitzen dunkel."""
    u = X - 0.5
    shaft = np.exp(-(u / 0.035) ** 2)
    barb = 0.5 + 0.5 * np.sin(2 * np.pi * (26 * (Y + 0.9 * np.abs(u))))
    split = smooth(0.90, 0.97, np.sin(2 * np.pi * (2.5 * (Y + 0.9 * np.abs(u)) + 0.2 * np.sign(u))))
    band = 0.5 + 0.5 * np.cos(2 * np.pi * 3 * Y)
    save("feather", 0.5 * shaft + 0.30 * barb - 0.5 * split,
         0.56 + 0.20 * barb * (1 - shaft) + 0.20 * shaft + 0.14 * band - 0.32 * split, 3.5)


# ------------------------------------------------------------- Natur

def wood():
    grain = noise(81, 12, 100, ax=1.0, ay=14.0, slope=0.7)
    ring = 0.5 + 0.5 * np.sin(2 * np.pi * (7 * X + 1.6 * noise(82, 1, 4, ay=3.0)))
    save("wood", 0.6 * grain + 0.4 * ring, 0.44 + 0.34 * grain + 0.24 * ring, 3.5)


def bark():
    """Borke: lange Furchen, quer gerissen."""
    ridge = np.abs(noise(91, 3, 16, ax=1.0, ay=4.5) - 0.5) * 2
    ridge = smooth(0.0, 0.34, ridge)
    cross = smooth(0.0, 0.10, np.abs(noise(92, 5, 20, ax=3.0) - 0.5) * 2)
    fine = noise(93, 25, 100, ay=3.0)
    h = 0.75 * ridge + 0.15 * cross + 0.15 * fine
    save("bark", h, 0.40 + 0.30 * ridge + 0.10 * cross + 0.22 * fine, 5.5)


def leaf():
    """Laub: viele kleine Blaetter kreuz und quer."""
    rng = np.random.default_rng(101)
    h = np.zeros((N, N))
    s = np.full((N, N), 0.25)
    for k in range(420):
        cx, cy, a = rng.random(), rng.random(), rng.random() * np.pi * 2
        dx = (X - cx + 0.5) % 1.0 - 0.5
        dy = (Y - cy + 0.5) % 1.0 - 0.5
        u = (dx * np.cos(a) + dy * np.sin(a)) / 0.050
        v = (-dx * np.sin(a) + dy * np.cos(a)) / 0.024
        inside = (np.abs(u) < 1) & (np.abs(v) < (1 - u * u))
        lvl = k / 420.0
        vein = np.exp(-(v / 0.16) ** 2)
        h = np.where(inside, 0.25 + 0.6 * lvl + 0.15 * (1 - np.abs(v)), h)
        s = np.where(inside, 0.36 + 0.44 * lvl + 0.16 * (1 - np.abs(v)) + 0.10 * vein, s)
    save("leaf", h, s, 4.0)


def rock():
    """Fels: Schichten, Klueftung, Flechten."""
    a, b, _ = cells(111, 4, 1.0)
    crack = smooth(0.0, 0.10, b - a + 0.25 * noise(112, 6, 30) - 0.06)
    rough = noise(113, 3, 60, slope=1.1)
    strata = noise(114, 3, 24, ax=5.0, ay=1.0)
    save("rock", 0.45 * crack + 0.5 * rough + 0.3 * strata,
         0.30 + 0.18 * crack + 0.38 * rough + 0.22 * strata, 7.0)


# ------------------------------------------------------------- Bauten

def masonry():
    """Quadermauer: versetzte Lagen, jeder Stein mit eigener Faerbung."""
    rows, cols = 8, 4
    wob = (noise(121, 4, 20) - 0.5) * 0.10
    fy = (Y + wob * 0.15) * rows
    row = np.floor(fy).astype(int) % rows
    fx = X * cols + np.where(row % 2, 0.5, 0.0) + wob
    col = np.floor(fx).astype(int) % cols
    dx = np.minimum(fx % 1.0, 1 - fx % 1.0) / cols
    dy = np.minimum(fy % 1.0, 1 - fy % 1.0) / rows
    joint = smooth(0.004, 0.018, np.minimum(dx, dy))
    tone = np.random.default_rng(122).random((rows, cols))[row, col]
    rough = noise(123, 6, 70)
    save("masonry", 0.75 * joint + 0.25 * rough, 0.34 * joint + 0.34 + 0.20 * tone * joint + 0.16 * (rough - 0.3), 5.5)


def shingle():
    """Dachziegel: Reihen mit rundem Saum, jede wirft Schatten auf die naechste."""
    rows, cols = 8, 8
    h = np.zeros((N, N))
    s = np.zeros((N, N))
    rng = np.random.default_rng(131)
    tone = rng.random((rows, cols))
    # Bildzeile 0 ist oben am Dach: von unten nach oben zeichnen.
    for row in range(rows, -2, -1):
        fx = X * cols + (0.5 if row % 2 else 0.0)
        u = (fx % 1.0 - 0.5) * 2
        c = np.floor(fx).astype(int) % cols
        v = Y * rows - row
        low = 1.25 - 0.32 * u * u
        inside = (v >= 0) & (v < low)
        t = np.clip(v / low, 0, 1)
        side = smooth(1.0, 0.86, np.abs(u))
        h = np.where(inside, 0.3 + 0.7 * t * side, h)
        s = np.where(inside, 0.30 + 0.34 * smooth(0.0, 0.45, v) + 0.20 * tone[row % rows][c]
                     + 0.14 * side - 0.18 * smooth(0.93, 1.0, t), s)
    save("shingle", h, s, 6.0)


def plaster():
    """Putz: Kellenstriche, feine Risse, Wasserflecken."""
    a, b, _ = cells(141, 4, 1.0)
    crack = smooth(0.0, 0.035, b - a + 0.16 * noise(142, 6, 30) - 0.03)
    trowel = noise(143, 3, 40, ax=1.0, ay=1.6)
    stain = noise(144, 1, 5, ay=2.5)
    save("plaster", 0.5 * trowel + 0.3 * crack, 0.66 + 0.10 * crack + 0.12 * trowel + 0.16 * (stain - 0.4), 2.5)


def planks():
    """Bretter mit Fugen, Maserung und Naegeln."""
    n = 5
    u = X * n
    c = np.floor(u).astype(int) % n
    f = u % 1.0
    joint = smooth(0.0, 0.07, np.minimum(f, 1 - f))
    grain = noise(151, 10, 100, ax=1.0, ay=12.0, slope=0.7)
    tone = np.array([0.1, 0.8, 0.4, 1.0, 0.55])[c]
    nail = 0.0
    for ny in (0.12, 0.62):
        nail = np.maximum(nail, np.exp(-((((f - 0.5) / n) ** 2 + (Y - ny) ** 2) / 0.00006)))
    save("planks", 0.7 * joint + 0.3 * grain, 0.26 + 0.26 * joint + 0.28 * grain + 0.18 * tone - 0.35 * nail, 5.0)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    made = [chain, plate, steel, gold, cloth, leather, skin_, hide, fur, scales, bone, feather,
            wood, bark, leaf, rock, masonry, shingle, plaster, planks]
    for f in made:
        f()
    sheet = Image.new("RGB", (len(made) // 2 * 200 + 200, 800))
    for i, f in enumerate(made):
        nm = f.__name__.strip("_")
        for j, s in enumerate("an"):
            im = Image.open(os.path.join(OUT, "%s_%s.png" % (nm, s))).resize((196, 196))
            sheet.paste(im, (i % 10 * 200, i // 10 * 400 + j * 200))
            if s == "a":
                # In LINEAREM Licht: so rechnet Godot das Bild auf die Farbe.
                print(nm, "%.3f" % ((np.asarray(im) / 255.0) ** 2.2).mean())
    if os.environ.get("BOGEN"):
        sheet.save(os.environ["BOGEN"])
