extends Node2D

# =====================================================================
# Terrain prototype v4 - close-up rover scale
# Mesas with visible cliff walls, dirt tracks, biomes, props. No tiles.
# WASD move | wheel or +/- zoom | N new world | H hillshade
# =====================================================================

const N = 128                   # texels per chunk side
const WB = 30                   # extra rows above each chunk (for cliff walls)
var res = 1.0                   # world px per texel
var chunk_world = 128.0
var sea = 0.38
var terrace_step = 0.10         # height of one plateau level
var wall_unit = 7               # px of wall per level of height difference
var shadow_len = 9              # px of shadow at the foot of walls
var track_w = 0.07              # dirt track half-width (noise units)
var chunks_per_frame = 2
var keep_margin = 3
var min_zoom = 0.8
var max_zoom = 5.0
var zoom_level = 2.0
var move_speed = 500.0
var show_hillshade = true
var light = Vector2(-0.7, -0.7).normalized()

var crater_layers = [
	{"cell": 700, "chance": 0.70, "rmin": 90.0, "rmax": 170.0},
	{"cell": 300, "chance": 0.75, "rmin": 32.0, "rmax": 65.0},
	{"cell": 120, "chance": 0.70, "rmin": 10.0, "rmax": 22.0},
]

# palettes, index: 0 rust, 1 basalt, 2 green
var TOP_LO = [Color(0.80, 0.40, 0.18), Color(0.27, 0.25, 0.27), Color(0.33, 0.52, 0.17)]
var TOP_HI = [Color(0.93, 0.58, 0.32), Color(0.45, 0.42, 0.42), Color(0.56, 0.66, 0.28)]
var WALL = [Color(0.48, 0.22, 0.13), Color(0.20, 0.19, 0.21), Color(0.42, 0.26, 0.15)]
var PATCH = [Color(0.70, 0.32, 0.15), Color(0.42, 0.28, 0.14), Color(0.50, 0.50, 0.24)]
var TRACK_COL = Color(0.84, 0.70, 0.52)
var TRACK_DARK = Color(0.58, 0.53, 0.48)
var c_shallow = Color(0.55, 0.88, 0.82)
var c_mid = Color(0.20, 0.66, 0.85)
var c_deep = Color(0.05, 0.25, 0.65)
var c_sand = Color(0.86, 0.70, 0.50)
var c_crater = Color(0.30, 0.17, 0.10)

var world_seed = 0
var height_noise: FastNoiseLite
var ramp_noise: FastNoiseLite
var track_noise: FastNoiseLite
var biome_noise: FastNoiseLite
var grain_noise: FastNoiseLite
var patch_noise: FastNoiseLite
var chunks = {}
var camera: Camera2D
var label: Label

# results of sample()
var _h = 0.0
var _cm = 0.0
var _tv = 1.0
var _lv = 0
var _rp = false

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
		n.fractal_gain = 0.4
	else:
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n

func new_world() -> void:
	world_seed = randi() % 100000
	height_noise = make_noise(0, 0.006, 3)
	ramp_noise = make_noise(1, 0.012, 1)
	track_noise = make_noise(2, 0.0035, 1)
	biome_noise = make_noise(3, 0.0012, 1)
	grain_noise = make_noise(4, 0.15, 1)
	patch_noise = make_noise(5, 0.03, 1)
	regenerate()

func regenerate() -> void:
	for k in chunks:
		chunks[k].queue_free()
	chunks.clear()

# ---------------- hashing ----------------
func rnd(a: int, b: int, salt: int) -> float:
	var h = (a * 374761393 + b * 668265263 + salt * 2147483647 + world_seed * 1274126177) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h & 0xFFFF) / 65535.0

# ---------------- height ----------------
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
	var h = 0.5 + height_noise.get_noise_2d(wx, wy) * 0.9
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
		if r > 60.0 and t < 0.15:
			h += 0.12 * (1.0 - t / 0.15)
		_cm = maxf(_cm, 1.0 - smoothstep(0.85, 1.05, t))
	return clampf(h, 0.0, 1.2)

# fills _h, _cm, _tv, _lv, _rp for one world position
func sample(wx: float, wy: float, craters: Array) -> void:
	_h = height_raw(wx, wy, craters)
	_tv = absf(track_noise.get_noise_2d(wx, wy))
	_lv = floori((_h - sea) / terrace_step)
	_rp = ramp_noise.get_noise_2d(wx, wy) > 0.25 or _h < sea + terrace_step or _tv < track_w * 1.6

func mix3(arr: Array, wb: float, wg: float) -> Color:
	return arr[0].lerp(arr[1], wb).lerp(arr[2], wg)

# ---------------- pixel helpers ----------------
func put(buf: PackedByteArray, i: int, c: Color) -> void:
	buf[i] = int(clampf(c.r, 0.0, 1.0) * 255.0)
	buf[i + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
	buf[i + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
	buf[i + 3] = 255

func get_px(buf: PackedByteArray, i: int) -> Color:
	return Color(buf[i] / 255.0, buf[i + 1] / 255.0, buf[i + 2] / 255.0)

func shade_px(buf: PackedByteArray, x: int, y: int, f: float) -> void:
	if x < 0 or y < 0 or x >= N or y >= N:
		return
	var i = (y * N + x) * 4
	buf[i] = int(buf[i] * f)
	buf[i + 1] = int(buf[i + 1] * f)
	buf[i + 2] = int(buf[i + 2] * f)

func fill_ellipse(buf: PackedByteArray, cx: int, cy: int, rx: int, ry: int, col: Color, shadow: bool) -> void:
	for yy in range(cy - ry, cy + ry + 1):
		for xx in range(cx - rx, cx + rx + 1):
			if xx < 0 or yy < 0 or xx >= N or yy >= N:
				continue
			var nx = float(xx - cx) / float(rx)
			var ny = float(yy - cy) / float(ry)
			if nx * nx + ny * ny <= 1.0:
				if shadow:
					shade_px(buf, xx, yy, 0.65)
				else:
					var lit = 1.2 - 0.5 * ((nx + ny) * 0.5 + 0.5)
					put(buf, (yy * N + xx) * 4, col * lit)

func draw_rock(buf: PackedByteArray, cx: int, cy: int, rx: int, ry: int, col: Color) -> void:
	fill_ellipse(buf, cx + 2, cy + 2, rx + 1, ry + 1, col, true)
	fill_ellipse(buf, cx, cy, rx, ry, col, false)

func draw_crystal(buf: PackedByteArray, cx: int, cy: int) -> void:
	fill_ellipse(buf, cx + 2, cy + 1, 6, 2, Color.BLACK, true)
	for s in range(3):
		var off = (s - 1) * 3
		var ht = 6 + int(rnd(cx + s, cy, 80) * 5.0)
		for t in range(ht):
			var wdt = 1 if t < int(ht * 0.6) else 0
			var col = Color(0.55, 0.25, 0.85).lerp(Color(0.92, 0.72, 1.0), float(t) / float(ht))
			for dx in range(-wdt, wdt + 1):
				var px = cx + off + dx
				var py = cy - t
				if px >= 0 and py >= 0 and px < N and py < N:
					put(buf, (py * N + px) * 4, col)

# ---------------- chunk painting ----------------
func generate_chunk(c: Vector2i) -> void:
	var ox = c.x * N
	var oy = c.y * N
	var craters = craters_for(ox * res, (oy - WB) * res, (ox + N) * res, (oy + N) * res)
	var W = N + 2
	var H = N + WB + 1
	var hs = PackedFloat32Array()
	hs.resize(W * H)
	var cms = PackedFloat32Array()
	cms.resize(W * H)
	var tvs = PackedFloat32Array()
	tvs.resize(W * H)
	var lv = PackedInt32Array()
	lv.resize(W * H)
	var rp = PackedByteArray()
	rp.resize(W * H)
	for y in range(H):
		for x in range(W):
			sample((ox + x - 1) * res, (oy + y - WB) * res, craters)
			var i = y * W + x
			hs[i] = _h
			cms[i] = _cm
			tvs[i] = _tv
			lv[i] = _lv
			rp[i] = 1 if _rp else 0

	var buf = PackedByteArray()
	buf.resize(N * N * 4)
	var kind = PackedByteArray()      # 0 water, 1 top, 2 wall, 3 track
	kind.resize(N * N)
	var pgw = PackedFloat32Array()    # green weight per texel
	pgw.resize(N * N)
	var pbw = PackedFloat32Array()    # basalt weight per texel
	pbw.resize(N * N)

	for y in range(N):
		for x in range(N):
			var i = (y + WB) * W + (x + 1)
			var h = hs[i]
			var wx = (ox + x) * res
			var wy = (oy + y) * res
			var g = Vector2(hs[i + 1] - hs[i - 1], hs[i + W] - hs[i - W]) / (2.0 * res)
			var bn = biome_noise.get_noise_2d(wx, wy)
			var wB = smoothstep(0.08, 0.3, bn)
			var wG = smoothstep(0.08, 0.3, -bn)
			pbw[y * N + x] = wB
			pgw[y * N + x] = wG
			var col: Color
			var k = 1

			if h < sea:
				k = 0
				var d = (sea - h) / sea
				d = lerpf(d, floor(d * 12.0) / 12.0, 0.6)
				col = c_shallow.lerp(c_mid, smoothstep(0.0, 0.2, d)).lerp(c_deep, smoothstep(0.2, 0.7, d))
				col = col.lerp(Color.WHITE, 0.5 * (1.0 - smoothstep(0.0, 0.015, sea - h)))   # foam
			else:
				# find a cliff wall above this texel
				var wallf = -1.0
				var shadowf = 0.0
				var wall_lv = 0
				if rp[i] == 0:
					for j in range(1, WB + 1):
						var ia = i - j * W
						var d = lv[ia] - lv[i]
						if d != 0:
							if d > 0 and rp[ia] == 0:
								var wh = mini(d, 3) * wall_unit
								if j <= wh:
									wallf = float(j) / float(wh)
									wall_lv = lv[ia]
								elif j <= wh + shadow_len:
									shadowf = 1.0 - float(j - wh) / float(shadow_len)
							break

				if wallf >= 0.0:
					# vertical rock face
					k = 2
					col = mix3(WALL, wB, wG)
					col = col * (1.15 - 0.75 * wallf)
					col = col * (1.0 + grain_noise.get_noise_2d(wx * 6.0, 0.0) * 0.25)
					col = col * (1.0 + sin(wy * 1.3 + wall_lv * 2.0) * 0.06)
				else:
					var lvl = lv[i]
					var t = clampf(float(lvl) / 6.0, 0.0, 1.0)
					col = mix3(TOP_LO, wB, wG).lerp(mix3(TOP_HI, wB, wG), t)
					col = col * (0.93 + 0.14 * rnd(lvl, 0, 50))
					var fr = fposmod((h - sea) / terrace_step, 1.0)
					col = col * (0.96 + 0.08 * fr)
					# ground texture
					col = col * (1.0 + grain_noise.get_noise_2d(wx, wy) * 0.10 + (rnd(ox + x, oy + y, 60) - 0.5) * 0.08)
					var p = smoothstep(0.35, 0.5, patch_noise.get_noise_2d(wx, wy))
					col = col.lerp(mix3(PATCH, wB, wG), p * 0.6)
					# beach and crater floors
					col = col.lerp(c_sand, 0.8 * (1.0 - smoothstep(sea, sea + 0.06, h)))
					var cm = cms[i]
					if cm > 0.0:
						col = col.lerp(c_crater, cm * 0.6)
					# dirt track with tyre grooves
					var tv = tvs[i]
					var ta = 1.0 - smoothstep(track_w * 0.75, track_w, tv)
					if ta > 0.0:
						col = col.lerp(TRACK_COL.lerp(TRACK_DARK, wB), ta * 0.85)
						var gr = exp(-pow((tv - track_w * 0.45) / (track_w * 0.1), 2.0))
						col = col * (1.0 - 0.18 * gr * ta)
						if ta > 0.3:
							k = 3
					# hillshade
					if show_hillshade:
						var s = clampf(-g.dot(light) * 45.0, -0.3, 0.3)
						if s > 0.0:
							col = col.lerp(Color.WHITE, s * 0.5)
						else:
							col = col * (1.0 + s)
					# shadow cast at the foot of a wall
					col = col * (1.0 - 0.45 * shadowf)

			put(buf, (y * N + x) * 4, col)
			kind[y * N + x] = k

	# props on flat ground
	var P = 16
	for gy in range(N / P):
		for gx in range(N / P):
			var wgx = c.x * (N / P) + gx
			var wgy = c.y * (N / P) + gy
			var px = gx * P + 6 + int(rnd(wgx, wgy, 21) * 4.0)
			var py = gy * P + 6 + int(rnd(wgx, wgy, 22) * 4.0)
			var pi = py * N + px
			if kind[pi] != 1:
				continue
			var r = rnd(wgx, wgy, 20)
			var base = get_px(buf, pi * 4)
			var rock_col = base.lerp(Color(0.40, 0.38, 0.37), 0.5) * 0.85
			if r < 0.20:
				draw_rock(buf, px, py, 2 + int(rnd(wgx, wgy, 23) * 2.0), 2, rock_col)
			elif r < 0.26:
				draw_rock(buf, px, py, 5, 4, rock_col)
			elif r > 0.985 - 0.03 * pbw[pi]:
				draw_crystal(buf, px, py)
			elif pgw[pi] > 0.5 and r > 0.3 and r < 0.55:
				draw_rock(buf, px, py, 3, 3, Color(0.25, 0.58, 0.18))

	var img = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, buf)
	var spr = Sprite2D.new()
	spr.texture = ImageTexture.create_from_image(img)
	spr.centered = false
	spr.position = Vector2(c.x, c.y) * chunk_world
	spr.scale = Vector2(res, res)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
	label.text = "chunks %d   zoom %.2f   N new world | H shade" % [chunks.size(), zoom_level]

func set_zoom_level(z: float) -> void:
	zoom_level = clampf(z, min_zoom, max_zoom)
	camera.zoom = Vector2(zoom_level, zoom_level)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_N:
			new_world()
		elif event.keycode == KEY_H:
			show_hillshade = not show_hillshade
			regenerate()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

# ---------------- gameplay helpers (for the rover) ----------------
func height_at(pos: Vector2) -> float:
	return height_raw(pos.x, pos.y, craters_for(pos.x, pos.y, pos.x, pos.y))

func is_water(pos: Vector2) -> bool:
	return height_at(pos) < sea

# true if this spot is painted as a cliff wall (same rule as the renderer)
func is_wall(pos: Vector2) -> bool:
	var cr = craters_for(pos.x - 2, pos.y - WB - 2, pos.x + 2, pos.y + 2)
	sample(pos.x, pos.y, cr)
	if _h < sea or _rp:
		return false
	var l0 = _lv
	for j in range(1, WB + 1):
		sample(pos.x, pos.y - j * res, cr)
		var d = _lv - l0
		if d != 0:
			if d > 0 and not _rp:
				return j <= mini(d, 3) * wall_unit
			return false
	return false

func on_track(pos: Vector2) -> bool:
	return absf(track_noise.get_noise_2d(pos.x, pos.y)) < track_w * 0.75
