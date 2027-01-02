extends SceneTree

# Helden finden, waehlen, mit Truppen versorgen (It. 95):
#
#   godot --headless --path game/ --script tools/test_heroes_ui.gd
#
# Rueckmeldung: "kaum ersichtlich, wo ein Held spawnt" und "den aus der
# Garnison zu holen ist schwierig" - die Knoepfe dafuer lagen ausserhalb des
# Bildschirms.

var _fails: int = 0
var _done: Array = []
var _wm


func _init() -> void:
	root.size = Vector2i(1080, 2340)
	_wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	_wm.walk_step_sec = 0.0
	root.add_child(_wm)
	await process_frame
	await _test_hire_with_hero_in_city()
	await _test_hire_into_empty_city()
	await _test_panel_fits()
	await _test_move_all()
	await _test_other_hero_in_city()
	await _test_hero_bar()
	_test_marks()
	print("Helden-Oberflaeche: %s" % ("ALLE CHECKS GRUEN" if _fails == 0
		else "%d CHECK(S) ROT" % _fails))
	quit(0 if _fails == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _test_marks() -> void:
	_done.append("_test_marks")
	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(), "alle Tests liefen durch (abgebrochen: %s)" % str(missing))


# Neues Spiel; der Held steht in seiner Stadt. Liefert deren Index.
func _fresh() -> int:
	_wm._start(4711, 3)
	if _wm._xchg_panel != null:
		_wm._xchg_panel.visible = false
	_wm._purse.set_amount("gold", 9000)
	_wm._city_screen.visible = false
	await process_frame
	return _wm._city_at(_wm._hero.position)


func _buttons(n: Node, out: Array = []) -> Array:
	for c in n.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c)
		_buttons(c, out)
	return out


func _button(n: Node, text: String) -> Button:
	for b in _buttons(n):
		if (b as Button).text == text:
			return b
	return null


func _test_hire_with_hero_in_city() -> void:
	var ci: int = await _fresh()
	var old: Hero = _wm._hero
	old.army = {"ork_goblin": 56, "ork_ogre": 4}
	_wm._show_city(ci)
	_wm._city_screen._hire_btn.pressed.emit()
	await process_frame
	var h: Hero = _wm._hero
	_check(h != old and _wm._heroes.size() == 2, "der neue Held ist gleich ausgewaehlt")
	_check(h.position != old.position, "und steht nicht auf demselben Feld wie der alte")
	var t: int = int(_wm._map["tiles"][h.position.y * _wm.MAP_WIDTH + h.position.x])
	_check(t != MapGen.TILE_FOREST, "nicht unter Baeumen versteckt")
	_check(not _wm._city_screen.visible and _wm._xchg_panel.visible,
		"Karte und Truppentausch gehen auf")
	var give: Button = _button(_wm._xchg_panel, "Alle zu Held 2")
	_check(give != null, "mit einem Knopf fuer alles")
	if give != null:
		give.pressed.emit()
	_check(int(h.army.get("ork_goblin", 0)) == 58 and int(h.army.get("ork_ogre", 0)) == 4
		and old.army.is_empty(), "ein Tipp gibt die ganze Armee weiter (%s)" % str(h.army))
	_done.append("_test_hire_with_hero_in_city")


func _test_hire_into_empty_city() -> void:
	var ci: int = await _fresh()
	_wm._hero.position = _wm._free_spot_near(_wm._hero.position)
	_wm._show_city(ci)
	_wm._city_screen._hire_btn.pressed.emit()
	await process_frame
	_check(_wm._hero.position == Vector2i(_wm._cities[ci]["pos"]),
		"leere Stadt: der neue Held steht darin")
	_check(_wm._city_screen._gar_panel.visible
		and "Held 2 ist da" in _wm._city_screen._gar_title.text,
		"und das Truppenfenster sagt es (%s)" % _wm._city_screen._gar_title.text)
	_done.append("_test_hire_into_empty_city")


func _test_panel_fits() -> void:
	var ci: int = await _fresh()
	# Der schlimmste Fall: jede Einheit des Spiels, lange Namen, grosse Zahlen.
	_wm._hero.army = {"ork_goblin": 1234, "ork_wolfrider": 999}
	for uid in UnitType.all_ids():
		_wm._cities[ci]["garrison_army"][String(uid)] = 1234
	_wm._show_city(ci)
	_wm._city_screen.open_garrison()
	await process_frame
	await process_frame
	var panel: Rect2 = _wm._city_screen._gar_panel.get_global_rect()
	var out: Array = []
	for b in _buttons(_wm._city_screen._gar_panel):
		var r: Rect2 = (b as Button).get_global_rect()
		if r.position.x < panel.position.x or r.end.x > panel.end.x:
			out.append((b as Button).text)
	_check(out.is_empty(), "kein Knopf ragt seitlich aus dem Fenster (%s)" % str(out))
	var screen: Rect2 = _wm._city_screen.get_global_rect()
	_check(screen.size.x >= 1080.0 and screen.encloses(panel),
		"das Fenster liegt im Bildschirm (%s in %s)" % [panel, screen])
	_check(panel.encloses(_button(_wm._city_screen._gar_panel, "Fertig").get_global_rect()),
		"'Fertig' bleibt bei langer Liste erreichbar")
	_wm._cities[ci]["garrison_army"] = {}
	_done.append("_test_panel_fits")


func _test_move_all() -> void:
	var ci: int = await _fresh()
	_wm._hero.army = {"ork_goblin": 2}
	_wm._cities[ci]["garrison_army"] = {"ork_goblin": 30, "ork_ogre": 7}
	_wm._show_city(ci)
	_wm._city_screen.open_garrison()
	_button(_wm._city_screen._gar_panel, "Alle zum Helden").pressed.emit()
	_check(_wm._hero.army == {"ork_goblin": 32, "ork_ogre": 7},
		"alle Truppen beim Helden (%s)" % str(_wm._hero.army))
	_check((_wm._cities[ci]["garrison_army"] as Dictionary).is_empty(), "Stadt leer")
	_check((_wm._city_screen._gar_all[false] as Button).disabled, "Knopf danach aus")
	_button(_wm._city_screen._gar_panel, "Alle in die Stadt").pressed.emit()
	_check(_wm._hero.army.is_empty()
		and int(_wm._cities[ci]["garrison_army"]["ork_goblin"]) == 32, "und wieder zurueck")
	_done.append("_test_move_all")


func _test_other_hero_in_city() -> void:
	# Held 1 steht in der Stadt, ausgewaehlt ist ein anderer weit weg.
	var ci: int = await _fresh()
	var inside: Hero = _wm._hero
	inside.army = {"ork_goblin": 5}
	var far := Hero.new(_wm._free_spot_near(inside.position), 40)
	_wm._heroes.append(far)
	_wm._active_hero = 1
	_wm._cities[ci]["garrison_army"] = {"ork_ogre": 3}
	_wm._show_city(ci)
	_wm._city_screen.open_garrison()
	_check("Held 1" in _wm._city_screen._gar_title.text, "das Fenster nennt den Helden in der Stadt")
	_button(_wm._city_screen._gar_panel, "Alle zum Helden").pressed.emit()
	_check(int(inside.army.get("ork_ogre", 0)) == 3 and far.army.is_empty(),
		"die Truppen gehen an ihn, nicht an den ausgewaehlten")
	inside.position = Vector2i(0, 0)
	_wm._show_city(ci)
	_check(not _wm._city_screen._gar_head.visible, "ohne Held in der Stadt keine Tauschknoepfe")
	_done.append("_test_other_hero_in_city")


func _test_hero_bar() -> void:
	await _fresh()
	_check(_wm._hero_bar.get_child_count() == 0, "ein Held: keine Leiste")
	var second := Hero.new(Vector2i(1, 1), 40)
	_wm._heroes.append(second)
	_wm._update_labels()
	await process_frame
	_check(_wm._hero_bar.get_child_count() == 2, "zwei Helden: zwei Knoepfe")
	_check("in der Stadt" in _wm._hero_bar.get_child(0).text, "mit Ort (%s)"
		% _wm._hero_bar.get_child(0).text.replace("\n", ", "))
	_wm._hero_bar.get_child(1).pressed.emit()
	_check(_wm._hero == second, "Tipp waehlt den Helden")
	var at: Vector2 = _wm._pixel_of_tile(second.position)
	_check(Rect2(Vector2.ZERO, _wm._map_area.size).has_point(at), "und er ist im Bild (%s)" % at)
	_wm._heroes.remove_at(1)
	_wm._active_hero = 0
	_wm._update_labels()
	_check(_wm._hero_bar.get_child_count() == 0, "gefallen: Leiste schrumpft mit")
	_done.append("_test_hero_bar")
