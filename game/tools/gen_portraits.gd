extends SceneTree

# Truppenbilder (It. 104): jede Kreatur aus creatures.glb als Bild fuer
# Heldenblatt, Garnison, Anwerben und Auskunft - dieselbe Figur wie im Kampf.
#
#   xvfb-run -a godot --path game/ --fixed-fps 60 \
#       --rendering-method gl_compatibility --resolution 512x512 \
#       --script tools/gen_portraits.gd
#
# Schreibt assets/units/bilder/<id>.webp, danach `godot --headless --import`.
# BRAUCHT EINEN GRAFIKKONTEXT (kein --headless).

const CREATURES := "res://assets/models/creatures.glb"
const Scene3D := preload("res://scripts/ui/Scene3D.gd")
const PX := 256
# Hintergrund je Volk: [Mitte, Rand]
const BACK := [
	[Color("#7fa05a"), Color("#1c2c17")],
	[Color("#7d93bd"), Color("#1a2440")],
	[Color("#8a6496"), Color("#231529")],
	[Color("#c58d55"), Color("#3a1d10")],
]
# Beste Seite und Ausschnitt je Kreatur: [Drehung, Mitte x, Mitte y, Groesse],
# als Anteil des Quadrats, das die ganze Figur fasst. Von Hand gewaehlt: in
# 100 Pixeln zaehlt das Gesicht, nicht der Schwanz.
const SHOT := {
	"elf_archer": [60.0, 0.43, 0.22, 0.60], "elf_dwarf": [-20.0, 0.46, 0.33, 0.84],
	"elf_goldwyrm": [20.0, 0.42, 0.36, 0.74], "elf_pegasus": [-20.0, 0.38, 0.42, 0.78],
	"elf_treant": [20.0, 0.45, 0.38, 0.74], "elf_treefather": [-35.0, 0.50, 0.24, 0.98],
	"elf_unicorn": [-20.0, 0.52, 0.34, 0.70], "men_angel": [20.0, 0.50, 0.42, 0.62],
	"men_archer": [20.0, 0.56, 0.28, 0.56], "men_cavalier": [20.0, 0.60, 0.50, 0.76],
	"men_crusader": [20.0, 0.52, 0.29, 0.66], "men_griffin": [20.0, 0.76, 0.42, 0.66],
	"men_monk": [60.0, 0.56, 0.11, 0.90], "men_spearman": [-20.0, 0.50, 0.32, 0.62],
	"nec_blackknight": [60.0, 0.47, 0.52, 0.68], "nec_bonedragon": [20.0, 0.42, 0.36, 0.76],
	"nec_lich": [-20.0, 0.48, 0.35, 0.66], "nec_skeleton": [-20.0, 0.52, 0.33, 0.64],
	"nec_vampire": [20.0, 0.50, 0.30, 0.60], "nec_wight": [20.0, 0.50, 0.30, 0.62],
	"nec_zombie": [-20.0, 0.50, 0.30, 0.60], "ork_behemoth": [20.0, 0.50, 0.36, 0.76],
	"ork_cyclops": [-20.0, 0.48, 0.36, 0.74], "ork_goblin": [20.0, 0.42, 0.30, 0.60],
	"ork_ogre": [-20.0, 0.47, 0.34, 0.68], "ork_orc": [20.0, 0.48, 0.30, 0.60],
	"ork_roc": [-60.0, 0.40, 0.38, 0.76], "ork_wolfrider": [60.0, 0.66, 0.30, 0.74],
}
const BACK_SHADER := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec3 mid : source_color;
uniform vec3 rim : source_color;
void fragment() {
	float d = distance(UV, vec2(0.5, 0.42));
	ALBEDO = mix(mid, rim, smoothstep(0.02, 0.36, d));
}
"""


func _init() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute("res://assets/units/bilder")
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 24.0
	root.add_child(cam)
	for l in [[Vector3(-38, 38, 0), Color(1.0, 0.92, 0.78), 0.74, true],
			[Vector3(-12, -65, 0), Color(0.62, 0.74, 1.0), 0.28, false],
			[Vector3(-25, 160, 0), Color(1.0, 0.85, 0.6), 0.45, false]]:
		var d := DirectionalLight3D.new()
		d.rotation_degrees = l[0]
		d.light_color = l[1]
		d.light_energy = l[2]
		d.shadow_enabled = l[3]
		root.add_child(d)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.75, 0.82)
	env.environment.ambient_light_energy = 0.38
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var back := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(60, 60)
	back.mesh = quad
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = BACK_SHADER
	back.material_override = mat
	root.add_child(back)

	var src: Node = (load(CREATURES) as PackedScene).instantiate()
	Scene3D.dress_all(src)
	for uid in UnitType.all_ids():
		var node: MeshInstance3D = src.get_node_or_null(String(uid)) as MeshInstance3D
		if node == null:
			push_error("Kein Modell fuer %s" % uid)
			continue
		var fig := MeshInstance3D.new()
		fig.mesh = node.mesh
		var shot: Array = SHOT[uid]
		fig.rotation_degrees.y = shot[0]
		root.add_child(fig)
		var c: Array = BACK[UnitType.faction_of(String(uid))]
		mat.set_shader_parameter("mid", c[0])
		mat.set_shader_parameter("rim", c[1])
		_frame(cam, fig, back, shot)
		for i in 4:
			await process_frame
		var img: Image = root.get_texture().get_image()
		img.resize(PX, PX, Image.INTERPOLATE_LANCZOS)
		_rim(img)
		img.save_webp("res://assets/units/bilder/%s.webp" % uid, true, 0.9)
		fig.free()
	src.free()
	print("fertig")
	quit()


# Bronzerahmen wie bei den Knoepfen (gen_ui_art.py), gleich ins Bild: so
# sitzt er ueberall gleich, egal wer das Bild zeigt.
func _rim(img: Image) -> void:
	for ring in 13:
		for i in range(ring, PX - ring):
			var t: float = float(i) / PX
			for e in [[i, ring, 0.0], [i, PX - 1 - ring, 1.0], [ring, i, t], [PX - 1 - ring, i, t]]:
				img.set_pixel(e[0], e[1], Color("#0d0805") if ring < 3 or ring > 10
					else Color("#e3bd6c").lerp(Color("#7a5121"), e[2]))


# Kamera auf die Figur: erst das Quadrat, das sie ganz fasst, darin dann der
# Ausschnitt aus SHOT.
func _frame(cam: Camera3D, fig: MeshInstance3D, back: MeshInstance3D, shot: Array) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in range(fig.mesh.get_surface_count()):
		var arr: Array = fig.mesh.surface_get_arrays(i)
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for k in range(cols.size()):
			if cols[k].a < 0.75:
				continue  # Zubehoer, siehe Scene3D.body_aabb
			var p: Vector3 = fig.basis * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)[k]
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var full: float = maxf(hi.y - lo.y, hi.x - lo.x) * 1.02
	var side: float = full * float(shot[3])
	var mid := Vector3((lo.x + hi.x) * 0.5 + full * (float(shot[1]) - 0.5),
		hi.y + full * (0.05 - float(shot[2])), 0.0)
	var dist: float = side * 0.5 / tan(deg_to_rad(cam.fov * 0.5))
	cam.position = mid + Vector3(0, side * 0.10, dist)
	cam.look_at(mid, Vector3.UP)
	back.position = mid + Vector3(0, -side * 0.3, -side * 2.2)
	back.scale = Vector3.ONE * side * 0.06
