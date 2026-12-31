extends Control

# Zugleiste im Kampf (It. 105): wer zieht als Naechstes, von links nach
# rechts, ueber das Rundenende hinaus. Sie RECHNET nichts - die Reihenfolge
# kommt aus TacticalBattleScreen._upcoming(), also aus derselben Liste, nach
# der auch gezogen wird.

signal tapped(entry: Dictionary)

const UnitArt := preload("res://scripts/core/UnitArt.gd")
const GAP := 7.0
const RIMS := [Color(0.93, 0.76, 0.30), Color(0.88, 0.32, 0.28)]
const SLIDE_SEC := 0.22

# [{side, idx, type, count, round, blocked}] - der erste ist am Zug.
var entries: Array = []
var _boxes: Array = []
var _slide: float = 0.0
var _plate := StyleBoxFlat.new()
var _rim := StyleBoxFlat.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(queue_redraw)
	_plate.bg_color = Color(0.07, 0.05, 0.03, 0.94)
	_plate.set_corner_radius_all(6)
	_plate.set_border_width_all(2)
	_rim.draw_center = false
	_rim.set_corner_radius_all(6)
	set_process(false)


func show_order(list: Array, animate: bool) -> void:
	# Aufruecken, wenn der bisher Zweite jetzt vorn steht.
	if animate and entries.size() > 1 and not list.is_empty() \
			and _same(entries[1], list[0]) and not _same(entries[0], list[0]):
		_slide = 1.0
		set_process(true)
	entries = list
	queue_redraw()


static func _same(a: Dictionary, b: Dictionary) -> bool:
	return a["side"] == b["side"] and a["idx"] == b["idx"]


func _process(delta: float) -> void:
	_slide = maxf(0.0, _slide - delta / SLIDE_SEC)
	if _slide <= 0.0:
		set_process(false)
	queue_redraw()


# Der Erste gross, die anderen kleiner; vor jeder neuen Runde ein Strich.
# Was nicht mehr ganz hineinpasst, faellt weg.
func layout() -> Array:
	var out: Array = []
	var big: float = size.y
	var small: float = size.y * 0.80
	var x: float = 0.0
	for i in entries.size():
		var px: float = big if i == 0 else small
		var sep: float = 0.0
		if i > 0 and int(entries[i]["round"]) != int(entries[i - 1]["round"]):
			sep = 34.0
		if x + sep + px > size.x:
			break
		x += sep
		out.append({"rect": Rect2(x, size.y - px, px, px), "sep": sep, "entry": entries[i]})
		x += px + GAP
	return out


func _draw() -> void:
	var font: Font = get_theme_default_font()
	_boxes = layout()
	var shift: float = _slide * _slide * (size.y + GAP)
	for i in _boxes.size():
		var e: Dictionary = _boxes[i]["entry"]
		var r: Rect2 = _boxes[i]["rect"]
		r.position.x += shift
		if float(_boxes[i]["sep"]) > 0.0:
			var sx: float = r.position.x - 34.0
			draw_rect(Rect2(sx + 11.0, 14.0, 3.0, size.y - 38.0), Color(0.75, 0.58, 0.28, 0.9))
			draw_string(font, Vector2(sx - 4.0, size.y - 4.0), str(e["round"]),
				HORIZONTAL_ALIGNMENT_CENTER, 34.0, 20, Color(0.95, 0.80, 0.45))
		var dim: Color = Color(0.45, 0.45, 0.5) if bool(e["blocked"]) else Color.WHITE
		var tex: Texture2D = UnitArt.portrait_for(String(e["type"]))
		if tex != null:
			draw_texture_rect(tex, r, false, dim)
		# Der Rahmen sagt, wem der Trupp gehoert - dieselben Farben wie die
		# Zahlenschilder auf dem Feld.
		_rim.border_color = Color(1.0, 0.95, 0.70) if i == 0 and int(e["side"]) == 0 else RIMS[int(e["side"])]
		_rim.set_border_width_all(6 if i == 0 else 4)
		draw_style_box(_rim, r)
		var fs: int = 24 if i == 0 else 20
		var txt: String = str(e["count"])
		var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12.0
		var h: float = fs * 1.2
		var p := Rect2(r.end - Vector2(w, h), Vector2(w, h))
		_plate.border_color = RIMS[int(e["side"])]
		draw_style_box(_plate, p)
		draw_string(font, Vector2(p.position.x, p.position.y + h * 0.5 + fs * 0.36), txt,
			HORIZONTAL_ALIGNMENT_CENTER, w, fs, Color(1.0, 0.98, 0.92))


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	for b in layout():
		if (b["rect"] as Rect2).grow(GAP * 0.5).has_point(mb.position):
			tapped.emit(b["entry"])
			return
