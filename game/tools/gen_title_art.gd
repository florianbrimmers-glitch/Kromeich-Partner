extends SceneTree

# Titelbild und Volksbilder (It. 102), gerendert aus den EIGENEN 3D-Modellen.
#
#   xvfb-run -a godot --path game/ --fixed-fps 60 \
#       --rendering-method gl_compatibility --resolution 1080x2340 \
#       --script tools/gen_title_art.gd
#
# Schreibt assets/ui/title.webp und assets/ui/town_<volk>.webp. Danach
# `godot --headless --import`. BRAUCHT EINEN GRAFIKKONTEXT (kein --headless).
#
# Als BILD und nicht als lebende 3D-Szene: der Titelschirm soll sofort da
# sein, die Stadtmodelle allein sind 7 MB.

const City := preload("res://scripts/ui/CityView3D.gd")
const CREATURES := "res://assets/models/creatures.glb"
const Scene3D := preload("res://scripts/ui/Scene3D.gd")
const FACS := ["waldvolk", "menschen", "totenreich", "orks"]

# Wer vor der Burg steht: [Modell, x, z, Drehung in Grad, Groesse, y]
const ARMY := [
	["men_cavalier", -0.15, 6.5, 26.0, 1.15, 0.0],
	["men_crusader", 1.05, 6.2, -14.0, 1.1, 0.0],
	["men_spearman", -1.35, 6.35, 30.0, 1.1, 0.0],
	["men_spearman", -2.0, 5.7, 30.0, 1.1, 0.0],
	["men_spearman", -1.0, 5.2, 28.0, 1.1, 0.0],
	["men_archer", 0.75, 4.9, -10.0, 1.1, 0.0],
	["men_archer", 1.55, 5.2, -14.0, 1.1, 0.0],
	["men_monk", -2.75, 5.0, 30.0, 1.0, 0.0],
	["men_griffin", -2.5, -3.0, 50.0, 1.25, 7.0],
	["men_griffin", 2.9, -7.0, -78.0, 1.1, 8.3],
]


func _init() -> void:
	await process_frame
	var only: String = OS.get_environment("ONLY")
	if only == "" or only == "title":
		await _title()
	for f in FACS:
		if only == "" or only == f:
			await _town(f)
	quit()


func _city(fac: String, skip: Array = []) -> Node:
	var v = City.new()
	root.add_child(v)
	var layout: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/city_layout.json"))["buildings"]
	var blds: Array = []
	for id in layout.keys():
		if skip.has(id):
			continue
		var b: Dictionary = (layout[id] as Dictionary).duplicate()
		b["id"] = id
		b["built"] = true
		blds.append(b)
	v.refresh({"faction": fac, "buildings": blds, "seed": 7})
	return v


func _save(name: String, rect: Rect2i, size: Vector2i) -> void:
	for i in range(4):
		await process_frame
	var img: Image = root.get_texture().get_image().get_region(rect)
	img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	print(name, " ", img.save_webp("res://assets/ui/%s.webp" % name, true, 0.88))


func _title() -> void:
	# Ohne Mauer: davor steht das Heer.
	var v = _city("menschen", ["mauer"])
	# Spaeter Nachmittag: warmer Horizont, tiefes Blau oben.
	var sky: ShaderMaterial = v._sky_mat
	sky.set_shader_parameter("top_col", Color("#1d2f5e"))
	sky.set_shader_parameter("horizon_col", Color("#f0b070"))
	sky.set_shader_parameter("cloud_col", Color("#ffd9a8"))
	sky.set_shader_parameter("cloud_shade", Color("#8a5f78"))
	for c in v.get_children():
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
			env.fog_light_color = Color("#e0a070")
			env.fog_density = 0.008
			env.ambient_light_color = Color(0.72, 0.66, 0.78)
		elif c is DirectionalLight3D and (c as DirectionalLight3D).shadow_enabled:
			(c as DirectionalLight3D).rotation_degrees = Vector3(-24, -58, 0)
			(c as DirectionalLight3D).light_color = Color(1.0, 0.80, 0.55)
			(c as DirectionalLight3D).light_energy = 1.35
	var src: Node = (load(CREATURES) as PackedScene).instantiate()
	Scene3D.dress_all(src)
	for a in ARMY:
		var m := MeshInstance3D.new()
		m.mesh = (src.get_node(String(a[0])) as MeshInstance3D).mesh
		var ground: float = v.land_height(float(a[1]), float(a[2])) if float(a[5]) == 0.0 else 0.0
		m.position = Vector3(float(a[1]), ground + float(a[5]), float(a[2]))
		m.rotation_degrees.y = float(a[3])
		m.scale = Vector3.ONE * float(a[4])
		v.add_child(m)
	src.free()
	var cam: Camera3D = v._cam
	cam.fov = 46.0
	cam.position = Vector3(0.0, 3.1, 11.6)
	cam.look_at(Vector3(0.0, 0.1, -2.0), Vector3.UP)
	await _save("title", Rect2i(0, 0, 1080, 2340), Vector2i(1080, 2340))
	v.queue_free()
	await process_frame


# Streifen fuer die Volkswahl.
func _town(fac: String) -> void:
	var v = _city(fac)
	v._cam.fov = 38.0
	v._cam.position = Vector3(0.0, 4.6, 11.0)
	v._cam.look_at(Vector3(0.3, 3.4, -6.0), Vector3.UP)
	await _save("town_" + fac, Rect2i(0, 850, 1080, 380), Vector2i(800, 281))
	v.queue_free()
	await process_frame
