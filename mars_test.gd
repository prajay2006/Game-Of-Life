extends Node2D

var chunk_size = 16
var tile_px = 16
var chunks_per_frame = 6

# land height tiers
var peak_t = 0.85
var mountain_t = 0.72
var hill_t = 0.58
var flat_t = 0.42

# terrain shape
var flatness = 2.5          # higher = flatter plains, fewer hills
var relief = 0.7            # higher = taller hills and mountains

# water (mostly land, occasional rivers and lakes)
var river_width = 0.014
var river_region = 0.20     # higher = fewer rivers
var lake_threshold = 0.77   # higher = fewer lakes

# ridges (mountain chains)
var ridge_strength = 0.28
var ridge_region = 0.1      # higher = fewer ridge areas

# craters
var crater_depth = 0.34
var rim_height = 0.22
var crater_layers = [
	{"cell": 150, "chance": 0.85, "rmin": 18.0, "rmax": 34.0, "lake": 0.05},
	{"cell": 80, "chance": 0.80, "rmin": 9.0, "rmax": 16.0, "lake": 0.02},
	{"cell": 45, "chance": 0.60, "rmin": 5.0, "rmax": 8.0, "lake": 0.0},
]

@onready var tile_map: TileMapLayer = $TileMapLayer
@onready var camera: Camera2D = $Camera2D

var world_seed = 0
var height_noise: FastNoiseLite
var ridge_noise: FastNoiseLite
var ridge_mask: FastNoiseLite
var river_noise: FastNoiseLite
var river_mask: FastNoiseLite
var lake_noise: FastNoiseLite
var loaded_chunks = {}
var crater_cache = {}
var zoom_level = 1.0

func _ready() -> void:
	$CanvasLayer/Button.focus_mode = Control.FOCUS_NONE
	$CanvasLayer/Button.pressed.connect(new_world)
	new_world()

func make_noise(offset: int, type: int, freq: float) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.seed = world_seed + offset
	n.noise_type = type
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n

func new_world() -> void:
	world_seed = randi() % 100000
	height_noise = make_noise(0, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.009)
	height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	height_noise.fractal_octaves = 2
	ridge_noise = make_noise(2, FastNoiseLite.TYPE_PERLIN, 0.012)
	ridge_mask = make_noise(3, FastNoiseLite.TYPE_PERLIN, 0.005)
	river_noise = make_noise(4, FastNoiseLite.TYPE_PERLIN, 0.007)
	river_mask = make_noise(5, FastNoiseLite.TYPE_PERLIN, 0.005)
	lake_noise = make_noise(6, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03)
	tile_map.clear()
	loaded_chunks.clear()
	crater_cache.clear()

func _process(delta: float) -> void:
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_D): dir.x += 1
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_S): dir.y += 1
	if Input.is_key_pressed(KEY_W): dir.y -= 1
	camera.position += dir.normalized() * 500 * delta / zoom_level

	# zoom with + and - keys
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))

	update_chunks()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

func set_zoom_level(z: float) -> void:
	zoom_level = clamp(z, 0.5, 4.0)
	camera.zoom = Vector2(zoom_level, zoom_level)

func update_chunks() -> void:
	var half = get_viewport_rect().size / camera.zoom / 2.0
	var size = float(chunk_size * tile_px)
	var min_c = Vector2i(((camera.position - half) / size).floor())
	var max_c = Vector2i(((camera.position + half) / size).floor())
	var missing = []
	for cx in range(min_c.x - 1, max_c.x + 2):
		for cy in range(min_c.y - 1, max_c.y + 2):
			var c = Vector2i(cx, cy)
			if not loaded_chunks.has(c):
				missing.append(c)
	if missing.is_empty():
		return
	var cam_c = camera.position / size
	missing.sort_custom(func(a, b): return Vector2(a).distance_squared_to(cam_c) < Vector2(b).distance_squared_to(cam_c))
	for i in range(mini(missing.size(), chunks_per_frame)):
		loaded_chunks[missing[i]] = true
		generate_chunk(missing[i])

func rand01(a: int, b: int, salt: int) -> float:
	var h = hash(Vector4i(a, b, salt, world_seed))
	return float(h & 0xFFFF) / 65535.0

func get_crater(layer: int, cx: int, cy: int):
	var key = Vector3i(layer, cx, cy)
	if crater_cache.has(key):
		return crater_cache[key]
	var L = crater_layers[layer]
	var result = null
	if rand01(cx, cy, layer * 10) < L.chance:
		var x = (cx + rand01(cx, cy, layer * 10 + 1)) * L.cell
		var y = (cy + rand01(cx, cy, layer * 10 + 2)) * L.cell
		var r = lerpf(L.rmin, L.rmax, pow(rand01(cx, cy, layer * 10 + 3), 1.3))
		var lake = rand01(cx, cy, layer * 10 + 4) < L.lake
		result = [x, y, r, lake]
	crater_cache[key] = result
	return result

func base_height(x: float, y: float) -> float:
	# small noise values collapse to 0 (flat plains); only strong values rise or fall
	var n = height_noise.get_noise_2d(x, y)
	var h = 0.5 + signf(n) * pow(absf(n), flatness) * relief
	# mountain ridges in some regions
	var rm = clampf((ridge_mask.get_noise_2d(x, y) - ridge_region) / 0.25, 0.0, 1.0)
	if rm > 0.0:
		var r = clampf(1.0 - absf(ridge_noise.get_noise_2d(x, y)) * 2.0, 0.0, 1.0)
		h += ridge_strength * pow(r, 5.0) * rm
	return h

func generate_chunk(c: Vector2i) -> void:
	var origin = c * chunk_size

	var nearby = []
	for i in range(crater_layers.size()):
		var L = crater_layers[i]
		var margin = L.rmax * 1.6
		var x0 = floori((origin.x - margin) / L.cell)
		var x1 = floori((origin.x + chunk_size + margin) / L.cell)
		var y0 = floori((origin.y - margin) / L.cell)
		var y1 = floori((origin.y + chunk_size + margin) / L.cell)
		for cx in range(x0, x1 + 1):
			for cy in range(y0, y1 + 1):
				var cr = get_crater(i, cx, cy)
				if cr != null:
					nearby.append(cr)

	for x in range(chunk_size):
		for y in range(chunk_size):
			var px = origin.x + x
			var py = origin.y + y
			var terrain = base_height(px, py)
			var h = terrain
			var water = 0  # 0 none, 1 shallow, 2 deep

			# craters: round bowl, raised rim, soft ejecta, central peak on big ones
			for cr in nearby:
				var dx = px - cr[0]
				var dy = py - cr[1]
				var rr = cr[2]
				var d2 = dx * dx + dy * dy
				if d2 > rr * rr * 2.25:
					continue
				var t = sqrt(d2) / rr
				h -= crater_depth * maxf(0.0, 1.0 - t * t)
				h += rim_height * exp(-pow((t - 1.0) / 0.12, 2.0))
				if t > 1.0:
					h += 0.05 * exp(-(t - 1.0) / 0.3)
				if rr > 20.0 and t < 0.15:
					h += 0.25 * (1.0 - t / 0.15)
				if cr[3] and t < 0.6:
					water = 2 if t < 0.35 else 1

			# rivers: occasional, long and gentle
			var m = river_mask.get_noise_2d(px, py)
			if m > river_region and terrain < 0.7:
				var w = river_width * clampf((m - river_region) / 0.1, 0.0, 1.0)
				var rv = absf(river_noise.get_noise_2d(px, py))
				if rv < w:
					water = maxi(water, 2 if rv < w * 0.45 else 1)

			# lakes: rare
			var pn = (lake_noise.get_noise_2d(px, py) + 1.0) / 2.0
			if pn > lake_threshold and terrain < 0.55:
				water = maxi(water, 2 if pn > lake_threshold + 0.04 else 1)

			var tile = 3
			if water == 2:
				tile = 6
			elif water == 1:
				tile = 5
			else:
				if h > peak_t: tile = 0
				elif h > mountain_t: tile = 1
				elif h > hill_t: tile = 2
				elif h > flat_t: tile = 3
				else: tile = 4

			tile_map.set_cell(Vector2i(px, py), 0, Vector2i(tile, 0))
