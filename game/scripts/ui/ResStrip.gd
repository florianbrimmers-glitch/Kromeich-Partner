extends Control

# Rohstoffleiste mit Symbolen (It. 102), fuer Karte und Stadt dieselbe.
# Gold, Holz und Erz stehen IMMER da, auch mit 0 (It. 93): die Null ist der
# Grund, warum man nicht bauen kann. Der NAME bleibt neben dem Symbol, solange
# er passt - ein Symbol allein muss man erst lernen.

const ALWAYS := ["gold", "wood", "ore"]
const ICON := "res://assets/ui/res_%s.svg"
const FONT_MAX := 30
const FONT_MIN := 18

var rows: int = 1
var centered: bool = true
var _items: Array = []
# Festhalten: draw_texture_rect merkt sich nur die Kennung. Ein in _draw
# geladenes Bild war danach schon wieder frei, und es blieben weisse Kaesten.
static var _icons: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


static func icon(rid: String) -> Texture2D:
	if not _icons.has(rid):
		_icons[rid] = load(ICON % rid)
	return _icons[rid]


func show_wallet(purse: Wallet) -> void:
	_items.clear()
	for rid in Wallet.RESOURCE_IDS:
		var amt: int = purse.get_amount(rid) if purse != null else 0
		if amt > 0 or rid in ALWAYS:
			_items.append({"id": rid, "n": amt})
	queue_redraw()


# Was da steht, als Text - fuer die Tests.
func text() -> String:
	var parts: Array = []
	for it in _items:
		parts.append(Wallet.amount_text(it["id"], it["n"]))
	return "   ".join(parts)


# {fs, named, lines: [[{id, label, w}]]}; zuerst mit Namen, dann ohne, erst
# danach kleiner.
func layout() -> Dictionary:
	var font: Font = get_theme_default_font()
	var out: Dictionary = {}
	for named in [true, false]:
		for fs in range(FONT_MAX, FONT_MIN - 1, -2):
			if named and fs < FONT_MAX - 6:
				break
			var gap: float = fs * 0.75
			var lines: Array = [[]]
			var used: float = 0.0
			for it in _items:
				var label: String = Wallet.amount_text(it["id"], it["n"]) if named \
					else str(it["n"])
				var w: float = fs * 1.45 + font.get_string_size(label,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if used > 0.0 and used + gap + w > size.x:
					lines.append([])
					used = 0.0
				used += w + (gap if used > 0.0 else 0.0)
				(lines[-1] as Array).append({"id": it["id"], "label": label, "w": w})
			out = {"fs": fs, "gap": gap, "named": named, "lines": lines}
			if lines.size() <= rows:
				return out
	return out


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var lay: Dictionary = layout()
	var fs: int = lay["fs"]
	var lh: float = fs * 1.45
	var y: float = (size.y - lh * (lay["lines"] as Array).size()) * 0.5
	for line in lay["lines"]:
		var total: float = -float(lay["gap"])
		for it in line:
			total += float(it["w"]) + float(lay["gap"])
		var x: float = (size.x - total) * 0.5 if centered else 0.0
		for it in line:
			var tex: Texture2D = icon(it["id"])
			if tex != null:
				draw_texture_rect(tex, Rect2(x, y + lh * 0.06, fs * 1.28, fs * 1.28), false)
			draw_string(font, Vector2(x + fs * 1.45, y + lh * 0.5 + fs * 0.36),
				it["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#fff1cf"))
			x += float(it["w"]) + float(lay["gap"])
		y += lh
