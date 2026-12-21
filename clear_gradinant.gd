extends Node2D

# =====================================================================
# Mars world + ZONES prototype v1
# NEW sections are marked with "# NEW" so you can see what changed.
# =====================================================================

# ---- tile positions in mars_tiles_v3.png (left to right) ----
const BIOME_SIZE = 12          # per biome: 6 elevation levels x 2 variants
const MOSS_BASE = 48           # 4 tiles
const DUNE_BASE = 52           # 4 tiles: light, mid, dark, crest
const GROUND_MAX = 55
const WATER_SHALLOW = 56       # animated, uses tiles 56-58
const WATER_DEEP = 59          # animated, uses tiles 59-61
const SHORE = 62
const CLIFF_A = 63
const CLIFF_B = 64
const ROCK = 65
const BOULDER = 66
const CRYSTAL = 67
const CRYSTAL_TEAL = 68
const PEBBLE = 69
const SPROUT = 70
const GLOWBULB = 71
const RUIN = 72
const MUD_BASE = 73            # 4 mud tiles, drawn in code (not in the PNG)
const TILE_COUNT = 77

enum Kind { GROUND, WATER, CLIFF }

# NEW: what the ground is like to drive on
enum Surface { GROUND, SAND, MUD, SHALLOW, DEEP, CLIFF }
var surface_speed = [1.0, 0.7, 0.5, 0.55, 0.0, 0.0]    # speed multiplier per surface
var surface_names = ["Ground", "Sand", "Mud", "Shallow water", "Deep water", "Cliff"]

var start_fullscreen = false    # true = start fullscreen (F11 toggles anyway)
var day_night = true            # slow day and night colour cycle
var day_length = 240.0          # seconds for a full day
var dust_particles = true       # drifting dust

var source_id = -1
var chunk_size = 16
var tile_px = 16
var chunks_per_frame = 3

# NEW: zoom limits (smaller min_zoom = zoom out further)
var min_zoom = 0.15
var max_zoom = 5.0

# ---- NEW: ZONES ----------------------------------------------------
# Two very slow noise fields (a "temperature" field and a "weirdness" field)
# are combined on a grid to pick the zone: 4 temperature rows x 4 weirdness
# columns = 16 zones. Neighbouring zones only differ by one step, so the
# world changes gradually: cold to hot one way, natural to alien the other.
var zone_freq = 0.0007           # lower = bigger zones (0.002 was tiny, 0.0004 = huge)
var zone_gain = 2.4              # higher = reach the extreme zones more often
var zone_border = 10.0           # ragged border width between zones, in tiles
var zone_rows = 4                # temperature steps (cold to hot)
var zone_cols = 4                # weirdness steps (natural to alien)

# Zone number = temperature_row * zone_cols + weirdness_col.
# Each profile re-colours the whole tileset and changes a few world rules.
#   hue_shift:    rotate ground colours around the colour wheel (-1.0 to 1.0)
#   water_shift:  same, but for water tiles only (default = same as hue_shift)
#   hue_force:    if >= 0, every colour gets this hue (used for ice)
#   sat / val:    saturation and brightness mood (brightness is toned down by zone_val_strength)
#   mud:          how much mud this zone has (default 1.0)
#   river_region: lower = more rivers (default -0.15)
#   decor_mult:   multiplier on rocks / plants / crystals (default 1.0)
var zone_profiles = [
	# ---- row 0: coldest ----
	{"name": "Glacier", "mud": 0.3, "hue_force": 0.58, "sat": 0.30, "val": 1.25, "river_region": 0.05, "decor_mult": 0.6},
	{"name": "Tundra", "hue_shift": 0.22, "sat": 0.45, "val": 1.10, "water_shift": 0.0, "river_region": -0.05, "decor_mult": 0.7},
	{"name": "Ice Violet", "hue_shift": 0.72, "sat": 0.45, "val": 1.15, "water_shift": 0.12, "river_region": 0.0, "decor_mult": 0.8},
	{"name": "Aurora", "hue_shift": 0.42, "sat": 0.60, "val": 1.10, "water_shift": 0.0, "river_region": -0.10, "decor_mult": 1.0},
	# ---- row 1: cool ----
	{"name": "Slate", "hue_shift": 0.52, "sat": 0.50, "val": 0.90, "water_shift": 0.0, "river_region": -0.10, "decor_mult": 1.2},
	{"name": "Taiga", "mud": 1.3, "hue_shift": 0.25, "sat": 0.85, "val": 0.85, "water_shift": 0.0, "river_region": -0.20, "decor_mult": 1.3},
	{"name": "Plum", "hue_shift": 0.78, "sat": 0.80, "val": 0.90, "water_shift": 0.0, "river_region": -0.15, "decor_mult": 1.1},
	{"name": "Deep Teal", "mud": 1.2, "hue_shift": 0.42, "sat": 1.00, "val": 0.95, "water_shift": 0.35, "river_region": -0.25, "decor_mult": 1.4},
	# ---- row 2: warm ----
	{"name": "Mars", "hue_shift": 0.0, "sat": 1.0, "val": 1.0, "river_region": -0.15, "decor_mult": 1.0},
	{"name": "Verdant", "mud": 1.4, "hue_shift": 0.27, "sat": 1.0, "val": 1.05, "water_shift": 0.0, "river_region": -0.35, "decor_mult": 1.6},
	{"name": "Sulfur", "mud": 0.6, "hue_shift": 0.09, "sat": 1.10, "val": 1.15, "water_shift": 0.20, "river_region": 0.0, "decor_mult": 0.9},
	{"name": "Alien", "hue_shift": 0.45, "sat": 1.10, "val": 1.0, "river_region": -0.30, "decor_mult": 1.5},
	# ---- row 3: hottest ----
	{"name": "Ember", "mud": 0.4, "hue_shift": -0.04, "sat": 1.20, "val": 0.70, "water_shift": 0.45, "river_region": -0.05, "decor_mult": 1.2},
	{"name": "Jungle", "mud": 1.6, "hue_shift": 0.30, "sat": 1.20, "val": 0.80, "water_shift": 0.0, "river_region": -0.40, "decor_mult": 2.0},
	{"name": "Rose", "hue_shift": 0.86, "sat": 0.90, "val": 1.10, "water_shift": 0.0, "river_region": -0.10, "decor_mult": 1.0},
	{"name": "Toxic", "mud": 1.3, "hue_shift": 0.12, "sat": 1.30, "val": 1.0, "water_shift": 0.72, "river_region": -0.20, "decor_mult": 1.5},
]

# NEW: zone map in the corner (press M to hide / show)
const MAP_PX = 128               # zone map image size in pixels
const MAP_HALF = 64
const MAP_TILES_PER_PX = 32      # each map pixel covers this many tiles

# ---- NEW: readability (height) ----
var height_contrast = 1.35       # higher = bigger light/dark steps between height levels
var zone_val_strength = 0.35     # 0 = every zone equally bright, 1 = zones fully change brightness
var relief_max = 0.07            # how strongly slopes are lit / shaded

# ---- NEW: mud (wet low ground the rover can sink into) ----
var mud_threshold = 0.15         # higher = less mud
var mud_max_level = 1            # mud only on the lowest height levels (0..N)

# ---- NEW: test rover (R = drop it / pick it up, SPACE = free it when stuck) ----
var rover_speed = 140.0          # pixels per second on firm ground
var sink_rate = 0.5              # how fast it sinks while driving in mud (per second)
var sink_recover = 0.4           # how fast it recovers on firm ground (per second)
var free_per_press = 0.1         # sinking removed by each SPACE press when stuck

# elevation
var elev_contrast = 1.7                                     # higher = more extreme highs and lows
var level_thresholds = [0.30, 0.40, 0.50, 0.60, 0.70]       # heights where the shade steps up
var cliff_level = 5                                         # top plateaus get cliff walls
var ramp_threshold = 0.25                                   # higher = more gaps (ramps) in cliffs
var relief_strength = 6.0                                   # higher = stronger hill lighting
var dither = 0.03                                           # higher = more ragged shade borders

# rivers (only in the low ground)
# (river_region now lives in each zone profile above)
var river_width = 0.07
var warp_amount = 10.0                                      # higher = more winding
var river_max_level = 2

# craters: cell = spacing, chance = how common, rmin/rmax = radius, lake = chance of water
var crater_depth = 0.40
var rim_height = 0.32
var crater_layers = [
	{"cell": 380, "chance": 0.70, "rmin": 40.0, "rmax": 70.0, "lake": 0.30},
	{"cell": 110, "chance": 0.85, "rmin": 14.0, "rmax": 26.0, "lake": 0.12},
	{"cell": 60, "chance": 0.80, "rmin": 7.0, "rmax": 12.0, "lake": 0.05},
	{"cell": 28, "chance": 0.65, "rmin": 3.0, "rmax": 5.0, "lake": 0.0},
]

# decorations
var ruin_chance = 0.0006

@onready var tile_map: TileMapLayer = $TileMapLayer
@onready var camera: Camera2D = $Camera2D
var decor_map: TileMapLayer
var sky_mod: CanvasModulate
var sky: Gradient

var world_seed = 0
var height_noise: FastNoiseLite
var ramp_noise: FastNoiseLite
var river_noise: FastNoiseLite
var river_mask: FastNoiseLite
var warp_noise: FastNoiseLite
var biome_noise: FastNoiseLite
var detail_noise: FastNoiseLite
var ripple_noise: FastNoiseLite
var cluster_noise: FastNoiseLite
var zone_temp: FastNoiseLite          # NEW
var zone_weird: FastNoiseLite         # NEW
var zone_colors = []                  # NEW: colour of each zone on the zone map
var mud_noise: FastNoiseLite          # NEW
var rover: Polygon2D                  # NEW: test rover
var rover_on = false
var rover_sink = 0.0                  # 0 = firm, 1 = stuck
var rover_stuck = false
var loaded_chunks = {}
var crater_cache = {}
var zoom_level = 2.5
var day_time = 0.45
var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
var _lake = 0   # set by elev_at: 0 none, 1 shallow, 2 deep
var _wet = 0    # set by elev_at: 1 shore, 2 moss zone (around crater lakes)
var _zone = 0   # NEW: set by tile_at: which zone that tile is in

# NEW: HUD
var info_label: Label
var map_rect: TextureRect
var map_timer = 0.0

func _ready() -> void:
	if start_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

	var tex = load_tiles_texture()
	if tex == null:
		push_error("mars_tiles_v3.png not found. Drag it into the FileSystem dock.")
		set_process(false)
		return

	# NEW: build one row of tiles per zone, re-coloured from the original PNG
	var zone_tex = build_zone_texture(tex)

	# build the tileset in code from the PNG, so no editor setup is needed
	var ts = TileSet.new()
	ts.tile_size = Vector2i(16, 16)
	var src = TileSetAtlasSource.new()
	src.texture = zone_tex
	src.texture_region_size = Vector2i(16, 16)
	for z in range(zone_profiles.size()):          # NEW: one row per zone
		for t in range(TILE_COUNT):
			if t == 57 or t == 58 or t == 60 or t == 61:
				continue    # these are animation frames of the water tiles
			src.create_tile(Vector2i(t, z))
		for wt in [WATER_SHALLOW, WATER_DEEP]:
			if src.has_method("set_tile_animation_frames_count"):
				src.call("set_tile_animation_frames_count", Vector2i(wt, z), 3)
				for f in range(3):
					src.call("set_tile_animation_frame_duration", Vector2i(wt, z), f, 0.5)
	source_id = ts.add_source(src)

	tile_map.tile_set = ts
	tile_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	decor_map = TileMapLayer.new()
	decor_map.tile_set = ts
	decor_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(decor_map)

	setup_atmosphere()
	$CanvasLayer/Button.focus_mode = Control.FOCUS_NONE
	$CanvasLayer/Button.pressed.connect(new_world)
	zone_colors = []
	for zp in zone_profiles:
		zone_colors.append(zone_color(zp))
	setup_hud()    # NEW
	setup_rover()    # NEW
	set_zoom_level(zoom_level)
	new_world()

func load_tiles_texture():
	var p = "res://mars_tiles_v3.png"
	if ResourceLoader.exists(p):
		return load(p)
	var dir = DirAccess.open("res://")
	if dir:
		for f in dir.get_files():
			if f.begins_with("mars_tiles_v3") and f.ends_with(".png"):
				return load("res://" + f)
	return null

# NEW: makes a tall copy of the tile strip, one re-coloured row per zone.
# Ground keeps its light/dark order in every zone, so height always reads the
# same way; only hue and saturation change. Water keeps its old colour rules.
func build_zone_texture(tex) -> ImageTexture:
	var img: Image = tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var tex_w = img.get_width()
	var tex_h = img.get_height()    # 16, one row of tiles
	var out_w = maxi(tex_w, TILE_COUNT * 16)
	var out = Image.create_empty(out_w, tex_h * zone_profiles.size(), false, Image.FORMAT_RGBA8)
	for z in range(zone_profiles.size()):
		var p = zone_profiles[z]
		var hs = p.get("hue_shift", 0.0)
		var ws = p.get("water_shift", hs)
		var hf = p.get("hue_force", -1.0)
		var sat = p.get("sat", 1.0)
		var val = p.get("val", 1.0)
		var val_soft = lerpf(1.0, val, zone_val_strength)
		var water_identity = ws == 0.0 and hf < 0.0 and sat == 1.0 and val == 1.0
		for y in range(tex_h):
			for x in range(tex_w):
				var c = img.get_pixel(x, y)
				if c.a > 0.0:
					var tile_x = x >> 4    # which tile this pixel belongs to
					var is_water = tile_x >= WATER_SHALLOW and tile_x <= WATER_DEEP + 2
					if is_water:
						# water: same rules as before
						if not water_identity:
							var whue = fposmod(c.h + ws, 1.0)
							if hf >= 0.0:
								whue = hf
							c = Color.from_hsv(whue, clampf(c.s * sat, 0.0, 1.0), clampf(c.v * val, 0.0, 1.0), c.a)
					else:
						# ground and decorations: new hue, but keep (and boost) the brightness steps
						var lum0 = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
						var c2 = c
						if hs != 0.0 or hf >= 0.0 or sat != 1.0:
							var hue = fposmod(c.h + hs, 1.0)
							if hf >= 0.0:
								hue = hf
							c2 = Color.from_hsv(hue, clampf(c.s * sat, 0.0, 1.0), c.v)
						var lum1 = 0.299 * c2.r + 0.587 * c2.g + 0.114 * c2.b
						var target = clampf((lum0 - 0.4) * height_contrast + 0.4, 0.0, 1.0) * val_soft
						if lum1 > 0.001:
							var k = target / lum1
							c = Color(clampf(c2.r * k, 0.0, 1.0), clampf(c2.g * k, 0.0, 1.0), clampf(c2.b * k, 0.0, 1.0), c.a)
						else:
							c = Color(c2.r, c2.g, c2.b, c.a)
				out.set_pixel(x, z * tex_h + y, c)
		# mud tiles for this zone (dark wet brown, tinted a little by the zone)
		var mud_base = zone_color(p).darkened(0.5).lerp(Color(0.30, 0.20, 0.13), 0.5)
		for v in range(4):
			out.blit_rect(make_mud_tile(v, mud_base), Rect2i(0, 0, 16, 16), Vector2i((MUD_BASE + v) * 16, z * tex_h))
	return ImageTexture.create_from_image(out)

# NEW: draws one 16x16 mud tile: dark, churned, with a wet shine and a bubble
func make_mud_tile(variant: int, base: Color) -> Image:
	var img = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 7000 + variant
	var dark = base.darkened(0.30)
	var light = base.lightened(0.22)
	var sheen = base.lerp(Color(0.80, 0.88, 0.95), 0.55)
	for y in range(16):
		for x in range(16):
			var wave = sin((x + variant * 5) * 0.8 + sin(y * 0.6 + variant) * 2.2)
			var c = base
			if wave > 0.55:
				c = dark
			elif wave < -0.75:
				c = light
			if rng.randf() < 0.10:
				c = c.darkened(0.15)
			img.set_pixel(x, y, c)
	for i in range(3):
		var sx = rng.randi_range(1, 11)
		var sy = rng.randi_range(1, 14)
		for k in range(rng.randi_range(2, 4)):
			img.set_pixel(sx + k, sy, sheen)
	var bx = rng.randi_range(3, 12)
	var by = rng.randi_range(3, 12)
	for o in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		img.set_pixel(bx + o.x, by + o.y, dark)
	img.set_pixel(bx, by, sheen)
	return img

# NEW: colour of a zone on the zone map
func zone_color(p) -> Color:
	var hue = fposmod(0.06 + p.get("hue_shift", 0.0), 1.0)
	if p.get("hue_force", -1.0) >= 0.0:
		hue = p["hue_force"]
	return Color.from_hsv(hue, clampf(0.65 * p.get("sat", 1.0), 0.0, 1.0), clampf(0.85 * p.get("val", 1.0), 0.0, 1.0))

# NEW: info text (bottom-left) and zone map (top-right)
func setup_hud() -> void:
	info_label = Label.new()
	info_label.anchor_top = 1.0
	info_label.anchor_bottom = 1.0
	info_label.offset_left = 10.0
	info_label.offset_top = -60.0
	info_label.offset_bottom = -10.0
	info_label.add_theme_color_override("font_outline_color", Color.BLACK)
	info_label.add_theme_constant_override("outline_size", 4)
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CanvasLayer.add_child(info_label)

	map_rect = TextureRect.new()
	map_rect.anchor_left = 1.0
	map_rect.anchor_right = 1.0
	map_rect.offset_left = -266.0
	map_rect.offset_right = -10.0
	map_rect.offset_top = 10.0
	map_rect.offset_bottom = 266.0
	map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_rect.stretch_mode = TextureRect.STRETCH_SCALE
	map_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CanvasLayer.add_child(map_rect)

func setup_atmosphere() -> void:
	if day_night:
		sky_mod = CanvasModulate.new()
		add_child(sky_mod)
		sky = Gradient.new()
		sky.set_color(0, Color(0.62, 0.66, 0.95))
		sky.set_color(1, Color(0.62, 0.66, 0.95))
		sky.add_point(0.25, Color(1.0, 0.88, 0.76))
		sky.add_point(0.5, Color(1.0, 1.0, 1.0))
		sky.add_point(0.75, Color(1.0, 0.76, 0.62))
		sky_mod.color = sky.sample(day_time)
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
	biome_noise = make_noise(5, FastNoiseLite.TYPE_PERLIN, 0.006)
	detail_noise = make_noise(6, FastNoiseLite.TYPE_PERLIN, 0.08)
	ripple_noise = make_noise(7, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03)
	cluster_noise = make_noise(8, FastNoiseLite.TYPE_PERLIN, 0.05)
	zone_temp = make_noise(9, FastNoiseLite.TYPE_PERLIN, zone_freq)     # NEW
	zone_weird = make_noise(10, FastNoiseLite.TYPE_PERLIN, zone_freq)    # NEW
	mud_noise = make_noise(11, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03)    # NEW
	tile_map.clear()
	decor_map.clear()
	loaded_chunks.clear()
	crater_cache.clear()
	map_timer = 0.0    # NEW: redraw the zone map right away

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
	if rover_on:
		update_rover(delta, dir)
	else:
		camera.position += dir.normalized() * 400 * delta / zoom_level

	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))

	if day_night and sky_mod != null:
		day_time = fmod(day_time + delta / day_length, 1.0)
		sky_mod.color = sky.sample(day_time)

	update_chunks()
	update_hud(delta)    # NEW

# NEW: info text + zone map refresh
func update_hud(delta: float) -> void:
	if zone_temp == null:
		return
	if info_label != null:
		var tp = world_to_tile(camera.position)
		var z = zone_at(tp.x, tp.y)
		info_label.text = "Zone: %s    tile %d, %d    zoom %.2f    (M = zone map, R = rover)" % [zone_profiles[z]["name"], tp.x, tp.y, zoom_level]
		if rover_on:
			var surf = surface_at(rover.position)
			var status = "firm"
			if rover_stuck:
				status = "STUCK! mash SPACE"
			elif rover_sink > 0.0:
				status = "sinking %d%%" % int(rover_sink * 100.0)
			info_label.text += "\nRover on %s: %s" % [surface_names[surf], status]
	map_timer -= delta
	if map_timer <= 0.0 and map_rect != null and map_rect.visible:
		map_timer = 0.5
		refresh_map()

# NEW: draws the zone field around the camera as a little coloured map
func refresh_map() -> void:
	var img = Image.create_empty(MAP_PX, MAP_PX, false, Image.FORMAT_RGBA8)
	var cx = int(camera.position.x / tile_px)
	var cy = int(camera.position.y / tile_px)
	for mx in range(MAP_PX):
		for my in range(MAP_PX):
			var tx = cx + (mx - MAP_HALF) * MAP_TILES_PER_PX
			var ty = cy + (my - MAP_HALF) * MAP_TILES_PER_PX
			var z = zone_of_values(zone_temp.get_noise_2d(tx, ty), zone_weird.get_noise_2d(tx, ty))
			img.set_pixel(mx, my, zone_colors[z])
	# white cross = where the camera is
	for d in range(-2, 3):
		img.set_pixel(MAP_HALF + d, MAP_HALF, Color.WHITE)
		img.set_pixel(MAP_HALF, MAP_HALF + d, Color.WHITE)
	map_rect.texture = ImageTexture.create_from_image(img)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		toggle_fullscreen()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:    # NEW
		if map_rect != null:
			map_rect.visible = not map_rect.visible
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:    # NEW
		toggle_rover()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:    # NEW
		if rover_on and rover_stuck:
			rover_sink -= free_per_press
			if rover_sink <= 0.5:
				rover_stuck = false
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

func set_zoom_level(z: float) -> void:
	zoom_level = clamp(z, min_zoom, max_zoom)    # NEW: uses min_zoom / max_zoom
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
	# NEW: build more chunks per frame when zoomed out so the world fills in faster
	var budget = chunks_per_frame
	if zoom_level < 1.0:
		budget = chunks_per_frame * 4
	for i in range(mini(missing.size(), budget)):
		loaded_chunks[missing[i]] = true
		generate_chunk(missing[i])

func rand01(a: int, b: int, salt: int) -> float:
	var h = hash(Vector4i(a, b, salt, world_seed))
	return float(h & 0xFFFF) / 65535.0

# NEW: which zone is this tile in? (with ragged dithered borders)
func zone_at(px: int, py: int) -> int:
	var sx = px + (rand01(px, py, 41) - 0.5) * zone_border
	var sy = py + (rand01(px, py, 42) - 0.5) * zone_border
	return zone_of_values(zone_temp.get_noise_2d(sx, sy), zone_weird.get_noise_2d(sx, sy))

# turns a noise value into a row/column number 0 .. bins-1
func axis_bin(v: float, bins: int) -> int:
	var u = clampf(0.5 + v * zone_gain * 0.5, 0.0, 0.9999)
	return int(u * bins)

func zone_of_values(tv: float, wv: float) -> int:
	return axis_bin(tv, zone_rows) * zone_cols + axis_bin(wv, zone_cols)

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
	_wet = 0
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
		var peak = rr > 16.0 and t < 0.12
		if peak:
			e += 0.3 * (1.0 - t / 0.12)    # central peak (an island if the crater has a lake)
		if cr[3] and t < 0.75 and not peak:
			if t < 0.3:
				_lake = maxi(_lake, 2)
			elif t < 0.55:
				_lake = maxi(_lake, 1)
			elif t < 0.64:
				_wet = maxi(_wet, 1)
			else:
				_wet = maxi(_wet, 2)
	return e

func level_of(e: float) -> int:
	var l = 0
	for th in level_thresholds:
		if e > th:
			l += 1
	return l

func is_lower(px: int, py: int, nearby: Array) -> bool:
	return level_of(elev_at(px, py, nearby)) < cliff_level

# 0 dust, 1 red badlands, 2 salt flats, 3 basalt, 4 dunes
func biome_of(px: int, py: int) -> int:
	var v = biome_noise.get_noise_2d(px, py) + detail_noise.get_noise_2d(px, py) * 0.1
	if v < -0.28:
		return 3
	if v < -0.1:
		return 1
	if v < 0.15:
		return 0
	if v < 0.3:
		return 4
	return 2

# which tile sits at this tile position (also sets _zone for that tile)
func tile_at(px: int, py: int, nearby: Array) -> int:
	_zone = zone_at(px, py)    # NEW
	var river_region = zone_profiles[_zone].get("river_region", -0.15)    # NEW: per-zone rivers
	var e = elev_at(px, py, nearby)
	var lake = _lake
	var wet = _wet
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

	# rivers in the low ground, warped so they wind, with banks
	var bank = wet
	if lv <= river_max_level:
		var rm = river_mask.get_noise_2d(px, py)
		if rm > river_region:
			var wx = px + warp_noise.get_noise_2d(px, py) * warp_amount
			var wy = py + warp_noise.get_noise_2d(py + 500, px - 500) * warp_amount
			var w = river_width * clampf((rm - river_region) / 0.1, 0.0, 1.0)
			var rv = absf(river_noise.get_noise_2d(wx, wy))
			if rv < w:
				return WATER_DEEP if rv < w * 0.5 else WATER_SHALLOW
			elif w > 0.015:
				if rv < w + 0.012:
					bank = maxi(bank, 1)
				elif rv < w + 0.05:
					bank = maxi(bank, 2)

	if bank == 1:
		return SHORE
	if bank == 2 and rand01(px, py, 3) < 0.8:
		return MOSS_BASE + mini(3, int(rand01(px, py, 4) * 4.0))
	# NEW: mud = wet, low ground. The rover can sink in here.
	if lv <= mud_max_level:
		var mud_amount = zone_profiles[_zone].get("mud", 1.0)
		var mv = mud_noise.get_noise_2d(px, py) + (0.25 if bank == 2 else 0.0)
		if mv > mud_threshold - (mud_amount - 1.0) * 0.15:
			return MUD_BASE + mini(3, int(rand01(px, py, 6) * 4.0))

	# ground: biome + lit relief + ragged shade borders
	var b = biome_of(px, py)
	var e_nw = elev_at(px - 1, py - 1, nearby)
	var shaded = e + clampf((e - e_nw) * relief_strength, -relief_max, relief_max) + (rand01(px, py, 5) - 0.5) * dither
	var lvs = level_of(shaded)

	if b == 4:
		var wv = sin(px * 0.5 + py * 0.22 + ripple_noise.get_noise_2d(px, py) * 9.0) + (shaded - 0.5) * 1.5
		if wv > 0.85:
			return DUNE_BASE + 3
		elif wv > 0.1:
			return DUNE_BASE
		elif wv > -0.6:
			return DUNE_BASE + 1
		return DUNE_BASE + 2

	var t = b * BIOME_SIZE + lvs * 2
	if rand01(px, py, 1) < 0.14:
		t += 1
	return t

# rocks, crystals, plants and ruins sit on ground tiles
func decor_at(px: int, py: int, tile: int, zone: int = -1) -> int:
	if tile > GROUND_MAX:
		return -1
	if zone < 0:
		zone = zone_at(px, py)
	var dm = zone_profiles[zone].get("decor_mult", 1.0)    # NEW: per-zone decoration amount
	var r = rand01(px, py, 2)
	if r < ruin_chance * dm:
		return RUIN
	if tile >= MOSS_BASE and tile < MOSS_BASE + 4:
		if r < 0.07 * dm:
			return SPROUT
		if r < 0.10 * dm:
			return GLOWBULB
		return -1
	if tile >= DUNE_BASE:
		if r < 0.004 * dm:
			return PEBBLE
		if r < 0.006 * dm:
			return ROCK
		return -1
	var k = 1.0
	if cluster_noise.get_noise_2d(px, py) > 0.3:
		k = 4.0    # boulder fields and crystal veins
	var table = []
	match floori(tile / 12.0):
		0: table = [[0.008 * k, ROCK], [0.003, CRYSTAL], [0.02, PEBBLE]]
		1: table = [[0.012 * k, BOULDER], [0.01, ROCK], [0.02, PEBBLE]]
		2: table = [[0.012 * k, CRYSTAL_TEAL], [0.006, ROCK], [0.01, PEBBLE]]
		3: table = [[0.018 * k, BOULDER], [0.008, ROCK], [0.004, CRYSTAL]]
	var c = 0.0
	for entry in table:
		c += entry[0] * dm
		if r < c:
			return entry[1]
	return -1

func generate_chunk(c: Vector2i) -> void:
	var origin = c * chunk_size
	var nearby = craters_near(origin.x - 3, origin.y - 3, origin.x + chunk_size + 3, origin.y + chunk_size + 3)
	for x in range(chunk_size):
		for y in range(chunk_size):
			var px = origin.x + x
			var py = origin.y + y
			var t = tile_at(px, py, nearby)
			var z = _zone    # NEW: tile_at just worked out this tile's zone
			tile_map.set_cell(Vector2i(px, py), source_id, Vector2i(t, z))
			var d = decor_at(px, py, t, z)
			if d >= 0:
				decor_map.set_cell(Vector2i(px, py), source_id, Vector2i(d, z))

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
	var d = decor_at(tp.x, tp.y, t)
	return d == ROCK or d == BOULDER or d == RUIN

func has_crystal(pos: Vector2) -> bool:
	var tp = world_to_tile(pos)
	var d = decor_at(tp.x, tp.y, tile_at_pos(tp))
	return d == CRYSTAL or d == CRYSTAL_TEAL

# ---------- NEW: surfaces and the test rover ----------
func surface_at(pos: Vector2) -> int:
	var t = tile_at_pos(world_to_tile(pos))
	if t == WATER_DEEP:
		return Surface.DEEP
	if t == WATER_SHALLOW:
		return Surface.SHALLOW
	if t == CLIFF_A or t == CLIFF_B:
		return Surface.CLIFF
	if t >= MUD_BASE and t < MUD_BASE + 4:
		return Surface.MUD
	if t >= DUNE_BASE and t <= GROUND_MAX:
		return Surface.SAND
	return Surface.GROUND

func setup_rover() -> void:
	rover = Polygon2D.new()
	rover.polygon = PackedVector2Array([Vector2(-7, -5), Vector2(8, 0), Vector2(-7, 5)])
	rover.color = Color(1.0, 1.0, 1.0)
	rover.z_index = 4
	rover.visible = false
	add_child(rover)

func toggle_rover() -> void:
	rover_on = not rover_on
	rover.visible = rover_on
	rover_sink = 0.0
	rover_stuck = false
	if rover_on:
		drop_rover()

# puts the rover at the camera, nudged to the nearest spot it can stand on
func drop_rover() -> void:
	var spot = camera.position
	for r in range(0, 24):
		var found = false
		for a in range(8):
			var cand = camera.position + Vector2.from_angle(a * TAU / 8.0) * r * tile_px
			if rover_can_enter(cand):
				spot = cand
				found = true
				break
		if found:
			break
	rover.position = spot

func rover_can_enter(pos: Vector2) -> bool:
	var surf = surface_at(pos)
	if surf == Surface.DEEP or surf == Surface.CLIFF:
		return false
	return not is_wall(pos)

func try_move(step: Vector2) -> void:
	var from = rover.position
	if rover_can_enter(from + step):
		rover.position = from + step
	elif rover_can_enter(from + Vector2(step.x, 0.0)):
		rover.position = from + Vector2(step.x, 0.0)
	elif rover_can_enter(from + Vector2(0.0, step.y)):
		rover.position = from + Vector2(0.0, step.y)

func update_rover(delta: float, dir: Vector2) -> void:
	var surf = surface_at(rover.position)
	var mult = surface_speed[surf]
	if rover_stuck:
		mult = 0.0    # freed by pressing SPACE (see _unhandled_input)
	elif surf == Surface.MUD:
		if dir != Vector2.ZERO:
			rover_sink += sink_rate * delta
			if rover_sink >= 1.0:
				rover_sink = 1.0
				rover_stuck = true
	else:
		rover_sink = maxf(0.0, rover_sink - sink_recover * delta)
	mult *= (1.0 - 0.6 * rover_sink)    # the deeper it sinks, the slower it goes
	if dir != Vector2.ZERO and mult > 0.0:
		try_move(dir.normalized() * rover_speed * mult * delta)
		rover.rotation = dir.angle()
	camera.position = camera.position.lerp(rover.position, minf(1.0, 8.0 * delta))
