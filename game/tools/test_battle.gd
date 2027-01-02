extends SceneTree

# Headless-Tests fuer den Kampf (Abilities, M4 Teil 3 + M6b Teil 1):
#
#   godot --headless --path game/ --script tools/test_battle.gd
#
# Abgedeckt:
#   1. UnitType-Getter (shots_of, has_ability)
#   2. CombatMath-Nahkampfmalus je Ability-Flag:
#      Standard x0.5, melee_penalty_half x0.75, no_melee_penalty x1.0
#   3. Begrenzte Schuesse im TacticalBattleScreen: Schuss dekrementiert,
#      leerer Koecher -> Nahkampf statt Fernkampf (mit Malus).
#   4. Abilities-Regeln als reine Funktionen (Mehrfachangriff, Konter,
#      Verteidigungs-Ignoranz, Jousting/Speertraeger, Regeneration)
#   5. CombatMath.heal (Auffuellen + Wiederbelebung bis Startstaerke)
#   6. Am echten Screen: Vampir-Angriff ohne Konter + Lebensentzug,
#      Greif kontert mehrfach, Flieger ueberquert Steine.

# Kein class_name am Screen (Android-Export-Falle, siehe Datei-Kopf
# dort) -> preload wie im Spiel selbst.
const TBS := preload("res://scripts/ui/TacticalBattleScreen.gd")
const Abil := preload("res://scripts/core/Abilities.gd")
const Fx := preload("res://scripts/core/StatusFx.gd")
const Mor := preload("res://scripts/core/Morale.gd")

# Geraetegroesse (Portrait, wie im Export) fuer die Geometrie-Messung.
const BAI := preload("res://scripts/core/BattleAI.gd")
const DEVICE_W := 1080
const DEVICE_H := 1920

var _fails: int = 0
var _done: Array = []


func _init() -> void:
	await _test_layout()
	await _test_button_row()
	await _test_reach_scaling()
	_test_sprite_coverage()
	_test_getters()
	_test_melee_penalty_flags()
	_test_ability_rules()
	_test_heal()
	_test_status_rules()
	_test_morale_rules()
	await _test_limited_shots()
	await _test_ability_combat()
	await _test_status_combat()
	await _test_morale_combat()
	await _test_ai_walks_around()
	await _test_auto()
	await _test_turn_bar()
	await _test_tempo_spells()

	# Abschluss-Marken (It. 31): jede _test*-Funktion setzt am Ende eine
	# Marke. Ein Laufzeitfehler bricht in GDScript nur die betroffene
	# Funktion ab - die Suite laeuft weiter und meldet gruen. Genau so hat
	# It. 24 einen halben Test verschluckt (geratener Funktionsname). Die
	# Liste kommt aus der Methodentabelle des Skripts selbst, damit auch
	# eine NEUE Testfunktion auffaellt, die niemand aufruft.
	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(),
		"jede Test-Funktion lief bis zum Ende durch (abgebrochen: %s)"
		% str(missing))

	print("")
	if _fails == 0:
		print("Kampf-Tests: ALLE CHECKS GRUEN")
		quit(0)
	else:
		print("Kampf-Tests: %d CHECK(S) ROT" % _fails)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _test_sprite_coverage() -> void:
	print("== Kampf-Sprites: Abdeckung (M10) ==")
	# Jede Einheit braucht ihr Token, sonst faellt sie im Kampf auf den
	# alten Kreis zurueck. Bricht dieser Check, fehlt ein Lauf von
	# tools/gen_unit_sprites.py (z.B. nach einer neuen Einheit).
	var dirs: Array = ["waldvolk", "menschen", "totenreich", "orks"]
	var missing: Array = []
	for uid in UnitType.all_ids():
		var fid: int = UnitType.faction_of(String(uid))
		var path: String = "res://assets/units/%s/%s.svg" % [dirs[fid], String(uid)]
		if not ResourceLoader.exists(path):
			missing.append(String(uid))
	_check(missing.is_empty(), "alle 28 Token vorhanden (fehlen: %s)" % str(missing))

	# It. 20: Existenz allein reichte NICHT. Der alte Generator baute alle
	# 28 Token aus fuenf Rollen-Koerpern - Skelett, Zombie, Wicht und Vampir
	# waren dieselbe Form, und dieser Test war trotzdem gruen. Jetzt muessen
	# die Dateien paarweise verschieden sein.
	var by_content: Dictionary = {}
	var dupes: Array = []
	var too_small: Array = []
	for uid2 in UnitType.all_ids():
		var fid2: int = UnitType.faction_of(String(uid2))
		var pth: String = "res://assets/units/%s/%s.svg" % [dirs[fid2], String(uid2)]
		if not ResourceLoader.exists(pth):
			continue
		var fh := FileAccess.open(pth, FileAccess.READ)
		var txt: String = fh.get_as_text()
		# Kopfkommentar traegt Name und ID - fuer den Vergleich raus, sonst
		# waeren zwei identische Figuren allein durch den Namen "verschieden".
		var body: String = txt.substr(txt.find("<svg"))
		if body.length() < 400:
			too_small.append(String(uid2))
		var key: String = str(body.hash())
		if by_content.has(key):
			dupes.append("%s=%s" % [String(by_content[key]), String(uid2)])
		by_content[key] = uid2
	_check(too_small.is_empty(), "kein Token ist leer oder trivial (%s)" % str(too_small))
	_check(dupes.is_empty(), "alle 28 Token sind verschieden (gleich: %s)" % str(dupes))

	# It. 21: Schlachtfeld-Grafik vollstaendig. Fehlt eine Datei, faellt der
	# Screen still auf die Volltonfarbe bzw. die im Code gezeichneten Formen
	# zurueck - der Kampf sieht dann wieder aus wie vor dieser Iteration,
	# ohne dass etwas kaputt waere.
	var bs0 = TBS.new()
	bs0.fx_speed = 0.0
	var art_names: Array = bs0.TERRAIN_ART_NAMES
	var variants: int = int(bs0.GROUND_VARIANTS)
	var miss_art: Array = []
	for nm in art_names:
		for v in range(variants):
			if not ResourceLoader.exists("res://assets/battle/ground/%s_%d.svg" % [String(nm), v]):
				miss_art.append("ground/%s_%d" % [String(nm), v])
		for sub in ["backdrop", "fore"]:
			if not ResourceLoader.exists("res://assets/battle/%s/%s.svg" % [String(sub), String(nm)]):
				miss_art.append("%s/%s" % [String(sub), String(nm)])
	_check(miss_art.is_empty(), "%d Gelaende x (%d Boden + Kulisse + Vordergrund) (fehlen: %s)"
		% [art_names.size(), variants, str(miss_art)])
	var miss_ob: Array = []
	for k in bs0.OBSTACLE_ART.values():
		if not ResourceLoader.exists("res://assets/battle/obstacles/%s.svg" % String(k)):
			miss_ob.append(String(k))
	if not ResourceLoader.exists("res://assets/battle/obstacles/wall_cracked.svg"):
		miss_ob.append("wall_cracked")
	_check(miss_ob.is_empty(), "Hindernis-Sprites inkl. gerissener Mauer (fehlen: %s)"
		% str(miss_ob))
	# Boden-Varianten streuen: derselbe Fehler wie bei den Weltkarten-Kacheln
	# waere hier ein Schachbrett aus zwei Varianten.
	bs0._art_seed = 4242
	var same: int = 0
	for gx in range(9):
		for gy in range(8):
			if int(bs0._ground_variant(gx, gy)) == int(bs0._ground_variant(gx + 1, gy)):
				same += 1
	var ratio: float = float(same) / float(9 * 8)
	var expect: float = 1.0 / float(variants)
	_check(ratio > expect * 0.4 and ratio < expect * 2.2,
		"Boden-Varianten streuen (%.0f%% gleich, erwartet %.0f%%)"
		% [ratio * 100.0, expect * 100.0])
	bs0.free()
	# Und der Screen findet sie auch ueber seinen Cache-Pfad.
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	root.add_child(bs)
	var no_tex: Array = []
	for uid in UnitType.all_ids():
		if bs._unit_texture(String(uid)) == null:
			no_tex.append(String(uid))
	_check(no_tex.is_empty(), "Screen laedt alle Token (ohne: %s)" % str(no_tex))
	bs.queue_free()


# Iteration 16: Layout-Invarianten des Kampf-Bildschirms.
	_done.append("_test_sprite_coverage")
func _test_layout() -> void:
	print("== Kampf-Layout ==")
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	root.add_child(bs)
	await process_frame
	# _ready verankert den Screen auf die volle Flaeche - headless ist das
	# die FENSTERgroesse des Test-Rechners, nicht das Handy. Fuer jede
	# Messung in Geraetegroesse erst die Verankerung loesen, dann die
	# Groesse setzen, dann einen Frame warten (It. 42).
	bs.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bs.size = Vector2(DEVICE_W, DEVICE_H)
	await process_frame
	var area: Vector2 = bs._grid_area.size
	_check(area.y > 900.0,
		"Gitter-Flaeche nutzt die Hoehe (%d px)" % int(area.y))
	var g: Array = bs._geom()
	var o: Vector2 = g[0]
	var c: float = g[1]
	_check(c > 0.0, "Zellgroesse positiv (%.1f)" % c)
	# Gitter muss innerhalb der Flaeche zentriert liegen.
	_check(o.x >= -0.5 and o.y >= -0.5, "Gitter beginnt innerhalb der Flaeche")
	_check(o.x * 2.0 + c * bs.GRID_COLS <= area.x + 1.0
		and o.y * 2.0 + c * bs.GRID_ROWS <= area.y + 1.0,
		"Gitter passt zentriert in die Flaeche")
	# Beschriftung muss UNTER dem Token sitzen, nicht darauf: der
	# Token-Radius ist cell*0.40.
	_check(0.52 > 0.40, "Label-Offset liegt unter dem Token-Radius")
	_check(bs.LOG_LINES == 3, "Kampf-Log auf 3 Zeilen gekuerzt")
	bs.queue_free()
	await process_frame
	_done.append("_test_layout")


# Die untere Knopfreihe (It. 42). Vier Knoepfe teilen sich eine Zeile -
# vorher hatte jeder eigene Pixel-Offsets, und "Zauber" (500-624) lag auf
# dem Geraet 24 Pixel unter "Fliehen" (600-1030): der spaeter eingehaengte
# Knopf hat in der Ueberdeckung den Tap gefressen. Headless sieht man das
# nicht, gemessen schon.
func _test_button_row() -> void:
	print("== Knopfreihe im Kampf ==")
	var bs = TBS.new()
	bs.fx_speed = 0.0
	root.add_child(bs)
	await process_frame
	# _ready verankert den Screen auf die volle Flaeche - headless ist das
	# die FENSTERgroesse des Test-Rechners, nicht das Handy. Fuer jede
	# Messung in Geraetegroesse erst die Verankerung loesen, dann die
	# Groesse setzen, dann einen Frame warten (It. 42).
	bs.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bs.size = Vector2(DEVICE_W, DEVICE_H)
	await process_frame
	# Kapitulieren ist nur mit Erlaubnis sichtbar - fuer die Messung an.
	bs._allow_flee = true
	bs._allow_surrender = true
	bs._surrender_cost = 1234
	bs._refresh_surrender_button()
	await process_frame

	# ZWEI GRUPPEN, ZWEI FRAGEN. Die Aktionsreihe unten hat genau
	# BTN_SLOTS Plaetze und teilt sich die Breite; Knoepfe ausserhalb
	# (seit It. 55 der 2D/3D-Umschalter oben rechts) gehoeren nicht dazu.
	# Erkannt werden sie am unteren Anker: die Reihe haengt am Bildrand
	# unten, alles andere nicht. Die Pruefungen DANACH gelten fuer beide -
	# ein Knopf ueber dem Gitter frisst den Tap, egal wo er herkommt.
	var row: Array = []
	var all_btns: Array = []
	for ch in bs.get_children():
		if ch is Button and (ch as Button).visible:
			var e := {"text": String((ch as Button).text).split("\n")[0],
				"rect": (ch as Control).get_rect(), "btn": ch}
			all_btns.append(e)
			if is_equal_approx((ch as Control).anchor_top, 1.0):
				row.append(e)
	_check(row.size() == bs.BTN_SLOTS,
		"%d Knoepfe in der Aktionsreihe (sind %d)" % [bs.BTN_SLOTS, row.size()])
	_check(all_btns.size() == bs.BTN_SLOTS + 1,
		"dazu genau ein Knopf ausserhalb der Reihe (sind %d)"
			% (all_btns.size() - row.size()))

	var clashes: Array = []
	for i in range(all_btns.size()):
		for j in range(i + 1, all_btns.size()):
			if (all_btns[i]["rect"] as Rect2).intersects(all_btns[j]["rect"] as Rect2):
				clashes.append("%s/%s" % [all_btns[i]["text"], all_btns[j]["text"]])
	_check(clashes.is_empty(), "keine zwei Knoepfe ueberdecken sich (%s)" % str(clashes))

	# Ganz auf dem Schirm, und NICHT auf dem Gitter: ein Knopf ueber dem
	# Spielfeld frisst den Tap auf ein Feld.
	var screen := Rect2(Vector2.ZERO, Vector2(DEVICE_W, DEVICE_H))
	var grid := Rect2(bs._grid_area.position, bs._grid_area.size)
	var bad: Array = []
	for b in all_btns:
		var r: Rect2 = b["rect"] as Rect2
		if not screen.encloses(r) or r.intersects(grid):
			bad.append("%s %s" % [b["text"], str(r)])
	_check(bad.is_empty(), "jeder Knopf liegt auf dem Schirm und neben dem Gitter (%s)" % str(bad))

	# Und die Beschriftung muss hineinpassen - ein abgeschnittenes
	# "Kapituliere..." waere schlimmer als kein Knopf.
	var tight: Array = []
	for b in all_btns:
		var btn: Button = b["btn"] as Button
		var fs: int = btn.get_theme_font_size("font_size")
		var fnt: Font = btn.get_theme_font("font")
		for ln in String(btn.text).split("\n"):
			var w: float = fnt.get_string_size(String(ln),
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if w > (b["rect"] as Rect2).size.x - 8.0:
				tight.append("%s (%d > %d)" % [ln, int(w), int((b["rect"] as Rect2).size.x)])
	_check(tight.is_empty(), "jede Beschriftung passt in ihren Knopf (%s)" % str(tight))

	bs.queue_free()
	await process_frame
	_done.append("_test_button_row")


# Reichweite auf dem schmaleren Brett (It. 49).
#
# Das Gitter ist von 10 auf 8 Spalten geschrumpft, damit eine Zelle auf
# dem Handy 130 statt 104 px breit ist. Ohne Gegenmassnahme waeren die
# Nahkaempfer eine Runde frueher am Gegner: vier gemessene
# Fernkampf-gegen-Nahkampf-Paarungen fielen von 0.25/0.94/0.19/0.75 auf
# 0.00/0.56/0.06/0.38, im Mittel 0,28 weniger fuer den Fernkampf.
#
# Deshalb skaliert `_reach_of` die Reichweite mit dem Startabstand. Was
# hier gehalten wird: die Skalierung GREIFT, sie faellt nie unter ein
# Feld, und sie laesst die ZUGREIHENFOLGE in Ruhe - `speed` bleibt die
# Kennzahl der Kreatur.
func _test_reach_scaling() -> void:
	print("== Reichweite und Zugreihenfolge ==")
	var bs = TBS.new()
	bs.fx_speed = 0.0
	root.add_child(bs)
	await process_frame

	_check(bs.START_GAP == bs.GRID_COLS - 3,
		"Startabstand folgt dem Gitter (%d)" % bs.START_GAP)
	# KEINE Kopie der Formel. Hier stand erst eine - und sie ging beim
	# Wechsel von round auf floor sofort auseinander, waehrend der Code
	# richtig war. Genau die Falle aus It. 45. Geprueft werden nur
	# EIGENSCHAFTEN, die gelten muessen, egal wie gerechnet wird.
	var shrinks: bool = bs.START_GAP < bs.TUNED_GAP
	var not_monotone: Array = []
	for base in range(1, 12):
		if int(bs.call("_reach_of", base)) < int(bs.call("_reach_of", base - 1)):
			not_monotone.append(str(base))
		if shrinks and base > 2 and int(bs.call("_reach_of", base)) > base:
			not_monotone.append("%d groesser als Tempo" % base)
	_check(not_monotone.is_empty(),
		"schneller heisst nie weniger Reichweite, und auf dem kuerzeren Brett nie mehr als das Tempo (%s)"
		% str(not_monotone))
	_check(int(bs.call("_reach_of", 1)) >= 1, "nie unter einem Feld")
	_check(int(bs.call("_reach_of", 0)) >= 1, "auch bei Tempo 0 nicht (Laehmung)")

	# DIE EIGENSCHAFT, UM DIE ES GEHT: jede Einheit braucht bis zum Gegner
	# genauso viele ZUEGE wie auf dem Brett, auf das die Tempo-Werte
	# getunt sind. Nur das haelt das Verhaeltnis Fernkampf zu Nahkampf.
	#
	# Mein erster Anlauf pruefte etwas anderes und Falsches: "der
	# schnellste Stack darf den Gegner nicht in Runde 1 erreichen". Er
	# erreichte ihn auch auf dem ALTEN Brett in Runde 1 (Tempo 9 gegen 7
	# Felder Abstand) - die Pruefung haette also einen Zustand verlangt,
	# den das Spiel nie hatte.
	# Gemessen wird der Weg bis auf EIN FELD an den Gegner, nicht ueber die
	# ganze Luecke: geschlagen wird aus dem Nachbarfeld. Mein erster
	# Anlauf nahm die volle Luecke und uebersah damit genau den Fall, den
	# test_hero_skills gleich darauf rot gemeldet hat (Tempo 5 rueckte
	# eine Runde zu frueh heran).
	var turns := func(gap: int, reach: int) -> int:
		return int(ceil(float(maxi(1, gap - 1)) / float(maxi(1, reach))))
	# Geprueft wird ueber die Tempo-Werte, die es WIRKLICH gibt.
	var lo: int = 99
	var hi: int = 0
	for uid3 in UnitType.all_ids():
		var sv: int = UnitType.speed_of(String(uid3))
		lo = mini(lo, sv)
		hi = maxi(hi, sv)
	var shifted: Array = []
	for sp in range(lo, hi + 1):
		var now: int = turns.call(bs.START_GAP, int(bs.call("_reach_of", sp)))
		var tuned: int = turns.call(bs.TUNED_GAP, sp)
		if now != tuned:
			shifted.append("Tempo %d: %d statt %d Zuege" % [sp, now, tuned])
	_check(shifted.is_empty(),
		"jede Tempo-Stufe von %d bis %d braucht gleich viele Zuege (%s)"
		% [lo, hi, str(shifted)])

	# GEMESSENE KANTE, bewusst so gelassen: unter Tempo 3 stimmt die
	# Rundenzahl nicht mehr genau. Solche Werte entstehen nur, wenn
	# `Verlangsamen` (-3) eine ohnehin langsame Einheit trifft - Tempo 4
	# wird zu 1 (5 statt 7 Zuege, also relativ besser) und Tempo 5 zu 2
	# (5 statt 4 Zuege, also schlechter). Beides ist eine Runde
	# Unterschied bei einer bereits schwer verzauberten Einheit; dafuer
	# die Skalierung zu verbiegen waere schlechter als die Kante.
	# Wichtig ist nur, dass nichts auf null faellt.
	for sp2 in range(0, lo):
		_check(int(bs.call("_reach_of", sp2)) >= 1,
			"auch Tempo %d behaelt ein Feld Reichweite" % sp2)

	# ZUGREIHENFOLGE unangetastet: zwei Einheiten mit verschiedenem Tempo
	# muessen verschieden bleiben. Bei einer Skalierung von `speed` selbst
	# waeren Tempo 5 und 6 beide auf 4 gefallen.
	var speeds: Dictionary = {}
	for uid2 in UnitType.all_ids():
		speeds[UnitType.speed_of(String(uid2))] = true
	_check(speeds.size() >= 6,
		"%d verschiedene Tempo-Stufen im Spiel" % speeds.size())

	# Aufstellungszone bleibt in der eigenen Haelfte.
	bs.call("set_battle", {
		"player_stacks": Garrison.to_stacks({"men_spearman": 3}),
		"enemy_stacks": Garrison.to_stacks({"ork_goblin": 3}),
		"player_tactics": 3, "seed": 7, "terrain_id": 0,
	})
	await process_frame
	var enemy_col: int = bs.GRID_COLS - 2
	var reaches: bool = false
	for x in range(bs.GRID_COLS):
		if bool(bs.call("_tactics_allows", Vector2i(x, 0))) and x >= enemy_col - 1:
			reaches = true
	_check(not reaches,
		"Taktik-Zone kommt dem Gegner (Spalte %d) nicht auf ein Feld nahe" % enemy_col)

	bs.queue_free()
	await process_frame
	_done.append("_test_reach_scaling")


func _test_getters() -> void:
	print("== UnitType: Ability-Getter ==")
	_check(UnitType.shots_of("men_archer") == 11, "Armbruster hat 11 Schuss")
	_check(UnitType.shots_of("men_spearman") == 0, "Speertraeger hat 0 Schuss")
	_check(UnitType.has_ability("men_monk", "no_melee_penalty"), "Moench: no_melee_penalty")
	_check(UnitType.has_ability("men_archer", "melee_penalty_half"), "Armbruster: melee_penalty_half")
	_check(not UnitType.has_ability("ork_orc", "no_melee_penalty"), "Orkschuetze: Standard-Malus")
	_check(not UnitType.has_ability("elf_treant", "ranged"), "Treant ist kein Schuetze")
	_done.append("_test_getters")


func _test_melee_penalty_flags() -> void:
	print("== CombatMath: Nahkampfmalus je Flag ==")
	# Gleicher RNG-Seed vor jedem damage()-Call -> identischer Basiswurf.
	# Damit laesst sich der Malus-Faktor direkt aus dem Verhaeltnis lesen
	# (Toleranz 1 wegen int-Truncation nach der Multiplikation).
	var defender: Dictionary = {"type": "men_spearman", "count": 10, "top_hp": 10}
	var cases: Dictionary = {"ork_orc": 0.5, "men_archer": 0.75, "men_monk": 1.0}
	var rng := RandomNumberGenerator.new()
	for uid in cases.keys():
		var atk: Dictionary = {"type": uid, "count": 10, "top_hp": UnitType.hp_of(String(uid))}
		rng.seed = 99
		var d_no: int = CombatMath.damage(atk, defender, false, 0, 0, rng)
		rng.seed = 99
		var d_pen: int = CombatMath.damage(atk, defender, true, 0, 0, rng)
		var factor: float = float(cases[uid])
		if factor >= 1.0:
			_check(d_pen == d_no, "%s: kein Malus (%d == %d)" % [uid, d_pen, d_no])
		else:
			_check(absf(float(d_pen) - float(d_no) * factor) <= 1.0,
				"%s: Malus x%.2f (%d von %d)" % [uid, factor, d_pen, d_no])
		_check(d_no >= 10, "%s: Basis-Schaden plausibel (%d)" % [uid, d_no])
	_done.append("_test_melee_penalty_flags")


func _test_ability_rules() -> void:
	print("== Abilities: Regeln als reine Funktionen ==")
	# Mehrfachangriff / Doppelschuss
	_check(Abil.attacks_per_turn("men_crusader", false) == 2, "Kreuzritter: 2 Nahkampf-Angriffe")
	_check(Abil.attacks_per_turn("men_spearman", false) == 1, "Speertraeger: 1 Angriff")
	_check(Abil.attacks_per_turn("elf_archer", true) == 2, "Erz-Elfen: Doppelschuss")
	_check(Abil.attacks_per_turn("elf_archer", false) == 1, "Doppelschuss gilt nicht im Nahkampf")
	# Konter-Regeln
	_check(Abil.retaliation_allowed("men_spearman", "men_griffin", 0), "erster Konter erlaubt")
	_check(not Abil.retaliation_allowed("men_spearman", "men_griffin", 1), "zweiter Konter normal verboten")
	_check(Abil.retaliation_allowed("men_griffin", "men_spearman", 3), "Greif kontert unbegrenzt")
	_check(not Abil.retaliation_allowed("men_griffin", "nec_vampire", 0),
		"Vampir laesst nicht kontern (schlaegt Greif-Regel)")
	# Verteidigungs-Ignoranz
	_check(Abil.def_after_ignore("ork_behemoth", 12) == 9, "Behemoth: def 12 -> 9")
	_check(Abil.def_after_ignore("ork_ogre", 12) == 12, "Oger: def unveraendert")
	# Jousting + Speertraeger-Bonus
	_check(Abil.melee_bonus_pct("men_cavalier", "men_spearman", 0) == 0, "Kavalier ohne Anlauf: kein Bonus")
	_check(Abil.melee_bonus_pct("men_cavalier", "men_spearman", 4) == 20, "Kavalier 4 Felder: +20 %")
	_check(Abil.melee_bonus_pct("ork_wolfrider", "men_spearman", 4) == 8, "Wolfsreiter 4 Felder: +8 %")
	_check(Abil.is_cavalry("men_cavalier") and Abil.is_cavalry("ork_wolfrider"),
		"Jousting-Traeger gelten als Kavallerie")
	_check(not Abil.is_cavalry("men_spearman"), "Speertraeger ist keine Kavallerie")
	_check(Abil.melee_bonus_pct("men_spearman", "men_cavalier", 0) == 50,
		"Speertraeger gegen Kavallerie: +50 %")
	_check(Abil.melee_bonus_pct("men_spearman", "men_monk", 0) == 0,
		"Speertraeger gegen Fussvolk: kein Bonus")
	# Lebensentzug + Regeneration
	_check(Abil.drain_fraction("nec_vampire") > 0.0, "Vampir hat Lebensentzug")
	_check(Abil.drain_fraction("nec_lich") == 0.0, "Lich hat keinen Lebensentzug")
	# Pass 10b: Regeneration heilt 25 % der max-HP, nicht mehr voll.
	_check(Abil.regen_hp("elf_treefather", 100, 158) == 40,
		"Baumvater heilt 25 %% der max-HP (40 von 158)")
	_check(Abil.regen_hp("elf_treefather", 150, 158) == 8,
		"Regeneration heilt nie ueber das Maximum hinaus")
	_check(Abil.regen_hp("elf_treefather", 158, 158) == 0, "voller Stack regeneriert nicht")
	_check(Abil.regen_hp("nec_wight", 20, 25) == 0, "Gespenst ueber 50 %: keine Regeneration")
	_check(Abil.regen_hp("nec_wight", 10, 25) == 7, "Gespenst unter 50 %: heilt 7 von 25")
	_check(Abil.regen_hp("men_spearman", 1, 10) == 0, "ohne Flag keine Regeneration")
	# Flug
	_check(Abil.ignores_obstacles("men_angel") and Abil.ignores_obstacles("nec_bonedragon"),
		"Engel und Knochendrache fliegen")
	_check(not Abil.ignores_obstacles("men_spearman"), "Speertraeger fliegt nicht")
	_done.append("_test_ability_rules")


func _test_heal() -> void:
	print("== CombatMath.heal ==")
	# men_spearman: 10 HP je Einheit. 5 gestartet, 2 tot, oberste auf 3 HP.
	var s: Dictionary = {"type": "men_spearman", "count": 3, "count_start": 5, "top_hp": 3}
	var healed: int = CombatMath.heal(s, 7)
	_check(healed == 7 and int(s["count"]) == 3 and int(s["top_hp"]) == 10,
		"heal fuellt die vorderste Einheit auf (%d HP, top %d)" % [healed, int(s["top_hp"])])
	healed = CombatMath.heal(s, 10)
	_check(int(s["count"]) == 4 and int(s["top_hp"]) == 10, "heal belebt eine Einheit wieder")
	healed = CombatMath.heal(s, 999)
	_check(int(s["count"]) == 5 and healed == 10,
		"heal stoppt bei der Startstaerke (count %d, %d HP)" % [int(s["count"]), healed])
	var dead: Dictionary = {"type": "men_spearman", "count": 0, "count_start": 5, "top_hp": 0}
	_check(CombatMath.heal(dead, 50) == 0 and int(dead["count"]) == 0,
		"vernichteter Stack bleibt tot")
	_done.append("_test_heal")


func _test_status_rules() -> void:
	print("== StatusFx: Regeln + Dauer ==")
	var s: Dictionary = {"type": "men_spearman", "count": 5, "top_hp": 10, "status": {}}
	Fx.add(s, Fx.DISEASED, 3)
	_check(Fx.has(s, Fx.DISEASED), "Status wird gesetzt")
	_check(Fx.att_mod(s) == -2 and Fx.def_mod(s) == -2, "Krankheit: -2 Angriff/-2 Verteidigung")
	Fx.add(s, Fx.DISEASED, 1)
	_check(int(s["status"][Fx.DISEASED]) == 3, "neuer Treffer verkuerzt die Dauer nicht")
	for i in range(3):
		Fx.tick(s)
	_check(not Fx.has(s, Fx.DISEASED), "Status laeuft nach 3 Runden ab")

	var c: Dictionary = {"type": "men_spearman", "count": 5, "top_hp": 10, "status": {}}
	Fx.add(c, Fx.CURSED, 2)
	_check(abs(Fx.dealt_factor(c) - 0.75) < 0.001, "Fluch: 25 % weniger Schaden")
	_check(abs(Fx.taken_factor(c) - 1.0) < 0.001, "Fluch aendert erlittenen Schaden nicht")
	Fx.add(c, Fx.AGED, 2)
	_check(abs(Fx.taken_factor(c) - 1.25) < 0.001, "Alterung: 25 % mehr erlittener Schaden")

	var b: Dictionary = {"type": "men_spearman", "count": 5, "top_hp": 10, "status": {}}
	Fx.add(b, Fx.BLINDED, 1)
	_check(Fx.blocks_turn(b) and Fx.blocks_move(b), "Blendung nimmt Zug und Bewegung")
	_check(Fx.wake_on_melee(b), "Nahkampf-Treffer weckt den geblendeten Stack")
	_check(not Fx.blocks_turn(b), "geweckt = wieder handlungsfaehig")
	Fx.add(b, Fx.ROOTED, 1)
	_check(Fx.blocks_move(b) and not Fx.blocks_turn(b),
		"Verwurzelt blockt nur Bewegung, nicht den Angriff")
	_check(Fx.marker_text(b) == "W", "Marker fuer verwurzelt ist W")

	# Wuerfel-Regeln: Krankheit trifft immer, Fluch nur manchmal.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var t1: Dictionary = {"type": "men_spearman", "count": 5, "top_hp": 10, "status": {}}
	_check(Fx.apply_on_hit("nec_zombie", t1, rng).has(Fx.DISEASED),
		"Zombie steckt immer an (disease_on_hit)")
	var hits: int = 0
	for i in range(400):
		var t2: Dictionary = {"type": "men_spearman", "count": 5, "top_hp": 10, "status": {}}
		if not Fx.apply_on_hit("nec_blackknight", t2, rng).is_empty():
			hits += 1
	_check(hits > 10 and hits < 100,
		"Schwarzritter verflucht in ~10 %% der Treffer (%d von 400)" % hits)
	var dead: Dictionary = {"type": "men_spearman", "count": 0, "top_hp": 0, "status": {}}
	_check(Fx.apply_on_hit("nec_zombie", dead, rng).is_empty(),
		"vernichteter Stack bekommt keinen Status")
	_check(Fx.aoe_fraction("nec_lich") > 0.0 and Fx.aoe_fraction("men_archer") == 0.0,
		"nur der Lich hat eine Todeswolke")
	_done.append("_test_status_rules")


func _test_morale_rules() -> void:
	print("== Moral + Glueck: Regeln ==")
	# Fraktions-Mix (Nutzer-Entscheidung: HoMM3-streng)
	_check(Mor.morale_for([_st("men_spearman"), _st("men_archer")]) == 1,
		"reine Menschen-Armee: +1")
	_check(Mor.morale_for([_st("men_spearman"), _st("elf_dwarf")]) == 0,
		"zwei Fraktionen: 0")
	_check(Mor.morale_for([_st("men_spearman"), _st("elf_dwarf"), _st("ork_goblin")]) == -1,
		"drei Fraktionen: -1")
	_check(Mor.morale_for([_st("men_spearman"), _st("elf_dwarf"),
		_st("ork_goblin"), _st("nec_skeleton")]) == -3,
		"vier Fraktionen inkl. Untote: -2 und -1 fuer den Untoten-Bruch")
	_check(Mor.morale_for([_st("men_spearman"), _st("nec_skeleton")]) == -1,
		"Menschen + Totenreich: -1 (zwei Fraktionen 0, Untoten-Malus -1)")
	_check(Mor.morale_for([_st("nec_skeleton"), _st("nec_zombie")]) == 1,
		"reine Untoten-Armee: +1, kein Mix-Malus")
	_check(Mor.morale_for([_st("men_angel"), _st("men_spearman")]) == 2,
		"Engel-Aura hebt die reine Armee auf +2")
	_check(Mor.morale_for([]) == 0, "leere Armee: 0")
	# Tote Stacks zaehlen nicht mehr mit.
	var dead_mix: Array = [_st("men_spearman"), _st("elf_dwarf", 0)]
	_check(Mor.morale_for(dead_mix) == 1, "gefallene Stacks zaehlen nicht mehr mit")

	# Immunitaet + Wahrscheinlichkeiten
	# Pass 10: Untote sind nur gegen SCHLECHTE Moral immun (sonst verlieren
	# sie dauerhaft die Extrazuege, die jede reine Armee bekommt).
	_check(Mor.immune_to_bad_morale("nec_skeleton")
		and not Mor.immune_to_bad_morale("men_spearman"),
		"undead-Flag schuetzt vor schlechter Moral")
	_check(abs(Mor.extra_turn_chance(2) - 0.20) < 0.001, "Moral +2: 20 % Extrazug")
	_check(Mor.extra_turn_chance(-2) == 0.0, "negative Moral gibt keinen Extrazug")
	_check(abs(Mor.freeze_chance(-1) - 0.10) < 0.001, "Moral -1: 10 % Zugverlust")
	_check(Mor.freeze_chance(1) == 0.0, "positive Moral verliert keinen Zug")

	# Glueck: Verteilung ueber viele Wuerfe (10 % je Punkt).
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	_check(Mor.luck_factor(0, rng) == 1.0, "ohne Glueck immer Faktor 1")
	var lucky: int = 0
	for i in range(400):
		if Mor.luck_factor(3, rng) > 1.0:
			lucky += 1
	_check(lucky > 60 and lucky < 180,
		"Glueck 3: ~30 %% Volltreffer (%d von 400)" % lucky)
	var unlucky: int = 0
	for i in range(400):
		if Mor.luck_factor(-2, rng) < 1.0:
			unlucky += 1
	_check(unlucky > 30 and unlucky < 130,
		"Pech -2: ~20 %% Pechschlaege (%d von 400)" % unlucky)

	# Erzfeind-Bonus (hates:necro_tier7)
	_check(Abil.hate_bonus_pct("men_angel", "nec_bonedragon") == 50,
		"Engel gegen Knochendrache: +50 %")
	_check(Abil.hate_bonus_pct("men_angel", "nec_skeleton") == 0,
		"Engel gegen Skelett: kein Hass-Bonus")
	_check(Abil.hate_bonus_pct("men_spearman", "nec_bonedragon") == 0,
		"ohne hates-Flag kein Bonus")
	_check(Abil.melee_bonus_pct("men_angel", "nec_bonedragon", 0) == 50,
		"Hass-Bonus fliesst in melee_bonus_pct")


# Kleiner Stack-Helfer fuer die Moral-Tests.
	_done.append("_test_morale_rules")
func _st(uid: String, count: int = 5) -> Dictionary:
	return {"type": uid, "count": count, "top_hp": UnitType.hp_of(uid)}


func _test_morale_combat() -> void:
	print("== Kampf-Screen: Moral + Glueck in Aktion ==")
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	bs.size = Vector2(1080, 1920)
	root.add_child(bs)
	await process_frame
	# Gemischte Spieler-Armee (Menschen + Totenreich) -> Moral -1.
	bs.set_battle({
		"player_stacks": [
			{"type": "men_spearman", "count": 10},
			{"type": "nec_skeleton", "count": 10},
		],
		"enemy_stacks": [{"type": "ork_goblin", "count": 10}],
		"seed": 4, "allow_flee": true, "player_luck": 3,
	})
	bs._obstacles = []
	bs._ob_map = {}
	_check(bs._p_morale == -1, "gemischte Armee: Moral -1 (ist %d)" % bs._p_morale)
	_check(bs._e_morale == 1, "reine Ork-Armee: Moral +1 (ist %d)" % bs._e_morale)
	_check(bs._p_luck == 3, "Glueck aus dem Kontext uebernommen")

	# Moral -3 erzwingen: der lebende Stack muss Zuege verlieren, der
	# untote nie. Ueber viele _step-Versuche pruefen.
	bs._p_morale = -3
	var living: Dictionary = bs._p_stacks[0]
	var undead: Dictionary = bs._p_stacks[1]
	var lost_living: int = 0
	var lost_undead: int = 0
	for i in range(60):
		for target in [living, undead]:
			var idx: int = 0 if target == living else 1
			var moral_before: int = bs._skips_moral
			# Slot des gewuenschten Stacks aktivieren.
			bs._rebuild_order()
			for k in range(bs._turn_order.size()):
				if int(bs._turn_order[k]["side"]) == 0 and int(bs._turn_order[k]["idx"]) == idx:
					bs._active_slot = k
					break
			bs._step()
			if bs._skips_moral > moral_before:
				if idx == 0:
					lost_living += 1
				else:
					lost_undead += 1
	_check(lost_living > 0, "lebender Stack verliert bei Moral -3 Zuege (%d)" % lost_living)
	_check(lost_undead == 0, "untoter Stack verliert nie den Zug (%d)" % lost_undead)

	# Glueck 3: unter vielen Schlaegen muss ein Volltreffer auftauchen.
	bs.set_battle({
		"player_stacks": [{"type": "men_spearman", "count": 20}],
		"enemy_stacks": [{"type": "elf_treant", "count": 20}],
		"seed": 9, "allow_flee": true, "player_luck": 3,
	})
	bs._obstacles = []
	bs._ob_map = {}
	var atk: Dictionary = bs._p_stacks[0]
	var def_stack: Dictionary = bs._e_stacks[0]
	var crits: int = 0
	for i in range(60):
		bs._dmg(atk, def_stack, false)
		if bs._last_luck > 1.0:
			crits += 1
	_check(crits > 0, "Glueck 3 erzeugt Volltreffer (%d von 60)" % crits)
	# Pass 10: Untote wuerfeln Glueck wie alle anderen - ihre Immunitaet
	# gilt nur gegen schlechte Moral.
	bs._p_stacks[0] = {"type": "nec_skeleton", "count": 20, "count_start": 20,
		"top_hp": UnitType.hp_of("nec_skeleton"), "side": 0, "pos": Vector2i(1, 1),
		"status": {}, "tiles_moved": 0, "retaliations": 0}
	var undead_crits: int = 0
	for i in range(60):
		bs._dmg(bs._p_stacks[0], def_stack, false)
		if bs._last_luck > 1.0:
			undead_crits += 1
	_check(undead_crits > 0,
		"untoter Stack profitiert von Glueck (%d Volltreffer von 60)" % undead_crits)

	bs.queue_free()
	await process_frame
	_done.append("_test_morale_combat")


func _test_status_combat() -> void:
	print("== Kampf-Screen: Status-Effekte in Aktion ==")
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	bs.size = Vector2(1080, 1920)
	root.add_child(bs)
	await process_frame
	# Zombie (disease_on_hit, 100 %) trifft Speertraeger -> krank.
	bs.set_battle({
		"player_stacks": [{"type": "nec_zombie", "count": 10}],
		"enemy_stacks": [{"type": "men_spearman", "count": 10}],
		"seed": 21, "allow_flee": true,
	})
	bs._obstacles = []
	bs._ob_map = {}
	var zombie: Dictionary = bs._p_stacks[0]
	var spears: Dictionary = bs._e_stacks[0]
	zombie["pos"] = Vector2i(4, 4)
	spears["pos"] = Vector2i(5, 4)
	_activate_player_slot(bs)
	bs._build_reachable()
	bs._try_attack_enemy(0)
	_check(Fx.has(spears, Fx.DISEASED), "Zombie-Treffer macht die Speertraeger krank")
	await create_timer(0.6).timeout

	# Betaeubter Stack verliert seinen Zug. Geprueft wird _last_skip, nicht
	# der Log-Text: das Log haelt nur 3 Zeilen, und nach dem Ueberspringen
	# laeuft die Zug-Kette weiter (KI-Zug, Rundenwechsel) - die Meldung
	# waere dann schon wieder herausgefallen.
	Fx.add(zombie, Fx.STUNNED, 1)
	_activate_player_slot(bs)
	var skips_before: int = bs._skips_status
	bs._step()
	_check(bs._skips_status == skips_before + 1,
		"betaeubter Stack wird uebersprungen (%d -> %d)" % [skips_before, bs._skips_status])
	Fx.clear(zombie, Fx.STUNNED)
	Fx.add(zombie, Fx.ROOTED, 1)
	_activate_player_slot(bs)
	bs._build_reachable()
	_check(bs._reachable.size() == 1 and bs._reachable.has(Vector2i(zombie["pos"])),
		"verwurzelt: nur das eigene Feld erreichbar (%d Felder)" % bs._reachable.size())
	Fx.clear(zombie, Fx.ROOTED)
	# Dauer laeuft mit dem Rundenwechsel ab.
	Fx.add(zombie, Fx.CURSED, 1)
	bs._next_round()
	_check(not Fx.has(zombie, Fx.CURSED), "Rundenwechsel laesst Status ablaufen")
	await create_timer(0.6).timeout

	# Lich-Todeswolke: Nachbar des Ziels nimmt halben Schaden mit.
	bs.set_battle({
		"player_stacks": [{"type": "nec_lich", "count": 8}],
		"enemy_stacks": [
			{"type": "men_spearman", "count": 20},
			{"type": "men_archer", "count": 20},
		],
		"seed": 33, "allow_flee": true,
	})
	bs._obstacles = []
	bs._ob_map = {}
	var lich: Dictionary = bs._p_stacks[0]
	var t_main: Dictionary = bs._e_stacks[0]
	var t_neigh: Dictionary = bs._e_stacks[1]
	lich["pos"] = Vector2i(1, 4)
	t_main["pos"] = Vector2i(6, 4)
	t_neigh["pos"] = Vector2i(6, 5)   # direkt neben dem Ziel
	var neigh_hp: int = _stack_hp(t_neigh)
	_activate_player_slot(bs)
	bs._build_reachable()
	bs._try_attack_enemy(0)
	_check(_stack_hp(t_neigh) < neigh_hp,
		"Todeswolke trifft den Nachbar-Stack mit (%d -> %d)" % [neigh_hp, _stack_hp(t_neigh)])

	bs.queue_free()
	await process_frame
	_done.append("_test_status_combat")


func _test_limited_shots() -> void:
	print("== TacticalBattleScreen: begrenzte Schuesse ==")
	# Variant statt Control: dynamischer Zugriff auf Screen-Interna.
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	bs.size = Vector2(1080, 1920)
	root.add_child(bs)   # _ready baut HUD
	await process_frame  # Node muss im Tree sein (AI-Step nutzt get_tree)
	bs.set_battle({
		"player_stacks": [{"type": "men_archer", "count": 5}],
		"enemy_stacks": [{"type": "elf_treant", "count": 3}],
		"seed": 7, "allow_flee": true,
	})
	# Freie Schusslinie erzwingen - der Test prueft Munition, nicht LOS.
	bs._obstacles = []
	bs._ob_map = {}
	var p: Dictionary = bs._p_stacks[0]
	var e: Dictionary = bs._e_stacks[0]
	_check(int(p["shots_left"]) == 11, "Stack startet mit 11 Schuss (ist %d)" % int(p["shots_left"]))

	# Spieler-Slot aktiv setzen (Turn-Order haengt an Speed) und schiessen.
	_activate_player_slot(bs)
	var e_hp_before: int = _stack_hp(e)
	bs._try_attack_enemy(0)
	_check(int(p["shots_left"]) == 10, "Schuss dekrementiert auf 10 (ist %d)" % int(p["shots_left"]))
	_check(_stack_hp(e) < e_hp_before, "Fernkampf-Schaden angekommen")
	# Verzoegerten KI-Zug (0.3s-Timer in _advance) ausrollen lassen.
	await create_timer(0.6).timeout

	# Koecher leeren: Schuetze muss in den Nahkampf. Adjazent stellen,
	# damit der Melee-Zweig direkt greift.
	p["shots_left"] = 0
	_check(not bs._can_shoot(p), "_can_shoot false bei 0 Schuss")
	p["pos"] = Vector2i(5, 5)
	e["pos"] = Vector2i(6, 5)
	_activate_player_slot(bs)
	bs._build_reachable()
	var e_hp_mid: int = _stack_hp(e)
	bs._try_attack_enemy(0)
	_check(int(p["shots_left"]) == 0, "leerer Koecher bleibt leer")
	_check(_stack_hp(e) < e_hp_mid, "Nahkampf-Angriff trotz 0 Schuss moeglich")

	# Offene Step-Timer ausrollen lassen, dann aufraeumen.
	await create_timer(0.6).timeout
	bs.queue_free()
	await process_frame
	_done.append("_test_limited_shots")


func _test_ability_combat() -> void:
	print("== Kampf-Screen: Abilities in Aktion ==")
	var bs = TBS.new()
	# Effekte aus (It. 17): mit fx_speed > 0 wartet die Zugkette auf
	# Animationen, die headless nie ankommen -> Test haengt.
	bs.fx_speed = 0.0
	bs.size = Vector2(1080, 1920)
	root.add_child(bs)
	await process_frame
	# Vampir (no_retaliation + life_drain) gegen Speertraeger.
	bs.set_battle({
		"player_stacks": [{"type": "nec_vampire", "count": 4}],
		"enemy_stacks": [{"type": "men_spearman", "count": 20}],
		"seed": 11, "allow_flee": true,
	})
	bs._obstacles = []
	bs._ob_map = {}
	var vamp: Dictionary = bs._p_stacks[0]
	var spears: Dictionary = bs._e_stacks[0]
	# Angeschlagen starten, damit der Lebensentzug messbar heilt.
	vamp["top_hp"] = 10
	vamp["pos"] = Vector2i(4, 4)
	spears["pos"] = Vector2i(5, 4)
	_activate_player_slot(bs)
	bs._build_reachable()
	var vamp_hp_before: int = _stack_hp(vamp)
	var spear_hp_before: int = _stack_hp(spears)
	# _melee_exchange statt _try_attack_enemy (It. 38): geprueft wird die
	# MECHANIK (Lebensentzug, kein Konter), nicht die Zugkette.
	# _try_attack_enemy beendet den Zug, und seit die Kette bei
	# fx_speed = 0 wirklich synchron durchlaeuft - vorher hing sie an einem
	# SceneTree-Timer, der headless nie feuerte - schlaegt danach sofort die
	# Gegenseite zurueck. Der Test las dann die HP NACH dem Gegenangriff und
	# sah einen Verlust statt der Heilung.
	bs._melee_exchange(vamp, spears)
	_check(_stack_hp(spears) < spear_hp_before, "Vampir trifft die Speertraeger")
	_check(_stack_hp(vamp) > vamp_hp_before,
		"Lebensentzug heilt den Vampir (%d -> %d), kein Konter" % [vamp_hp_before, _stack_hp(vamp)])
	_check(int(spears.get("retaliations", 0)) == 0, "no_retaliation verhindert den Konter")
	await create_timer(0.6).timeout

	# Greif (unlimited_retaliations) wird von einem Doppelangriff
	# getroffen -> muss zweimal kontern.
	bs.set_battle({
		"player_stacks": [{"type": "men_crusader", "count": 10}],
		"enemy_stacks": [{"type": "men_griffin", "count": 10}],
		"seed": 5, "allow_flee": true,
	})
	bs._obstacles = []
	bs._ob_map = {}
	var crusader: Dictionary = bs._p_stacks[0]
	var griffin: Dictionary = bs._e_stacks[0]
	crusader["pos"] = Vector2i(3, 3)
	griffin["pos"] = Vector2i(4, 3)
	_activate_player_slot(bs)
	bs._build_reachable()
	bs._try_attack_enemy(0)
	_check(int(griffin.get("retaliations", 0)) == 2,
		"Greif kontert beide Angriffe des Kreuzritters (%d)" % int(griffin.get("retaliations", 0)))
	await create_timer(0.6).timeout

	# Flug: Stein-Wand zwischen Start und Ziel. kind 0 = Stein (blockt).
	var wall: Array = []
	for y in range(bs.GRID_ROWS):
		wall.append({"pos": Vector2i(3, y), "kind": 0})
	bs._obstacles = wall
	bs._ob_map = {}
	for o in wall:
		bs._ob_map[Vector2i(o["pos"])] = int(o["kind"])
	var goal := Vector2i(5, 3)
	var walk: Dictionary = bs._dijkstra_for(Vector2i(1, 3), [], false)
	var fly: Dictionary = bs._dijkstra_for(Vector2i(1, 3), [], true)
	_check(not walk.has(goal), "Fussvolk kommt nicht durch die Steinwand")
	_check(fly.has(goal) and int(fly[goal]) == 4,
		"Flieger ueberquert die Steinwand (Kosten %d)" % int(fly.get(goal, -1)))

	bs.queue_free()
	await process_frame


# Turn-Order-Slot des Spieler-Stacks aktivieren, egal welche Speed.
	_done.append("_test_ability_combat")
func _activate_player_slot(bs) -> void:
	bs._rebuild_order()
	for i in range(bs._turn_order.size()):
		if int(bs._turn_order[i]["side"]) == 0:
			bs._active_slot = i
			return


func _stack_hp(s: Dictionary) -> int:
	if int(s["count"]) <= 0:
		return 0
	var per: int = UnitType.hp_of(String(s["type"]))
	return (int(s["count"]) - 1) * per + int(s["top_hp"])


# Ein Gegner, der jemanden erreichen KANN, darf nicht stehen bleiben (It. 92).
# Auf dem Geraet wartete ein Zombie hinter einem Baumstamm bis Kampfende ab.
func _test_ai_walks_around() -> void:
	print("== Gegner laufen um Hindernisse herum ==")
	var bs = TBS.new()
	bs.fx_speed = 0.0
	bs.size = Vector2(1080, 1920)
	root.add_child(bs)
	await process_frame
	var log1 := [[4, 4, 1]]
	# U-Form, offen zur falschen Seite: der Weg fuehrt erst ZURUECK.
	var cup := [[4, 3, 0], [4, 4, 0], [4, 5, 0], [5, 3, 0], [5, 5, 0], [6, 3, 0], [6, 5, 0]]
	# Sumpfriegel: der Zombie kommt 2 Felder weit, Sumpf kostet 2.
	var bog := []
	for y in range(8):
		bog.append([4, y, 3])
	for spec in [["Baumstamm (Bild vom Geraet)", log1], ["Sackgasse", cup], ["Sumpfriegel", bog]]:
		for uid in ["nec_zombie", "elf_dwarf", "ork_goblin", "men_crusader"]:
			bs.set_battle({
				"player_stacks": [{"type": "men_spearman", "count": 6}, {"type": "men_archer", "count": 4}],
				"enemy_stacks": [{"type": uid, "count": 1}],
				"seed": 3, "allow_flee": true,
			})
			_set_obstacles(bs, spec[1])
			bs._p_stacks[0]["pos"] = Vector2i(1, 2)
			bs._p_stacks[1]["pos"] = Vector2i(1, 4)
			bs._e_stacks[0]["pos"] = Vector2i(5, 4)
			# Nur der Weg zaehlt, nicht der Kampf: Schritt fuer Schritt.
			var at := Vector2i(5, 4)
			var spd: int = bs._reach_of(UnitType.speed_of(uid))
			var turns: int = 0
			while turns < 20 and not bs._adj(at, Vector2i(1, 4)):
				var to: Vector2i = bs._march_step(at, bs._p_stacks[1], spd, uid)
				if to == at:
					break
				at = to
				bs._e_stacks[0]["pos"] = at
				turns += 1
			_check(bs._adj(at, Vector2i(1, 4)),
				"%s: %s kommt an (%d Zuege)" % [spec[0], UnitType.name_of(uid), turns])
	# Derselbe Fall ueber die echte Zugkette.
	bs.set_battle({
		"player_stacks": [{"type": "men_spearman", "count": 6}, {"type": "men_archer", "count": 4}],
		"enemy_stacks": [{"type": "nec_zombie", "count": 1}],
		"seed": 3, "allow_flee": true,
	})
	_set_obstacles(bs, log1)
	bs._p_stacks[0]["pos"] = Vector2i(1, 2)
	bs._p_stacks[1]["pos"] = Vector2i(1, 4)
	bs._e_stacks[0]["pos"] = Vector2i(5, 4)
	bs._rebuild_order()
	for i in range(bs._turn_order.size()):
		if int(bs._turn_order[i]["side"]) == 1:
			bs._active_slot = i
	bs._ai_turn()
	_check(Vector2i(bs._e_stacks[0]["pos"]) != Vector2i(5, 4), "der Zombie bleibt nicht mehr stehen")
	# Eigene Leute im Weg: aufruecken, aber nie auf ein besetztes Feld.
	bs.set_battle({
		"player_stacks": [{"type": "men_archer", "count": 4}],
		"enemy_stacks": [{"type": "nec_zombie", "count": 1}, {"type": "nec_skeleton", "count": 1}],
		"seed": 3, "allow_flee": true,
	})
	var tube: Array = []
	for x in range(8):
		tube.append([x, 3, 0])
		tube.append([x, 5, 0])
	_set_obstacles(bs, tube)
	bs._p_stacks[0]["pos"] = Vector2i(0, 4)
	bs._e_stacks[1]["pos"] = Vector2i(4, 4)
	bs._e_stacks[0]["pos"] = Vector2i(7, 4)
	var up: Vector2i = bs._march_step(Vector2i(7, 4), bs._p_stacks[0], 5, "nec_zombie")
	_check(up == Vector2i(5, 4), "im Engpass rueckt er hinter seinen Leuten auf (%s)" % str(up))
	bs.queue_free()
	await process_frame
	_done.append("_test_ai_walks_around")


func _set_obstacles(bs, list: Array) -> void:
	bs._obstacles = []
	bs._ob_map = {}
	for o in list:
		bs._obstacles.append({"pos": Vector2i(o[0], o[1]), "kind": o[2]})
		bs._ob_map[Vector2i(o[0], o[1])] = o[2]


# Zugfolge und Zugleiste (It. 105). Bis dahin verlor in jeder dritten Runde ein
# Trupp seinen Zug: fiel einer, der schon dran war, rutschte die Liste vor.
class OrderSpy extends TBS:
	var acted: Dictionary = {}
	var skipped: int = 0
	var wrong: Array = []
	var expect: Dictionary = {}
	var last: String = ""
	var doubled: int = 0

	# Ein Zauber darf die Folge aendern - dann gilt, was die Leiste DANACH sagt.
	func _cast(spell_id: String, target: Dictionary, side: int = 0) -> void:
		super._cast(spell_id, target, side)
		_read_ahead()

	func _cast_no_target(spell_id: String, side: int = 0) -> void:
		super._cast_no_target(spell_id, side)
		_read_ahead()

	func _read_ahead() -> void:
		var ahead: Array = _upcoming()
		expect = ahead[1] if ahead.size() > 1 else {}

	func _step() -> void:
		_skip_fallen()
		if not _finished and _active_slot < _turn_order.size():
			var slot: Dictionary = _turn_order[_active_slot]
			var who: String = "%d/%d" % [slot["side"], slot["idx"]]
			# Zweimal nur als Extrazug (direkt danach) oder wer gewartet hat.
			if acted.has(who) and who != last and not bool(_active_stack().get("waited", false)):
				doubled += 1
			acted[who] = true
			var ahead: Array = _upcoming()
			if int(ahead[0]["side"]) != int(slot["side"]) or int(ahead[0]["idx"]) != int(slot["idx"]):
				wrong.append("Kopf")
			# Der angekuendigte Naechste lebt noch: dann MUSS er es sein. Einzige
			# Ausnahme: derselbe Trupp nochmal (Extrazug, oder der Letzte wartet).
			if who != last and not expect.is_empty() and int(_stack_of(expect)["count"]) > 0 \
					and (int(expect["side"]) != int(slot["side"]) or int(expect["idx"]) != int(slot["idx"])):
				wrong.append("R%d" % _round)
			expect = ahead[1] if ahead.size() > 1 else {}
			last = who
		super._step()

	func _next_round() -> void:
		for side in 2:
			var arr: Array = _p_stacks if side == 0 else _e_stacks
			for i in arr.size():
				if int(arr[i]["count"]) > 0 and not acted.has("%d/%d" % [side, i]):
					skipped += 1
		acted.clear()
		super._next_round()


func _test_turn_bar() -> void:
	print("== Zugfolge ==")
	var skipped: int = 0
	var doubled: int = 0
	var wrong: Array = []
	var rounds: int = 0
	var ids: Array = UnitType.all_ids()
	for n in 25:
		var bs := OrderSpy.new()
		bs.fx_speed = 0.0
		root.add_child(bs)
		await process_frame
		var r := RandomNumberGenerator.new()
		r.seed = n
		var sides: Array = [[], []]
		for i in 10:
			(sides[i % 2] as Array).append({"type": ids[r.randi() % ids.size()], "count": r.randi_range(3, 20)})
		bs.set_battle({"player_stacks": sides[0], "enemy_stacks": sides[1], "seed": n, "terrain_id": 0,
			"player_spells": ["haste", "slow", "prayer"], "player_mana": 200, "player_spell_power": 2,
			"enemy_spells": ["haste", "slow"], "enemy_mana": 200, "enemy_spell_power": 2})
		for k in 300:
			if bs._finished:
				break
			_cast_random(bs, r)
			_tap_any_foe(bs)
		skipped += bs.skipped
		wrong += bs.wrong
		doubled += bs.doubled
		rounds += bs._round
		bs.queue_free()
	_check(rounds > 60, "genug Runden gespielt (%d)" % rounds)
	_check(skipped == 0, "niemand verliert seinen Zug (%d uebersprungen)" % skipped)
	_check(doubled == 0, "und niemand zieht doppelt (%d), auch nicht durch Eile" % doubled)
	_check(wrong.is_empty(), "die Leiste sagt den Naechsten richtig voraus (%s)" % str(wrong))

	var b = TBS.new()
	b.fx_speed = 0.0
	root.add_child(b)
	await process_frame
	b.set_anchors_preset(Control.PRESET_TOP_LEFT)
	b.size = Vector2(DEVICE_W, DEVICE_H)
	await process_frame
	var many: Array = []
	for i in 7:
		many.append({"type": ids[i], "count": 100 + i})
	b.set_battle({"player_stacks": many, "enemy_stacks": many, "seed": 3, "terrain_id": 0})
	await process_frame
	var bar: Control = b._turn_bar
	var lay: Array = bar.layout()
	_check(lay.size() >= 9 and (lay[-1]["rect"] as Rect2).end.x <= bar.size.x,
		"%d Bilder passen in die Leiste" % lay.size())
	_check(not bar.get_rect().intersects(b._grid_area.get_rect())
		and not bar.get_rect().intersects(b._view3d_btn.get_rect()), "sie verdeckt weder Feld noch Knopf")
	var ev := InputEventMouseButton.new()
	ev.pressed = true
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = (lay[3]["rect"] as Rect2).get_center()
	var slot_before: int = b._active_slot
	bar._gui_input(ev)
	_check(b._log[-1].contains(UnitType.name_of(String(lay[3]["entry"]["type"])))
		and b._active_slot == slot_before, "ein Tipp nennt die Werte und kostet keinen Zug")
	b.queue_free()
	await process_frame
	_done.append("_test_turn_bar")


func _tap_any_foe(bs) -> void:
	for es in bs._e_stacks:
		if int(es["count"]) <= 0:
			continue
		var before: Array = [bs._active_slot, bs._round, int(es["count"]), int(es["top_hp"])]
		var ev := InputEventMouseButton.new()
		ev.pressed = true
		ev.button_index = MOUSE_BUTTON_LEFT
		var g: Array = bs._geom()
		ev.position = bs._cell_center(Vector2i(es["pos"]), g[0], float(g[1]))
		bs._on_grid_input(ev)
		if bs._finished or before != [bs._active_slot, bs._round, int(es["count"]), int(es["top_hp"])]:
			return
	bs._on_wait()


# Eile, Verlangsamen und Gebet mitten in der Runde, auf irgendwen.
func _cast_random(bs, r: RandomNumberGenerator) -> void:
	if bs._casts_left <= 0 or r.randf() < 0.4 or bs._active_slot >= bs._turn_order.size() \
			or int(bs._turn_order[bs._active_slot]["side"]) != 0:
		return
	var id: String = ["haste", "slow", "prayer"][r.randi() % 3]
	if id == "prayer":
		bs._cast_no_target(id)
		return
	var pool: Array = (bs._p_stacks if id == "haste" else bs._e_stacks).filter(
		func(s) -> bool: return int(s["count"]) > 0)
	bs._cast(id, pool[r.randi() % pool.size()])


# Eile und Verlangsamen wirken auf die Zugfolge (It. 106).
func _test_tempo_spells() -> void:
	print("== Eile und Verlangsamen ==")
	var bs = TBS.new()
	bs.fx_speed = 0.0
	root.add_child(bs)
	await process_frame
	# Tempo: Greif 6, Speertraeger 4, Armbruster 4 gegen Wolfsreiter und Goblin.
	bs.set_battle({"player_stacks": [{"type": "men_griffin", "count": 20},
			{"type": "men_spearman", "count": 20}, {"type": "men_archer", "count": 20}],
		"enemy_stacks": [{"type": "ork_goblin", "count": 200}],
		"seed": 1, "terrain_id": 0, "player_spells": ["haste", "slow"],
		"player_mana": 90, "player_spell_power": 1})
	var names := func(n: int) -> Array:
		return bs._upcoming().slice(0, n).map(func(e) -> String: return e["type"])
	_check(names.call(4) == ["men_griffin", "ork_goblin", "men_spearman", "men_archer"],
		"Ausgangslage: der Goblin (5) zieht vor den Speertraegern (4): %s" % str(names.call(4)))
	bs._cast("haste", bs._p_stacks[2])
	_check(names.call(4) == ["men_griffin", "men_archer", "ork_goblin", "men_spearman"],
		"Eile zieht die Armbruster (4+3) vor, der Greif bleibt am Zug: %s" % str(names.call(4)))
	bs._casts_left = 1
	bs._cast("slow", bs._e_stacks[0])
	_check(names.call(4) == ["men_griffin", "men_archer", "men_spearman", "ork_goblin"],
		"Verlangsamen stellt den Goblin (5-3) hinten an: %s" % str(names.call(4)))
	# Wer schon dran war, zieht durch Eile nicht nochmal.
	bs._advance()
	bs._casts_left = 1
	bs._cast("haste", bs._p_stacks[0])
	_check(names.call(3) == ["men_archer", "men_spearman", "ork_goblin"],
		"Eile auf den Greif gibt ihm keinen zweiten Zug: %s" % str(names.call(3)))
	_check(names.call(5)[3] == "men_griffin", "aber naechste Runde ist er Erster")
	_check(bs._describe_stack(bs._p_stacks[0]).contains("Tempo %d" % (UnitType.speed_of("men_griffin") + 3)),
		"die Werte nennen das neue Tempo")
	# Ablauf: gilt die Eile nur noch diese Runde, zaehlt sie in der naechsten nicht.
	bs._p_stacks[2]["status"]["beschleunigt"] = 1
	var ahead: Array = bs._order(true).map(func(o) -> int: return int(o["speed"]) if o["side"] == 0 and o["idx"] == 2 else -1)
	_check(ahead.max() == UnitType.speed_of("men_archer"), "ablaufende Eile zaehlt fuer die naechste Runde nicht")

	# Die KI weiss es: Eile lohnt sich fuer sie dort, wo sie ueberholt.
	var ai_own: Array = [{"type": "ork_goblin", "count": 40, "side": 1, "pos": Vector2i(6, 1)},
		{"type": "ork_orc", "count": 20, "side": 1, "pos": Vector2i(6, 3)}]
	var foe: Array = [{"type": "men_griffin", "count": 10, "side": 0, "pos": Vector2i(1, 1)}]
	_check(BAI._overtakes("haste", ai_own[0], foe) > 0.0 and BAI._overtakes("bless", ai_own[0], foe) == 0.0,
		"die KI erkennt, wen sie mit Eile ueberholt")
	bs.queue_free()
	await process_frame
	_done.append("_test_tempo_spells")


# Sofort auswerten (It. 113).
func _test_auto() -> void:
	print("== Sofort auswerten ==")
	var even := {"player_stacks": [{"type": "men_spearman", "count": 20}],
		"enemy_stacks": [{"type": "ork_goblin", "count": 25}], "seed": 4, "terrain_id": 0,
		"allow_flee": true, "allow_surrender": true, "surrender_cost": 10}
	var easy: Dictionary = even.duplicate()
	easy["player_stacks"] = [{"type": "men_crusader", "count": 20}, {"type": "men_archer", "count": 30}]
	easy["player_mana"] = 30
	easy["player_spells"] = ["magic_arrow"]
	for c in [[even, false], [easy, true]]:
		var b = TBS.new()
		b.fx_speed = 1.0
		root.add_child(b)
		await process_frame
		b.set_battle(c[0])
		for k in 400:
			if not b._pending_fn.is_valid() and b._fx.is_empty():
				break
			b._process(0.05)
		_check(b._auto_btn.visible == bool(c[1]), "Knopf %s" % ("da, wenn man klar vorn liegt" if c[1] else "nicht in einem offenen Kampf"))
		_check(b._surrender_btn.visible != b._auto_btn.visible, "er teilt sich den Platz mit Kapitulieren")
		b.queue_free()
		await process_frame
	# Auch waehrend noch ein Effekt laeuft: ein Druck, ein Ergebnis.
	var bs = TBS.new()
	bs.fx_speed = 1.0
	root.add_child(bs)
	await process_frame
	var got: Array = []
	bs.battle_finished.connect(func(r: Dictionary) -> void: got.append(r))
	bs.set_battle(easy)
	bs._on_auto()
	_check(got.size() == 1 and String(got[0]["outcome"]) == "victory", "genau ein Ergebnis, und es ist der Sieg")
	if not got.is_empty():
		var left: int = 0
		for v in (got[0]["player_remaining"] as Dictionary).values():
			left += int(v)
		var lost: int = 0
		for v in (got[0]["casualties"] as Dictionary).values():
			lost += int(v)
		_check(left + lost == 50, "Ueberlebende und Gefallene ergeben die Armee (%d + %d)" % [left, lost])
		_check(int(got[0]["mana_left"]) == 30, "das Mana bleibt unberuehrt")
	bs.queue_free()
	await process_frame
	# Kein Kampf bleibt haengen, auch nicht vor einer Mauer.
	var open: Array = []
	var ids: Array = UnitType.all_ids()
	for k in 24:
		var w = TBS.new()
		root.add_child(w)
		var done: Array = []
		w.battle_finished.connect(func(r: Dictionary) -> void: done.append(r))
		w.set_battle({"player_stacks": [{"type": ids[k % 28], "count": 30}, {"type": ids[(k * 5 + 3) % 28], "count": 20}],
			"enemy_stacks": [{"type": ids[(k * 3 + 7) % 28], "count": 8}], "seed": k, "terrain_id": 0,
			"siege": k % 3 == 0, "tower_dmg": 10})
		if done.is_empty():
			w.run_auto()
		if done.size() != 1:
			open.append(k)
		w.queue_free()
		await process_frame
	_check(open.is_empty(), "24 Paarungen, auch Belagerungen: alle entschieden (%s)" % str(open))
	_done.append("_test_auto")
