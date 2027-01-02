extends Node

# Spielprotokoll (It. 103). Schreibt mit, was in einer Partie passiert, damit
# sich hinterher klaeren laesst, warum etwas schiefging - auch das, was man
# auf dem Handy nicht sieht: Gegnerstaerken, Bildrate, Skriptfehler.
#
# NICHTS WIRD VERSCHICKT. Das Protokoll liegt auf dem Geraet; der Spieler
# kopiert es von Hand (Anleitung bzw. Schlusstafel) und fuegt es ein, wo er
# will. Es stehen nur Spieldaten und das Geraetemodell darin.
#
# Als Autoload misst dieser Knoten die Bildrate und oeffnet die Datei. In
# Tools-Skripten ist das Protokoll AUS, jeder Aufruf kehrt sofort zurueck.
# Ein Test schaltet es mit open() selbst ein.
#
# Lesen: tools/read_log.py zieht den Spielstand wieder heraus.

const DIR := "user://protokoll"
# Obergrenze fuers Kopieren, in Zeichen. Androids Zwischenablage vertraegt
# rund 500 000, danach stuerzt die App ab; ein Chat will weit weniger.
const EXPORT_MAX := 100000
const FILE_MAX := 3000000
# Einzelzuege im Kampf: beim Kuerzen gehen sie zuerst, die aeltesten vorweg.
const DETAIL := "  . "
const BYE := "-- App im Hintergrund oder beendet"
const SAVE_HEAD := "== SPIELSTAND (gzip, base64) =="

static var _dir: String = ""
static var _file: FileAccess = null
static var _mutex := Mutex.new()
static var _busy: bool = false
static var _last: String = ""
static var _errors: Dictionary = {}
static var _catcher: Catcher = null

# Bildrate je Ansicht
static var _view: String = ""
static var _ms: PackedFloat32Array = PackedFloat32Array()
static var _load_ms: float = 0.0
static var _settle: int = 0


class Catcher extends Logger:
	func _log_error(function: String, file: String, line: int, code: String,
			rationale: String, _editor_notify: bool, error_type: int,
			backtraces: Array[ScriptBacktrace]) -> void:
		var where: String = "%s:%d %s" % [file.get_file(), line, function]
		for bt in backtraces:
			if bt.get_frame_count() > 0:
				var steps: Array = []
				for i in mini(4, bt.get_frame_count()):
					steps.append("%s:%d" % [bt.get_frame_file(i).get_file(), bt.get_frame_line(i)])
				where += " <- " + " <- ".join(steps)
		load("res://scripts/core/GameLog.gd").fault("WARNUNG" if error_type == ERROR_TYPE_WARNING
			else "FEHLER", rationale if rationale != "" else code, where)

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Autoloads kommen AUCH bei "godot --script" in den Baum, nur ein Bild
	# spaeter als _init. Dort gehoert die Datei dem Test, nicht uns; zwei
	# Suiten nebeneinander schrieben sonst in dieselbe.
	if get_tree().get_script() == null:
		open()


func _process(delta: float) -> void:
	# Ueber eine Sekunde ist kein Bild, sondern die Rueckkehr aus dem Hintergrund.
	if _dir == "" or _view == "" or delta > 1.0:
		return
	# Die ersten Bilder nach einem Wechsel bauen die Szene auf - eigene Zahl.
	if _settle > 0:
		_settle -= 1
		_load_ms = maxf(_load_ms, delta * 1000.0)
	else:
		_ms.append(delta * 1000.0)
		if _ms.size() >= 20000:
			view(_view, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		view("")
		line(BYE)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		line("-- wieder da")
		view(_last_view)


static func is_on() -> bool:
	return _dir != ""


static func open(dir: String = DIR) -> void:
	close()
	DirAccess.make_dir_recursive_absolute(dir)
	var crashed: bool = false
	var path: String = dir + "/partie.log"
	if FileAccess.file_exists(path):
		_file = FileAccess.open(path, FileAccess.READ_WRITE)
		if _file != null and _file.get_length() > 0:
			var tail: int = mini(400, int(_file.get_length()))
			_file.seek(_file.get_length() - tail)
			crashed = not _file.get_buffer(tail).get_string_from_utf8().strip_edges().ends_with(BYE)
			_file.seek_end()
	else:
		_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return
	_dir = dir
	_last = ""
	_errors.clear()
	if _catcher == null:
		_catcher = Catcher.new()
	OS.add_logger(_catcher)
	if crashed:
		line("!! Letzte Sitzung brach ohne Abschied ab (Absturz oder hart beendet)")
	line("-- Start %s | Fassung %s | %s" % [
		Time.get_datetime_string_from_system(false, true), version(), device()])


static func close() -> void:
	if _dir == "":
		return
	OS.remove_logger(_catcher)
	_file = null
	_dir = ""
	_view = ""


static func version() -> String:
	var v: String = String(ProjectSettings.get_setting("application/config/version", ""))
	return v if v != "" else "dev"


static func device() -> String:
	var s: Vector2i = DisplayServer.window_get_size()
	return "%s, %s %s, %dx%d, %s" % [OS.get_model_name(), OS.get_name(), OS.get_version(),
		s.x, s.y, RenderingServer.get_video_adapter_name()]


# Neue Partie: die vorige bleibt daneben liegen. Wer verliert und gleich neu
# anfaengt, soll die verlorene noch zeigen koennen.
static func begin(head: String) -> void:
	if _dir == "":
		return
	_file = null
	DirAccess.rename_absolute(_dir + "/partie.log", _dir + "/vorige.log")
	_file = FileAccess.open(_dir + "/partie.log", FileAccess.WRITE)
	line("== NEUE PARTIE %s | Fassung %s | %s | %s" % [
		Time.get_datetime_string_from_system(false, true), version(), device(), head])


static func line(s: String) -> void:
	if _dir == "":
		return
	_mutex.lock()
	# _busy: scheitert das Schreiben selbst, meldet Godot einen Fehler, und
	# der Fehler landete wieder hier.
	# Status- und Kampfzeile sagen oft dasselbe; die Kampfzeile traegt "* ".
	var bare: String = s.trim_prefix("* ")
	if not _busy and bare != _last and _file != null and _file.get_position() < FILE_MAX:
		_busy = true
		_last = bare
		var t: int = Time.get_ticks_msec() / 1000
		_file.store_line("[%d:%02d] %s" % [t / 60, t % 60, s.replace("\n", " / ")])
		# Sofort auf die Platte: bei einem Absturz zaehlt die letzte Zeile.
		_file.flush()
		_busy = false
	_mutex.unlock()


static func detail(s: String) -> void:
	line(DETAIL + s)


# Derselbe Fehler kommt oft in jedem Bild. Einmal hinschreiben, dann zaehlen.
static func fault(kind: String, what: String, where: String) -> void:
	if _dir == "" or _busy:
		return
	_mutex.lock()
	var key: String = kind + " " + where
	var n: int = int(_errors.get(key, 0)) + 1
	_errors[key] = n
	if n == 1 and _errors.size() <= 60 or n == 100 or n == 10000:
		line("!! %s%s: %s @ %s" % [kind, "" if n == 1 else " (%dx)" % n, what, where])
	_mutex.unlock()


static var _last_view: String = ""

# Wechsel der Ansicht: die Bildrate der alten abrechnen, die neue beginnen.
static func view(name: String, force: bool = false) -> void:
	if _dir == "" or (name == _view and not force):
		return
	if _ms.size() >= 60:
		var sum: float = 0.0
		var hitches: int = 0
		for v in _ms:
			sum += v
			if v > 50.0:
				hitches += 1
		_ms.sort()
		line("~~ %s: %d s, %.0f Bilder/s, langsamste 1%% %.0f ms, schlimmstes %.0f ms, %d Ruckler, Aufbau %.0f ms, %d Zeichenaufrufe, %d MB Bildspeicher" % [
			_view, sum / 1000.0, _ms.size() * 1000.0 / sum,
			_ms[int(_ms.size() * 0.99)], _ms[_ms.size() - 1], hitches, _load_ms,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	_ms.clear()
	_load_ms = 0.0
	_settle = 10
	if name != "":
		_last_view = name
	_view = name


# --- Kopieren ---------------------------------------------------------------

static func export_text(save: Dictionary = {}) -> String:
	if _dir == "":
		return ""
	view(_view, true)
	var pack: String = ""
	if not save.is_empty():
		pack = "\n%s\n%s\n" % [SAVE_HEAD, Marshalls.raw_to_base64(
			JSON.stringify(save).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))]
	var head: String = "KROMEICH HEROES - SPIELPROTOKOLL\nFassung %s | %s\n" % [version(), device()]
	if not _errors.is_empty():
		head += "Fehler und Warnungen in dieser Sitzung:\n"
		for k in _errors.keys().slice(0, 20):
			head += "  %dx %s\n" % [_errors[k], k]
	var room: int = EXPORT_MAX - pack.length() - head.length() - 200
	var now: String = FileAccess.get_file_as_string(_dir + "/partie.log")
	# Kurze Partie? Dann ist wohl die davor gemeint.
	var before: String = ""
	if FileAccess.file_exists(_dir + "/vorige.log"):
		var share: int = maxi(room / 6, room - now.length())
		before = "\n== VORIGE PARTIE ==\n" + shorten(
			FileAccess.get_file_as_string(_dir + "/vorige.log"), share)
		room -= before.length()
	return head + before + "\n== DIESE PARTIE ==\n" + shorten(now, room) + pack


# Auf hoechstens `room` Zeichen: erst die Einzelzuege der aeltesten Kaempfe,
# dann die Mitte. Anfang (Startlage) und Ende (was zuletzt geschah) bleiben.
static func shorten(text: String, room: int) -> String:
	if text.length() <= room:
		return text
	var rows: PackedStringArray = text.split("\n")
	var over: int = text.length() - room
	var kept: PackedStringArray = PackedStringArray()
	for r in rows:
		if over > 0 and r.contains("] " + DETAIL):
			over -= r.length() + 1
		else:
			kept.append(r)
	text = "\n".join(kept)
	if text.length() <= room:
		return text
	var front: int = room / 6
	return text.left(front) + "\n[... gekürzt ...]\n" + text.right(room - front - 30)


# Beim Kopieren: das Neueste, was es gibt. Nach Sieg oder Niederlage ist der
# Spielstand geloescht, dann der aufgehobene letzte Tag (SaveManager).
static func copy(save: Dictionary) -> int:
	var t: String = export_text(save)
	if t != "":
		DisplayServer.clipboard_set(t)
	return t.length()
