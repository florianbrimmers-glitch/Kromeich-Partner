extends "res://scripts/ui/Scene3D.gd"

# Raeumliche Ansicht der Weltkarte - im Stil der Heroes-4-Abenteuerkarte
# (It. 77; Grundlage It. 53).
#
# ZWEITE ANSICHT, KEIN ERSATZ. Beide lesen dasselbe Modell (`_map["tiles"]`,
# `_cities`, `_monsters`, `_objects`, `_fog_player`, `_costs`) - Wegfindung,
# Kampf, Balance und Spielstaende sind davon nicht beruehrt.
#
# KEINE LOGIK HIER. Alles kommt ueber `refresh(ctx)`.
#
# WAS SICH GEGENUEBER It. 53 GEAENDERT HAT: dort lag je Kachel eine Platte
# in ihrer Gelaendefarbe - die Karte sah aus wie ein Brettspiel. Die
# Abenteuerkarte von Heroes 4 hat KEINE Kachelkanten: Wiese laeuft in Wald
# und Sand ueber, Berge ragen auf, Wasser hat Ufer, Waelder sind dicht, und
# das Unerforschte liegt unter einem dunklen Schleier. Genau das baut diese
# Ansicht:
#
#   * EIN Gelaendenetz fuer die ganze Karte (`_build_land`), Hoehe aus
#     `ground_height` - Berge hoch, Wasser tief, alles Begehbare flach,
#     dazwischen weiche Uebergaenge. Farbe im Shader (world_land.gdshader)
#     aus Gewichten je Gelaendeart.
#   * WASSER als eigene Flaeche mit Ufersaum (world_water.gdshader).
#   * NEBEL als kleine Textur, eine Zelle je Kachel (`_fog_img`), gefiltert:
#     weicher Schleierrand, und unter dem Schleier wird das Gelaende flach.
#   * AUSSTATTUNG je Kachel aus nature.glb: dichte Waelder, Felsen und
#     Kiefern im Gebirge, Bueche und Gras auf der Wiese.
#   * STAEDTE, HELDEN, MONSTER aus den neuen Modellen: die Zitadelle der
#     Fraktion aus city.glb, der Held als Reiter, das Monster als seine
#     Kreatur aus creatures.glb.
#
# DER TIPP bleibt der Strahl auf y = 0 (Scene3D.cell_at). Das geht, weil
# alles BEGEHBARE flach bleibt (|h| <= WALK_MAX); hoch und tief sind nur
# Berge und Wasser, und die sind unpassierbar (Movement.base_cost).

const MODELS_PATH := "res://assets/models/world.glb"
const NATURE_PATH := "res://assets/models/nature.glb"
# Kartenobjekte im Heroes-4-Stil (tools/gen_mapobj3d.py). NACH world.glb
# geladen: gleiche Namen, die neuen ersetzen die alten Klotz-Modelle.
const MAPOBJ_PATH := "res://assets/models/mapobj.glb"
const CREATURES_PATH := "res://assets/models/creatures.glb"
const CITY_PATH := "res://assets/models/city.glb"
const LAND_SHADER := preload("res://scripts/ui/world_land.gdshader")
const WATER_SHADER := preload("res://scripts/ui/world_water.gdshader")
const DETAIL_TEX := "res://assets/textures/battle/detail_%s.png"

const TILE := 1.0

# Gelaendearten wie MapGen.TILE_*.
const T_GRASS := 0
const T_FOREST := 1
const T_WATER := 2
const T_MOUNTAIN := 3
const T_SAND := 4
const T_SWAMP := 5
const TERRAIN_NAMES := ["grass", "forest", "water", "mountain", "sand", "swamp"]

# Grundhoehe je Gelaendeart (Kachelmitte). Begehbares bleibt in WALK_MAX.
const BASE_HEIGHT := {0: 0.0, 1: 0.02, 2: -0.34, 3: 0.55, 4: -0.02, 5: -0.04}
const WALK_MAX := 0.05
const WATER_LEVEL := -0.08
# Zusaetzliche Zackenhoehe im Gebirge.
const MOUNTAIN_PEAK := 0.60

# Unerforschter Rand um die Karte, damit die Karte nicht im Leeren endet.
const MARGIN := 12
# Breite des flachen Nebelrahmens darum herum.
const FRAME := 60.0
# Netzaufloesung: Unterteilungen je Kachel.
const SUBDIV := 4

# Nebelstufen als Helligkeit in der Nebeltextur (siehe Shader).
const VIS_HIDDEN := 0.0
const VIS_EXPLORED := 0.5
const VIS_OUT_OF_REACH := 0.75
const VIS_REACH := 1.0

# Instanzfarbe der Ausstattung und Figuren je Nebelstufe.
const FOG_DIM := Color(0.48, 0.50, 0.56)
const OUT_OF_REACH := Color(0.70, 0.72, 0.76)

# Was auf einer Kachel steht, je Gelaendeart: [Praefix, Anzahl, Zielhoehe].
# Zielhoehe in Kacheln - die Modelle aus nature.glb haben verschiedene
# Groessen, also wird jedes auf seine Hoehe eingepasst (`_fit_scale`).
const SCATTER := {
	0: [["grass_", 3, 0.12], ["flower_", 1, 0.10], ["shrub_autumn_", 0.18, 0.30],
		["bush_plain_", 0.15, 0.28], ["boulder_", 0.06, 0.22], ["tree_leaf_", 0.08, 0.75]],
	1: [["tree_leaf_", 2.2, 0.80], ["tree_pine_", 1.4, 0.95], ["bush_plain_", 0.5, 0.30],
		["grass_", 1, 0.12]],
	3: [["boulder_", 0.7, 0.26], ["tree_pine_", 1.1, 0.75]],
	4: [["rock_", 0.3, 0.12], ["bare_", 0.10, 0.55]],
	5: [["grass_", 2.5, 0.16], ["bare_", 0.6, 0.65], ["shrub_green_", 0.4, 0.28]],
}

# Die Dinge auf der Karte.
const CITY_MODEL := "b_%s_zitadelle"
const CITY_FRONT := 0.62
const CITY_SIZE := 1.15          # Breite der Stadt in Kacheln
const HERO_MODEL := "men_cavalier"
const FIGURE_SIZE := 0.80        # Raumdiagonale von Held und Monster
# Helden ueberragen ihr Feld (It. 109): sie sind das, was man sucht. Ein
# Kavalier als MONSTER bleibt so gross wie die anderen.
const HERO_GROW := 1.35
const OBJECT_SIZE := 0.75
# Ab und zu regt sich ein Monster: Abstand in Sekunden.
const FIDGET := Vector2(9.0, 26.0)
const FALL_SEC := 1.5
# Was sich dreht: Modell -> [Teil, Nabe, Umdrehungen je Sekunde]. Die Teile
# sind in gen_mapobj3d.py um ihren Nullpunkt gebaut.
const SPIN := {
	"obj_windmill": ["spin_windmill", Vector3(0.0, 0.48, 0.11), 0.10],
	"obj_watermill": ["spin_watermill", Vector3(-0.10, 0.16, 0.06), -0.14],
}

# Fuer Werkzeuge und Tests: welche Modelle die Ansicht anfordert.
# Drehung stehender Figuren: leicht aus der Kameraachse.
const REST_ROT := PI * 0.12
const RING_MODEL := "marker_ring"
const DISC_MODEL := "marker_disc"

var _built: bool = false
var _land: MeshInstance3D = null
var _water: MeshInstance3D = null
# Nebel rund um das Gelaendenetz, damit das Bild auch weit herausgezoomt
# nicht im Schwarzen endet.
var _frame: MeshInstance3D = null
# Der Ring unter dem Helden, der gerade laeuft (It. 87): eigener Knoten, damit
# ein Schritt nicht die ganze Karte neu aufstellt.
var _walker_ring: MultiMeshInstance3D = null
var _walker_key: String = ""

# Bewegte Figuren (It. 109): "h<kennung>" Held, "m<x>,<y>" Monster. Derselbe
# Held behaelt seine Figur, ob er steht oder laeuft.
var _actors: Dictionary = {}
var _placed: Dictionary = {}
# Besiegte, die gerade umfallen: [{actor, left}]
var _falling: Array = []
var _clock: float = 0.0
var _view_rect := Rect2(-1000, -1000, 2000, 2000)
var _land_key: String = ""
var _w: int = 0
var _h: int = 0
var _tiles: Array = []
var _fog_img: Image = null
var _fog_tex: ImageTexture = null
var _noise := FastNoiseLite.new()
var _noise_tex: Texture2D = null
# Ausstattung je Kachel: index -> Array[{model, pos, rot, scale}].
var _scatter: Dictionary = {}
var _fit_cache: Dictionary = {}


func _init() -> void:
	model_paths = [MODELS_PATH, MAPOBJ_PATH, NATURE_PATH, CREATURES_PATH, CITY_PATH]
	# STEILER ALS IM KAMPF (-34 bis It. 86). Flach sieht huebscher aus, aber
	# ein Berg verdeckte zwei Reihen hinter sich: auf Seed 4711 waren Held
	# UND Startstadt zu Spielbeginn unsichtbar. Steiler nutzt ausserdem das
	# hohe Handybild besser aus.
	pitch_deg = -52.0
	cam_up = 11.0
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.35
	_noise.fractal_octaves = 3
	_noise.seed = 2027


func _ready() -> void:
	super()
	_soften_light()


# Licht wie auf dem Schlachtfeld (am Heroes-4-Bild gemessen, It. 72b).
func _soften_light() -> void:
	for c in get_children():
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
			env.adjustment_enabled = true
			env.adjustment_saturation = 0.70
			env.tonemap_exposure = 0.85
			env.ambient_light_color = Color(0.78, 0.76, 0.70)
			env.ambient_light_energy = 0.42
			env.background_color = Color(0.05, 0.06, 0.08)
		elif c is DirectionalLight3D and (c as DirectionalLight3D).shadow_enabled:
			var sun := c as DirectionalLight3D
			sun.light_energy = 0.9
			sun.light_color = Color(1.0, 0.94, 0.82)


# --- Hoehe -------------------------------------------------------------------

func _tile_at(x: int, y: int) -> int:
	x = clampi(x, 0, _w - 1)
	y = clampi(y, 0, _h - 1)
	return int(_tiles[y * _w + x])


# Gewicht je Gelaendeart an einer Stelle: weiche Mischung der vier
# naechsten Kachelmitten. Die Glaettung (smoothstep auf dem Anteil) laesst
# jede Kachelmitte REIN stehen - nur zwischen den Kacheln wird gemischt.
func _weights(fx: float, fz: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([0, 0, 0, 0, 0, 0])
	var x0: int = int(floor(fx))
	var z0: int = int(floor(fz))
	var tx: float = smoothstep(0.0, 1.0, fx - float(x0))
	var tz: float = smoothstep(0.0, 1.0, fz - float(z0))
	out[_tile_at(x0, z0)] += (1.0 - tx) * (1.0 - tz)
	out[_tile_at(x0 + 1, z0)] += tx * (1.0 - tz)
	out[_tile_at(x0, z0 + 1)] += (1.0 - tx) * tz
	out[_tile_at(x0 + 1, z0 + 1)] += tx * tz
	return out


# DIE EINE HOEHE. Netz, Ausstattung und Figuren lesen hier.
func ground_height(fx: float, fz: float) -> float:
	if _tiles.is_empty():
		return 0.0
	var wt := _weights(fx, fz)
	var h := 0.0
	for t in range(6):
		h += wt[t] * float(BASE_HEIGHT[t])
	# Zacken im Gebirge: Rauschen, nur wo Berg ist.
	var m: float = wt[T_MOUNTAIN]
	if m > 0.0:
		var r: float = 1.0 - absf(_noise.get_noise_2d(fx * 1.4, fz * 1.4))
		h += m * m * MOUNTAIN_PEAK * (r * r * 1.2 + 0.25 * _noise.get_noise_2d(fx * 3.1, fz * 3.1))
	# Wasser: Mulde zur Mitte hin tiefer.
	h += wt[T_WATER] * 0.05 * _noise.get_noise_2d(fx * 2.0, fz * 2.0)
	# Feine Unebenheit, auf Begehbarem kaum.
	h += 0.015 * _noise.get_noise_2d(fx * 4.0, fz * 4.0)
	return h


# --- Aufbau des Gelaendes ----------------------------------------------------

func _build_land() -> void:
	var nx: int = (_w - 1 + 2 * MARGIN) * SUBDIV + 1
	var nz: int = (_h - 1 + 2 * MARGIN) * SUBDIV + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(nx * nz)
	norms.resize(nx * nz)
	cols.resize(nx * nz)
	var step: float = 1.0 / float(SUBDIV)
	# Hoehen EINMAL ins Gitter, Normalen aus den Nachbarn. Fuenf Aufrufe
	# der Hoehenfunktion je Punkt (fuer die Normale) haetten beim ersten
	# Einschalten auf dem Handy spuerbar gedauert - die Karte hat rund
	# 30.000 Punkte.
	for j in range(nz):
		for i in range(nx):
			var x: float = -float(MARGIN) + float(i) * step
			var z: float = -float(MARGIN) + float(j) * step
			var k: int = j * nx + i
			verts[k] = Vector3(x, ground_height(x, z), z)
			var wt := _weights(x, z)
			cols[k] = Color(wt[T_FOREST], wt[T_SAND], wt[T_SWAMP], wt[T_MOUNTAIN])
	for j in range(nz):
		for i in range(nx):
			var l: float = verts[j * nx + maxi(i - 1, 0)].y
			var r: float = verts[j * nx + mini(i + 1, nx - 1)].y
			var u: float = verts[maxi(j - 1, 0) * nx + i].y
			var d: float = verts[mini(j + 1, nz - 1) * nx + i].y
			norms[j * nx + i] = Vector3(l - r, 2.0 * step, u - d).normalized()
	var idx := PackedInt32Array()
	idx.resize((nx - 1) * (nz - 1) * 6)
	var q := 0
	for j in range(nz - 1):
		for i in range(nx - 1):
			var a: int = j * nx + i
			idx[q] = a
			idx[q + 1] = a + 1
			idx[q + 2] = a + nx
			idx[q + 3] = a + 1
			idx[q + 4] = a + nx + 1
			idx[q + 5] = a + nx
			q += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	if _noise_tex == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_octaves = 4
		n.seed = 4711
		var img: Image = n.get_seamless_image(512, 512)
		img.generate_mipmaps()
		_noise_tex = ImageTexture.create_from_image(img)
	_fog_img = Image.create(_w, _h, false, Image.FORMAT_L8)
	_fog_tex = ImageTexture.create_from_image(_fog_img)
	var wimg := Image.create(_w, _h, false, Image.FORMAT_L8)
	for y in range(_h):
		for x in range(_w):
			wimg.set_pixel(x, y, Color.WHITE if _tile_at(x, y) == T_WATER else Color.BLACK)
	var wtex := ImageTexture.create_from_image(wimg)

	if _land == null:
		_land = MeshInstance3D.new()
		_land.name = "Gelaende"
		var mat := ShaderMaterial.new()
		mat.shader = LAND_SHADER
		mat.set_shader_parameter("detail_a", load(DETAIL_TEX % "grass_a"))
		mat.set_shader_parameter("detail_b", load(DETAIL_TEX % "grass_b"))
		mat.set_shader_parameter("detail_dirt", load(DETAIL_TEX % "dirt"))
		_land.material_override = mat
		add_child(_land)
		_water = MeshInstance3D.new()
		_water.name = "Wasser"
		var wm := ShaderMaterial.new()
		wm.shader = WATER_SHADER
		_water.material_override = wm
		_water.mesh = PlaneMesh.new()
		add_child(_water)
		_frame = MeshInstance3D.new()
		_frame.name = "Nebelrahmen"
		_frame.material_override = mat
		_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_frame)
	_land.mesh = mesh
	_frame.mesh = _build_frame()
	var lm := _land.material_override as ShaderMaterial
	lm.set_shader_parameter("noise", _noise_tex)
	lm.set_shader_parameter("fog_tex", _fog_tex)
	lm.set_shader_parameter("map_size", Vector2(_w, _h))
	lm.set_shader_parameter("water_level", WATER_LEVEL)
	var wmat := _water.material_override as ShaderMaterial
	wmat.set_shader_parameter("noise", _noise_tex)
	wmat.set_shader_parameter("fog_tex", _fog_tex)
	wmat.set_shader_parameter("water_mask", wtex)
	wmat.set_shader_parameter("map_size", Vector2(_w, _h))
	(_water.mesh as PlaneMesh).size = Vector2(_w - 1 + 2 * MARGIN, _h - 1 + 2 * MARGIN)
	_water.position = Vector3((_w - 1) * 0.5, WATER_LEVEL, (_h - 1) * 0.5)
	_build_scatter()


# Vier flache Streifen um das Gelaendenetz. Dasselbe Material: ausserhalb
# der Karte rechnet der Shader ohnehin nur noch Schleier, und so laeuft
# dessen Muster ohne Naht weiter. MARGIN groesser zu machen waere der
# naheliegende Weg gewesen - er haette das Netz auf dem Handy verdoppelt.
func _build_frame() -> ArrayMesh:
	var x0: float = -float(MARGIN)
	var z0: float = -float(MARGIN)
	var x1: float = float(_w - 1 + MARGIN)
	var z1: float = float(_h - 1 + MARGIN)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in [Rect2(x0 - FRAME, z0 - FRAME, x1 - x0 + 2.0 * FRAME, FRAME),
			Rect2(x0 - FRAME, z1, x1 - x0 + 2.0 * FRAME, FRAME),
			Rect2(x0 - FRAME, z0, FRAME, z1 - z0),
			Rect2(x1, z0, FRAME, z1 - z0)]:
		var a := Vector3(r.position.x, 0.02, r.position.y)
		var b := Vector3(r.end.x, 0.02, r.position.y)
		var c := Vector3(r.position.x, 0.02, r.end.y)
		var d := Vector3(r.end.x, 0.02, r.end.y)
		for v in [a, b, c, b, d, c]:
			st.set_normal(Vector3.UP)
			st.set_color(Color(0, 0, 0, 0))
			st.add_vertex(v)
	return st.commit()


# Modellgroesse einpassen: jedes Ausstattungsteil auf seine Zielhoehe.
func _fit_scale(model: String, target_h: float) -> float:
	if not _meshes.has(model):
		return 1.0
	if not _fit_cache.has(model):
		var a: AABB = (_meshes[model] as Mesh).get_aabb()
		_fit_cache[model] = maxf(0.01, a.size.y)
	return target_h / float(_fit_cache[model])


# Ausstattung je Kachel, EINMAL je Karte gewuerfelt (deterministisch aus
# Lage und Seed), danach nur noch nach Nebel ein- und ausgeblendet.
func _build_scatter() -> void:
	_scatter.clear()
	var pools: Dictionary = {}
	for k in _meshes.keys():
		for t in SCATTER.keys():
			for e in (SCATTER[t] as Array):
				var pre: String = String((e as Array)[0])
				if String(k).begins_with(pre):
					if not pools.has(pre):
						pools[pre] = []
					if not (pools[pre] as Array).has(k):
						(pools[pre] as Array).append(String(k))
	for pre in pools.keys():
		(pools[pre] as Array).sort()
	for y in range(_h):
		for x in range(_w):
			var t: int = _tile_at(x, y)
			if not SCATTER.has(t):
				continue
			var items: Array = []
			var salt := 0
			for e in (SCATTER[t] as Array):
				var ea: Array = e
				var pre: String = String(ea[0])
				if not pools.has(pre):
					continue
				var pool: Array = pools[pre]
				var want: float = float(ea[1])
				var n: int = int(floor(want))
				salt += 13
				if float(hash3(x, y, salt) % 1000) / 1000.0 < want - float(n):
					n += 1
				for i in range(n):
					var hh: int = hash3(x, y, salt + 101 + i * 37)
					var model: String = String(pool[hh % pool.size()])
					# Waelder stehen bis an den Kachelrand, sonst bleiben
					# Gassen, durch die man das Kachelraster wieder sieht.
					var spread: float = 0.92 if t == T_FOREST else 0.72
					var px: float = float(x) + (float((hh / 7) % 1000) / 1000.0 - 0.5) * spread
					var pz: float = float(y) + (float((hh / 7000) % 1000) / 1000.0 - 0.5) * spread
					var th: float = float(ea[2]) * (0.80 + float((hh / 70) % 40) * 0.01)
					var sc: float = _fit_scale(model, th)
					items.append({"model": model,
						"pos": Vector3(px, ground_height(px, pz) - 0.01, pz),
						"rot": float(hh % 360) * PI / 180.0,
						"scale": Vector3(sc, sc, sc)})
			_scatter[y * _w + x] = items


# --- Die eine Schnittstelle nach aussen -----------------------------------

# ctx:
#   tiles       Array[int]        Gelaendearten, width * height
#   width/height int
#   fog         Array[int]        FOG_HIDDEN / EXPLORED / VISIBLE
#   seed        int
#   cities      Array[{pos, faction, color}]
#   faction_dirs Array[String]    Fraktions-Index -> Verzeichnisname
#   monsters    Array[{pos, unit, color}]
#   walker      Kennung des Helden, der gerade laeuft (steht NICHT in heroes)
#   objects     Array[{pos, kind}]
#   heroes      Array[{id, pos, color, cloth, rot, front}]
#   enemies     Array[{id, pos, color, cloth, rot, front}]
#   object_model Dictionary       kind -> Modellname
#   reach       Array[Vector2i]   Felder in Zugreichweite; LEER heisst
#                                 "keine Angabe" und dunkelt nichts ab
func refresh(ctx: Dictionary) -> void:
	if _meshes.is_empty():
		return
	var w: int = int(ctx.get("width", 0))
	var h: int = int(ctx.get("height", 0))
	var tiles: Array = ctx.get("tiles", []) as Array
	var fog: Array = ctx.get("fog", []) as Array
	if w <= 0 or h <= 0 or tiles.size() < w * h:
		return
	var key: String = "%d|%d|%d|%d" % [w, h, int(ctx.get("seed", 0)), hash(tiles)]
	if key != _land_key:
		_w = w
		_h = h
		_tiles = tiles.duplicate()
		_build_land()
		_land_key = key
		# Neue Karte: niemand faellt um, alle sind einfach weg.
		for k in _actors.keys():
			(_actors[k]["node"] as Node3D).queue_free()
		_actors.clear()

	var reach: Dictionary = {}
	for r in (ctx.get("reach", []) as Array):
		reach[r] = true
	var has_reach: bool = not reach.is_empty()

	# Nebeltextur und Ausstattung nach Nebel.
	var per_model: Dictionary = {}
	for y in range(h):
		for x in range(w):
			var i: int = y * w + x
			var f: int = int(fog[i]) if i < fog.size() else 2
			var v: float = VIS_HIDDEN
			var col := Color.WHITE
			if f == 1:
				v = VIS_EXPLORED
				col = FOG_DIM
			elif f == 2:
				v = VIS_OUT_OF_REACH if (has_reach and not reach.has(Vector2i(x, y))) \
					else VIS_REACH
				col = OUT_OF_REACH if v < VIS_REACH else Color.WHITE
			_fog_img.set_pixel(x, y, Color(v, v, v))
			if f == 0:
				continue
			for it in (_scatter.get(i, []) as Array):
				var d: Dictionary = it
				var m: String = String(d["model"])
				if not per_model.has(m):
					per_model[m] = []
				(per_model[m] as Array).append({"pos": d["pos"], "rot": d["rot"],
					"scale": d["scale"], "color": col})
	_fog_tex.update(_fog_img)

	_placed.clear()
	# Wer angekommen ist, steht ab jetzt wieder fest - sonst galoppierte er auf
	# der Stelle weiter.
	var walker: int = int(ctx.get("walker", 0))
	_walker_key = "h%d" % walker if walker != 0 else ""
	_place_things(ctx, fog, w, per_model)
	_drop_actors(fog, w, walker)
	for name in per_model.keys():
		_fill(String(name), per_model[name])
	_clear_except(per_model, [])
	_spinning.clear()
	for m in SPIN.keys():
		if per_model.has(SPIN[m][0]):
			_spinning[SPIN[m][0]] = per_model[SPIN[m][0]]
	_spin()
	_built = true


# DAS MODELL SAGT WAS, DER RING SAGT WEM (It. 53): das Modell steht in
# seinen eigenen Farben, die Zugehoerigkeit liegt als Ring (Stadt, Held)
# oder Scheibe (Monster: Bedrohung) darunter.
func _place_things(ctx: Dictionary, fog: Array, w: int, per_model: Dictionary) -> void:
	var add := func(model: String, cell: Vector2i, size: float, mark: String,
			mark_col: Color, mark_scale: float = 1.0, rot: float = REST_ROT,
			front: bool = false, key: String = "", cloth: Variant = null) -> void:
		var i: int = cell.y * w + cell.x
		if i < 0 or i >= _tiles.size() or not _meshes.has(model):
			return
		var f: int = int(fog[i]) if i < fog.size() else 2
		if f == 0:
			return
		var pos := Vector3(float(cell.x), ground_height(cell.x, cell.y), float(cell.y))
		# Ein Held in der Stadt steht VOR dem Tor, sonst steckt er unsichtbar
		# in den Mauern (It. 95).
		if front:
			pos.z += CITY_FRONT
		var dim: Color = Color.WHITE if f == 2 else FOG_DIM
		var sc: float = model_scale(model, size) * (HERO_GROW if key.begins_with("h") else 1.0)
		if key != "" and f == 2 and has_actor(model):
			# Im Blickfeld bewegt es sich; im erkundeten Nebel steht das
			# starre Modell - dort sieht man eine Erinnerung.
			_stand(key, model, pos, rot, sc, cloth)
		else:
			if not per_model.has(model):
				per_model[model] = []
			(per_model[model] as Array).append({"pos": pos, "color": dim,
				"scale": Vector3(sc, sc, sc), "rot": rot})
		if SPIN.has(model) and _meshes.has(SPIN[model][0]):
			var part: String = SPIN[model][0]
			if not per_model.has(part):
				per_model[part] = []
			(per_model[part] as Array).append({"pos": pos + Basis(Vector3.UP, rot) * (SPIN[model][1] as Vector3),
				"rot": rot, "color": dim, "turns": float(SPIN[model][2])})
		if mark == "" or not _meshes.has(mark):
			return
		if not per_model.has(mark):
			per_model[mark] = []
		(per_model[mark] as Array).append({"pos": pos + Vector3(0, 0.01, 0),
			"scale": Vector3(mark_scale, 1.0, mark_scale),
			"color": mark_col if f == 2 else mark_col * FOG_DIM})

	var fac_names: Array = ctx.get("faction_dirs", [])
	for c in (ctx.get("cities", []) as Array):
		var cd: Dictionary = c as Dictionary
		var fi: int = int(cd.get("faction", 1))
		var fname: String = String(fac_names[fi]) if fi < fac_names.size() else "menschen"
		var model: String = CITY_MODEL % fname
		if not _meshes.has(model):
			model = "city_" + fname
		add.call(model, Vector2i(cd["pos"]), -CITY_SIZE, RING_MODEL,
			cd.get("color", Color.WHITE) as Color, 1.35)
	var omap: Dictionary = ctx.get("object_model", {}) as Dictionary
	for o in (ctx.get("objects", []) as Array):
		var od: Dictionary = o as Dictionary
		var model: String = String(omap.get(int(od.get("kind", -1)), ""))
		# Einzelnes Objekt mit eigenem Modell (Minenart, It. 80) - nur, wenn
		# es das Modell gibt; sonst das der Art.
		var own: String = String(od.get("model", ""))
		if own != "" and _meshes.has(own):
			model = own
		if model != "":
			add.call(model, Vector2i(od["pos"]), 0.0, "", Color.WHITE)
	for m in (ctx.get("monsters", []) as Array):
		var md: Dictionary = m as Dictionary
		var unit: String = String(md.get("unit", ""))
		var model: String = unit if _meshes.has(unit) else "monster"
		add.call(model, Vector2i(md["pos"]), FIGURE_SIZE if model == unit else 0.0,
			DISC_MODEL, md.get("color", Color(0.9, 0.35, 0.3)) as Color, 1.0, REST_ROT, false,
			"m%d,%d" % [(md["pos"] as Vector2i).x, (md["pos"] as Vector2i).y] if model == unit else "")
	for e in (ctx.get("enemies", []) as Array):
		add.call(HERO_MODEL, Vector2i((e as Dictionary)["pos"]), FIGURE_SIZE,
			RING_MODEL, (e as Dictionary).get("color", Color(0.9, 0.3, 0.3)) as Color, 1.0,
			float((e as Dictionary).get("rot", REST_ROT)),
			bool((e as Dictionary).get("front", false)),
			"h%d" % int((e as Dictionary).get("id", 0)), (e as Dictionary).get("cloth"))
	for hh in (ctx.get("heroes", []) as Array):
		add.call(HERO_MODEL, Vector2i((hh as Dictionary)["pos"]), FIGURE_SIZE,
			RING_MODEL, (hh as Dictionary).get("color", Color.WHITE) as Color, 1.0,
			float((hh as Dictionary).get("rot", REST_ROT)),
			bool((hh as Dictionary).get("front", false)),
			"h%d" % int((hh as Dictionary).get("id", 0)), (hh as Dictionary).get("cloth"))


# Massstab eines Dings auf der Karte.
#   size > 0: Raumdiagonale (Figuren - dieselbe Groessenregel wie
#             fit_to_tier, damit ein Drache groesser bleibt als ein Goblin,
#             aber jedes Ding auf seine Kachel passt).
#   size < 0: Breite in Kacheln (Stadt).
#   size = 0: wie gebaut (die Kartenobjekte aus world.glb).
func model_scale(model: String, size: float) -> float:
	if size == 0.0 or not _meshes.has(model):
		return 1.0
	var a: AABB = (_meshes[model] as Mesh).get_aabb()
	if size < 0.0:
		return -size / maxf(0.01, maxf(a.size.x, a.size.z))
	# Figuren: Diagonale, aber nie breiter als eine Kachel.
	var k: float = size / maxf(0.01, a.size.length()) * 1.6
	return minf(k, 0.95 / maxf(0.01, maxf(a.size.x, a.size.z)))


# Kamera auf denselben Ausschnitt wie die 2D-Karte.
func look_at_map(center: Vector2, tiles_across: float) -> void:
	# KAMERAHOEHE FOLGT DEM ZOOM. Bei orthogonaler Sicht aendert die Hoehe
	# das Bild nicht - aber steht die Kamera zu tief, liegt der untere
	# Bildrand HINTER ihr und wird abgeschnitten. Auf dem hohen
	# Handybildschirm war das ein schwarzer Balken unter der Karte.
	if _cam != null and _cam.get_viewport() != null:
		var vs: Vector2 = _cam.get_viewport().get_visible_rect().size
		var half_rows: float = 0.5 * tiles_across * vs.y / maxf(1.0, vs.x) \
			/ vertical_scale()
		cam_up = maxf(11.0, half_rows * 0.5 + 3.0)
		# Mit Rand: Figuren ragen ueber ihr Feld hinaus.
		var half := Vector2(tiles_across * 0.5 + 1.0, half_rows + 2.0)
		_view_rect = Rect2(center - half, half * 2.0)
	look_at_cells(center, tiles_across)


# Wie hoch eine Kachel im Bild ist, gemessen an ihrer Breite. Die Kamera
# blickt flach, also ist sie gestaucht. JEDE Umrechnung von Bildpunkten auf
# Felder braucht diese Zahl - ohne sie lief die Karte dem Finger davon.
func vertical_scale() -> float:
	return sin(deg_to_rad(absf(pitch_deg)))


# Den laufenden Helden zeigen. `at` in Kacheln (Bruchteile erlaubt),
# `step_sec` = Sekunden je Feld, 0 = er steht (vor dem Gegner).
func set_walker(id: int, at: Vector2, rot: float, color: Color, cloth: Color, step_sec: float) -> void:
	if not has_actor(HERO_MODEL):
		return
	_walker_key = "h%d" % id
	var pos := Vector3(at.x, ground_height(at.x, at.y), at.y)
	_stand(_walker_key, HERO_MODEL, pos, rot,
		model_scale(HERO_MODEL, FIGURE_SIZE) * HERO_GROW, cloth)
	var a: Dictionary = _actors[_walker_key]
	# Beim Laufen dreht der Schirm selbst weich (_face); hier sofort.
	(a["node"] as Node3D).rotation.y = rot
	if step_sec > 0.0:
		_act(a, "walk", clampf((a["player"] as AnimationPlayer).get_animation("walk").length
			/ (step_sec * CELLS_PER_STRIDE), 1.0, 3.2))
	else:
		_act(a, "idle")
	if _walker_ring == null and _meshes.has(RING_MODEL):
		_walker_ring = MultiMeshInstance3D.new()
		_walker_ring.name = "LaeuferRing"
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _meshes[RING_MODEL]
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		_walker_ring.multimesh = mm
		add_child(_walker_ring)
	if _walker_ring != null:
		_walker_ring.visible = true
		_walker_ring.position = pos + Vector3(0, 0.01, 0)
		_walker_ring.multimesh.set_instance_color(0, color)


func hide_walker() -> void:
	if _walker_ring != null:
		_walker_ring.visible = false
	# Steht er inzwischen wieder fest auf der Karte, bleibt die Figur.
	if _walker_key != "" and not _placed.has(_walker_key) and _actors.has(_walker_key):
		_actors[_walker_key]["hidden"] = true
	_walker_key = ""


# --- Bewegte Figuren (It. 109) ---------------------------------------------

# Ein Galoppsprung traegt ueber so viele Felder.
const CELLS_PER_STRIDE := 1.25
var _spinning: Dictionary = {}


func _stand(key: String, uid: String, pos: Vector3, rot: float, size: float, cloth: Variant) -> void:
	_placed[key] = true
	if _actors.has(key) and String(_actors[key]["type"]) != uid:
		(_actors[key]["node"] as Node3D).queue_free()
		_actors.erase(key)
	var fresh: bool = not _actors.has(key)
	if fresh:
		_actors[key] = make_actor(uid, size)
	var a: Dictionary = _actors[key]
	a["hidden"] = false
	a["face"] = rot
	(a["node"] as Node3D).position = pos
	if cloth is Color:
		dye(a, cloth)
	if fresh:
		(a["node"] as Node3D).rotation.y = rot
		_act(a, "idle")
		# Nicht im Gleichtakt atmen, nicht alle zugleich zucken.
		var h: float = float(absi(hash(key)) % 1000) * 0.001
		var p: AnimationPlayer = a["player"]
		p.seek(h * p.get_animation("idle").length, true)
		a["fidget"] = _clock + lerpf(2.0, FIDGET.y, h)
	elif key != _walker_key:
		_act(a, "idle")


# Nur beim Wechsel starten - refresh kommt beim Laufen bei jedem Feld.
func _act(a: Dictionary, clip: String, speed: float = 1.0) -> void:
	if String(a["act"]) == clip:
		return
	a["act"] = clip
	var p: AnimationPlayer = a["player"]
	p.clear_queue()
	p.play(clip, 0.12, speed)


# Wer nicht mehr aufgestellt wurde: ein besiegtes Monster faellt sichtbar um,
# alles andere (in den Nebel geraten, Held weg) verschwindet.
func _drop_actors(fog: Array, w: int, walker: int) -> void:
	for key in _actors.keys():
		if _placed.has(key) or key == "h%d" % walker:
			continue
		var a: Dictionary = _actors[key]
		_actors.erase(key)
		var c: Vector3 = (a["node"] as Node3D).position
		var i: int = roundi(c.z) * w + roundi(c.x)
		if String(key).begins_with("m") and i >= 0 and i < fog.size() and int(fog[i]) == 2:
			_act(a, "die")
			_falling.append({"actor": a, "left": FALL_SEC})
		else:
			(a["node"] as Node3D).queue_free()


func _process(delta: float) -> void:
	_clock += delta
	for key in _actors.keys():
		var a: Dictionary = _actors[key]
		var node: Node3D = a["node"]
		# Ausserhalb des Bildes weder zeichnen noch rechnen.
		var on: bool = not bool(a["hidden"]) \
			and _view_rect.has_point(Vector2(node.position.x, node.position.z))
		if on != node.visible:
			node.visible = on
			(a["player"] as AnimationPlayer).active = on
		if not on:
			continue
		var walking: bool = String(a["act"]) == "walk"
		if key != _walker_key:
			node.rotation.y = lerp_angle(node.rotation.y, float(a["face"]), minf(1.0, delta * 10.0))
		a["turn"] = move_toward(float(a["turn"]), 0.0 if walking else float(a["yaw"]), delta * 4.0)
		(a["rig"] as Node3D).rotation.y = float(a["turn"])
		if String(key).begins_with("m") and _clock >= float(a["fidget"]):
			a["fidget"] = _clock + randf_range(FIDGET.x, FIDGET.y)
			var p: AnimationPlayer = a["player"]
			p.play("attack", 0.2, 0.75)
			p.queue("idle")
	for f in _falling.duplicate():
		f["left"] = float(f["left"]) - delta
		var n: Node3D = f["actor"]["node"]
		if float(f["left"]) < 0.3:
			n.position.y -= delta * 1.2
		if float(f["left"]) <= 0.0:
			n.queue_free()
			_falling.erase(f)
	_spin()


func _spin() -> void:
	for part in _spinning.keys():
		var mmi: MultiMeshInstance3D = _multi.get(part)
		if mmi == null:
			continue
		var items: Array = _spinning[part]
		for i in range(mini(items.size(), mmi.multimesh.instance_count)):
			mmi.multimesh.set_instance_transform(i, _spin_pose(items[i]))


func _spin_pose(it: Dictionary) -> Transform3D:
	# Jede Muehle mit eigenem Anfangswinkel.
	var ang: float = TAU * (_clock * float(it["turns"]) + (it["pos"] as Vector3).x * 0.37)
	return Transform3D(Basis(Vector3.UP, float(it["rot"])) * Basis(Vector3.BACK, ang), it["pos"] as Vector3)


func tile_at(screen_pos: Vector2, _viewport_size: Vector2) -> Vector2i:
	return cell_at(screen_pos)


func land_node() -> MeshInstance3D:
	return _land


func water_node() -> MeshInstance3D:
	return _water


func fog_image() -> Image:
	return _fog_img


func scatter_count() -> int:
	var n := 0
	for k in _scatter.keys():
		n += (_scatter[k] as Array).size()
	return n


func is_built() -> bool:
	return _built
