extends SceneTree

# Baut assets/ui/theme.tres (It. 102). Das Thema haengt in project.godot
# (gui/theme/custom) und gilt damit fuer JEDEN Knopf und jedes Fenster, auch
# fuer kuenftige. Nach tools/gen_ui_art.py und einem --import ausfuehren.

const MARGIN_BTN := 24
const MARGIN_PANEL := 32


func _box(name: String, margin: int, pad_x: float, pad_y: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/%s.svg" % name)
	sb.set_texture_margin_all(margin)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _buttons(t: Theme, type: String, up: String, down: String, col: Color) -> void:
	var n: StyleBoxTexture = _box(up, MARGIN_BTN, 9, 6)
	t.set_stylebox("normal", type, n)
	t.set_stylebox("hover", type, n)
	t.set_stylebox("pressed", type, _box(down, MARGIN_BTN, 9, 6))
	t.set_stylebox("disabled", type, _box("btn_off", MARGIN_BTN, 9, 6))
	# Kein Fokusrahmen: auf dem Handy gibt es keine Tastatur, und der letzte
	# angetippte Knopf behielt einen weissen Rand.
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_focus_color",
			"font_hover_pressed_color"]:
		t.set_color(c, type, col)
	t.set_color("font_pressed_color", type, col.lightened(0.25))
	t.set_color("font_disabled_color", type, Color("#978a78"))


func _init() -> void:
	var t := Theme.new()
	_buttons(t, "Button", "btn", "btn_down", Color("#f6e8c9"))
	t.set_type_variation("GoldButton", "Button")
	_buttons(t, "GoldButton", "btn_gold", "btn_gold_down", Color("#2a1604"))
	t.set_stylebox("panel", "Panel", _box("panel", MARGIN_PANEL, 30, 30))
	t.set_stylebox("panel", "PanelContainer", _box("panel", MARGIN_PANEL, 30, 30))
	var le := StyleBoxFlat.new()
	le.bg_color = Color("#120b07")
	le.border_color = Color("#8a6230")
	le.set_border_width_all(3)
	le.set_corner_radius_all(8)
	le.content_margin_left = 20
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le)
	# Titelschrift: Cinzel (OFL, assets/ui/Cinzel-LICENSE.txt).
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", load("res://assets/ui/Cinzel-Bold.woff2"))
	t.set_color("font_color", "TitleLabel", Color("#f4cf6e"))
	t.set_color("font_shadow_color", "TitleLabel", Color(0.05, 0.02, 0.0, 0.9))
	t.set_constant("shadow_offset_x", "TitleLabel", 2)
	t.set_constant("shadow_offset_y", "TitleLabel", 3)
	print("theme ", ResourceSaver.save(t, "res://assets/ui/theme.tres"))
	# App-Symbol: Android verlangt PNG, Vorder- und Hintergrund getrennt.
	for ic in [["icon_fg", 432], ["icon_bg", 432], ["../icon", 192]]:
		var svg: String = FileAccess.get_file_as_string("res://assets/ui/%s.svg" % ic[0])
		var img := Image.new()
		img.load_svg_from_string(svg, float(ic[1]) / 512.0)
		var out: String = "icon_192" if int(ic[1]) == 192 else String(ic[0])
		print(out, " ", img.save_png("res://assets/ui/%s.png" % out))
	quit()
