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
const Manual := preload("res://scripts/core/Manual.gd")
const Difficulty := preload("res://scripts/core/Difficulty.gd")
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
var _difficulty: int = 0
var _difficulty_btns: Array = []
var _difficulty_hint: Label
var _help_panel: Panel

func _ready() -> void:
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
		cont.custom_minimum_size = wbtn.custom_minimum_size
		cont.anchor_left = wbtn.anchor_left
		cont.anchor_top = wbtn.anchor_top
		cont.anchor_right = wbtn.anchor_right
		cont.anchor_bottom = wbtn.anchor_bottom
		cont.offset_left = wbtn.offset_left
		cont.offset_right = wbtn.offset_right
		var h: float = max(wbtn.size.y, wbtn.custom_minimum_size.y)
		cont.offset_top = wbtn.offset_top - h - 24.0
		cont.offset_bottom = wbtn.offset_bottom - h - 24.0
		cont.pressed.connect(_on_continue_pressed)
		wbtn.get_parent().add_child(cont)

func _on_continue_pressed() -> void:
	var save: Dictionary = SaveLib.read_save()
	if save.is_empty():
		return
	var sm := get_node_or_null(^"/root/SaveManager")
	if sm != null:
		sm.pending_load = save
	get_tree().change_scene_to_file("res://scenes/WorldMap.tscn")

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
	panel.offset_top = -690
	panel.offset_right = 420
	panel.offset_bottom = 690
	add_child(panel)
	_new_game_panel = panel

	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.12, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(bg)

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
	title.add_theme_font_size_override("font_size", 44)
	vb.add_child(title)

	# Schwierigkeit VOR der Fraktion: der Tipp auf die Fraktion startet.
	var dlabel := Label.new()
	dlabel.text = "Schwierigkeit:"
	dlabel.add_theme_font_size_override("font_size", 30)
	vb.add_child(dlabel)
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 12)
	vb.add_child(drow)
	_difficulty_btns = []
	for lv in range(Difficulty.LEVELS.size()):
		var dbtn := Button.new()
		dbtn.text = Difficulty.name_of(lv)
		dbtn.custom_minimum_size = Vector2(0, 100)
		dbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dbtn.add_theme_font_size_override("font_size", 30)
		dbtn.pressed.connect(_on_difficulty_chosen.bind(lv))
		drow.add_child(dbtn)
		_difficulty_btns.append(dbtn)
	_difficulty_hint = Label.new()
	_difficulty_hint.add_theme_font_size_override("font_size", 28)
	vb.add_child(_difficulty_hint)
	_on_difficulty_chosen(_difficulty)

	var flabel := Label.new()
	flabel.text = "Fraktion wählen und starten:"
	flabel.add_theme_font_size_override("font_size", 30)
	vb.add_child(flabel)

	for fid in range(FACTIONS.size()):
		var fbtn := Button.new()
		fbtn.text = String(FACTIONS[fid])
		fbtn.custom_minimum_size = Vector2(0, 110)
		fbtn.add_theme_font_size_override("font_size", 34)
		fbtn.add_theme_color_override("font_color", FACTION_COLORS[fid])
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


func _on_difficulty_chosen(level: int) -> void:
	_difficulty = Difficulty.clamped(level)
	_difficulty_hint.text = Difficulty.hint_of(_difficulty)
	for i in range(_difficulty_btns.size()):
		var on: bool = i == _difficulty
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.72, 0.53, 0.16) if on else Color(0.16, 0.18, 0.23)
		box.set_corner_radius_all(8)
		for st in ["normal", "hover", "pressed", "focus"]:
			(_difficulty_btns[i] as Button).add_theme_stylebox_override(st, box)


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
		sm.pending_new_game = {"seed": seed_val, "faction": fid,
			"difficulty": _difficulty}
	get_tree().change_scene_to_file("res://scenes/WorldMap.tscn")

