extends SceneTree
# Schattentest (It. 111): alle Truppen in Spielgroesse, einmal normal und
# einmal als schwarzer Umriss. Wer zwei Umrisse verwechselt, verwechselt im
# Kampf auch die Truppen.
#
#   OUT=/tmp/schatten xvfb-run -a godot --path game/ --fixed-fps 60 \
#       --rendering-method gl_compatibility --resolution 900x720 \
#       --script tools/preview_silhouettes.gd      # -> _n.png und _s.png
#
# DIR=<ordner> nimmt Modelle von dort statt aus assets/models/anim.
const S := preload("res://scripts/ui/BattleField3D.gd")
const S3 := preload("res://scripts/ui/Scene3D.gd")
func _init():
	RenderingServer.render_loop_enabled = false
	await process_frame
	var f = S.new(); root.add_child(f); await process_frame
	f._ensure_ground(0, 8, 8)
	var us = UnitType.all_ids()
	var dir: String = OS.get_environment("DIR") if OS.has_environment("DIR") else ProjectSettings.globalize_path("res://assets/models/anim")
	var mi_all := []
	for i in us.size():
		var doc := GLTFDocument.new(); var st := GLTFState.new()
		doc.append_from_file(dir + "/" + us[i] + ".glb", st, 8)
		var n: Node3D = doc.generate_scene(st); f.add_child(n); S3.dress_all(n)
		n.position = Vector3(1.0 * (i % 7), 0, 1.45 * (i / 7)); n.rotation_degrees.y = 60.0
		mi_all.append_array(n.find_children("*", "MeshInstance3D", true, false))
		var ap = n.find_children("*", "AnimationPlayer", true, false)[0]; ap.play("idle"); ap.seek(0.3, true); ap.pause()
	var cam := Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	# 1 Feld = 120 px wie im Kampf auf 1080 Breite
	cam.size = root.size.y / 120.0; cam.rotation_degrees = f._cam.rotation_degrees if f._cam else Vector3(-45, 0, 0)
	f.add_child(cam); cam.position = Vector3(3, 0.4, 2.3) + cam.basis.z * 14; cam.make_current()
	for t in ["n", "s"]:
		if t == "s":
			var b := StandardMaterial3D.new(); b.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; b.albedo_color = Color.BLACK
			for m in mi_all: m.material_override = b
			for c in f.get_children():
				if c is MeshInstance3D or c is MultiMeshInstance3D: c.visible = false
			for c in f.find_children("*", "WorldEnvironment", true, false): c.environment.background_mode = Environment.BG_COLOR; c.environment.background_color = Color.WHITE
		RenderingServer.render_loop_enabled = true
		for i in 4: await process_frame
		root.get_texture().get_image().save_png(OS.get_environment("OUT") + "_" + t + ".png")
		RenderingServer.render_loop_enabled = false
	quit()
