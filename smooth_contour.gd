extends Node2D

# =====================================================================
# Terrain prototype v3 - terraced mesas, canyon rivers, cliffs (no tiles)
# WASD move | wheel or +/- zoom | N new world | C contours | H hillshade
# =====================================================================

const N = 128                   # texels per chunk side
var res = 2.0                   # world px per texel (1.0 = sharper but ~4x slower)
var chunk_world = 256.0         # N * res
var sea = 0.40
var terrace_step = 0.05
var contour_step = 0.022
var chunks_per_frame = 2
var keep_margin = 3
var min_zoom = 0.35
var max_zoom = 3.0
var zoom_level = 0.8
var move_speed = 700.0
var show_contours = false
var show_hillshade = true
var light = Vector2(-0.7, -0.7).normalized()

var crater_layers = [
	{"cell": 520, "chance": 0.75, "rmin": 70.0, "rmax": 120.0},
	{"cell": 200, "chance": 0.80, "rmin": 22.0, "rmax": 45.0},
	{"cell": 80, "chance": 0.70, "rmin": 8.0, "rmax": 16.0},
]

# palette
var c_shallow = Color(0.55, 0.88, 0.82)
var c_mid = Color(0.20, 0.66, 0.85)
var c_deep = Color(0.05, 0.25, 0.65)
var c_sand = Color(0.86, 0.70, 0.50)
var c_green = Color(0.20, 0.48, 0.10)
var c_olive = Color(0.62, 0.62, 0.30)
var c_rust = Color(0.68, 0.28, 0.10)
var c_orange = Color(0.90, 0.50, 0.22)
var c_orange_hi = Color(0.93, 0.66, 0.40)
var c_grey = Color(0.45, 0.38, 0.34)
var c_white = Color(0.97, 0.97, 0.98)
var c_crater = Color(0.27, 0.15, 0.09)
var c_cliff = Color(0.36, 0.17, 0.10)
var c_river = Color(0.15, 0.55, 0.88)
var c_line = Color(0.10, 0.06, 0.04)

var world_seed = 0
var height_noise: FastNoiseLite
var moist_noise: FastNoiseLite
var river_noise: FastNoiseLite
var river_mask: FastNoiseLite
var warp_noise: FastNoiseLite
var grain_noise: FastNoiseLite
var chunks = {}
var camera: Camera2D
var label: Label
var _cm = 0.0

func _ready() -> void:
	chunk_world = N * res
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	camera.zoom = Vector2(zoom_level, zoom_level)
	var layer = CanvasLayer.new()
	add_child(layer)
	label = Label.new()
	label.position = Vector2(10, 10)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	layer.add_child(label)
	new_world()

func make_noise(off: int, freq: float, octaves: int) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.seed = world_seed + off
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	if octaves > 1:
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = octaves
		n.fractal_gain = 0.5
	else:
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n

func new_world() -> void:
	world_seed = randi() % 100000
	height_noise = make_noise(0, 0.0032, 4)
	moist_noise = make_noise(1, 0.0025, 2)
	river_noise = make_noise(2, 0.006, 1)
	river_mask = make_noise(3, 0.002, 1)
	warp_noise = make_noise(4, 0.01, 1)
	grain_noise = make_noise(5, 0.05, 1)
	regenerate()

# ---------------- hashing ----------------
func rnd(a: int, b: int, salt: int) -> float:
	var h = (a * 374761393 + b * 668265263 + salt * 2147483647 + world_seed * 1274126177) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h & 0xFFFF) / 65535.0

# ---------------- height ----------------
func terrace(x: float) -> float:
	var s = x / terrace_step
	var f = floor(s)
	return (f + smoothstep(0.78, 1.0, s - f)) * terrace_step

func river_val(wx: float, wy: float) -> float:
	var x = wx + warp_noise.get_noise_2d(wx, wy) * 80.0
	var y = wy + warp_noise.get_noise_2d(wy + 500.0, wx - 500.0) * 80.0
	return absf(river_noise.get_noise_2d(x, y))

func craters_for(x0: float, y0: float, x1: float, y1: float) -> Array:
	var out = []
	for i in range(crater_layers.size()):
		var L = crater_layers[i]
		var cell = float(L["cell"])
		var m = float(L["rmax"]) * 1.6
		for cx in range(floori((x0 - m) / cell), floori((x1 + m) / cell) + 1):
			for cy in range(floori((y0 - m) / cell), floori((y1 + m) / cell) + 1):
				if rnd(cx, cy, i * 10) < float(L["chance"]):
					out.append({
						"x": (cx + rnd(cx, cy, i * 10 + 1)) * cell,
						"y": (cy + rnd(cx, cy, i * 10 + 2)) * cell,
						"r": lerpf(float(L["rmin"]), float(L["rmax"]), rnd(cx, cy, i * 10 + 3)),
					})
	return out

func height_raw(wx: float, wy: float, craters: Array) -> float:
	var h = 0.5 + height_noise.get_noise_2d(wx, wy) * 1.1
	_cm = 0.0
	for c in craters:
		var dx = wx - c["x"]
		var dy = wy - c["y"]
		var r = c["r"]
		var d2 = dx * dx + dy * dy
		if d2 > r * r * 2.6:
			continue
		var t = sqrt(d2) / r
		h -= 0.17 * maxf(0.0, 1.0 - t * t)
		h += 0.15 * exp(-pow((t - 1.0) / 0.12, 2.0))
		if t > 1.0:
			h += 0.04 * exp(-(t - 1.0) / 0.3)
		if r > 40.0 and t < 0.15:
			h += 0.12 * (1.0 - t / 0.15)
		_cm = maxf(_cm, 1.0 - smoothstep(0.85, 1.05, t))
	# canyon: carve rivers before terracing so the terraces cut around them
	var rm = smoothstep(0.0, 0.3, river_mask.get_noise_2d(wx, wy))
	h -= 0.10 * rm * (1.0 - smoothstep(0.0, 0.07, river_val(wx, wy)))
	h = clampf(h, 0.0, 1.2)
	if h > sea:
		h = sea + terrace(h - sea)
	return h

# ---------------- chunk painting ----------------
func put(buf: PackedByteArray, i: int, c: Color) -> void:
	buf[i] = int(clampf(c.r, 0.0, 1.0) * 255.0)
	buf[i + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
	buf[i + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
	buf[i + 3] = 255

func dot(buf: PackedByteArray, cx: int, cy: int, rad: float, col: Color) -> void:
	for yy in range(cy - 2, cy + 3):
		for xx in range(cx - 2, cx + 3):
			if xx < 0 or yy < 0 or xx >= N or yy >= N:
				continue
			if Vector2(xx - cx, yy - cy).length() <= rad:
				put(buf, (yy * N + xx) * 4, col)

func generate_chunk(c: Vector2i) -> void:
	var ox = c.x * N
	var oy = c.y * N
	var craters = craters_for(ox * res, oy * res, (ox + N) * res, (oy + N) * res)
	var W = N + 2
	var hs = PackedFloat32Array()
	hs.resize(W * W)
	var cms = PackedFloat32Array()
	cms.resize(W * W)
	for y in range(W):
		for x in range(W):
			hs[y * W + x] = height_raw((ox + x - 1) * res, (oy + y - 1) * res, craters)
			cms[y * W + x] = _cm

	var buf = PackedByteArray()
	buf.resize(N * N * 4)
	var kind = PackedByteArray()      # 0 water, 1 green, 2 dry, 3 rock, 4 crater, 5 cliff
	kind.resize(N * N)

	for y in range(N):
		for x in range(N):
			var i = (y + 1) * W + (x + 1)
			var h = hs[i]
			var cm = cms[i]
			var wx = (ox + x) * res
			var wy = (oy + y) * res
			var g = Vector2(hs[i + 1] - hs[i - 1], hs[i + W] - hs[i - W]) / (2.0 * res)
			var col: Color
			var k = 2

			if h < sea:
				k = 0
				var d = (sea - h) / sea
				d = lerpf(d, floor(d * 12.0) / 12.0, 0.6)   # depth banding
				col = c_shallow.lerp(c_mid, smoothstep(0.0, 0.2, d)).lerp(c_deep, smoothstep(0.2, 0.7, d))
			else:
				var e = (h - sea) / (1.0 - sea)
				var m = clampf(0.5 + moist_noise.get_noise_2d(wx, wy) * 1.3, 0.0, 1.0)
				var wet = smoothstep(0.48, 0.56, m)
				var dry_col = c_rust.lerp(c_orange, smoothstep(0.0, 0.3, e)).lerp(c_orange_hi, smoothstep(0.3, 0.55, e))
				var wet_col = c_green.lerp(c_olive, smoothstep(0.0, 0.4, e))
				col = dry_col.lerp(wet_col, wet)
				if wet > 0.5:
					k = 1
				var rock_t = smoothstep(0.38, 0.5, e)
				var rock = c_grey.lerp(c_white, smoothstep(0.55, 0.72, e))
				col = col.lerp(rock, rock_t)
				if rock_t > 0.5:
					k = 3

				# sandy shore
				col = col.lerp(c_sand, 0.8 * (1.0 - smoothstep(sea, sea + 0.03, h)))
				# strata tint: each terrace layer gets its own shade
				var idx = int(floor((h - sea) / terrace_step))
				col = col * (0.90 + 0.2 * rnd(idx, 0, 50))
				# painterly grain
				col = col * (1.0 + grain_noise.get_noise_2d(wx, wy) * 0.08)

				# crater floors
				if cm > 0.0:
					col = col.lerp(c_crater, cm * 0.9)
					if cm > 0.5:
						k = 4

				# rivers (widen toward the coast into deltas)
				if cm < 0.3 and e < 0.35:
					var coast = 1.0 - smoothstep(0.0, 0.15, e)
					var rmk = smoothstep(0.0, 0.3, river_mask.get_noise_2d(wx, wy))
					var w = 0.02 * rmk * (1.0 + 3.0 * coast)
					if w > 0.002:
						col = col.lerp(c_river.lerp(c_mid, coast), 1.0 - smoothstep(w * 0.6, w, river_val(wx, wy)))

				# cliff walls
				var cliff = smoothstep(0.006, 0.016, g.length())
				col = col.lerp(c_cliff, cliff * 0.85)
				if cliff > 0.4:
					k = 5

				# hillshade
				if show_hillshade:
					var s = clampf(-g.dot(light) * 70.0, -0.4, 0.4)
					if s > 0.0:
						col = col.lerp(Color.WHITE, s * 0.6)
					else:
						col = col * (1.0 + s)

				# optional contour lines
				if show_contours:
					var f = fposmod(h, contour_step)
					var dist = minf(f, contour_step - f)
					var gl = maxf(g.length(), 0.0001)
					var line = clampf(1.1 - dist / gl / res, 0.0, 1.0)
					var major = int(round(h / contour_step)) % 5 == 0
					col = col.lerp(c_line, line * (0.75 if major else 0.45))

			put(buf, (y * N + x) * 4, col)
			kind[y * N + x] = k

	# props: bushes, pebbles, crystals (flat ground only)
	var P = 8
	for gy in range(N / P):
		for gx in range(N / P):
			var wgx = c.x * (N / P) + gx
			var wgy = c.y * (N / P) + gy
			var px = gx * P + 2 + int(rnd(wgx, wgy, 21) * 4.0)
			var py = gy * P + 2 + int(rnd(wgx, wgy, 22) * 4.0)
			var kk = kind[py * N + px]
			var r = rnd(wgx, wgy, 20)
			if kk == 1 and r < 0.35:
				dot(buf, px, py, 1.5, Color(0.25, 0.65, 0.18))
			elif (kk == 2 or kk == 3) and r < 0.08:
				dot(buf, px, py, 1.0, Color(0.55, 0.55, 0.57))
			elif kk >= 1 and kk <= 3 and r > 0.985:
				dot(buf, px, py, 1.2, Color(0.72, 0.42, 0.92))

	var img = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, buf)
	var spr = Sprite2D.new()
	spr.texture = ImageTexture.create_from_image(img)
	spr.centered = false
	spr.position = Vector2(c.x, c.y) * chunk_world
	spr.scale = Vector2(res, res)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(spr)
	chunks[c] = spr

# ---------------- streaming + input ----------------
func update_chunks() -> void:
	var half = get_viewport_rect().size / camera.zoom / 2.0
	var min_c = Vector2i(((camera.position - half) / chunk_world).floor())
	var max_c = Vector2i(((camera.position + half) / chunk_world).floor())
	var missing = []
	for cx in range(min_c.x, max_c.x + 1):
		for cy in range(min_c.y, max_c.y + 1):
			var c = Vector2i(cx, cy)
			if not chunks.has(c):
				missing.append(c)
	var cam_c = camera.position / chunk_world
	missing.sort_custom(func(a, b): return Vector2(a).distance_squared_to(cam_c) < Vector2(b).distance_squared_to(cam_c))
	for i in range(mini(missing.size(), chunks_per_frame)):
		generate_chunk(missing[i])
	for k in chunks.keys():
		if k.x < min_c.x - keep_margin or k.x > max_c.x + keep_margin or k.y < min_c.y - keep_margin or k.y > max_c.y + keep_margin:
			chunks[k].queue_free()
			chunks.erase(k)

func _process(delta: float) -> void:
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_D): dir.x += 1
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_S): dir.y += 1
	if Input.is_key_pressed(KEY_W): dir.y -= 1
	camera.position += dir.normalized() * move_speed * delta / zoom_level
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))
	update_chunks()
	label.text = "chunks %d   zoom %.2f   N new world | C contours | H shade" % [chunks.size(), zoom_level]

func set_zoom_level(z: float) -> void:
	zoom_level = clampf(z, min_zoom, max_zoom)
	camera.zoom = Vector2(zoom_level, zoom_level)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_N:
			new_world()
		elif event.keycode == KEY_C:
			show_contours = not show_contours
			regenerate()
		elif event.keycode == KEY_H:
			show_hillshade = not show_hillshade
			regenerate()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

func regenerate() -> void:
	for k in chunks:
		chunks[k].queue_free()
	chunks.clear()

# ---------------- gameplay helpers (for the rover) ----------------
func height_at(pos: Vector2) -> float:
	return height_raw(pos.x, pos.y, craters_for(pos.x, pos.y, pos.x, pos.y))

func is_water(pos: Vector2) -> bool:
	return height_at(pos) < sea

func slope_at(pos: Vector2) -> float:
	var d = 4.0
	var gx = height_at(pos + Vector2(d, 0)) - height_at(pos - Vector2(d, 0))
	var gy = height_at(pos + Vector2(0, d)) - height_at(pos - Vector2(0, d))
	return Vector2(gx, gy).length() / (2.0 * d)    # above ~0.012 = cliff

func moisture_at(pos: Vector2) -> float:
	return clampf(0.5 + moist_noise.get_noise_2d(pos.x, pos.y) * 1.3, 0.0, 1.0)   # high = mud
