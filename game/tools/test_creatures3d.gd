extends SceneTree

# Headless-Tests fuer die raeumlichen Kreaturen und das Kampffeld (It. 54):
#
#   godot --headless --path game/ --script tools/test_creatures3d.gd
#
# WIE AUSSEHEN wird hier nicht geprueft - dafuer gibt es
# tools/preview_creatures3d.gd. Diese Suite haelt die Stellen fest, an
# denen etwas SCHIEF sein kann, ohne dass ein Bild es verraet:
#
#  * Eine Einheit ohne Modell faellt stumm aus (_fill kehrt einfach um).
#  * Ein Modell, dessen Ursprung nicht eingebacken ist, verliert seinen
#    Versatz beim Laden - Moench und Lich standen so bis zur Huefte im
#    Boden, und die Markierungsscheiben lagen 0.01 zu tief. Das eine sah
#    man, das andere nicht.
#  * Ein Modell breiter als eine Zelle ragt ins Nachbarfeld, und dann ist
#    nicht mehr zu sehen, wo die Einheit steht.
#  * Die Groesse erzaehlt die Stufe. Laeuft die Reihenfolge auseinander,
#    ist die Aussage falsch, aber das Bild sieht normal aus.

const Field := preload("res://scripts/ui/BattleField3D.gd")
const Scene3D := preload("res://scripts/ui/Scene3D.gd")

var _fails: int = 0
var _done: Array = []
var _f = null
var _units: Array = []


func _init() -> void:
	_units = _load_units()
	_f = Field.new()
	root.add_child(_f)
	await process_frame

	await _test_every_unit_has_a_model()
	await _test_stands_on_the_ground()
	await _test_fits_the_cell()
	await _test_size_tells_the_tier()
	await _test_instance_colors_enabled()
	await _test_field_places_everything()
	await _test_screen_integration()
	await _test_actors()
	await _test_last_blow()
	await _test_shot_timing()
	await _test_surfaces()

	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(),
		"jede Test-Funktion lief bis zum Ende durch (abgebrochen: %s)" % str(missing))

	print("")
	if _fails == 0:
		print("Kreaturen-3D-Tests: ALLE CHECKS GRUEN")
		quit(0)
	else:
		print("Kreaturen-3D-Tests: %d CHECK(S) ROT" % _fails)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _load_units() -> Array:
	var f := FileAccess.open("res://data/units.json", FileAccess.READ)
	return (JSON.parse_string(f.get_as_text()) as Dictionary)["units"] as Array


func _test_every_unit_has_a_model() -> void:
	print("== Jede Einheit aus units.json hat ein Modell ==")
	var missing: Array = []
	for u in _units:
		var id: String = String((u as Dictionary)["id"])
		if not _f._meshes.has(id):
			missing.append(id)
	_check(missing.is_empty(),
		"%d Einheiten, keine ohne Modell (fehlend: %s)" % [_units.size(), str(missing)])
	# Und die Gegenrichtung: ein Modell ohne Einheit ist eine Leiche im
	# glb, die niemand mehr aufraeumt.
	var ids: Dictionary = {}
	for u in _units:
		ids[String((u as Dictionary)["id"])] = true
	var orphan: Array = []
	for name in _f._meshes.keys():
		var n: String = String(name)
		if (n.begins_with("men_") or n.begins_with("elf_")
				or n.begins_with("nec_") or n.begins_with("ork_")) \
				and not ids.has(n):
			orphan.append(n)
	_check(orphan.is_empty(), "kein Modell ohne Einheit (%s)" % str(orphan))
	# Und die Hindernisse: jede Art, die BattleField3D nennen kann, muss
	# es geben. Ein fehlendes Modell faellt sonst stumm aus.
	var no_ob: Array = []
	for k in Field.OBSTACLE_MODEL.keys():
		if not _f._meshes.has(String(Field.OBSTACLE_MODEL[k])):
			no_ob.append(String(Field.OBSTACLE_MODEL[k]))
	if not _f._meshes.has("ob_wall_cracked"):
		no_ob.append("ob_wall_cracked")
	_check(no_ob.is_empty(), "jede Hindernisart hat ein Modell (%s)" % str(no_ob))
	_done.append("_test_every_unit_has_a_model")


func _test_stands_on_the_ground() -> void:
	print("== Jede Figur steht auf dem Boden ==")
	var bad: Array = []
	for u in _units:
		var id: String = String((u as Dictionary)["id"])
		if not _f._meshes.has(id):
			continue
		var a: AABB = (_f._meshes[id] as Mesh).get_aabb()
		# Das Gespenst schwebt ABSICHTLICH - es hat keine Beine, und auf
		# dem Boden stehend waere es ein Mann im Bettlaken. Genau deshalb
		# steht es hier namentlich und mit eigener Erwartung: eine stille
		# Ausnahme waere in beide Richtungen wertlos.
		var floats: bool = id == "nec_wight"
		var lo: float = 0.06 if floats else -0.02
		var hi: float = 0.14 if floats else 0.03
		if a.position.y < lo or a.position.y > hi:
			bad.append("%s (Unterkante %+.3f, erwartet %.2f..%.2f)"
				% [id, a.position.y, lo, hi])
	_check(bad.is_empty(),
		"jede Figur auf dem Boden, das Gespenst darueber (%s)" % str(bad))
	_done.append("_test_stands_on_the_ground")


# Die erlaubte Grundflaeche je Stufe kommt AUS DEM GENERATOR, nicht aus
# einer zweiten Tabelle hier. Eine Kopie waere genau die Doppelung, an der
# It. 36/37, It. 42 und It. 33 gescheitert sind: die Zahl wird woanders
# nachgebaut und driftet still auseinander. gen_city3d.py liest aus
# demselben Grund die Hofzahlen aus CityView3D.gd.
func _caps_from_generator() -> Dictionary:
	var out: Dictionary = {}
	var f := FileAccess.open("res://tools/gen_creatures.py", FileAccess.READ)
	if f == null:
		return out
	var txt: String = f.get_as_text()
	var i: int = txt.find("MAX_XY_BY_TIER")
	if i < 0:
		return out
	var j: int = txt.find("}", i)
	if j < 0:
		return out
	var body: String = txt.substr(i, j - i)
	var re := RegEx.new()
	re.compile("(\\d+)\\s*:\\s*([0-9.]+)")
	for m in re.search_all(body):
		out[int(m.get_string(1))] = float(m.get_string(2))
	return out


func _test_fits_the_cell() -> void:
	print("== Jede Figur bleibt auf ihrer Zelle ==")
	var caps: Dictionary = _caps_from_generator()
	_check(caps.size() == 7,
		"Grundflaechen-Tabelle aus gen_creatures.py gelesen (%d Stufen)"
		% caps.size())
	var over: Array = []
	for u in _units:
		var ud: Dictionary = u as Dictionary
		var id: String = String(ud["id"])
		if not _f._meshes.has(id):
			continue
		var cap: float = float(caps.get(int(ud["tier"]), 0.98)) * Scene3D.CELL
		var a: AABB = Scene3D.body_aabb(_f._meshes[id] as Mesh)
		if a.size.x > cap + 0.01 or a.size.z > cap + 0.01:
			over.append("%s (%.2f x %.2f, erlaubt %.2f)"
				% [id, a.size.x, a.size.z, cap])
	_check(over.is_empty(),
		"keine Figur breiter als ihre Stufe erlaubt (%s)" % str(over))
	_done.append("_test_fits_the_cell")


# Die Groesse IST die Stufenanzeige (in 2D uebernimmt das die Punktreihe am
# Sockel). Innerhalb einer Fraktion muss sie deshalb monoton wachsen.
#
# GEMESSEN WIRD DIE RAUMDIAGONALE des KOERPERS, nicht die Hoehe. Zubehoer
# (It. 111: Helmbusch, Banner, Stab) zaehlt nicht mit.
#
# Das stand hier schon vor It. 69 und war richtig: ein Vierbeiner ist lang
# statt hoch, ein Baum breit statt hoch - der Greif waere sonst "kleiner"
# als der Armbruster, ohne es zu sein.
#
# It. 69 hat den GENERATOR umgestellt (er normiert jetzt die Hoehe, nicht
# die Diagonale, weil in der Diagonale Breite und Tiefe mitsteckten und
# breite Wesen dadurch flach wurden). Ich habe daraufhin auch diesen Test
# auf die Hoehe umgestellt - und er war sofort rot, mit Recht: die
# Grundflaechen-Grenze drueckt breite Figuren unter ihre Stufenhoehe.
# Die Diagonale bleibt also das Mass fuer "wie gross ist das Wesen"; die
# Hoehe ist nur, woran der Generator skaliert.
func _test_size_tells_the_tier() -> void:
	print("== Groesse waechst mit der Stufe ==")
	var by_fac: Dictionary = {}
	for u in _units:
		var ud: Dictionary = u as Dictionary
		var id: String = String(ud["id"])
		if not _f._meshes.has(id):
			continue
		var fac: String = String(ud["faction"])
		if not by_fac.has(fac):
			by_fac[fac] = []
		(by_fac[fac] as Array).append({
			"tier": int(ud["tier"]), "id": id,
			"h": Scene3D.body_aabb(_f._meshes[id] as Mesh).size.length(),
		})
	for fac in by_fac.keys():
		var arr: Array = by_fac[fac]
		arr.sort_custom(func(a, b): return int(a["tier"]) < int(b["tier"]))
		var bad: Array = []
		for i in range(1, arr.size()):
			if float(arr[i]["h"]) <= float(arr[i - 1]["h"]) + 0.01:
				bad.append("%s (%.2f) nicht groesser als %s (%.2f)"
					% [arr[i]["id"], arr[i]["h"], arr[i - 1]["id"], arr[i - 1]["h"]])
		_check(bad.is_empty(), "%s: Stufe 1..7 wird durchgehend groesser (%s)"
			% [String(fac), str(bad)])
	_done.append("_test_size_tells_the_tier")


func _test_instance_colors_enabled() -> void:
	print("== Materialien nehmen die Instanzfarbe an ==")
	var off: Array = []
	for name in _f._meshes.keys():
		var m: Mesh = _f._meshes[String(name)] as Mesh
		for i in range(m.get_surface_count()):
			var mat := m.surface_get_material(i) as StandardMaterial3D
			if mat == null or not mat.vertex_color_use_as_albedo:
				off.append("%s[%d]" % [String(name), i])
	_check(off.is_empty(), "alle Materialien mit Instanzfarbe (aus: %s)" % str(off))
	_done.append("_test_instance_colors_enabled")


func _test_field_places_everything() -> void:
	print("== Das Kampffeld stellt auf, was der Kontext nennt ==")
	var stacks: Array = [
		{"pos": Vector2i(1, 2), "type": "men_spearman", "side": 0, "active": true},
		{"pos": Vector2i(1, 5), "type": "men_archer", "side": 0},
		{"pos": Vector2i(6, 2), "type": "ork_goblin", "side": 1},
	]
	_f.refresh({"cols": 8, "rows": 8, "terrain": 0, "seed": 3,
		# kind 0 ist der Stein (Obstacles.KIND), als Literal wie im
		# Kampfschirm - cross-class class_name-Referenzen sind im
		# Android-Export unzuverlaessig.
		"stacks": stacks, "obstacles": [{"pos": Vector2i(4, 4), "kind": 0}],
		"move": [Vector2i(2, 2), Vector2i(3, 2)], "targets": [Vector2i(6, 2)]})
	# BODEN (seit It. 73): EINE durchgehende Flaeche mit dem Heroes-4-Shader
	# statt 64 Kacheln plus Rand. Sie muss den ganzen Ausschnitt decken, den
	# die Kamera zeigt - sonst waeren wieder Teile des Bildes schwarz (It. 69).
	# Die Groesse kommt aus apron_rect(), derselben Rechnung wie in der Ansicht.
	var gnode: MeshInstance3D = _f.ground_node()
	_check(gnode != null, "es gibt eine Bodenflaeche")
	if gnode != null:
		var ar: Rect2i = _f.apron_rect(8, 8)
		var gsize: Vector2 = (gnode.mesh as PlaneMesh).size
		_check(gsize.x >= ar.size.x and gsize.y >= ar.size.y,
			"Boden deckt den sichtbaren Ausschnitt (%s gegen %s)"
			% [str(gsize), str(ar.size)])
		var mat := gnode.material_override as ShaderMaterial
		_check(mat != null and mat.get_shader_parameter("detail_a") != null,
			"Boden hat Shader und Strukturkarte")
	# Die alten Kacheln duerfen nicht mehr im Bild liegen - zwei Boeden
	# uebereinander streiten sich um die Tiefe (Z-Fight, It. 62/69).
	_check(_count("bt_grass") == 0, "keine Bodenkacheln mehr (%d)" % _count("bt_grass"))
	# AUSSTATTUNG: Gruppen aus Felsen und Bueschen stehen da, aber NIE auf
	# dem Brett - ausser Gras ist alles hoeher als ein Feld und saehe aus wie
	# ein Hindernis, das die Kampflogik gar nicht kennt.
	var props: Dictionary = _f._scatter_props(8, 8, 0, 3)
	var n_props := 0
	var on_board: Array = []
	for name in props.keys():
		for it in (props[name] as Array):
			n_props += 1
			var pos: Vector3 = (it as Dictionary)["pos"]
			if String(name).begins_with("grass_"):
				continue
			if _f.board_rect(8, 8).has_point(Vector2(pos.x, pos.z)):
				on_board.append("%s@%.1f,%.1f" % [name, pos.x, pos.z])
	_check(n_props > 60, "das Feld ist ausgestattet (%d Teile)" % n_props)
	_check(on_board.is_empty(), "nichts Hohes auf dem Brett (%s)" % str(on_board))
	# Dieselbe Eingabe, dieselbe Ausstattung: sonst springen die Bueche bei
	# jedem Neuzeichnen, und refresh laeuft waehrend Animationen staendig.
	_f._props_key = ""
	var again: Dictionary = _f._scatter_props(8, 8, 0, 3)
	_check(str(again.keys()) == str(props.keys()) and
		(again.get("grass_0", []) as Array).size() == (props.get("grass_0", []) as Array).size(),
		"Ausstattung ist bei gleichem Seed gleich")
	for s in stacks:
		var t: String = String((s as Dictionary)["type"])
		_check(_count(t) == 1, "%s steht einmal (%d)" % [t, _count(t)])
	_check(_count("ob_stone") == 1, "ein Hindernis (%d)" % _count("ob_stone"))
	# Seit It. 73: Ringe nur noch unter Einheiten, die Reichweite liegt als
	# durchscheinende Felder (wie in Heroes 4 die einzige sichtbare Spur des
	# Rasters). Drei Stapel -> zwei Ringe und die Scheibe des Trupps am Zug
	# (It. 112); zwei Laufziele + ein Angriffsziel.
	_check(_count("marker_ring") == 2 and _f._active_mark.visible, "zwei Ringe und eine Scheibe (%d)" % _count("marker_ring"))
	_check(_count("marker_cell") == 3, "drei Reichweitenfelder (%d)" % _count("marker_cell"))
	# Die Figuren wachsen im Kampf um einen festen Betrag (FIGURE_GROW):
	# kleine deutlich, grosse wenig, und groesser bleibt groesser.
	var s_small: float = _f.figure_scale("men_spearman")
	var s_big: float = _f.figure_scale("nec_bonedragon")
	_check(s_small > s_big and s_big >= 1.0 and s_small <= 1.55 + 0.001,
		"Vergroesserung faellt mit der Groesse (%.2f / %.2f)" % [s_small, s_big])

	# Aufstellungsphase: die erlaubte Flaeche bekommt Ringe, und der
	# Stapel, den man gerade umstellt, einen eigenen. Ohne das waere die
	# Taktikphase in 3D nicht bedienbar - man saehe nicht, wohin man setzen
	# darf und welchen Stapel man in der Hand hat.
	var zone: Array = []
	for zy in range(8):
		zone.append(Vector2i(1, zy))
		zone.append(Vector2i(2, zy))
	_f.refresh({"cols": 8, "rows": 8, "terrain": 0, "seed": 3,
		"stacks": stacks, "obstacles": [], "move": [], "targets": [],
		"zone": zone, "picked": Vector2i(1, 5)})
	# 16 Zonenfelder als Flaechen, dazu Ringe und Scheibe.
	_check(_count("marker_cell") == 16,
		"Zonenflaeche aus 16 Feldern (%d)" % _count("marker_cell"))
	_check(_count("marker_ring") + int(_f._active_mark.visible) == 3, "und jeder Stapel ist markiert (%d Ringe)" % _count("marker_ring"))
	# DIE FARBE DES RINGS WIRD HIER NICHT GEPRUEFT. `get_instance_color`
	# liest headless nur Schwarz zurueck (der Dummy-Renderer haelt die
	# Instanzdaten nicht vor) - ein Vergleich waere immer rot, und zwar
	# ohne Aussage. Geprueft wird stattdessen die REGEL an ihrem Ursprung:
	# `_field3d_ctx` muss in der Aufstellungsphase die erlaubte Flaeche und
	# den umgestellten Stapel melden (siehe _test_screen_integration).

	# Zweiter Durchlauf ohne Einheiten: nichts darf stehenbleiben.
	_f.refresh({"cols": 8, "rows": 8, "terrain": 0, "seed": 3,
		"stacks": [], "obstacles": [], "move": [], "targets": []})
	var left: Array = []
	for s in stacks:
		var t2: String = String((s as Dictionary)["type"])
		if _count(t2) != 0:
			left.append(t2)
	_check(left.is_empty(), "gefallene Stapel verschwinden (%s)" % str(left))
	_check(_count("marker_ring") == 0, "und ihre Ringe mit ihnen (%d)"
		% _count("marker_ring"))
	_check(_count("marker_cell") == 0, "und keine Reichweite mehr (%d)"
		% _count("marker_cell"))
	_done.append("_test_field_places_everything")


# Der Umschalter, der Kontext und der Tipp AM ECHTEN KAMPFSCHIRM. Ohne
# diesen Test wuerde die Suite nur die Ansicht fuer sich pruefen - genau
# der Fehler, den die Vorschau-Werkzeuge in It. 36/37 gemacht haben.
func _test_screen_integration() -> void:
	print("== Einbettung in den Kampfschirm ==")
	var TBS := load("res://scripts/ui/TacticalBattleScreen.gd")
	var bs = TBS.new()
	bs.fx_speed = 0.0
	root.add_child(bs)
	await process_frame
	bs.set_battle({
		"player_stacks": [{"type": "men_spearman", "count": 20},
			{"type": "men_archer", "count": 8}],
		"enemy_stacks": [{"type": "ork_goblin", "count": 25}],
		"seed": 31337, "terrain_id": 0, "allow_flee": true,
	})
	await process_frame

	await process_frame
	_check(bool(bs.get("_field3d_on")), "startet in der 3D-Ansicht (It. 101)")
	_check(String((bs.get("_view3d_btn") as Button).text) == "2D",
		"der Knopf bietet 2D an")
	var f = bs.get("_field3d")
	_check(f != null and f.is_built(), "das Brett ist aufgebaut")

	# Der Kontext muss dieselbe Runde beschreiben, die der Schirm fuehrt:
	# jeder lebende Stapel genau einmal, an seinem Platz.
	var ctx: Dictionary = bs.call("_field3d_ctx")
	var seen: Dictionary = {}
	for st in (ctx["stacks"] as Array):
		seen[String((st as Dictionary)["type"])] = Vector2i((st as Dictionary)["pos"])
	var wrong: Array = []
	for arr in [bs.get("_p_stacks"), bs.get("_e_stacks")]:
		for st in (arr as Array):
			var sd: Dictionary = st as Dictionary
			if int(sd["count"]) <= 0:
				continue
			var t: String = String(sd["type"])
			if not seen.has(t) or seen[t] != Vector2i(sd["pos"]):
				wrong.append(t)
	_check(wrong.is_empty() and seen.size() == 3,
		"alle drei Stapel stehen im Kontext an ihrem Platz (%s, %d)"
			% [str(wrong), seen.size()])

	# Wer dran ist, steht auf einer eigenen Scheibe statt auf einem Ring
	# (It. 112) - in der Farbe seiner Seite, und sie gleitet zum Naechsten.
	var act: Dictionary = bs.call("_active_stack")
	f.refresh(bs.call("_field3d_ctx"))
	_check(f._active_mark.visible and f._active_goal.is_equal_approx(
		f._cell_pos(Vector2i(act["pos"])) + Vector3(0.0, 0.022, 0.0)), "die Scheibe liegt unter dem Trupp am Zug")
	_check((f._active_mark.material_override as ShaderMaterial).get_shader_parameter("tint")
		== f.ACTIVE_COLOR[int(act["side"])], "und traegt die Farbe seiner Seite")
	_check((f._multi["marker_ring"] as MultiMeshInstance3D).multimesh.instance_count == 2,
		"die beiden anderen stehen auf Ringen")
	f._active_mark.position = Vector3.ZERO
	for k in 60:
		f._process(0.05)
	_check(f._active_mark.position.distance_to(f._active_goal) < 0.01, "sie gleitet an ihr Ziel")
	var idle_ctx: Dictionary = bs.call("_field3d_ctx")
	for st in (idle_ctx["stacks"] as Array):
		(st as Dictionary)["active"] = false
	f.refresh(idle_ctx)
	_check(not f._active_mark.visible, "ist niemand dran, liegt keine")

	# Der Tipp muss dieselbe Zelle treffen, auf der die Ansicht zeichnet.
	var bad: Array = []
	for cy in range(8):
		for cx in range(8):
			var cell := Vector2i(cx, cy)
			var screen: Vector2 = f.project_cell(cell, 0.0)
			var back: Vector2i = bs.call("_cell_at", screen)
			if back != cell:
				bad.append("%s -> %s" % [str(cell), str(back)])
	_check(bad.is_empty(), "alle 64 Zellmitten treffen sich selbst (daneben: %s)"
		% str(bad))

	# DER EFFEKT-LAYER rechnet ausschliesslich ueber _cell_center und die
	# Zellgroesse. Folgt _cell_center der aktiven Ansicht, laufen Pfeile,
	# Einschlaege und Schadenszahlen ohne eigene Rechnung ueber dem
	# raeumlichen Brett - genau das ist hier zu pruefen.
	var off3: Array = []
	for c3 in [Vector2i(0, 0), Vector2i(3, 4), Vector2i(7, 7)]:
		var via_center: Vector2 = bs.call("_cell_center", c3, Vector2.ZERO, 100.0)
		var via_cam: Vector2 = f.project_cell(c3, 0.0)
		if via_center.distance_to(via_cam) > 0.5:
			off3.append("%s: %s vs %s" % [str(c3), str(via_center), str(via_cam)])
	_check(off3.is_empty(),
		"_cell_center folgt in 3D der Kamera (%s)" % str(off3))

	# Ganzes Brett samt hinterster Reihe im Bild, auf Handy und Tablet.
	bs.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for sz in [Vector2(1080, 2340), Vector2(1080, 1920), Vector2(1440, 1920)]:
		bs.size = sz
		await process_frame
		await process_frame
		bs.call("_field3d_apply")
		var ga: Vector2 = (bs.get("_grid_area") as Control).size
		var tl: Vector2 = f.project_cell(Vector2i(0, 0), 1.2)
		var br: Vector2 = f.project_cell(Vector2i(7, 7), 0.0)
		_check(tl.x > 0.0 and tl.y > 0.0 and br.x < ga.x
			and br.y + f.cell_pixels() * 0.6 < ga.y,
			"Brett passt bei %s ins Bild (%s bis %s von %s)" % [sz, tl, br, ga])
	# Aufstellung: jede Groesse nutzt verschiedene Reihen, alle auf dem Brett.
	var clash: Array = []
	for n in range(1, 9):
		var rows: Dictionary = {}
		for i in range(n):
			var row: int = bs.call("_row", i, n)
			if row >= 0 and row < 8:
				rows[row] = true
		if rows.size() != n:
			clash.append(n)
	_check(clash.is_empty(), "jeder Stapel hat seine eigene Reihe (%s)" % str(clash))
	# Unter dem Kampf ruht die Karte, danach laeuft sie wieder.
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	root.add_child(wm)
	wm._start(3, 1)
	await process_frame
	wm._open_battle("Probe", 5, true, 0, func(_r) -> void: pass)
	_check(wm._map3d_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"waehrend des Kampfes rechnet die Karte nicht mit")
	for ch in wm.get_children():
		if ch.has_signal("battle_finished"):
			ch.queue_free()
	await process_frame
	await process_frame
	_check(wm._map3d_vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"danach wieder")
	wm.queue_free()
	# Eigener Stapel angetippt: Auskunft statt Zug.
	var own: Dictionary = (bs.get("_p_stacks") as Array)[1]
	var said: String = bs.call("_describe_stack", own)
	_check(said.contains("8 x ") and said.contains("Angriff 6"),
		"ein Tipp nennt Namen und Werte (%s)" % said)

	bs.call("_toggle_view3d")
	await process_frame
	_check(not bool(bs.get("_field3d_on")), "Umschalter fuehrt zurueck nach 2D")
	# Und in 2D wieder die Pixelrechnung: Ursprung plus halbe Zelle.
	var c2: Vector2 = bs.call("_cell_center", Vector2i(3, 4), Vector2(10.0, 20.0),
		100.0)
	_check(c2.is_equal_approx(Vector2(10.0 + 3.5 * 100.0, 20.0 + 4.5 * 100.0)),
		"_cell_center rechnet in 2D wieder in Pixeln (%s)" % str(c2))
	bs.queue_free()
	await process_frame

	# Aufstellungsphase: die erlaubte Flaeche und der umgestellte Stapel
	# muessen im Kontext stehen, sonst ist die Taktikphase in 3D nicht
	# bedienbar.
	var bt = TBS.new()
	bt.fx_speed = 0.0
	root.add_child(bt)
	await process_frame
	bt.set_battle({
		"player_stacks": [{"type": "elf_dwarf", "count": 20},
			{"type": "elf_archer", "count": 10}],
		"enemy_stacks": [{"type": "nec_skeleton", "count": 30}],
		"seed": 31337, "terrain_id": 0, "player_tactics": 2,
	})
	await process_frame
	_check(bool(bt.get("_tactics_phase")), "die Aufstellungsphase laeuft")
	var tctx: Dictionary = bt.call("_field3d_ctx")
	var cols: Dictionary = {}
	for z in (tctx["zone"] as Array):
		cols[(z as Vector2i).x] = true
	var want_cols: int = int(bt.get("_tactics_cols")) + 1
	_check(cols.size() == want_cols and (tctx["zone"] as Array).size()
			== want_cols * int(bt.GRID_ROWS),
		"die erlaubte Flaeche umfasst %d Spalten mal %d Reihen (%d Felder in %d Spalten)"
			% [want_cols, bt.GRID_ROWS, (tctx["zone"] as Array).size(), cols.size()])
	# Einen Stapel "in die Hand nehmen" - im Spiel macht das ein Tipp auf
	# ihn; hier reicht der Zustand, den der Tipp setzt.
	bt.set("_tactics_pick", 0)
	var tctx2: Dictionary = bt.call("_field3d_ctx")
	_check(Vector2i(tctx2["picked"]) == Vector2i((bt.get("_p_stacks") as Array)[0]["pos"]),
		"der umgestellte Stapel steht im Kontext (%s)" % str(tctx2["picked"]))
	bt.queue_free()
	await process_frame
	_done.append("_test_screen_integration")


func _count(model: String) -> int:
	var mmi = _f._multi.get(model)
	return 0 if mmi == null else (mmi as MultiMeshInstance3D).multimesh.instance_count


const Screen := preload("res://scripts/ui/TacticalBattleScreen.gd")


# Animierte Figuren (It. 107): alle fuenf Bewegungen da, gleich gross wie das
# starre Modell, und jede Figur tut, was ihr Stapel tut.
func _test_actors() -> void:
	print("== Animierte Figuren ==")
	# Seit It. 108 alle: eine neue Kreatur ohne Bewegung faellt hier auf
	# (tools/gen_anim.py, STYLE).
	for uid in UnitType.all_ids():
		if not Field.has_actor(uid):
			_check(false, "%s hat keine animierte Figur" % uid)
			continue
		var a: Dictionary = _f._make_actor(uid)
		var p: AnimationPlayer = a["player"]
		var lacks: Array = ["idle", "walk", "attack", "hit", "die"].filter(
			func(c) -> bool: return not p.has_animation(c))
		if UnitType.is_ranged(uid) and not p.has_animation("shoot"):
			lacks.append("shoot")
		var mi: MeshInstance3D = a["node"].find_children("*", "MeshInstance3D", true, false)[0]
		var h: float = mi.mesh.get_aabb().size.y
		var still: float = (_f._meshes[uid] as Mesh).get_aabb().size.y
		_check(lacks.is_empty() and absf(h - still) < 0.04 and mi.mesh.get_surface_count() <= 14,
			"%s: Bewegungen da (fehlen: %s), Hoehe %.2f / %.2f, %d Materialien"
			% [uid, str(lacks), h, still, mi.mesh.get_surface_count()])
		a["node"].free()
	_check(not Field.has_actor("gibt_es_nicht"), "unbekannte Kreatur faellt auf das starre Modell zurueck")

	var spear := {"id": "0/0", "pos": Vector2i(1, 1), "side": 0, "type": "men_spearman", "act": {}}
	var gob := {"id": "1/0", "pos": Vector2i(6, 1), "side": 1, "type": "ork_goblin", "act": {}}
	# Ohne animierte Datei bleibt das starre Modell.
	var goblin = Field._actor_scenes["ork_goblin"]
	Field._actor_scenes["ork_goblin"] = null
	var show := func(list: Array) -> void:
		_f.refresh({"cols": 8, "rows": 8, "terrain": 0, "seed": 1, "stacks": list})
	show.call([spear, gob])
	_check(_f._actors.size() == 1 and _f._actors.has("0/0"), "nur der Speertraeger bekommt eine eigene Figur")
	_check((_f._multi["ork_goblin"] as MultiMeshInstance3D).multimesh.instance_count == 1, "der Goblin steht weiter als Modell da")
	var a: Dictionary = _f._actors["0/0"]
	var p: AnimationPlayer = a["player"]
	_check(p.current_animation == "idle", "ohne Auftrag steht er (%s)" % p.current_animation)
	spear["act"] = {"clip": "walk", "sec": 0.6, "dir": Vector2i(0, 1)}
	show.call([spear, gob])
	_check(p.current_animation == "walk" and absf(float(a["face"])) < 0.01, "er geht und schaut in Laufrichtung")
	spear["act"] = {"clip": "attack", "sec": 0.52, "dir": Vector2i(1, 0)}
	show.call([spear, gob])
	_check(p.current_animation == "attack" and absf(p.get_animation("attack").length / p.get_playing_speed() - 0.52) < 0.02,
		"der Schlag dauert so lange wie der Effekt")
	p.advance(0.2)
	var at: float = p.current_animation_position
	show.call([spear, gob])
	_check(p.current_animation_position >= at, "ein neues Bild startet ihn nicht von vorn")
	spear["act"] = {}
	show.call([spear, gob])
	_check(p.current_animation == "attack", "ein Schlag wird zu Ende gefuehrt")
	p.advance(2.0)
	p.advance(0.1)
	await process_frame
	_check(p.current_animation == "idle", "danach steht er wieder (%s)" % p.current_animation)
	show.call([gob])
	_check(_f._actors.is_empty(), "wer weg ist, hinterlaesst keine Figur")
	Field._actor_scenes["ork_goblin"] = goblin
	await process_frame
	_done.append("_test_actors")


# Der letzte Schlag ist noch zu sehen, bevor der Kampfschirm zugeht (It. 107).
func _test_last_blow() -> void:
	print("== Letzter Schlag ==")
	var bs = Screen.new()
	root.add_child(bs)
	await process_frame
	bs.set_battle({"player_stacks": [{"type": "men_griffin", "count": 50}],
		"enemy_stacks": [{"type": "men_spearman", "count": 1}], "seed": 1, "terrain_id": 0})
	var got: Array = []
	bs.battle_finished.connect(func(r: Dictionary) -> void: got.append(r["outcome"]))
	bs._fx.clear()
	bs._e_stacks[0]["pos"] = Vector2i(bs._p_stacks[0]["pos"]) + Vector2i(1, 0)
	bs._melee_exchange(bs._p_stacks[0], bs._e_stacks[0])
	_check(bs._check_end() and got.is_empty(), "der Kampf ist entschieden, aber noch nicht zu")
	_check(bs._field3d_ctx()["stacks"].size() == 2, "der Gefallene steht noch im Bild")
	for i in 30:
		bs._process(0.1)
	_check(got == ["victory"], "danach kommt das Ergebnis, genau einmal (%s)" % str(got))
	bs.queue_free()
	await process_frame
	_done.append("_test_last_blow")


# Schuetzen legen an, das Geschoss loest sich mitten in der Bewegung (It. 108).
func _test_shot_timing() -> void:
	print("== Schuss ==")
	var bs = Screen.new()
	root.add_child(bs)
	await process_frame
	bs.set_battle({"player_stacks": [{"type": "ork_cyclops", "count": 5}],
		"enemy_stacks": [{"type": "nec_lich", "count": 5}], "seed": 1, "terrain_id": 0})
	bs._fx.clear()
	var from: Vector2i = Vector2i(bs._p_stacks[0]["pos"])
	var lands: float = bs._loose("ork_cyclops", from, Vector2i(6, 1), 0.0)
	_check(absf(lands - 0.58) < 0.03, "Anlegen und Flug zusammen (%.2f s)" % lands)
	_check(String(bs._stack_act(from).get("clip", "")) == "shoot", "waehrenddessen schiesst die Figur")
	var ball: Dictionary = bs.Vfx.of_kind(bs._fx, bs.Vfx.PROJECTILE)[0]
	_check(bs.Vfx.pending(ball) and ball.has("look"), "das Geschoss wartet noch, und es ist ein Fels")
	_check(bs._late_sounds.size() == 1, "das Geraeusch kommt erst beim Abschuss")
	bs._process(0.4)
	_check(bs._late_sounds.is_empty(), "und dann genau einmal")
	bs.queue_free()
	await process_frame
	_done.append("_test_shot_timing")


# Gemalte Oberflaechen (It. 110).
func _test_surfaces() -> void:
	print("== Oberflaechen ==")
	var bad_img: Array = []
	for art in Scene3D.SURFACES:
		for k in ["a", "n"]:
			var t := load(Scene3D.SKIN_TEX % [Scene3D.SURFACES[art][0], k]) as Texture2D
			if t == null or not t.get_image().has_mipmaps():
				bad_img.append("%s_%s" % [art, k])
	_check(bad_img.is_empty(), "jede Oberflaeche hat Farbe und Relief, mit Mipmaps (fehlt: %s)" % str(bad_img))

	# Jede Kreatur, bewegt wie starr: jedes Material kennt seine Art, und was
	# ein Relief traegt, hat UV und Tangenten.
	var no_art: Array = []
	var no_uv: Array = []
	var flat: Array = []
	var scenes: Array = [(load("res://assets/models/creatures.glb") as PackedScene).instantiate()]
	for u in _units:
		scenes.append((load(Scene3D.ACTOR_PATH % u["id"]) as PackedScene).instantiate())
	for sc in scenes:
		Scene3D.dress_all(sc)
		for mi in (sc as Node).find_children("*", "MeshInstance3D", true, false):
			var m: Mesh = (mi as MeshInstance3D).mesh
			var painted := 0
			for i in range(m.get_surface_count()):
				var mat := m.surface_get_material(i) as StandardMaterial3D
				var tag: String = "%s/%s" % [mi.name, mat.resource_name]
				# Der Sumpf ist ein nasser Fleck, er bleibt glatt.
				if Scene3D.art_of(mat) == "" and mi.name != "ob_swamp":
					no_art.append(tag)
				if mat.normal_enabled:
					painted += 1
					var f: int = m.surface_get_format(i)
					if not (f & Mesh.ARRAY_FORMAT_TEX_UV) or not (f & Mesh.ARRAY_FORMAT_TANGENT) \
							or not (f & Mesh.ARRAY_FORMAT_COLOR):
						no_uv.append(tag)
			if painted == 0 and mi.name != "ob_swamp":
				flat.append(mi.name)
		(sc as Node).free()
	_check(no_art.is_empty(), "jedes Material kennt seine Art (ohne: %s)" % str(no_art.slice(0, 8)))
	_check(no_uv.is_empty(), "was ein Relief traegt, hat UV, Tangenten und Eckenschatten (ohne: %s)" % str(no_uv.slice(0, 8)))
	_check(flat.is_empty(), "keine Kreatur ist einfarbig glatt (%s)" % str(flat))

	# Zubehoer (It. 111) ist markiert und macht den Koerper nicht kleiner.
	var monk: Mesh = _f._meshes["men_monk"]
	_check(monk.get_aabb().size.y > Scene3D.body_aabb(monk).size.y * 1.05
		and is_equal_approx(Scene3D.body_aabb(_f._meshes["men_griffin"]).size.y, (_f._meshes["men_griffin"] as Mesh).get_aabb().size.y),
		"der Stab ragt ueber den Moench hinaus und zaehlt nicht zu seiner Groesse")

	# Zweimal anziehen darf nicht zweimal aufhellen: Karte, Kampf und Stadt
	# teilen sich die Materialien.
	var one := StandardMaterial3D.new()
	one.resource_name = "fur_e6e0d4"
	one.albedo_color = Color("#e6e0d4")
	Scene3D.dress(one)
	var c: Color = one.albedo_color
	Scene3D.dress(one)
	_check(one.albedo_color == c and c.r > 1.0, "zweimal angezogen ist nicht zweimal aufgehellt")
	_done.append("_test_surfaces")
