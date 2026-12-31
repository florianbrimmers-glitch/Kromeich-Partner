#!/usr/bin/env python3
"""Knoepfe, Fensterrahmen, Rohstoff-Symbole und App-Symbol (It. 102).

    python3 tools/gen_ui_art.py       # schreibt assets/ui/*.svg, assets/icon.svg
    godot --headless --path . --import
    godot --headless --path . --script tools/gen_ui_theme.gd

Leder und Bronze. Die Rahmen sind 9-Felder-Bilder: die Raender (MARGIN in
gen_ui_theme.gd) bleiben in Pixeln stehen, nur die Mitte wird gezogen - deshalb
liegen Nieten und Eckzier vollstaendig IM Rand.
"""
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui")


def save(name, w, h, body, defs="", path=None):
    p = path or os.path.join(OUT, name + ".svg")
    with open(p, "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
                f'viewBox="0 0 {w} {h}"><defs>{defs}</defs>{body}</svg>\n')


def grad(i, *stops, x2=0, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="{i}" x1="0" y1="0" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def button(name, top, bot, rim_hi, rim_lo, shine, stud):
    d = grad("f", (0, top), (1, bot)) + grad("r", (0, rim_hi), (1, rim_lo))
    b = ('<rect x="1" y="1" width="94" height="94" rx="13" fill="#0d0805"/>'
         '<rect x="4" y="4" width="88" height="88" rx="10" fill="url(#r)"/>'
         '<rect x="8" y="8" width="80" height="80" rx="7" fill="#0d0805"/>'
         '<rect x="10" y="10" width="76" height="76" rx="6" fill="url(#f)"/>'
         f'<rect x="14" y="11" width="68" height="2" rx="1" fill="{shine}" opacity="0.55"/>')
    for x, y in ((17, 17), (79, 17), (17, 79), (79, 79)):
        b += (f'<circle cx="{x}" cy="{y}" r="3.4" fill="#0d0805" opacity="0.7"/>'
              f'<circle cx="{x}" cy="{y - 0.6}" r="2.4" fill="{stud}"/>')
    save(name, 96, 96, b, d)


def panel():
    d = grad("f", (0, "#2b1d13"), (1, "#1a110b")) + \
        grad("r", (0, "#e3bd6c"), (0.5, "#a97836"), (1, "#7a5121"))
    b = ('<rect x="1" y="1" width="158" height="158" rx="16" fill="#0a0603"/>'
         '<rect x="4" y="4" width="152" height="152" rx="13" fill="url(#r)"/>'
         '<rect x="10" y="10" width="140" height="140" rx="9" fill="#0a0603"/>'
         '<rect x="12" y="12" width="136" height="136" rx="8" fill="url(#f)"/>'
         '<rect x="18" y="18" width="124" height="124" rx="5" fill="none" '
         'stroke="#8a6230" stroke-width="1.5" opacity="0.7"/>')
    for x, y in ((18, 18), (142, 18), (18, 142), (142, 142)):
        b += (f'<rect x="{x - 9}" y="{y - 9}" width="18" height="18" rx="2" fill="#0a0603" '
              f'transform="rotate(45 {x} {y})"/>'
              f'<rect x="{x - 7}" y="{y - 7}" width="14" height="14" rx="1.5" fill="url(#r)" '
              f'transform="rotate(45 {x} {y})"/>'
              f'<rect x="{x - 3}" y="{y - 3}" width="6" height="6" fill="#7c1f1c" '
              f'transform="rotate(45 {x} {y})"/>')
    save("panel", 160, 160, b, d)


O = 'stroke="#120a05" stroke-width="3" stroke-linejoin="round"'
ICONS = {
    "gold": ('<ellipse cx="32" cy="47" rx="21" ry="9" fill="#9a6a18" %s/>'
             '<ellipse cx="32" cy="38" rx="21" ry="9" fill="#c99428" %s/>'
             '<ellipse cx="32" cy="28" rx="21" ry="10" fill="#f6cf55" %s/>'
             '<ellipse cx="32" cy="27" rx="12" ry="5" fill="none" stroke="#b07a1c" stroke-width="3"/>') % (O, O, O),
    "wood": ('<g transform="rotate(-14 32 32)"><rect x="12" y="34" width="42" height="15" rx="7" fill="#7b4a24" %s/>'
             '<circle cx="15" cy="41.500" r="7.500" fill="#d9a868" %s/>'
             '<rect x="14" y="17" width="42" height="15" rx="7" fill="#94602f" %s/>'
             '<circle cx="17" cy="24.500" r="7.500" fill="#e7bd80" %s/>'
             '<circle cx="17" cy="24.500" r="3" fill="none" stroke="#a87440" stroke-width="2"/></g>') % (O, O, O, O),
    "ore": ('<path d="M8 48 L16 26 L30 16 L46 22 L57 46 L44 54 L18 54 Z" fill="#7d8088" %s/>'
            '<path d="M16 26 L30 16 L34 32 L22 38 Z" fill="#b4b8c0"/>'
            '<path d="M34 32 L46 22 L57 46 L42 42 Z" fill="#5c5f68"/>'
            '<circle cx="28" cy="45" r="3" fill="#e08a4a"/><circle cx="42" cy="34" r="2.500" fill="#e08a4a"/>') % O,
    "mercury": ('<path d="M26 8 H38 V24 L52 46 Q56 56 45 56 H19 Q8 56 12 46 L26 24 Z" fill="#33424f" %s/>'
                '<path d="M20 38 H44 L50 48 Q52 53 45 53 H19 Q12 53 14 48 Z" fill="#cfd8de"/>'
                '<circle cx="28" cy="46" r="3" fill="#ffffff"/><rect x="23" y="6" width="18" height="6" rx="2" fill="#a87a3a" %s/>') % (O, O),
    "sulfur": ('<path d="M8 52 Q14 30 24 32 Q28 14 38 24 Q50 24 56 52 Z" fill="#d9c22e" %s/>'
               '<path d="M18 46 Q22 36 28 38 Q32 24 38 32 Q32 40 34 46 Z" fill="#fbee80"/>') % O,
    "crystal": ('<path d="M32 5 L42 20 L38 56 H26 L22 20 Z" fill="#e2483c" %s/>'
                '<path d="M14 26 L21 34 L24 56 H12 L8 36 Z" fill="#b92f2c" %s/>'
                '<path d="M50 24 L57 36 L52 56 H41 L44 34 Z" fill="#c93a33" %s/>'
                '<path d="M32 9 L30 52 L27 52 L25 21 Z" fill="#ffb0a4"/>') % (O, O, O),
    "gems": ('<path d="M18 14 H46 L58 28 L32 57 L6 28 Z" fill="#2f9fd0" %s/>'
             '<path d="M18 14 L24 28 H6 Z" fill="#8fdcf5"/><path d="M24 28 H40 L32 54 Z" fill="#62c4ea"/>'
             '<path d="M18 14 H46 L40 28 H24 Z" fill="#c4f0fd"/>') % O,
}


def app_icon():
    d = grad("s", (0, "#2a3c78"), (0.62, "#e79a5a"), (1, "#f4c98c")) + \
        grad("r", (0, "#f3d48a"), (1, "#8a5a22")) + grad("w", (0, "#f2ead9"), (1, "#a89880"), x2=1, y2=0)
    back = ('<rect width="512" height="512" fill="url(#s)"/>'
         '<circle cx="256" cy="286" r="150" fill="#ffe2ae" opacity="0.35"/>'
         '<path d="M0 372 L90 270 L170 350 L256 292 L350 356 L430 262 L512 360 V512 H0 Z" fill="#4c4258"/>'
         '<path d="M0 420 Q256 330 512 420 V512 H0 Z" fill="#3f5c33"/>')
    o = 'stroke="#22150c" stroke-width="9" stroke-linejoin="round"'
    b = (f'<rect x="196" y="164" width="120" height="240" fill="url(#w)" {o}/>'
          f'<path d="M180 172 L256 62 L332 172 Z" fill="#3b5aa6" {o}/>'
          f'<rect x="124" y="236" width="76" height="172" fill="url(#w)" {o}/>'
          f'<path d="M110 242 L162 156 L214 242 Z" fill="#33509a" {o}/>'
          f'<rect x="312" y="236" width="76" height="172" fill="url(#w)" {o}/>'
          f'<path d="M298 242 L350 156 L402 242 Z" fill="#33509a" {o}/>'
          f'<path d="M222 408 V348 Q256 300 290 348 V408 Z" fill="#5a3518" {o}/>'
          '<rect x="244" y="212" width="24" height="44" rx="12" fill="#ffcf5a" stroke="#22150c" stroke-width="6"/>'
          '<rect x="152" y="280" width="18" height="36" rx="9" fill="#ffcf5a" stroke="#22150c" stroke-width="5"/>'
          '<rect x="342" y="280" width="18" height="36" rx="9" fill="#ffcf5a" stroke="#22150c" stroke-width="5"/>'
          f'<path d="M256 64 V22 L306 38 L256 54" fill="#c9372c" stroke="#22150c" stroke-width="7" stroke-linejoin="round"/>')
    save("", 512, 512, back + b, d, path=os.path.join(OUT, "..", "icon.svg"))
    # Android schneidet rund aus: das Schloss muss in die mittleren zwei Drittel.
    save("icon_bg", 512, 512, back, d)
    save("icon_fg", 512, 512, f'<g transform="translate(92 118) scale(0.64)">{b}</g>', d)


def main():
    os.makedirs(OUT, exist_ok=True)
    button("btn", "#6b472b", "#3c2516", "#d9ae5e", "#80551f", "#d8a877", "#e8c578")
    button("btn_down", "#2f1c10", "#4b3019", "#f0cb7c", "#a5732f", "#1a0f07", "#ffe0a0")
    button("btn_off", "#2e2722", "#231d19", "#6a5c49", "#463a2c", "#5a4f45", "#6a5c49")
    button("btn_gold", "#f0c863", "#a8701f", "#ffe9a8", "#7a4c14", "#fff3cc", "#fff0bd")
    button("btn_gold_down", "#a8701f", "#cf9a3c", "#ffe9a8", "#7a4c14", "#7a4c14", "#fff0bd")
    panel()
    for k, body in ICONS.items():
        save("res_" + k, 64, 64, body)
    app_icon()


if __name__ == "__main__":
    main()
