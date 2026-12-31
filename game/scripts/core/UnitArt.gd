extends RefCounted

# Kreatur-Grafik und Kreatur-Werte fuer die Oberflaeche (It. 29).
#
# Reine statische Schicht wie die anderen core-Module, eingebunden per
# `preload` (kein class_name - Android-Export-Vorsicht).
#
# WARUM: die Zuordnung "Unit-ID -> SVG-Datei" stand nur im Kampf-Screen
# (`_unit_texture` mit eigener Konstante und eigenem Cache). Die 28
# Kreatur-Sprites waren dadurch an genau EINER Stelle sichtbar; Rekrutier-
# und Garnisons-Panel zeigten Textkuerzel ("Sk:5 Zo:1"), obwohl die Bilder
# im Repo lagen. Jetzt fragt jeder Bildschirm hier nach.
#
# ACHTUNG, zweimal reingefallen: der Fraktionsname aus units.json
# (`orkstaemme`) ist NICHT der Verzeichnisname (`orks`). Die Reihenfolge
# hier ist die FACTION_ID-Reihenfolge aus UnitType.FACTION_STR_TO_ID.

const FACTION_DIRS := ["waldvolk", "menschen", "totenreich", "orks"]
const SPRITE_PATH := "res://assets/units/%s/%s.svg"

# Gerahmtes Bild der 3D-Figur (It. 104, tools/gen_portraits.gd) fuer alle
# Tafeln. Die SVGs oben bleiben fuer die 2D-Ansichten von Karte und Kampf.
const PORTRAIT_PATH := "res://assets/units/bilder/%s.webp"

# Fehlende Dateien werden als null gemerkt, damit nicht bei jedem Frame
# neu gesucht wird.
static var _cache: Dictionary = {}
static var _portraits: Dictionary = {}


static func path_for(uid: String) -> String:
	var fid: int = UnitType.faction_of(uid)
	if fid < 0 or fid >= FACTION_DIRS.size():
		return ""
	return SPRITE_PATH % [String(FACTION_DIRS[fid]), uid]


static func texture_for(uid: String) -> Texture2D:
	if _cache.has(uid):
		return _cache[uid] as Texture2D
	var tex: Texture2D = null
	var path: String = path_for(uid)
	if path != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_cache[uid] = tex
	return tex


static func portrait_for(uid: String) -> Texture2D:
	if not _portraits.has(uid):
		var path: String = PORTRAIT_PATH % uid
		_portraits[uid] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _portraits[uid] as Texture2D


static func has_sprite(uid: String) -> bool:
	return texture_for(uid) != null


# Ein fertiges Bild-Element fuer ein Panel. Gibt null zurueck, wenn kein
# Sprite da ist - der Aufrufer soll dann seine Textzeile behalten und
# nicht eine leere Kachel in die Reihe haengen.
static func icon(uid: String, px: int) -> TextureRect:
	var tex: Texture2D = portrait_for(uid)
	if tex == null:
		tex = texture_for(uid)
	if tex == null:
		return null
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = Vector2(px, px)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


# Eine Armee als Bilderreihe, Anzahl darunter.
static func army_row(army: Dictionary, px: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	for uid in army.keys():
		if int(army[uid]) <= 0:
			continue
		var pic: TextureRect = icon(String(uid), px)
		if pic == null:
			continue
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 0)
		col.add_child(pic)
		var n := Label.new()
		n.text = str(int(army[uid]))
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_font_size_override("font_size", 26)
		col.add_child(n)
		row.add_child(col)
	return row


# Kampfwerte in einer Zeile. Bisher stand im Rekrutier-Panel nur Name,
# Tier, Bestand und Wachstum - der Spieler kaufte, ohne zu sehen, was er
# kauft.
static func stat_line(uid: String) -> String:
	var t: Dictionary = UnitType.get_type(uid)
	if t.is_empty():
		return ""
	var out: String = "A%d  V%d  TP%d  Sch %d-%d  Tempo %d" % [
		int(t.get("att", 0)), int(t.get("def", 0)), int(t.get("hp", 0)),
		int(t.get("dmg_min", 0)), int(t.get("dmg_max", 0)),
		int(t.get("speed", 0))]
	var shots: int = int(t.get("shots", 0))
	if shots > 0:
		out += "  %d Schuss" % shots
	return out
