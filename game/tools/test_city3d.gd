extends SceneTree

# Headless-Tests fuer die raeumliche Stadt (It. 56):
#
#   godot --headless --path game/ --script tools/test_city3d.gd
#
# WIE DIE STADT AUSSIEHT, entscheidet nur ein Bild - dafuer gibt es
# tools/preview_city3d.gd. Diese Suite haelt fest, was schiefgehen kann,
# ohne dass ein Bild es verraet:
#
#  * Ein fehlendes Gebaeudemodell faellt stumm auf das Geruest zurueck -
#    die Stadt saehe dann nur "noch nicht gebaut" aus.
#  * Ein Bauplatz ohne Rezept fehlt einfach.
#  * Der Tipp muss denselben Bauplatz treffen, an dem die Ansicht das
#    Gebaeude zeichnet.
#  * Ungebaut zeigt das GERUEST, nicht nichts.

const City3D := preload("res://scripts/ui/CityView3D.gd")
const CityScreen := preload("res://scripts/ui/CityScreen.gd")

const DEVICE_W := 1080
const DEVICE_H := 1920

const FAC_DIRS := ["waldvolk", "menschen", "totenreich", "orks"]

var _fails: int = 0
var _done: Array = []
var _built: Array = []
var _v = null


func _init() -> void:
	_v = City3D.new()
	root.add_child(_v)
	await process_frame

	await _test_every_plot_has_a_model()
	await _test_unbuilt_shows_scaffold()
	await _test_screen_integration()

	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(),
		"jede Test-Funktion lief bis zum Ende durch (abgebrochen: %s)" % str(missing))

	print("")
	if _fails == 0:
		print("Stadt-3D-Tests: ALLE CHECKS GRUEN")
		quit(0)
	else:
		print("Stadt-3D-Tests: %d CHECK(S) ROT" % _fails)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _layout_ids() -> Array:
	var f := FileAccess.open("res://data/city_layout.json", FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text()) as Dictionary
	return (d["buildings"] as Dictionary).keys()


# Neun Bauplaetze mal vier Fraktionen. Fehlt eines, faellt die Ansicht auf
# das Geruest zurueck - eine fertige Stadt saehe dann teilweise unfertig
# aus, und niemand wuerde nach einem fehlenden Modell suchen.
func _test_every_plot_has_a_model() -> void:
	print("== Jeder Bauplatz hat ein Modell, in jeder Fraktion ==")
	var ids: Array = _layout_ids()
	var missing: Array = []
	for fac in FAC_DIRS:
		for bid in ids:
			var n: String = "b_%s_%s" % [String(fac), String(bid)]
			if not _v._meshes.has(n):
				missing.append(n)
	_check(missing.is_empty(), "%d Modelle (%d Plaetze x %d Fraktionen), keines fehlt (%s)"
		% [ids.size() * FAC_DIRS.size(), ids.size(), FAC_DIRS.size(), str(missing)])
	_check(_v._meshes.has(City3D.SCAFFOLD), "Notausgang-Geruest vorhanden")
	# Das Gerumpel im Hof (It. 63). Fehlt eines dieser Modelle, faellt es
	# stumm aus, und der Hof waere wieder die leere Flaeche, die er bis
	# dahin war.
	var no_prop: Array = []
	for entry in City3D.PROPS:
		var m: String = String((entry as Dictionary)["model"])
		if not _v._meshes.has(m):
			no_prop.append(m)
	_check(no_prop.is_empty(), "jedes Hof-Requisit hat ein Modell (%s)"
		% str(no_prop))
	_done.append("_test_every_plot_has_a_model")


func _test_unbuilt_shows_scaffold() -> void:
	print("== Ungebaut zeigt das Geruest ==")
	var ids: Array = _layout_ids()
	var bs: Array = []
	for i in range(ids.size()):
		bs.append({"id": String(ids[i]), "x": 0.3 + 0.4 * float(i % 2),
			"y": 0.1 + 0.1 * float(i), "built": i < 3})
	_v.refresh({"faction": "menschen", "buildings": bs, "plaza": {}})
	# JEDER BAUPLATZ HAT SEINE EIGENE BAUSTELLE (It. 69).
	#
	# Vorher bekam jeder ungebaute Platz dasselbe Geruest. Eine frische
	# Stadt - der haeufigste Anblick im Spiel - zeigte damit neun
	# identische Kaesten; der Nutzer hat genau das auf dem Geraet gesehen.
	# Die 2D-Ansicht macht es seit It. 18 richtig (construction-<id>.svg),
	# und dieser Test ist die Gegenprobe fuer die raeumliche Seite.
	var ohne: Array = []
	var je: int = 0
	for i in range(3, ids.size()):
		var bid: String = String(ids[i])
		var n: int = _count(City3D.SITE_PREFIX + bid)
		je += n
		if n != 1:
			ohne.append("%s (%d)" % [bid, n])
	_check(ohne.is_empty(),
		"jeder ungebaute Platz zeigt SEINE Baustelle (%d von %d, fehlend: %s)"
			% [je, ids.size() - 3, str(ohne)])
	# Das allgemeine Geruest ist nur noch der Notausgang und darf bei
	# vollstaendigem Modellsatz gar nicht mehr vorkommen.
	_check(_count(City3D.SCAFFOLD) == 0,
		"kein Platz faellt auf das allgemeine Geruest zurueck (%d)"
			% _count(City3D.SCAFFOLD))
	var built := 0
	for i in range(3):
		built += _count("b_menschen_%s" % String(ids[i]))
	_check(built == 3, "drei gebaute Gebaeude stehen (%d)" % built)

	# Alles gebaut: kein Geruest mehr, und keins bleibt als Rest stehen.
	for b in bs:
		(b as Dictionary)["built"] = true
	_v.refresh({"faction": "orks", "buildings": bs, "plaza": {}})
	_check(_count(City3D.SCAFFOLD) == 0,
		"nach dem Ausbau kein Geruest mehr (%d)" % _count(City3D.SCAFFOLD))
	_check(_count("b_menschen_%s" % String(ids[0])) == 0,
		"und kein Gebaeude der alten Fraktion (%d)"
			% _count("b_menschen_%s" % String(ids[0])))
	_done.append("_test_unbuilt_shows_scaffold")


# Der Tipp muss den Bauplatz treffen, an dem die Ansicht zeichnet - am
# ECHTEN Schirm, nicht an einer nachgebauten Rechnung.
# KEIN GEBAEUDE DARF HINTER EINEM ANDEREN VERSCHWINDEN - gemessen im BILD,
# in jeder Fraktion, mit allen Gebaeuden gebaut.
#
# Bis It. 74 rechnete gen_city3d.py das fuer die orthogonale Hofkamera
# nach. Seit dem Panorama (Perspektive, Terrassen, Groesse nach Abstand)
# stimmt keine Nachrechnung mehr; deshalb wird hier jedes Gebaeude mit
# seiner echten Mesh-Box und der echten Kamera ins Bild projiziert. Das
# Rechteck ist groesser als die Silhouette (Dachschraegen, Luft neben dem
# Turm) - die Grenze ist also eher streng.
const MAX_HIDDEN := 0.45


func _check_occlusion(v, plots: Array) -> void:
	var worst: Array = []
	var min_area: float = 1e12
	var max_frac := 0.0
	var cam_pos: Vector3 = City3D.CAM_POS
	for fac in FAC_DIRS:
		var rects: Array = []
		for p in plots:
			var pos: Vector3 = v.plot_pos(float(p["lx"]), float(p["ly"]))
			var sc: float = float(_layout_s(String(p["id"]))) * v.building_scale_at(pos)
			var m: Mesh = v._meshes.get("b_%s_%s" % [fac, String(p["id"])])
			if m == null:
				continue
			var a: AABB = m.get_aabb()
			var r := Rect2()
			var first := true
			for i in range(8):
				var c: Vector3 = pos + a.get_endpoint(i) * sc
				var sp: Vector2 = v.project_point(c)
				if first:
					r = Rect2(sp, Vector2.ZERO)
					first = false
				else:
					r = r.expand(sp)
			rects.append({"id": String(p["id"]), "r": r,
				"d": cam_pos.distance_to(pos)})
		for a in rects:
			var hid := 0.0
			for b in rects:
				if b["id"] == a["id"] or float(b["d"]) >= float(a["d"]):
					continue
				var o: Rect2 = (a["r"] as Rect2).intersection(b["r"] as Rect2)
				hid += o.get_area()
			var frac: float = minf(1.0, hid / maxf(1.0, (a["r"] as Rect2).get_area()))
			min_area = minf(min_area, (a["r"] as Rect2).get_area())
			max_frac = maxf(max_frac, frac)
			if frac > MAX_HIDDEN:
				worst.append("%s/%s %.0f%%" % [fac, a["id"], frac * 100.0])
	# Gegenprobe gegen eine leere Messung: headless ohne Bildgroesse waeren
	# alle Rechtecke Punkte, und "nichts verdeckt" waere wahr und wertlos.
	_check(min_area > 2000.0,
		"die Gebaeude haben im Bild eine Flaeche (kleinste %.0f px^2)" % min_area)
	_check(worst.is_empty(),
		"kein Gebaeude zu mehr als %.0f%% verdeckt, in allen Fraktionen (hoechstens %.0f%%; %s)"
			% [MAX_HIDDEN * 100.0, max_frac * 100.0, str(worst)])


func _layout_s(bid: String) -> float:
	var f := FileAccess.open("res://data/city_layout.json", FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text()) as Dictionary
	return float(((d["buildings"] as Dictionary)[bid] as Dictionary).get("s", 1.0))


func _test_screen_integration() -> void:
	print("== Einbettung in den Stadtschirm ==")
	var cs = CityScreen.new()
	root.add_child(cs)
	await process_frame
	_check(cs.get("_city3d") == null,
		"vor dem ersten Oeffnen ist nichts Raeumliches gebaut")
	cs.set_anchors_preset(Control.PRESET_TOP_LEFT)
	cs.size = Vector2(DEVICE_W, DEVICE_H)
	await process_frame
	var ids: Array = _layout_ids()
	var defs: Array = []
	for bid in ids:
		defs.append({"id": String(bid), "name": String(bid).capitalize(),
			"cost": {"gold": 100}, "effect": "x"})
	cs.open({
		"city": {"faction": 1, "buildings": [String(ids[0]), String(ids[1])],
			"garrison": []},
		"buildings": defs,
		"faction_names": ["Waldvolk", "Menschen", "Totenreich", "Orks"],
		"faction_colors": [Color.GREEN, Color.YELLOW, Color.PURPLE, Color.RED],
		"wallet": Wallet.new(), "own_city": true,
	})
	await process_frame

	# Standard seit It. 83: OHNE Knopfdruck raeumlich.
	await process_frame
	_check(bool(cs.get("_city3d_on")), "startet in der 3D-Ansicht")
	_check(String((cs.get("_view3d_btn") as Button).text) == "2D",
		"der Knopf bietet beim Start 2D an")
	var v = cs.get("_city3d")
	_check(v != null and v.is_built(), "der Hof ist aufgebaut")

	# Hin und zurueck: vom Bauplatz auf den Bildpunkt und wieder auf den
	# Bauplatz. Getroffen werden muss derselbe.
	var got: Array = []
	var want: Array = []
	cs.get("_plots").sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	for p in (cs.get("_plots") as Array):
		want.append(String(p["id"]))
		# Derselbe Weg wie der Tipp im Schirm (`plot_at`), kein Nachbau.
		var sp: Vector2 = v.project_point(v.plot_anchor(float(p["lx"]), float(p["ly"])))
		var hit: Dictionary = v.plot_at(sp, cs.get("_plots") as Array)
		got.append(String(hit.get("id", "")))
	_check(got == want, "jeder Bauplatz trifft sich selbst (%s vs %s)"
		% [str(got), str(want)])

	_check_occlusion(v, cs.get("_plots") as Array)

	# Der ganze Weg des Spielers: Tipp auf den Schirm -> Bau-Signal.
	cs.build_requested.connect(func(bid: String) -> void: _built.append(bid))
	var stage: Rect2 = cs._stage_rect()
	var open_ids: Array = []
	for p2 in (cs.get("_plots") as Array).duplicate():
		if String(p2["id"]) in [String(ids[0]), String(ids[1])]:
			continue
		open_ids.append(String(p2["id"]))
		cs._handle_tap(stage.position + v.project_point(
			v.plot_anchor(float(p2["lx"]), float(p2["ly"]))))
	_check(open_ids.size() == 7 and _built == open_ids,
		"Tipp in 3D loest den Bau aus (%s vs %s)" % [str(_built), str(open_ids)])

	# Geschlossen darf die Stadt nicht weiterrendern - sonst zahlt jeder
	# Spieler auf der Weltkarte dauerhaft fuer einen unsichtbaren Schirm.
	cs.visible = false
	await process_frame
	_check(cs._city3d_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"geschlossene Stadt rendert nicht weiter")
	cs.visible = true
	await process_frame

	cs.call("_toggle_view3d")
	await process_frame
	_check(not bool(cs.get("_city3d_on")), "Umschalter fuehrt nach 2D")
	cs.call("_toggle_view3d")
	await process_frame
	_check(bool(cs.get("_city3d_on")), "und wieder nach 3D")
	cs.queue_free()
	await process_frame
	_done.append("_test_screen_integration")


func _count(model: String) -> int:
	var mmi = _v._multi.get(model)
	return 0 if mmi == null else (mmi as MultiMeshInstance3D).multimesh.instance_count
