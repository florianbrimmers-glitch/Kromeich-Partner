extends SceneTree

# Headless-Tests fuers Spielprotokoll (It. 103):
#
#   godot --headless --path game/ --script tools/test_game_log.gd
#
#   1. Ohne open() ist es aus - Tools-Skripte schreiben nichts
#   2. Eine gespielte Partie steht drin: Lage aller Parteien, Kampf, Tag
#   3. Der angehaengte Spielstand kommt unversehrt wieder heraus
#   4. Skriptfehler werden gefangen, aber nicht endlos wiederholt
#   5. Kuerzen haelt die Obergrenze und behaelt Anfang und Ende
#   6. Ein Absturz faellt beim naechsten Start auf

const GLog := preload("res://scripts/core/GameLog.gd")
const ManualPanel := preload("res://scripts/ui/ManualPanel.gd")
const DIR := "user://protokoll_test"

var _fails: int = 0
var _done: Array = []


func _init() -> void:
	for f in ["partie.log", "vorige.log"]:
		if FileAccess.file_exists(DIR + "/" + f):
			DirAccess.remove_absolute(DIR + "/" + f)
	_test_off()
	await _test_game()
	_test_errors()
	_test_shorten()
	_test_crash()
	GLog.close()
	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(), "jede Test-Funktion lief durch (abgebrochen: %s)" % str(missing))
	print("Protokoll-Tests: %s" % ("ALLE CHECKS GRUEN" if _fails == 0 else "%d ROT" % _fails))
	quit(0 if _fails == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _test_off() -> void:
	GLog.line("darf nirgends landen")
	_check(not GLog.is_on() and GLog.export_text() == "", "ohne open() ist das Protokoll aus")
	_done.append("_test_off")


func _test_game() -> void:
	GLog.open(DIR)
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	root.add_child(wm)
	await process_frame
	wm._start(321, 3)
	wm._log_new_game()
	for i in 3:
		wm._on_end_turn()
		for k in 400:
			if wm._turn_number > i or wm._battles_open > 0:
				break
			wm._enemy_skip()
			await process_frame
	wm._open_battle("Monster", 5, true, 0, func(_r: Dictionary) -> void: pass)
	await process_frame
	for ch in wm.get_children():
		if ch.has_signal("battle_finished"):
			ch.fx_speed = 0.0
			ch._on_flee()
	await process_frame
	var state: Dictionary = wm._capture_state()
	var t: String = GLog.export_text(state)
	_check(t.contains("NEUE PARTIE") and t.contains("Karte 321, Volk Orks"), "Karte und Volk stehen am Anfang")
	_check(t.contains("==== Tag 1:") and t.contains("==== Tag 4:"), "jeder Tag hat seine Lage")
	_check(t.contains("Spieler |") and t.count("Kraft") >= 4 * 4, "alle Parteien mit Kampfkraft (%d)" % t.count("Kraft"))
	_check(t.contains(">> Kampf gegen Monster") and t.contains("<< Kampfende: flee"), "Kampf mit Anfang und Ende")
	_check(not t.contains("STEP 3"), "keine Bauschritte der Karte")

	var raw: PackedByteArray = Marshalls.base64_to_raw(t.get_slice(GLog.SAVE_HEAD, 1).strip_edges())
	var back: Variant = JSON.parse_string(raw.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	_check(back is Dictionary and JSON.stringify(back) == JSON.stringify(JSON.parse_string(JSON.stringify(state))),
		"der Spielstand kommt unversehrt heraus")
	_check(t.length() <= GLog.EXPORT_MAX, "%d Zeichen, davon Spielstand %d" % [
		t.length(), t.get_slice(GLog.SAVE_HEAD, 1).length()])

	# Der Knopf steht in der Anleitung und auf der Schlusstafel.
	wm._on_help()
	_check(wm._help_panel.find_child("Protokoll", true, false) != null, "Knopf in der Anleitung")
	_check(wm._victory_panel.find_child("Protokoll", true, false) != null, "Knopf auf der Schlusstafel")
	# Neue Partie: die alte bleibt daneben.
	wm._start(322, 1)
	wm._log_new_game()
	t = GLog.export_text()
	_check(t.contains("VORIGE PARTIE") and t.contains("Karte 321") and t.contains("Karte 322"),
		"die vorige Partie ist noch dabei")
	wm.queue_free()
	await process_frame
	_done.append("_test_game")


func _test_errors() -> void:
	for i in 30:
		push_error("Probefehler")
	var t: String = GLog.export_text()
	_check(t.contains("!! FEHLER: Probefehler"), "Fehler werden gefangen")
	_check(t.count("Probefehler") == 1 and t.contains("30x FEHLER"), "Wiederholungen nur gezaehlt (%d)" % t.count("Probefehler"))
	_check(t.contains("test_game_log.gd"), "mit Fundstelle")
	_done.append("_test_errors")


func _test_shorten() -> void:
	var rows: Array = ["[0:00] ANFANG"]
	for i in 4000:
		rows.append("[0:01] " + GLog.DETAIL + "Zug %d" % i if i % 4 else "[0:01] Tag %d" % i)
	rows.append("[9:99] ENDE")
	var text: String = "\n".join(rows)
	var mild: String = GLog.shorten(text, text.length() - 5000)
	_check(mild.contains("Tag 0\n") and mild.contains("Tag 3996") and not mild.contains("Zug 1\n")
		and mild.contains("Zug 3999"), "zuerst gehen die aeltesten Einzelzuege")
	var hard: String = GLog.shorten(text, 6000)
	_check(hard.length() <= 6000 and hard.contains("ANFANG") and hard.contains("ENDE"),
		"hart gekuerzt: %d Zeichen, Anfang und Ende da" % hard.length())
	_done.append("_test_shorten")


func _test_crash() -> void:
	GLog.close()
	GLog.open(DIR)
	_check(GLog.export_text().contains("brach ohne Abschied ab"), "ein Absturz faellt auf")
	var n: int = GLog.export_text().count("brach ohne")
	GLog.line(GLog.BYE)
	GLog.close()
	GLog.open(DIR)
	_check(GLog.export_text().count("brach ohne") == n, "ein normales Ende nicht")
	_done.append("_test_crash")
