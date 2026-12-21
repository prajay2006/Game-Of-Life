extends Node2D

# ======================================================================
#  TERRAIN PROTOTYPE
#  - greyscale art sheets recoloured per biome by shaders
#    (needs ground / cliffs / liquids / props / mountain_crowns .jpeg
#     files in the res:// root folder)
#  - terraced mesas with cliff faces and ramps, craters, rivers, lakes
#  - props, crystals and mountains scattered by the Art helper at the bottom
#  - sun that moves across the sky with cast shadows, day and night
#
#  Keys:  W A S D move | + / - or mouse wheel zoom | B change biome
#         Q / E scrub time | P pause time | R new world | F11 fullscreen
# ======================================================================

const TILE = 48
const LEVELS = 8
const HEIGHT_SCALE = 18.0

# tile positions inside the generated atlas (left to right)
# 0-23 ground: 6 families x 4 variants (soil, gravel, cracked, slabs, ripples, fibrous)
const FACE_BASE = 24        # 4 cliff face tiles
const RAMP_BASE = 28        # 2 ramp tiles
const SHALLOW_BASE = 30     # 2 shallow water tiles
const DEEP_BASE = 32        # 2 deep water tiles
const LAVA_BASE = 34        # 2 lava tiles
const DARK_BASE = 36        # 6 shadow tiles, light to dark
const LIGHT_BASE = 42       # 2 highlight tiles
const WALL_BASE = 44        # 4 lower wall tiles (second row of thick cliffs)
const RAMP_LOW_BASE = 48    # 2 lower ramp tiles
const TILE_COUNT = 50

# kinds of tile (used by the rover helpers at the bottom)
const K_GROUND = 0
const K_WATER = 1
const K_ICE = 2
const K_LAVA = 3
const K_CLIFF = 4
const K_RAMP = 5

# liquid types
const LIQ_WATER = 0
const LIQ_ICE = 1
const LIQ_LAVA = 2

const WATER_RAMP = ["#0f2f5e", "#1f5fa0", "#3fa0d8", "#b0e4f6"]
const ICE_RAMP = ["#5f7f9c", "#9cc0d8", "#d8ecf6", "#ffffff"]
const LAVA_RAMP = ["#1a0806", "#7a1a0c", "#e8501a", "#ffc040"]

# ---------------------------------------------------------------------
#  BIOME RECIPES - change the colours here to experiment
#  body    = 4 colours (dark to light) for rock walls and soil
#  surface = 4 colours (dark to light) for the top surface (grass, snow...)
#  families = how common each ground texture is:
#             soil, gravel, cracked, slabs, ripples, fibrous
#  liquid  = 0 water, 1 ice, 2 lava
# ---------------------------------------------------------------------
var biomes = [
	{"name": "Mars", "liquid": 0, "river_scale": 1.0,
	 "body": ["#2a1208", "#6e3a22", "#b4673a", "#e0a06a"],
	 "surface": ["#5a2a18", "#a04a28", "#d27a3e", "#f0b074"],
	 "families": [0.45, 0.20, 0.15, 0.10, 0.10, 0.0]},
	{"name": "Grassland", "liquid": 0, "river_scale": 1.2,
	 "body": ["#1c120a", "#4a3018", "#7a5430", "#b08658"],
	 "surface": ["#1f3c18", "#3d6e2a", "#6aa040", "#a8d060"],
	 "families": [0.12, 0.05, 0.05, 0.0, 0.0, 0.78]},
	{"name": "Tundra", "liquid": 1, "river_scale": 1.0,
	 "body": ["#1e1614", "#463228", "#6e5444", "#a08870"],
	 "surface": ["#6e7f96", "#a9bccf", "#dce8f2", "#ffffff"],
	 "families": [0.30, 0.20, 0.15, 0.10, 0.25, 0.0]},
	{"name": "Desert", "liquid": 0, "river_scale": 0.35,
	 "body": ["#5e3418", "#a05c2c", "#d08c4c", "#ecb878"],
	 "surface": ["#a8782e", "#d6a850", "#efcc7a", "#fbe6a8"],
	 "families": [0.25, 0.10, 0.10, 0.0, 0.55, 0.0]},
	{"name": "Volcanic", "liquid": 2, "river_scale": 0.8,
	 "body": ["#120c0c", "#2c1c18", "#503830", "#7a5a4c"],
	 "surface": ["#0e0d10", "#2a2628", "#4a4440", "#706860"],
	 "families": [0.10, 0.35, 0.30, 0.25, 0.0, 0.0]},
]

# ---------------- settings you can tweak ----------------
var start_fullscreen = false
var day_night = false           # false = permanent noon with a fixed sun
var day_length = 240.0          # seconds for one full day
var shadow_steps = 16           # how often shadows move during the day
var shadow_len = 16             # longest shadow in tiles
var dust_particles = true
var biome_override = 0          # -1 = mixed biomes, 0 to 4 = one biome everywhere
var time_paused = false

var chunk_size = 16
var tile_px = TILE
var chunks_per_frame = 3
var shade_per_frame = 2

var elev_contrast = 2.6         # higher = more extreme highs and lows
var mesa_threshold = -0.3      # lower = more terraced mesa areas
var hill_amount = 0.25          # extra hills and buttes on top of the big shapes
var ramp_chance = 0.5           # how many cliff stretches get a ramp
var ramp_threshold = 0.28       # lower = more ramps through cliffs
var river_width = 0.09
var river_region = -0.15        # higher = fewer rivers
var warp_amount = 10.0          # higher = more winding rivers
var river_max_level = 3         # rivers only in low ground
var crater_depth = 0.40
var rim_height = 0.32

# craters: cell = spacing, chance = how common, rmin/rmax = radius, lake = chance of a lake
var crater_layers = [
	{"cell": 380, "chance": 0.70, "rmin": 40.0, "rmax": 70.0, "lake": 0.30},
	{"cell": 110, "chance": 0.85, "rmin": 14.0, "rmax": 26.0, "lake": 0.12},
	{"cell": 60, "chance": 0.80, "rmin": 7.0, "rmax": 12.0, "lake": 0.05},
	{"cell": 28, "chance": 0.65, "rmin": 3.0, "rmax": 5.0, "lake": 0.0},
]

# ---------------- shaders (colour greyscale tiles with biome ramps) ----------------
const GROUND_SHADER = """
shader_type canvas_item;

uniform vec4 b0;
uniform vec4 b1;
uniform vec4 b2;
uniform vec4 b3;
uniform vec4 s0;
uniform vec4 s1;
uniform vec4 s2;
uniform vec4 s3;
uniform float drift_amount = 0.10;
uniform float bright = 1.0;

varying vec2 wp;

vec3 ramp(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	t = clamp(t, 0.0, 1.0) * 3.0;
	if (t < 1.0) {
		return mix(a, b, t);
	}
	if (t < 2.0) {
		return mix(b, c, t - 1.0);
	}
	return mix(c, d, t - 2.0);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 body = ramp(b0.rgb, b1.rgb, b2.rgb, b3.rgb, tex.r);
	vec3 surf = ramp(s0.rgb, s1.rgb, s2.rgb, s3.rgb, tex.r);
	vec3 col = mix(body, surf, tex.g);
	float d = 0.5 * sin(wp.x * 0.0021 + 2.0 * sin(wp.y * 0.0017)) + 0.5 * sin(wp.y * 0.0033 - wp.x * 0.0012);
	col = col * (1.0 + d * drift_amount);
	col = col * bright;
	col = col + vec3(0.04, 0.0, -0.03) * d * drift_amount * 4.0;
	COLOR = vec4(clamp(col, 0.0, 1.0), tex.a);
}
"""

const WATER_SHADER = """
shader_type canvas_item;

uniform vec4 w0;
uniform vec4 w1;
uniform vec4 w2;
uniform vec4 w3;
uniform float shimmer = 0.10;
uniform float speed = 1.6;

varying vec2 wp;

vec3 ramp(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	t = clamp(t, 0.0, 1.0) * 3.0;
	if (t < 1.0) {
		return mix(a, b, t);
	}
	if (t < 2.0) {
		return mix(b, c, t - 1.0);
	}
	return mix(c, d, t - 2.0);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float wave = sin(TIME * speed + wp.x * 0.11 + wp.y * 0.07 + tex.r * 9.0);
	float l = clamp(tex.r + shimmer * wave, 0.0, 1.0);
	COLOR = vec4(ramp(w0.rgb, w1.rgb, w2.rgb, w3.rgb, l), tex.a);
}
"""

const LAVA_SHADER = """
shader_type canvas_item;

uniform vec4 w0;
uniform vec4 w1;
uniform vec4 w2;
uniform vec4 w3;
uniform vec4 night_sky = vec4(1.0);
uniform float pulse_amount = 0.12;

varying vec2 wp;

vec3 ramp(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
	t = clamp(t, 0.0, 1.0) * 3.0;
	if (t < 1.0) {
		return mix(a, b, t);
	}
	if (t < 2.0) {
		return mix(b, c, t - 1.0);
	}
	return mix(c, d, t - 2.0);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float pulse = 0.5 + 0.5 * sin(TIME * 1.3 + wp.x * 0.03 + wp.y * 0.021);
	float l = clamp(tex.r + pulse_amount * pulse * tex.r, 0.0, 1.0);
	vec3 col = ramp(w0.rgb, w1.rgb, w2.rgb, w3.rgb, l);
	vec3 boosted = col / max(night_sky.rgb, vec3(0.1));
	float glow = smoothstep(0.45, 0.85, l);
	COLOR = vec4(mix(col, boosted, glow), tex.a);
}
"""

# ---------------- nodes and state ----------------
var art
var camera: Camera2D
var button: Button
var canvas_layer: CanvasLayer
var hud: Label
var tileset: TileSet
var source_id = 0
var ground_layers = []
var liquid_layers = []
var shade_map: TileMapLayer
var sky_mod: CanvasModulate
var sky: Gradient
var lava_mat: ShaderMaterial

var world_seed = 0
var height_noise: FastNoiseLite
var ramp_noise: FastNoiseLite
var river_noise: FastNoiseLite
var river_mask: FastNoiseLite
var warp_noise: FastNoiseLite
var biome_noise: FastNoiseLite
var detail_noise: FastNoiseLite
var mesa_noise: FastNoiseLite
var material_noise: FastNoiseLite
var hill_noise: FastNoiseLite

var loaded_chunks = {}
var crater_cache = {}
var elev_cache = {}
var lake_cache = {}
var shade_done = {}
var zoom_level = 0.7
var day_time = 0.40
var sun_up = false
var sun_vec = Vector2(0, 1)
var sun_tan = 1.0
var cur_step = -1
var step_id = 0
var hud_timer = 0.0
var _lake = 0   # set by height_raw: 0 none, 1 shallow, 2 deep


func _ready() -> void:
	if start_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

	camera = get_node_or_null("Camera2D")
	if camera == null:
		camera = Camera2D.new()
		add_child(camera)
	var old_map = get_node_or_null("TileMapLayer")
	if old_map != null:
		old_map.visible = false
	canvas_layer = get_node_or_null("CanvasLayer")
	if canvas_layer == null:
		canvas_layer = CanvasLayer.new()
		add_child(canvas_layer)
	button = get_node_or_null("CanvasLayer/Button")
	if button == null:
		button = Button.new()
		button.position = Vector2(10, 10)
		canvas_layer.add_child(button)
	button.text = "Random"
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_on_random_pressed)

	art = Art.new()
	var tex = art.build_atlas(TILE, TILE_COUNT)
	if tex == null:
		push_error("Art images not found. Put ground.jpeg, cliffs.jpeg and liquids.jpeg (plus props.jpeg and mountain_crowns.jpeg) in the res:// root folder.")
		set_process(false)
		return
	tileset = TileSet.new()
	tileset.tile_size = Vector2i(TILE, TILE)
	var src = TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(TILE, TILE)
	for i in range(TILE_COUNT):
		src.create_tile(Vector2i(i, 0))
	source_id = tileset.add_source(src)

	# one ground layer per biome, one layer per liquid type, then the shadow layer
	var biome_mats = []
	for b in range(biomes.size()):
		biome_mats.append(make_ground_material(biomes[b]))
		for band in range(LEVELS):
			var bm = make_ground_material(biomes[b])
			bm.set_shader_parameter("bright", 0.72 + 0.53 * float(band) / float(LEVELS - 1))
			ground_layers.append(make_layer(bm))
	for b in range(biomes.size()):
		var rm = make_ground_material(biomes[b])
		rm.set_shader_parameter("bright", 1.3)
		ground_layers.append(make_layer(rm))
	liquid_layers.append(make_layer(make_liquid_material(LIQ_WATER)))
	liquid_layers.append(make_layer(make_liquid_material(LIQ_ICE)))
	lava_mat = make_liquid_material(LIQ_LAVA)
	liquid_layers.append(make_layer(lava_mat))
	shade_map = make_layer(null)

	# props, crystals and mountains live in this node (drawn above the tiles)
	add_child(art)
	art.setup(biome_mats, GROUND_SHADER, TILE, LEVELS)

	setup_atmosphere()
	hud = Label.new()
	hud.position = Vector2(10, 56)
	hud.add_theme_color_override("font_color", Color.WHITE)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 5)
	canvas_layer.add_child(hud)

	set_zoom_level(zoom_level)
	new_world(false)


func make_layer(mat) -> TileMapLayer:
	var l = TileMapLayer.new()
	l.tile_set = tileset
	l.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if mat != null:
		l.material = mat
	add_child(l)
	return l


func make_material(code: String) -> ShaderMaterial:
	var sh = Shader.new()
	sh.code = code
	var m = ShaderMaterial.new()
	m.shader = sh
	return m


func set_ramp(m: ShaderMaterial, prefix: String, hexes: Array) -> void:
	for i in range(4):
		m.set_shader_parameter(prefix + str(i), Color.html(hexes[i]))


func make_ground_material(biome: Dictionary) -> ShaderMaterial:
	var m = make_material(GROUND_SHADER)
	set_ramp(m, "b", biome["body"])
	set_ramp(m, "s", biome["surface"])
	return m


func make_liquid_material(kind: int) -> ShaderMaterial:
	var m
	if kind == LIQ_LAVA:
		m = make_material(LAVA_SHADER)
		set_ramp(m, "w", LAVA_RAMP)
	else:
		m = make_material(WATER_SHADER)
		if kind == LIQ_ICE:
			set_ramp(m, "w", ICE_RAMP)
			m.set_shader_parameter("shimmer", 0.02)
		else:
			set_ramp(m, "w", WATER_RAMP)
	return m


func setup_atmosphere() -> void:
	if day_night:
		sky_mod = CanvasModulate.new()
		add_child(sky_mod)
		sky = Gradient.new()
		var night = Color(0.12, 0.14, 0.28)
		sky.set_color(0, night)
		sky.set_color(1, night)
		sky.add_point(0.2, night)
		sky.add_point(0.27, Color(1.0, 0.72, 0.55))
		sky.add_point(0.5, Color(1.0, 1.0, 1.0))
		sky.add_point(0.73, Color(1.0, 0.62, 0.48))
		sky.add_point(0.8, night)
	if dust_particles:
		var dust = CPUParticles2D.new()
		dust.amount = 70
		dust.lifetime = 7.0
		dust.preprocess = 7.0
		dust.local_coords = false
		dust.z_index = 5
		dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		dust.emission_rect_extents = Vector2(900, 520)
		dust.direction = Vector2(1, 0.2)
		dust.spread = 12.0
		dust.initial_velocity_min = 12.0
		dust.initial_velocity_max = 36.0
		dust.gravity = Vector2.ZERO
		dust.scale_amount_min = 0.6
		dust.scale_amount_max = 1.4
		dust.color = Color(1.0, 0.86, 0.72, 0.30)
		camera.add_child(dust)


func make_noise(offset: int, type: int, freq: float) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.seed = world_seed + offset
	n.noise_type = type
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n


func new_world(keep_seed: bool) -> void:
	if shade_map == null:
		return    # art images were missing, nothing to reset
	if not keep_seed or world_seed == 0:
		world_seed = randi() % 100000 + 1
	height_noise = make_noise(0, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.011)
	height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	height_noise.fractal_octaves = 3
	height_noise.fractal_gain = 0.45
	ramp_noise = make_noise(1, FastNoiseLite.TYPE_PERLIN, 0.08)
	river_noise = make_noise(2, FastNoiseLite.TYPE_PERLIN, 0.025)
	river_mask = make_noise(3, FastNoiseLite.TYPE_PERLIN, 0.006)
	warp_noise = make_noise(4, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02)
	biome_noise = make_noise(5, FastNoiseLite.TYPE_PERLIN, 0.0035)
	detail_noise = make_noise(6, FastNoiseLite.TYPE_PERLIN, 0.08)
	mesa_noise = make_noise(7, FastNoiseLite.TYPE_PERLIN, 0.008)
	material_noise = make_noise(8, FastNoiseLite.TYPE_PERLIN, 0.03)
	hill_noise = make_noise(9, FastNoiseLite.TYPE_PERLIN, 0.022)

	for l in ground_layers:
		l.clear()
	for l in liquid_layers:
		l.clear()
	shade_map.clear()
	loaded_chunks.clear()
	crater_cache.clear()
	elev_cache.clear()
	lake_cache.clear()
	shade_done.clear()
	step_id += 1
	art.reset(world_seed)


func _on_random_pressed() -> void:
	new_world(false)


func toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _process(delta: float) -> void:
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_D):
		dir.x += 1
	if Input.is_key_pressed(KEY_A):
		dir.x -= 1
	if Input.is_key_pressed(KEY_S):
		dir.y += 1
	if Input.is_key_pressed(KEY_W):
		dir.y -= 1
	camera.position += dir.normalized() * 500.0 * delta / zoom_level

	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))

	if day_night:
		if not time_paused:
			day_time = fposmod(day_time + delta / day_length, 1.0)
		if Input.is_key_pressed(KEY_Q):
			day_time = fposmod(day_time - 0.12 * delta, 1.0)
		if Input.is_key_pressed(KEY_E):
			day_time = fposmod(day_time + 0.12 * delta, 1.0)
		var sky_color = sky.sample(day_time)
		sky_mod.color = sky_color
		lava_mat.set_shader_parameter("night_sky", sky_color)
	else:
		day_time = 0.5

	update_sun()
	update_chunks()
	process_shading()

	hud_timer += delta
	if hud_timer > 0.25:
		hud_timer = 0.0
		update_hud()


func update_hud() -> void:
	var biome_name = "mixed (press B)"
	if biome_override >= 0:
		biome_name = biomes[biome_override]["name"]
	hud.text = "Time %.2f   Biome: %s\nWASD move | +/- zoom | B biome | Q/E time | P pause | R new world | F11 fullscreen" % [day_time, biome_name]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F11:
			toggle_fullscreen()
		elif event.keycode == KEY_B:
			biome_override += 1
			if biome_override >= biomes.size():
				biome_override = -1
			new_world(true)
		elif event.keycode == KEY_P:
			time_paused = not time_paused
		elif event.keycode == KEY_R:
			new_world(false)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)


func set_zoom_level(z: float) -> void:
	zoom_level = clamp(z, 0.4, 4.0)
	camera.zoom = Vector2(zoom_level, zoom_level)


# ---------------------------------------------------------------------
#  sun and shadows
# ---------------------------------------------------------------------
func update_sun() -> void:
	var t = (day_time - 0.25) / 0.5
	var up = t > 0.0 and t < 1.0
	if up != sun_up:
		sun_up = up
		shade_map.visible = up
		if up:
			step_id += 1
		art.set_sun(up, sun_vec)
	if not up:
		return
	var step_now = int(t * float(shadow_steps))
	if step_now != cur_step:
		cur_step = step_now
		step_id += 1
		var ang = PI * (float(step_now) + 0.5) / float(shadow_steps)
		sun_vec = Vector2(cos(ang), sin(ang)).normalized()
		sun_tan = tan(deg_to_rad(20.0 + 40.0 * sin(ang)))
		if not day_night:
			sun_vec = Vector2(-0.5, -0.87).normalized()     # fixed sun from the top left
			sun_tan = 0.7
		art.set_sun(true, sun_vec)


func has_all_neighbours(c: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if not loaded_chunks.has(Vector2i(c.x + dx, c.y + dy)):
				return false
	return true


func process_shading() -> void:
	if not sun_up:
		return
	var size = float(chunk_size * tile_px)
	var cam_c = camera.position / size
	var cands = []
	for c in loaded_chunks.keys():
		if shade_done.get(c, -1) != step_id and has_all_neighbours(c):
			cands.append(c)
	if cands.is_empty():
		return
	cands.sort_custom(func(a, b): return Vector2(a).distance_squared_to(cam_c) < Vector2(b).distance_squared_to(cam_c))
	for i in range(mini(cands.size(), shade_per_frame)):
		shade_chunk(cands[i])
		shade_done[cands[i]] = step_id


func shade_chunk(c: Vector2i) -> void:
	var origin = c * chunk_size
	for y in range(chunk_size):
		for x in range(chunk_size):
			var px = origin.x + x
			var py = origin.y + y
			var t = shade_tile_at(px, py)
			var cell = Vector2i(px, py)
			if t < 0:
				shade_map.erase_cell(cell)
			else:
				shade_map.set_cell(cell, source_id, Vector2i(t, 0))


func shade_tile_at(px: int, py: int) -> int:
	var h0 = get_h(px, py) * HEIGHT_SCALE
	var dark = 0.0
	var max_h = HEIGHT_SCALE * 1.05
	# cast shadow: walk towards the sun and look for anything taller than the ray
	for i in range(1, shadow_len + 1):
		var ray = h0 + float(i) * sun_tan
		if ray > max_h:
			break
		var qx = px + roundi(sun_vec.x * float(i))
		var qy = py + roundi(sun_vec.y * float(i))
		var hq = get_h(qx, qy) * HEIGHT_SCALE
		if hq > ray + 1.2:
			dark = clampf(0.4 + (hq - ray) * 0.08, 0.4, 0.85)
			break
	# slope lighting: surfaces facing the sun are lighter, the others darker
	var sx = 0
	var sy = 0
	if absf(sun_vec.x) > 0.38:
		sx = 1 if sun_vec.x > 0.0 else -1
	if absf(sun_vec.y) > 0.38:
		sy = 1 if sun_vec.y > 0.0 else -1
	var slope = (get_h(px + sx, py + sy) - get_h(px - sx, py - sy)) * HEIGHT_SCALE
	dark = maxf(dark, clampf(slope * 0.12 - 0.15, 0.0, 0.45))
	var lit = clampf(-slope * 0.12 - 0.12, 0.0, 0.5)
	if dark >= 0.1:
		return DARK_BASE + clampi(roundi(dark * 7.0), 1, 6) - 1
	if lit >= 0.12:
		return LIGHT_BASE + (0 if lit < 0.25 else 1)
	return -1


# ---------------------------------------------------------------------
#  chunks
# ---------------------------------------------------------------------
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


func generate_chunk(c: Vector2i) -> void:
	var origin = c * chunk_size
	var nearby = craters_near(origin.x - 3, origin.y - 3, origin.x + chunk_size + 3, origin.y + chunk_size + 3)
	# heights for this chunk plus a one tile border
	for y in range(-1, chunk_size + 1):
		for x in range(-1, chunk_size + 1):
			var k = Vector2i(origin.x + x, origin.y + y)
			if not elev_cache.has(k):
				elev_cache[k] = height_final(k.x, k.y, nearby)
				lake_cache[k] = _lake
	for y in range(chunk_size):
		for x in range(chunk_size):
			var px = origin.x + x
			var py = origin.y + y
			var info = tile_info(px, py)
			place_tile(px, py, info)
			art.spawn(px, py, info)


func place_tile(px: int, py: int, info: Dictionary) -> void:
	var cell = Vector2i(px, py)
	var tile = info["tile"]
	if info["liquid"] >= 0:
		liquid_layers[info["liquid"]].set_cell(cell, source_id, Vector2i(tile, 0))
	else:
		var li = info["biome"] * LEVELS + info["level"]
		if info["kind"] == K_RAMP:
			li = biomes.size() * LEVELS + info["biome"]
		ground_layers[li].set_cell(cell, source_id, Vector2i(tile, 0))


# ---------------------------------------------------------------------
#  terrain
# ---------------------------------------------------------------------
func rand01(a: int, b: int, salt: int) -> float:
	var h = hash(Vector4i(a, b, salt, world_seed))
	return float(h & 0xFFFF) / 65535.0


func get_crater(layer: int, cx: int, cy: int):
	var key = Vector3i(layer, cx, cy)
	if crater_cache.has(key):
		return crater_cache[key]
	var L = crater_layers[layer]
	var result = null
	if rand01(cx, cy, layer * 10) < L["chance"]:
		var x = (cx + rand01(cx, cy, layer * 10 + 1)) * L["cell"]
		var y = (cy + rand01(cx, cy, layer * 10 + 2)) * L["cell"]
		var r = lerpf(L["rmin"], L["rmax"], pow(rand01(cx, cy, layer * 10 + 3), 1.3))
		var lake = rand01(cx, cy, layer * 10 + 4) < L["lake"]
		result = [x, y, r, lake]
	crater_cache[key] = result
	return result


# all craters that could touch the tile area x0..x1, y0..y1
func craters_near(x0: int, y0: int, x1: int, y1: int) -> Array:
	var out = []
	for i in range(crater_layers.size()):
		var L = crater_layers[i]
		var margin = L["rmax"] * 1.6
		var cx0 = floori((x0 - margin) / L["cell"])
		var cx1 = floori((x1 + margin) / L["cell"])
		var cy0 = floori((y0 - margin) / L["cell"])
		var cy1 = floori((y1 + margin) / L["cell"])
		for cx in range(cx0, cx1 + 1):
			for cy in range(cy0, cy1 + 1):
				var cr = get_crater(i, cx, cy)
				if cr != null:
					out.append(cr)
	return out


func height_raw(px: int, py: int, nearby: Array) -> float:
	_lake = 0
	var e = (height_noise.get_noise_2d(px, py) * elev_contrast + 1.0) / 2.0
	e += hill_noise.get_noise_2d(px, py) * hill_amount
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
		var peak = rr > 16.0 and t < 0.12
		if peak:
			e += 0.3 * (1.0 - t / 0.12)    # central peak (an island if the crater has a lake)
		if cr[3] and t < 0.55 and not peak:
			_lake = maxi(_lake, 2 if t < 0.3 else 1)
	return e


# height after terracing: in mesa areas the land turns into flat steps
func height_final(px: int, py: int, nearby: Array) -> float:
	var e = height_raw(px, py, nearby)
	var m = clampf((mesa_noise.get_noise_2d(px, py) - mesa_threshold) / 0.25, 0.0, 1.0)
	if m > 0.0:
		var s = e * float(LEVELS)
		var f = s - floorf(s)
		var stepped = (floorf(s) + smoothstep(0.35, 0.65, f)) / float(LEVELS)
		e = lerpf(e, stepped, m)
	return e


func level_of(e: float) -> int:
	return clampi(int(floorf(e * float(LEVELS))), 0, LEVELS - 1)


func get_h(px: int, py: int) -> float:
	var k = Vector2i(px, py)
	if elev_cache.has(k):
		return elev_cache[k]
	var nearby = craters_near(px - 3, py - 3, px + 3, py + 3)
	var h = height_final(px, py, nearby)
	elev_cache[k] = h
	lake_cache[k] = _lake
	return h


func biome_of(px: int, py: int) -> int:
	if biome_override >= 0:
		return biome_override
	var bx = px + warp_noise.get_noise_2d(px + 300, py) * 30.0
	var by = py + warp_noise.get_noise_2d(px, py + 300) * 30.0
	var v = biome_noise.get_noise_2d(bx, by) + detail_noise.get_noise_2d(px, py) * 0.05
	if v < -0.30:
		return 4    # volcanic
	if v < -0.10:
		return 3    # desert
	if v < 0.12:
		return 0    # mars
	if v < 0.30:
		return 1    # grassland
	return 2        # tundra


# which ground texture family to use here (big patches that follow the biome's mix)
func pick_family(b: int, px: int, py: int) -> int:
	var w = biomes[b]["families"]
	var total = 0.0
	for v in w:
		total += v
	var n = material_noise.get_noise_2d(px, py)
	var u = 1.0 / (1.0 + exp(-n * 7.5))
	var m = clampf(u, 0.0, 0.999) * total
	var acc = 0.0
	for i in range(w.size()):
		acc += w[i]
		if m < acc:
			return i
	return 0


# is this tile the top row of a cliff wall (a higher tile is just north of it)?
func wall_here(px: int, py: int) -> bool:
	var drop = level_of(get_h(px, py - 1)) - level_of(get_h(px, py))
	if drop >= 2:
		return true
	return drop >= 1 and mesa_noise.get_noise_2d(px, py) > mesa_threshold + 0.125


# ramps are 2 tiles wide, spaced out, and only where the wall continues on both sides
func ramp_here(px: int, py: int) -> bool:
	var m = posmod(px, 7)
	if m != 2 and m != 3:
		return false
	if rand01(floori(px / 7.0), 17, 90) > ramp_chance:
		return false
	return wall_here(px - 1, py) and wall_here(px + 1, py)


# everything the game needs to know about one tile
func tile_info(px: int, py: int) -> Dictionary:
	var k = Vector2i(px, py)
	var h = get_h(px, py)
	var lake = lake_cache[k]
	var lv = level_of(h)
	var b = biome_of(px, py)
	var info = {"level": lv, "biome": b, "kind": K_GROUND, "tile": 0, "liquid": -1, "zone": false, "gap": false}

	# liquid: crater lakes and rivers (0 shallow, 1 deep)
	var depth = -1
	if lake > 0:
		depth = 1 if lake == 2 else 0
	elif lv <= river_max_level:
		var rm = river_mask.get_noise_2d(px, py)
		if rm > river_region:
			var wx = px + warp_noise.get_noise_2d(px, py) * warp_amount
			var wy = py + warp_noise.get_noise_2d(py + 500, px - 500) * warp_amount
			var w = river_width * biomes[b]["river_scale"] * clampf((rm - river_region) / 0.1, 0.0, 1.0)
			var rv = absf(river_noise.get_noise_2d(wx, wy))
			if rv < w:
				depth = 1 if rv < w * 0.5 else 0
	if depth >= 0:
		var liq = biomes[b]["liquid"]
		info["liquid"] = liq
		info["kind"] = [K_WATER, K_ICE, K_LAVA][liq]
		var variant = mini(1, int(rand01(px, py, 8) * 2.0))
		if liq == LIQ_LAVA:
			info["tile"] = LAVA_BASE + depth
		elif depth == 1:
			info["tile"] = DEEP_BASE + variant
		else:
			info["tile"] = SHALLOW_BASE + variant
		return info

	# cliffs: the tile just south of a higher tile becomes a wall face
	var zone = mesa_noise.get_noise_2d(px, py) > mesa_threshold + 0.125
	info["zone"] = zone
	if wall_here(px, py):
		var ramp = ramp_here(px, py)
		info["gap"] = ramp
		if ramp:
			info["kind"] = K_RAMP
			info["tile"] = RAMP_BASE + mini(1, int(rand01(px, py, 7) * 2.0))
		else:
			info["kind"] = K_CLIFF
			info["tile"] = FACE_BASE + mini(3, int(rand01(px, py, 6) * 4.0))
		return info
	# second row of the wall (cliffs are two tiles tall)
	if level_of(get_h(px, py - 1)) == lv and wall_here(px, py - 1):
		var ramp2 = ramp_here(px, py - 1)
		info["gap"] = ramp2
		if ramp2:
			info["kind"] = K_RAMP
			info["tile"] = RAMP_LOW_BASE + mini(1, int(rand01(px, py - 1, 7) * 2.0))
		else:
			info["kind"] = K_CLIFF
			info["tile"] = WALL_BASE + mini(3, int(rand01(px, py - 1, 6) * 4.0))
		return info

	# plain ground
	var fam = pick_family(b, px, py)
	info["tile"] = fam * 4 + mini(3, int(rand01(px, py, 1) * 4.0))
	return info


# ---------------------------------------------------------------------
#  helpers for the rover later
# ---------------------------------------------------------------------
func world_to_tile(pos: Vector2) -> Vector2i:
	return Vector2i((pos / float(tile_px)).floor())


func info_at(pos: Vector2) -> Dictionary:
	var tp = world_to_tile(pos)
	get_h(tp.x, tp.y)
	get_h(tp.x, tp.y - 1)
	return tile_info(tp.x, tp.y)


func get_kind(pos: Vector2) -> int:
	return info_at(pos)["kind"]


func get_level(pos: Vector2) -> int:
	return info_at(pos)["level"]


func is_wall(pos: Vector2) -> bool:
	return get_kind(pos) == K_CLIFF


func is_hazard(pos: Vector2) -> bool:
	var k = get_kind(pos)
	return k == K_WATER or k == K_LAVA


# can the rover step from one position to another?
func can_move(from_pos: Vector2, to_pos: Vector2) -> bool:
	var a = info_at(from_pos)
	var b = info_at(to_pos)
	if art.is_blocked(world_to_tile(to_pos)):
		return false    # mountains and volcanoes
	if b["kind"] == K_CLIFF:
		return false
	if a["kind"] == K_RAMP or b["kind"] == K_RAMP:
		return true
	var diff = absi(a["level"] - b["level"])
	if diff >= 2:
		return false
	if diff == 1 and (a["zone"] or b["zone"]) and not (a["gap"] or b["gap"]):
		return false
	return true


# ======================================================================
#  ART HELPER (builds the tile atlas, scatters props, crystals, mountains)
# ======================================================================
class Art extends Node2D:

	# ======================================================================
	#  TERRAIN ART HELPER
	#  Needs these images in the res:// root folder (drag them in Godot):
	#    ground.jpeg  cliffs.jpeg  liquids.jpeg  props.jpeg  mountain_crowns.jpeg
	#  - build_atlas() cuts tiles out of ground/cliffs/liquids
	#  - the node itself holds the props, crystals and mountains (y-sorted, so
	#    things lower on screen draw in front = depth)
	# ======================================================================

	# crystal colours per biome (dark to light): mars, grassland, tundra, desert, volcanic
	const CRYSTAL_RAMPS = [
		["#2a1040", "#6a2a9a", "#b060e0", "#f0c8ff"],
		["#103040", "#2a8a9a", "#60d0d0", "#d0ffff"],
		["#203860", "#4a80c0", "#90c8f0", "#ffffff"],
		["#402010", "#a04a20", "#e08040", "#ffe0a0"],
		["#400a0a", "#a01a20", "#f05030", "#ffd080"],
	]

	# what each biome scatters: small rocks, rock piles / pebbles, crystals, plants (sums to 1)
	const PROP_MIX = [
		[0.40, 0.30, 0.08, 0.22],
		[0.20, 0.10, 0.02, 0.68],
		[0.40, 0.25, 0.25, 0.10],
		[0.20, 0.15, 0.03, 0.62],
		[0.50, 0.40, 0.10, 0.00],
	]
	# chance per tile of getting a prop, per biome
	const PROP_DENSITY = [0.08, 0.12, 0.08, 0.07, 0.08]
	const CROWN_CHANCE = 0.012      # chance per high-ground tile of a mountain

	var seed_value = 1
	var tile_px = 48
	var max_level = 6
	var prop_tex: ImageTexture
	var crown_tex: ImageTexture
	var shadow_tex: GradientTexture2D
	var prop_cell = 88
	var crown_cell = 88
	var mats = []
	var crystal_mats = []
	var crown_cells = {}
	var blocked = {}
	var shadow_off = Vector2(-6, -3)


	# ---------------------------------------------------------------------
	#  image helpers
	# ---------------------------------------------------------------------
	func load_image(img_name: String) -> Image:
		for nm in [img_name, img_name.replace("_", " ")]:
			for ext in ["jpeg", "jpg", "png"]:
				var p = "res://%s.%s" % [nm, ext]
				if ResourceLoader.exists(p):
					var t = load(p)
					if t is Texture2D:
						var img = t.get_image()
						if img.is_compressed():
							img.decompress()
						img.convert(Image.FORMAT_RGBA8)
						return img
		return null


	func crop(img: Image, x: int, y: int, w: int, h: int, out: int) -> Image:
		var c = img.get_region(Rect2i(x, y, w, h))
		c.resize(out, out, Image.INTERPOLATE_LANCZOS)
		return c


	# blends a tile with a half-shifted copy of itself so its edges match when repeated
	func make_seamless(a: Image) -> Image:
		var s = a.get_width()
		var half = int(s / 2.0)
		var out = Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
		for y in range(s):
			var wy = smoothstep(0.0, 0.5, 1.0 - absf(2.0 * float(y) / float(s) - 1.0))
			for x in range(s):
				var wx = smoothstep(0.0, 0.5, 1.0 - absf(2.0 * float(x) / float(s) - 1.0))
				var c1 = a.get_pixel(x, y)
				var c2 = a.get_pixel((x + half) % s, (y + half) % s)
				out.set_pixel(x, y, c2.lerp(c1, wx * wy))
		return out


	# red = greyscale brightness, green = body(0) / surface(1) mix for the shader,
	# magenta pixels become transparent when key is true.
	# g_rows: green value per band of `cell` pixels tall. norm > 0 stretches contrast.
	func encode(img: Image, g_rows: Array, cell: int, key: bool, norm: float) -> void:
		var w = img.get_width()
		var h = img.get_height()
		var mean = 0.5
		if norm > 0.0:
			var sum = 0.0
			for y in range(h):
				for x in range(w):
					sum += img.get_pixel(x, y).r
			mean = sum / float(w * h)
		for y in range(h):
			var g = g_rows[mini(int(y / cell), g_rows.size() - 1)]
			for x in range(w):
				var c = img.get_pixel(x, y)
				if key and c.r - c.g > 0.08 and c.b - c.g > 0.08:
					img.set_pixel(x, y, Color(0.5, 0.5, 0.0, 0.0))
					continue
				var v = (c.r + c.g + c.b) / 3.0
				if norm > 0.0:
					v = clampf((v - mean) * norm + 0.55, 0.0, 1.0)
				img.set_pixel(x, y, Color(v, g, 0.0, 1.0))


	# ---------------------------------------------------------------------
	#  tile atlas (same layout as before: 0-23 ground, 24-27 cliff faces,
	#  28-29 ramps, 30-31 shallow, 32-33 deep, 34-35 lava, 36-41 dark, 42-43 light)
	# ---------------------------------------------------------------------
	func build_atlas(T: int, count: int):
		var ground = load_image("ground")
		var cliffs = load_image("cliffs")
		var liquids = load_image("liquids")
		if ground == null or cliffs == null or liquids == null:
			return null
		var atlas = Image.create_empty(T * count, T, false, Image.FORMAT_RGBA8)

		# ground: 6 texture families x 4 variants
		var gw = int(ground.get_width() / 8.0)
		var gh = int(ground.get_height() / 6.0)
		for f in range(6):
			for v in range(4):
				var t = crop(ground, v * 2 * gw, f * gh, gw, gh, T)
				t = make_seamless(t)
				encode(t, [0.85], 9999, false, 2.0)
				atlas.blit_rect(t, Rect2i(0, 0, T, T), Vector2i((f * 4 + v) * T, 0))

		# cliff faces (4) and ramps (2); the flat top strip uses the surface colours
		var cw = int(cliffs.get_width() / 8.0)
		var ch = int(cliffs.get_height() / 6.0)
		var face_rows = []
		var top_rows = []
		for y in range(T):
			face_rows.append(1.0 - smoothstep(0.22, 0.32, float(y) / float(T)))
			top_rows.append(1.0 - smoothstep(0.30, 0.42, float(y) / float(T)))
		var cells = [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 1), Vector2i(1, 1), Vector2i(0, 3), Vector2i(4, 3)]
		for i in range(cells.size()):
			var c = cells[i]
			var x0 = c.x * cw + 2
			var y0 = c.y * ch + 2
			var top = crop(cliffs, x0, y0, cw - 4, int(ch * 0.72), T)
			encode(top, top_rows, 1, true, 0.0)
			atlas.blit_rect(top, Rect2i(0, 0, T, T), Vector2i((24 + i) * T, 0))
			var low = crop(cliffs, x0, c.y * ch + int(ch * 0.28), cw - 4, int(ch * 0.72) - 2, T)
			encode(low, [0.0], 9999, true, 0.0)
			atlas.blit_rect(low, Rect2i(0, 0, T, T), Vector2i((44 + i) * T, 0))

		# liquids: row 0 shallow, row 1 deep, row 2 lava (2 variants each)
		var lw = liquids.get_width() / 8.0
		var lh = liquids.get_height() / 3.0
		var cols = [1, 5]
		for row in range(3):
			for k in range(2):
				var t = crop(liquids, int(cols[k] * lw) + 3, int(row * lh) + 3, int(lw) - 6, int(lh) - 6, T)
				t = make_seamless(t)
				encode(t, [0.0], 9999, false, 0.0)
				atlas.blit_rect(t, Rect2i(0, 0, T, T), Vector2i((30 + row * 2 + k) * T, 0))

		# shadow and highlight overlay tiles (plain colours with different strengths)
		for i in range(6):
			var d = Image.create_empty(T, T, false, Image.FORMAT_RGBA8)
			d.fill(Color(0.04, 0.02, 0.12, 0.06 + 0.08 * float(i)))
			atlas.blit_rect(d, Rect2i(0, 0, T, T), Vector2i((36 + i) * T, 0))
		for i in range(2):
			var l = Image.create_empty(T, T, false, Image.FORMAT_RGBA8)
			l.fill(Color(1.0, 0.93, 0.75, 0.07 + 0.08 * float(i)))
			atlas.blit_rect(l, Rect2i(0, 0, T, T), Vector2i((42 + i) * T, 0))

		return ImageTexture.create_from_image(atlas)


	# ---------------------------------------------------------------------
	#  props, crystals, mountains
	# ---------------------------------------------------------------------
	func build_sheet(img_name: String, g_per_row: Array):
		var img = load_image(img_name)
		if img == null:
			return null
		img.resize(int(img.get_width() / 2.0), int(img.get_height() / 2.0), Image.INTERPOLATE_LANCZOS)
		var cell = int(img.get_width() / 8.0)
		encode(img, g_per_row, cell, true, 0.0)
		return [ImageTexture.create_from_image(img), cell]


	func setup(ground_mats: Array, shader_code: String, tile: int, top: int) -> void:
		mats = ground_mats
		tile_px = tile
		max_level = top
		y_sort_enabled = true
		var p = build_sheet("props", [0.0, 0.0, 1.0, 0.85])
		if p != null:
			prop_tex = p[0]
			prop_cell = p[1]
		var m = build_sheet("mountain_crowns", [0.15, 0.15, 1.0, 0.15])
		if m != null:
			crown_tex = m[0]
			crown_cell = m[1]
		var g = Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.5))
		g.set_color(1, Color(0, 0, 0, 0.0))
		shadow_tex = GradientTexture2D.new()
		shadow_tex.gradient = g
		shadow_tex.fill = GradientTexture2D.FILL_RADIAL
		shadow_tex.fill_from = Vector2(0.5, 0.5)
		shadow_tex.fill_to = Vector2(1.0, 0.5)
		shadow_tex.width = 64
		shadow_tex.height = 64
		for ramp in CRYSTAL_RAMPS:
			var sh = Shader.new()
			sh.code = shader_code
			var mat = ShaderMaterial.new()
			mat.shader = sh
			for i in range(4):
				mat.set_shader_parameter("b" + str(i), Color.html(ramp[i]))
				mat.set_shader_parameter("s" + str(i), Color.html(ramp[i]))
			mat.set_shader_parameter("drift_amount", 0.0)
			crystal_mats.append(mat)


	func reset(new_seed: int) -> void:
		seed_value = new_seed
		crown_cells.clear()
		blocked.clear()
		for c in get_children():
			c.queue_free()


	func rand01(a: int, b: int, salt: int) -> float:
		return float(hash(Vector4i(a, b, salt, seed_value)) & 0xFFFF) / 65535.0


	func is_blocked(tp: Vector2i) -> bool:
		return blocked.has(tp)


	# called when the sun moves: props' fake shadows follow it and hide at night
	func set_sun(up: bool, sun_vec: Vector2) -> void:
		shadow_off = -sun_vec * Vector2(10.0, 5.0)
		get_tree().call_group("prop_shadows", "set_position", shadow_off)
		get_tree().call_group("prop_shadows", "set_visible", up)


	func spawn(px: int, py: int, info: Dictionary) -> void:
		if info["liquid"] >= 0 or info["kind"] != 0:
			return
		var b = info["biome"]
		var pos = Vector2((float(px) + 0.15 + 0.7 * rand01(px, py, 30)) * tile_px, (float(py) + 0.3 + 0.6 * rand01(px, py, 31)) * tile_px)
		if crown_tex != null and info["level"] >= max_level - 2 and not info["zone"] and rand01(px, py, 32) < CROWN_CHANCE:
			var cell = Vector2i(floori(px / 5.0), floori(py / 5.0))
			if not crown_cells.has(cell):
				crown_cells[cell] = true
				add_crown(b, px, py, pos)
			return
		if prop_tex != null and rand01(px, py, 33) < PROP_DENSITY[b]:
			add_prop(b, px, py, pos)


	func add_crown(b: int, px: int, py: int, pos: Vector2) -> void:
		var row = 0
		var col = mini(7, int(rand01(px, py, 34) * 8.0))
		if b == 2:
			row = 2                      # snowy peaks in tundra
		elif b == 4 and rand01(px, py, 35) < 0.5:
			row = 3                      # volcanoes
			col = mini(1, int(rand01(px, py, 36) * 2.0))
		elif (b == 0 or b == 3) and rand01(px, py, 35) < 0.4:
			row = 3                      # mesas and rock arches
			col = 2 + mini(5, int(rand01(px, py, 36) * 6.0))
		var sc = 1.2 + 0.8 * rand01(px, py, 37)
		add_sprite(crown_tex, crown_cell, row, col, pos, Vector2(0, -crown_cell * 0.45), sc, mats[b], 1.0)
		for dx in range(-1, 2):
			blocked[Vector2i(px + dx, py)] = true
		blocked[Vector2i(px, py - 1)] = true


	func add_prop(b: int, px: int, py: int, pos: Vector2) -> void:
		var w = PROP_MIX[b]
		var r = rand01(px, py, 40)
		var cat = 0
		var acc = 0.0
		for i in range(4):
			acc += w[i]
			if r < acc:
				cat = i
				break
		var col = mini(7, int(rand01(px, py, 41) * 8.0))
		var mat = mats[b]
		if cat == 2:
			mat = crystal_mats[b]
		var sc = 0.8 + 0.5 * rand01(px, py, 42)
		var s = add_sprite(prop_tex, prop_cell, cat, col, pos, Vector2(0, -prop_cell * 0.12), sc, mat, 0.55)
		s.flip_h = rand01(px, py, 43) < 0.5


	func add_sprite(tex: Texture2D, cell: int, row: int, col: int, pos: Vector2, off: Vector2, sc: float, mat: Material, shadow_w: float) -> Sprite2D:
		var s = Sprite2D.new()
		s.texture = tex
		s.region_enabled = true
		s.region_rect = Rect2(col * cell, row * cell, cell, cell)
		s.position = pos
		s.offset = off
		s.scale = Vector2(sc, sc)
		s.material = mat
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		var sh = Sprite2D.new()
		sh.texture = shadow_tex
		sh.show_behind_parent = true
		sh.scale = Vector2(shadow_w, shadow_w * 0.35)
		sh.position = shadow_off
		sh.add_to_group("prop_shadows")
		s.add_child(sh)
		return s
