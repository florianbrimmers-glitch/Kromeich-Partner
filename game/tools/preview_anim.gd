extends SceneTree

# Bildfolge der animierten Kreaturen (It. 107), OHNE Import: liest die glb
# direkt. Von der Zahl im Generator bis zum Bild vergehen so Sekunden.
#
#   GLB=/pfad/men_griffin.glb OUT=/pfad/folge.png xvfb-run -a godot --path game/ \
#       --rendering-method gl_compatibility --resolution 1600x1400 \
#       --script tools/preview_anim.gd
#
# GLB darf mehrere Dateien nennen (mit Komma): dann eine Zeile je Kreatur mit
# ausgewaehlten Augenblicken (MOMENTS) - der Kontaktbogen fuer den ganzen Satz.
# CLIPS=walk,attack waehlt Bewegungen aus, dann wird alles groesser.
# Eine Zeile je Bewegung, von links nach rechts die Zeit. YAW dreht die Figur
# (90 = wie der Spieler im Kampf). BRAUCHT EINEN GRAFIKKONTEXT.

const COLS := 8
const Scene3D := preload("res://scripts/ui/Scene3D.gd")
# EditorSceneFormatImporter.IMPORT_GENERATE_TANGENT_ARRAYS: das Relief braucht sie.
const WITH_TANGENTS := 8
# [Bewegung, Zeitpunkt 0..1]; wer nicht schiesst, zeigt dort den Treffer.
const MOMENTS := [["idle", 0.0], ["walk", 0.0], ["walk", 0.3], ["walk", 0.65],
	["attack", 0.3], ["attack", 0.5], ["shoot", 0.45], ["die", 1.0]]


func _init() -> void:
	await process_frame
	var yaw: float = float(OS.get_environment("YAW")) if OS.has_environment("YAW") else 90.0
	var files: PackedStringArray = OS.get_environment("GLB").split(",", false)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(files[0], st, WITH_TANGENTS) != OK:
		push_error("glb nicht lesbar")
		quit(1)
		return
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#5f7350")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.85)
	env.environment.ambient_light_energy = 0.5
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(80, 80)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("#6d8459")
	ground.material_override = gm
	root.add_child(ground)
	var names: Array = []
	var step := Vector2(1.55, 2.3)
	var probe: Node = doc.generate_scene(st)
	var ap0: AnimationPlayer = probe.find_children("*", "AnimationPlayer", true, false)[0]
	var want: PackedStringArray = OS.get_environment("CLIPS").split(",", false)
	if want.is_empty():
		want = PackedStringArray(["idle", "walk", "attack", "hit", "die"])
	for n in want:
		if ap0.has_animation(n):
			names.append(n)
	print("Bewegungen: ", ap0.get_animation_list())
	probe.free()
	if files.size() > 1:
		names = Array(files)
	for r in names.size():
		for c in COLS:
			if files.size() > 1 and c == 0:
				st = GLTFState.new()
				doc.append_from_file(files[r], st, WITH_TANGENTS)
			var fig: Node3D = doc.generate_scene(st)
			root.add_child(fig)
			Scene3D.dress_all(fig)
			fig.position = Vector3((c - (COLS - 1) * 0.5) * step.x, 0, (r - (names.size() - 1) * 0.5) * step.y)
			fig.rotation_degrees.y = yaw
			var ap: AnimationPlayer = fig.find_children("*", "AnimationPlayer", true, false)[0]
			if files.size() > 1:
				var m: Array = MOMENTS[c]
				var clip: String = m[0] if ap.has_animation(m[0]) else "hit"
				ap.play(clip)
				ap.seek(ap.get_animation(clip).length * float(m[1]), true)
				ap.pause()
				continue
			var a: Animation = ap.get_animation(names[r])
			ap.play(names[r])
			ap.seek(a.length * c / float(COLS - (1 if names[r] in ["attack", "hit", "die"] else 0)), true)
			ap.pause()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(names.size() * step.y * 0.76, COLS * step.x * root.size.y / root.size.x)
	cam.rotation_degrees.x = -46
	cam.position = Vector3(0, 20, 20 / tan(deg_to_rad(46)) + 0.2)
	root.add_child(cam)
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_environment("OUT"))
	quit()
