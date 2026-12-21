extends Node2D

# tile positions in mars_tiles_v2.png (left to right)
const GROUND_MAX = 7        # tiles 0-7 are ground: 2 per elevation level
const WATER_SHALLOW = 8
const WATER_DEEP = 9
const CLIFF_A = 10
const CLIFF_B = 11
const ROCK = 12
const CRYSTAL = 13
const PEBBLE = 14

enum Kind { GROUND, WATER, CLIFF }

var start_fullscreen = false    # true = start fullscreen (F11 toggles anyway)
var source_id = -1
var chunk_size = 16
var tile_px = 16
var chunks_per_frame = 2

# elevation
var elev_contrast = 1.7                     # higher = more extreme highs and lows
var level_thresholds = [0.36, 0.52, 0.68]   # heights where the shade steps up
var cliff_level = 3                         # plateaus at this level get cliff walls
var ramp_threshold = 0.25                   # higher = more gaps (ramps) in cliffs

# rivers (only in the low ground)
var river_width = 0.07
var river_region = -0.15                    # higher = fewer rivers
var warp_amount = 10.0                      # higher = more winding
var river_max_level = 1

# craters: cell = spacing, chance = how common, rmin/rmax = radius, lake = chance of water
var crater_depth = 0.40
var rim_height = 0.32
var crater_layers = [
	{"cell": 110, "chance": 0.85, "rmin": 14.0, "rmax": 26.0, "lake": 0.12},
	{"cell": 60, "chance": 0.80, "rmin": 7.0, "rmax": 12.0, "lake": 0.05},
	{"cell": 28, "chance": 0.65, "rmin": 3.0, "rmax": 5.0, "lake": 0.0},
]

# decorations
var rock_chance = 0.008
var crystal_chance = 0.003
var pebble_chance = 0.02

@onready var tile_map: TileMapLayer = $TileMapLayer
@onready var camera: Camera2D = $Camera2D
var decor_map: TileMapLayer

var world_seed = 0
var height_noise: FastNoiseLite
var ramp_noise: FastNoiseLite
var river_noise: FastNoiseLite
var river_mask: FastNoiseLite
var warp_noise: FastNoiseLite
var loaded_chunks = {}
var crater_cache = {}
var zoom_level = 2.5
var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
var _lake = 0   # set by elev_at: 0 none, 1 shallow, 2 deep

func _ready() -> void:
	if start_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

	# build the tileset in code from the PNG, so no editor setup is needed
	var tex = load("res://mars_tiles_v2(1).png")
	if tex == null:
		push_error("mars_tiles_v2.png not found. Drag it into the FileSystem dock.")
		set_process(false)
		return
	var ts = TileSet.new()
	ts.tile_size = Vector2i(16, 16)
	var src = TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(16, 16)
	for t in range(15):
		src.create_tile(Vector2i(t, 0))
	source_id = ts.add_source(src)
	print("Tileset ready, atlas id: ", source_id)

	tile_map.tile_set = ts
	tile_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	decor_map = TileMapLayer.new()
	decor_map.tile_set = ts
	decor_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(decor_map)

	$CanvasLayer/Button.focus_mode = Control.FOCUS_NONE
	$CanvasLayer/Button.pressed.connect(new_world)
	set_zoom_level(zoom_level)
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
	height_noise = make_noise(0, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.011)
	height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	height_noise.fractal_octaves = 3
	height_noise.fractal_gain = 0.45
	ramp_noise = make_noise(1, FastNoiseLite.TYPE_PERLIN, 0.05)
	river_noise = make_noise(2, FastNoiseLite.TYPE_PERLIN, 0.025)
	river_mask = make_noise(3, FastNoiseLite.TYPE_PERLIN, 0.006)
	warp_noise = make_noise(4, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02)
	tile_map.clear()
	decor_map.clear()
	loaded_chunks.clear()
	crater_cache.clear()

func toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _process(delta: float) -> void:
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_D): dir.x += 1
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_S): dir.y += 1
	if Input.is_key_pressed(KEY_W): dir.y -= 1
	camera.position += dir.normalized() * 400 * delta / zoom_level

	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))

	update_chunks()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		toggle_fullscreen()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

func set_zoom_level(z: float) -> void:
	zoom_level = clamp(z, 1.0, 5.0)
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

# all craters that could touch the tile area x0..x1, y0..y1
func craters_near(x0: int, y0: int, x1: int, y1: int) -> Array:
	var out = []
	for i in range(crater_layers.size()):
		var L = crater_layers[i]
		var margin = L.rmax * 1.6
		var cx0 = floori((x0 - margin) / L.cell)
		var cx1 = floori((x1 + margin) / L.cell)
		var cy0 = floori((y0 - margin) / L.cell)
		var cy1 = floori((y1 + margin) / L.cell)
		for cx in range(cx0, cx1 + 1):
			for cy in range(cy0, cy1 + 1):
				var cr = get_crater(i, cx, cy)
				if cr != null:
					out.append(cr)
	return out

# terrain height at a tile (0 = low, 1 = high), including craters
func elev_at(px: int, py: int, nearby: Array) -> float:
	_lake = 0
	var e = (height_noise.get_noise_2d(px, py) * elev_contrast + 1.0) / 2.0
	for cr in nearby:
		var dx = px - cr[0]
		var dy = py - cr[1]
		var rr = cr[2]
		var d2 = dx * dx + dy * dy
		if d2 > rr * rr * 2.25:
			continue
		var t = sqrt(d2) / rr
		e -= crater_depth * maxf(0.0, 1.0 - t * t)
		e += rim_height * exp(-pow((t - 1.0) / 0.14, 2.0))
		if t > 1.0:
			e += 0.05 * exp(-(t - 1.0) / 0.3)
		if rr > 16.0 and t < 0.12:
			e += 0.3 * (1.0 - t / 0.12)    # central peak
		if cr[3] and t < 0.55:
			_lake = maxi(_lake, 2 if t < 0.3 else 1)
	return e

func level_of(e: float) -> int:
	var l = 0
	for th in level_thresholds:
		if e > th:
			l += 1
	return l

func is_lower(px: int, py: int, nearby: Array) -> bool:
	return level_of(elev_at(px, py, nearby)) < cliff_level

# which tile sits at this tile position
func tile_at(px: int, py: int, nearby: Array) -> int:
	var e = elev_at(px, py, nearby)
	var lake = _lake
	var lv = level_of(e)

	# crater lakes
	if lake == 2:
		return WATER_DEEP
	if lake == 1:
		return WATER_SHALLOW

	# cliff walls around the highest plateaus (ramps leave gaps)
	if lv >= cliff_level and ramp_noise.get_noise_2d(px, py) < ramp_threshold:
		for d in dirs:
			if is_lower(px + d.x, py + d.y, nearby):
				return CLIFF_B
		for d in dirs:
			if is_lower(px + d.x * 2, py + d.y * 2, nearby):
				return CLIFF_A

	# rivers in the low ground, warped so they wind
	if lv <= river_max_level:
		var rm = river_mask.get_noise_2d(px, py)
		if rm > river_region:
			var wx = px + warp_noise.get_noise_2d(px, py) * warp_amount
			var wy = py + warp_noise.get_noise_2d(py + 500, px - 500) * warp_amount
			var w = river_width * clampf((rm - river_region) / 0.1, 0.0, 1.0)
			var rv = absf(river_noise.get_noise_2d(wx, wy))
			if rv < w:
				return WATER_DEEP if rv < w * 0.5 else WATER_SHALLOW

	# ground: 2 tiles per level
	var t = lv * 2
	if rand01(px, py, 1) < 0.14:
		t += 1
	return t

# rocks, crystals and pebbles sit on ground tiles
func decor_at(px: int, py: int, tile: int) -> int:
	if tile > GROUND_MAX:
		return -1
	var r = rand01(px, py, 2)
	if r < rock_chance:
		return ROCK
	elif r < rock_chance + crystal_chance:
		return CRYSTAL
	elif r < rock_chance + crystal_chance + pebble_chance:
		return PEBBLE
	return -1

func generate_chunk(c: Vector2i) -> void:
	var origin = c * chunk_size
	var nearby = craters_near(origin.x - 3, origin.y - 3, origin.x + chunk_size + 3, origin.y + chunk_size + 3)
	for x in range(chunk_size):
		for y in range(chunk_size):
			var px = origin.x + x
			var py = origin.y + y
			var t = tile_at(px, py, nearby)
			tile_map.set_cell(Vector2i(px, py), source_id, Vector2i(t, 0))
			var d = decor_at(px, py, t)
			if d >= 0:
				decor_map.set_cell(Vector2i(px, py), source_id, Vector2i(d, 0))

# ---------- helpers for the rover later ----------
func world_to_tile(pos: Vector2) -> Vector2i:
	return Vector2i((pos / tile_px).floor())

func tile_at_pos(tp: Vector2i) -> int:
	var nearby = craters_near(tp.x - 3, tp.y - 3, tp.x + 3, tp.y + 3)
	return tile_at(tp.x, tp.y, nearby)

func get_kind(pos: Vector2) -> int:
	var t = tile_at_pos(world_to_tile(pos))
	if t == WATER_SHALLOW or t == WATER_DEEP:
		return Kind.WATER
	if t == CLIFF_A or t == CLIFF_B:
		return Kind.CLIFF
	return Kind.GROUND

func is_water(pos: Vector2) -> bool:
	return get_kind(pos) == Kind.WATER

func is_wall(pos: Vector2) -> bool:
	var tp = world_to_tile(pos)
	var t = tile_at_pos(tp)
	if t == CLIFF_A or t == CLIFF_B:
		return true
	return decor_at(tp.x, tp.y, t) == ROCK

func has_crystal(pos: Vector2) -> bool:
	var tp = world_to_tile(pos)
	return decor_at(tp.x, tp.y, tile_at_pos(tp)) == CRYSTAL
