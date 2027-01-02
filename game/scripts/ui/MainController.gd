extends Control

# Titel-Screen. Einstiegspunkte:
# - Fortsetzen: laedt den Autosave (nur sichtbar, wenn einer existiert)
# - Neues Spiel: Fraktionswahl + Seed
# - Anleitung: die Spielregeln (It. 46)
#
# Der dritte Knopf hiess bis It. 46 "Kampf-Test" und fuehrte in
# scenes/Battle.tscn - ein Auto-Battle-Replay aus der Zeit VOR dem
# Taktik-Kampf (M4), mit fest verdrahteter Demo-Armee. Ein
# Entwickler-Werkzeug im Spielermenue ist eine Sackgasse; Szene und
# Skript sind mit dem Knopf gegangen (gleiche Begruendung wie das
# Loeschen von preview_battle.gd in It. 36).

const SaveLib := preload("res://scripts/core/SaveManager.gd")
const GLog := preload("res://scripts/core/GameLog.gd")
const AiPlan := preload("res://scripts/core/AiPlan.gd")
const Manual := preload("res://scripts/core/Manual.gd")
const ManualPanel := preload("res://scripts/ui/ManualPanel.gd")
# NUR fuer die Zahlen der Anleitung: sie muessen aus den Konstanten
# kommen, die sie im Spiel bestimmen, sonst luegt die Anleitung nach der
# ersten Balance-Aenderung. Das Skript wird dabei nicht instanziiert.
const WMS := preload("res://scripts/ui/WorldMapScreen.gd")
const TBS := preload("res://scripts/ui/TacticalBattleScreen.gd")
const Spl := preload("res://scripts/core/HeroSpells.gd")

# Muss zur Reihenfolge in WorldMapScreen.FACTION_NAMES passen.
const FACTIONS := ["Waldvolk", "Menschen", "Totenreich", "Orks"]
const FACTION_COLORS := [
	Color(0.45, 0.85, 0.45),
	Color(0.95, 0.85, 0.35),
	Color(0.70, 0.45, 0.90),
	Color(0.95, 0.35, 0.30),
]

@export var worldmap_button_path: NodePath = ^"WorldMapBtn"
@export var help_button_path: NodePath     = ^"HelpBtn"

# Untertitel des Titelschirms. Bis It. 46 stand hier "MVP - Linux/..." -
# das Spiel hat sich selbst als Prototyp vorgestellt und die
# Geraetekennung des Entwicklers mitgeliefert.
const SUBTITLE := "Vier Fraktionen, eine Landkarte, ein Heer"

var _new_game_panel: Panel
var _seed_edit: LineEdit
# Schwierigkeit (It. 116): Stelle in AiPlan.LEVELS. Die letzte Wahl merkt
# sich das Geraet.
const SETTINGS := "user://einstellungen.cfg"
var _difficulty: int = 0
var _level_buttons: Array = []
var _level_text: Label
var _help_panel: Panel

func _ready() -> void:
	GLog.view("Menü")
	var wbtn := get_node_or_null(worldmap_button_path) as Button
	if wbtn != null:
		wbtn.pressed.connect(_on_worldmap_pressed)
	var hbtn := get_node_or_null(help_button_path) as Button
	if hbtn != null:
		hbtn.pressed.connect(_on_help_pressed)
	var sub := get_node_or_null(^"Subtitle") as Label
	if sub != null:
		sub.text = SUBTITLE
	# "Fortsetzen" dynamisch ueber dem Weltkarte-Button einfuegen, damit
	# die .tscn unveraendert bleibt. Nur zeigen, wenn ein Autosave existiert.
	if SaveLib.has_autosave() and wbtn != null:
		var cont := Button.new()
		cont.text = "Fortsetzen"
		cont.theme_type_variation = "GoldButton"
		cont.add_theme_font_size_override("font_size", 40)
		cont.custom_minimum_size = wbtn.custom_minimum_size
		cont.anchor_left = wbtn.anchor_left
		cont.anchor_top = wbtn.anchor_top
		cont.anchor_right = wbtn.anchor_right
		cont.anchor_bottom = wbtn.anchor_bottom
		cont.offset_left = wbtn.offset_left
		cont.offset_right = wbtn.offset_right
		var h: float = wbtn.offset_bottom - wbtn.offset_top
		cont.offset_top = wbtn.offset_top - h - 24.0
		cont.offset_bottom = wbtn.offset_bottom - h - 24.0
		cont.pressed.connect(_on_continue_pressed)
		wbtn.get_parent().add_child(cont)
	elif wbtn != null:
		wbtn.theme_type_variation = "GoldButton"

func _on_continue_pressed() -> void:
	var save: Dictionary = SaveLib.read_save()
	if save.is_empty():
		return
	var sm := get_node_or_null(^"/root/SaveManager")
	if sm != null:
		sm.pending_load = save
	get_tree().change_scene_to_file.call_deferred("res://scenes/WorldMap.tscn")

func _on_worldmap_pressed() -> void:
	# "Weltkarte" oeffnet jetzt den Neues-Spiel-Dialog (Fraktion + Seed)
	# statt sofort zu starten.
	if _new_game_panel == null:
		_build_new_game_panel()
	_new_game_panel.visible = true

# --- Anleitung (It. 46) --------------------------------------------------

# Die Zahlen der Anleitung, EINMAL aus ihren Quellen gelesen.
static func manual_numbers() -> Dictionary:
	return Manual.numbers(
		WMS.MAX_HEROES,
		int((WMS.HERO_HIRE_COST as Dictionary).get("gold", 0)),
		WMS.LOSS_GRACE_DAYS,
		Hero.MAX_ARMY_SLOTS,
		TBS.GRID_COLS, TBS.GRID_ROWS,
		Spl.CASTS_PER_ROUND)


func _on_help_pressed() -> void:
	if _help_panel == null:
		_help_panel = ManualPanel.build(self, manual_numbers())
	_help_panel.visible = true


# --- Neues-Spiel-Dialog (M2): Fraktionswahl + Seed ---

func _build_new_game_panel() -> void:
	var panel := Panel.new()
	panel.visible = false
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -420
	panel.offset_top = -820
	panel.offset_right = 420
	panel.offset_bottom = 820
	add_child(panel)
	_new_game_panel = panel


	var vb := VBoxContainer.new()
	vb.anchor_right = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = 40
	vb.offset_top = 40
	vb.offset_right = -40
	vb.offset_bottom = -40
	vb.add_theme_constant_override("separation", 24)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "Neues Spiel"
	title.theme_type_variation = "TitleLabel"
	title.add_theme_font_size_override("font_size", 44)
	vb.add_child(title)

	# UEBER den Voelkern: ein Tipp auf ein Volk startet sofort.
	_build_level_row(vb)

	var flabel := Label.new()
	flabel.text = "Fraktion wählen:"
	flabel.add_theme_font_size_override("font_size", 30)
	vb.add_child(flabel)

	for fid in range(FACTIONS.size()):
		var fbtn := Button.new()
		fbtn.text = String(FACTIONS[fid])
		fbtn.custom_minimum_size = Vector2(0, 190)
		fbtn.add_theme_font_size_override("font_size", 46)
		fbtn.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02))
		fbtn.add_theme_constant_override("outline_size", 14)
		fbtn.add_theme_color_override("font_color", (FACTION_COLORS[fid] as Color).lightened(0.35))
		_town_picture(fbtn, String(FACTIONS[fid]).to_lower())
		fbtn.pressed.connect(_on_faction_chosen.bind(fid))
		vb.add_child(fbtn)

	var slabel := Label.new()
	slabel.text = "Karten-Seed (leer = Zufall):"
	slabel.add_theme_font_size_override("font_size", 28)
	vb.add_child(slabel)

	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "z.B. 1337"
	_seed_edit.custom_minimum_size = Vector2(0, 90)
	_seed_edit.add_theme_font_size_override("font_size", 32)
	# Nur Ziffern sinnvoll; Godot-virtuelle Tastatur auf Zahlen stellen.
	_seed_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	vb.add_child(_seed_edit)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	var close_btn := Button.new()
	close_btn.text = "Zurück"
	close_btn.custom_minimum_size = Vector2(0, 100)
	close_btn.add_theme_font_size_override("font_size", 30)
	close_btn.pressed.connect(func() -> void: _new_game_panel.visible = false)
	vb.add_child(close_btn)


func _build_level_row(vb: VBoxContainer) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		_difficulty = clampi(int(cfg.get_value("spiel", "schwierigkeit", 0)),
			0, AiPlan.LEVELS.size() - 1)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	vb.add_child(row)
	_level_buttons = []
	for i in range(AiPlan.LEVELS.size()):
		var b := Button.new()
		b.text = String(AiPlan.level(i)["name"])
		b.custom_minimum_size = Vector2(0, 100)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 34)
		b.pressed.connect(_choose_level.bind(i))
		row.add_child(b)
		_level_buttons.append(b)
	_level_text = Label.new()
	_level_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_level_text.custom_minimum_size = Vector2(0, 80)
	_level_text.add_theme_font_size_override("font_size", 28)
	vb.add_child(_level_text)
	_show_level()


func _choose_level(i: int) -> void:
	_difficulty = i
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("spiel", "schwierigkeit", i)
	cfg.save(SETTINGS)
	_show_level()


func _show_level() -> void:
	for i in range(_level_buttons.size()):
		(_level_buttons[i] as Button).theme_type_variation = \
			"GoldButton" if i == _difficulty else ""
	_level_text.text = String(AiPlan.level(_difficulty)["text"])


# Die Stadt des Volks im Rahmen des Knopfs (tools/gen_title_art.gd). Hinter
# der Schrift (show_behind_parent) und ohne den Tipp zu schlucken.
func _town_picture(btn: Button, fac: String) -> void:
	var frame := Control.new()
	frame.name = "Bild"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 10
	frame.offset_top = 10
	frame.offset_right = -10
	frame.offset_bottom = -10
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pic := TextureRect.new()
	pic.texture = load("res://assets/ui/town_%s.webp" % fac)
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(pic)
	btn.add_child(frame)
	# Die Schrift des Knopfs laege UNTER dem Bild; sie kommt darum darauf.
	var lbl := Label.new()
	lbl.theme_type_variation = "TitleLabel"
	lbl.text = btn.text
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.offset_left = 26
	lbl.offset_bottom = -14
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for prop in ["font_color", "font_outline_color"]:
		lbl.add_theme_color_override(prop, btn.get_theme_color(prop))
	lbl.add_theme_constant_override("outline_size", 14)
	lbl.add_theme_font_size_override("font_size", 46)
	btn.add_child(lbl)


func new_game_order(seed_val: int, fid: int, random: bool) -> Dictionary:
	return {"seed": seed_val, "faction": fid, "random": random,
		"difficulty": _difficulty}


func _on_faction_chosen(fid: int) -> void:
	var seed_val: int = 0
	var txt: String = _seed_edit.text.strip_edges() if _seed_edit != null else ""
	if txt.is_valid_int():
		seed_val = txt.to_int()
	else:
		# Zufalls-Seed aus der Uhr; positiv halten fuer Anzeige/Eingabe.
		seed_val = int(Time.get_ticks_usec()) % 1000000000
		if seed_val <= 0:
			seed_val = 42
	var sm := get_node_or_null(^"/root/SaveManager")
	if sm != null:
		sm.pending_new_game = new_game_order(seed_val, fid, not txt.is_valid_int())
	get_tree().change_scene_to_file.call_deferred("res://scenes/WorldMap.tscn")

