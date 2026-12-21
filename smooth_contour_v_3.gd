extends Node2D

# =====================================================================
# Terrain prototype v5.1 - GPU shader terrain, rover-scale, crisp at any zoom
# WASD drive rover | wheel or +/- zoom | N new world | H hillshade
# =====================================================================

const SHADER_CODE = """
shader_type canvas_item;
render_mode unshaded;

uniform vec2 cam_pos = vec2(0.0);
uniform vec2 view_size = vec2(1152.0, 648.0);
uniform float zoom = 2.5;
uniform int wseed = 1;
uniform bool hillshade = true;

const float SEA = 0.30;
const float STEP = 0.10;
const float WALL_UNIT = 7.0;
const float SHADOW_LEN = 9.0;
const float TRACK_W = 0.03;
const float RAMP_T = 0.62;
const vec2 SUN_DIR = vec2(-0.7071, -0.7071);

uint hu(ivec2 p, int salt) {
	uint h = uint(p.x) * 374761393u + uint(p.y) * 668265263u + uint(wseed) * 1013904223u + uint(salt) * 2246822519u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return h ^ (h >> 16u);
}

float h01(ivec2 p, int salt) {
	return float(hu(p, salt) & 65535u) / 65535.0;
}

float vn(vec2 p, int salt) {
	vec2 fl = floor(p);
	ivec2 i = ivec2(fl);
	vec2 f = p - fl;
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = h01(i, salt);
	float b = h01(i + ivec2(1, 0), salt);
	float c = h01(i + ivec2(0, 1), salt);
	float d = h01(i + ivec2(1, 1), salt);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p, int salt) {
	float v = 0.0;
	float a = 0.5;
	float tot = 0.0;
	for (int k = 0; k < 3; k++) {
		v += a * vn(p, salt + k);
		tot += a;
		a *= 0.5;
		p = vec2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + vec2(17.0, 31.0);
	}
	return v / tot;
}

float crater_layer(vec2 p, float cell, float rmin, float rmax, float chance, int salt, inout float cm) {
	ivec2 c = ivec2(floor(p / cell));
	if (h01(c, salt) > chance) {
		return 0.0;
	}
	float r = mix(rmin, rmax, h01(c, salt + 1));
	float m = r * 1.5 / cell;
	vec2 ctr = (vec2(c) + vec2(mix(m, 1.0 - m, h01(c, salt + 2)), mix(m, 1.0 - m, h01(c, salt + 3)))) * cell;
	float t = length(p - ctr) / r;
	if (t > 2.0) {
		return 0.0;
	}
	float q = (t - 1.0) / 0.12;
	float dh = -0.17 * max(0.0, 1.0 - t * t) + 0.15 * exp(-q * q);
	if (t > 1.0) {
		dh += 0.04 * exp(-(t - 1.0) / 0.3);
	}
	if (r > 60.0 && t < 0.15) {
		dh += 0.12 * (1.0 - t / 0.15);
	}
	cm = max(cm, 1.0 - smoothstep(0.85, 1.05, t));
	return dh;
}

float terrain_h(vec2 p, out float cm) {
	vec2 w = vec2(vn(p * 0.004, 11), vn(p * 0.004, 12)) - 0.5;
	vec2 q = p + w * 90.0;
	float h = 0.5 + (fbm3(q * 0.006, 20) - 0.5) * 2.6;
	cm = 0.0;
	h += crater_layer(p, 700.0, 90.0, 170.0, 0.7, 30, cm);
	h += crater_layer(p, 300.0, 32.0, 65.0, 0.75, 40, cm);
	h += crater_layer(p, 120.0, 10.0, 22.0, 0.7, 50, cm);
	return clamp(h, 0.0, 1.2);
}

float ramp_n(vec2 p) {
	return vn(p * 0.012, 70);
}

float track_n(vec2 p) {
	return abs(0.8 * vn(p * 0.003, 62) + 0.2 * vn(p * 0.012, 63) - 0.5);
}

void lite(vec2 p, out int lv, out bool rp) {
	float cm;
	float h = terrain_h(p, cm);
	lv = int(floor((h - SEA) / STEP));
	rp = ramp_n(p) > RAMP_T || h < SEA + STEP;
}

// distance upward (screen -y) to the next level change; refines the edge
float wall_scan(vec2 p, int lv0, out int dlv, out bool arp) {
	for (int k = 1; k <= 10; k++) {
		float j = float(k) * 3.0;
		int l;
		bool r;
		lite(p - vec2(0.0, j), l, r);
		if (l != lv0) {
			float a = j - 3.0;
			float b = j;
			for (int m = 0; m < 4; m++) {
				float mid = 0.5 * (a + b);
				int lm;
				bool rm;
				lite(p - vec2(0.0, mid), lm, rm);
				if (lm != lv0) {
					b = mid;
				} else {
					a = mid;
				}
			}
			dlv = l - lv0;
			arp = r;
			return b;
		}
	}
	dlv = 0;
	arp = false;
	return 1000.0;
}

vec3 mix3(vec3 a, vec3 b, vec3 c, float wb, float wg) {
	return mix(mix(a, b, wb), c, wg);
}

vec3 draw_blob(vec3 col, vec2 d, float rx, float ry, vec3 base, float sv) {
	vec2 ds = d - vec2(3.0, 3.5);
	float es = length(ds / vec2(rx * 1.05, ry * 0.9));
	col *= 1.0 - 0.5 * (1.0 - smoothstep(0.8, 1.15, es));
	float wob = (vn(d * 0.35 + vec2(sv), 210) - 0.5) * 0.35;
	float e = length(d / vec2(rx, ry)) + wob;
	if (e < 1.0) {
		vec3 n = normalize(vec3(d / vec2(rx, ry), sqrt(max(0.0, 1.0 - e * e)) + 0.05));
		float lit = clamp(dot(n, normalize(vec3(-0.5, -0.6, 0.65))), 0.0, 1.0);
		vec3 rc = base * (0.55 + 0.85 * lit);
		rc *= 1.0 + (vn(d * 0.9 + vec2(sv), 211) - 0.5) * 0.35;
		col = mix(col, rc, 1.0 - smoothstep(0.93, 1.0, e));
	}
	return col;
}

vec3 draw_crystal(vec3 col, vec2 d) {
	col *= 1.0 - 0.4 * (1.0 - smoothstep(0.7, 1.2, length((d - vec2(3.0, 1.5)) / vec2(8.0, 2.5))));
	col += vec3(0.5, 0.2, 0.8) * 0.18 * exp(-length(d - vec2(0.0, -5.0)) * 0.18);
	for (int s = 0; s < 3; s++) {
		float off = float(s - 1) * 3.5;
		float ht = 8.0 + 2.0 * float(s);
		if (s == 1) {
			ht = 13.0;
		}
		vec2 q = d - vec2(off, 0.0);
		if (q.y <= 0.0 && q.y >= -ht) {
			float hh = -q.y / ht;
			float w = 2.2 * (1.0 - hh);
			float ax = abs(q.x);
			if (ax < w) {
				vec3 cc = mix(vec3(0.45, 0.18, 0.75), vec3(0.93, 0.75, 1.0), hh);
				if (q.x < 0.0) {
					cc *= 1.15;
				} else {
					cc *= 0.8;
				}
				col = mix(col, cc, 1.0 - smoothstep(w - 0.6, w, ax));
			}
		}
	}
	return col;
}

bool prop_ok(vec2 c) {
	float cm;
	float h = terrain_h(c, cm);
	if (h < SEA + 0.05 || cm > 0.5) {
		return false;
	}
	if (track_n(c) < TRACK_W * 1.3) {
		return false;
	}
	int l0 = int(floor((h - SEA) / STEP));
	for (int k = 1; k <= 3; k++) {
		int l;
		bool r;
		lite(c - vec2(0.0, float(k) * 9.0), l, r);
		if (l != l0) {
			return false;
		}
	}
	return true;
}

vec3 props(vec3 col, vec2 p, float wB, float wG) {
	float PC = 28.0;
	ivec2 c = ivec2(floor(p / PC));
	float r = h01(c, 200);
	vec2 ctr = (vec2(c) + vec2(0.4 + 0.2 * h01(c, 201), 0.4 + 0.2 * h01(c, 202))) * PC;
	vec2 d = p - ctr;
	if (dot(d, d) > 144.0) {
		return col;
	}
	float sv = float(c.x * 7 + c.y * 13);
	int kind = 0;
	if (r < 0.18) {
		kind = 1;
	} else if (r < 0.30) {
		kind = 2;
	} else if (r < 0.34) {
		kind = 3;
	} else if (r > 0.975 - 0.03 * wB) {
		kind = 4;
	} else if (wG > 0.5 && r > 0.4 && r < 0.6) {
		kind = 5;
	}
	if (kind == 0) {
		return col;
	}
	if (!prop_ok(ctr)) {
		return col;
	}
	vec3 rock = mix(col, vec3(0.40, 0.38, 0.37), 0.5) * 0.9;
	if (kind == 1) {
		return draw_blob(col, d, 2.6, 2.2, rock, sv);
	} else if (kind == 2) {
		return draw_blob(col, d, 4.5 + 2.0 * h01(c, 203), 3.8, rock, sv);
	} else if (kind == 3) {
		return draw_blob(col, d, 7.0, 6.0, rock, sv);
	} else if (kind == 4) {
		return draw_crystal(col, d);
	}
	return draw_blob(col, d, 5.0, 4.5, vec3(0.22, 0.50, 0.16), sv);
}

void fragment() {
	vec2 p = cam_pos + (UV - 0.5) * view_size / zoom;
	float pxw = 1.0 / zoom;
	float cm;
	float h = terrain_h(p, cm);
	float bn = vn(p * 0.0012, 100) * 2.0 - 1.0;
	float wB = smoothstep(0.1, 0.35, bn);
	float wG = smoothstep(0.1, 0.35, -bn);
	vec3 col;

	if (h < SEA) {
		float d = (SEA - h) / SEA;
		d = mix(d, floor(d * 12.0) / 12.0, 0.6);
		col = mix(mix(vec3(0.55, 0.88, 0.82), vec3(0.20, 0.66, 0.85), smoothstep(0.0, 0.2, d)), vec3(0.05, 0.25, 0.65), smoothstep(0.2, 0.7, d));
		col = mix(col, vec3(1.0), 0.5 * (1.0 - smoothstep(0.0, 0.015, SEA - h)));
		col *= 1.0 + (vn(p * 0.15 + vec2(TIME * 0.3, 0.0), 95) - 0.5) * 0.12;
	} else {
		float tv = track_n(p);
		int lv = int(floor((h - SEA) / STEP));
		float fr = fract((h - SEA) / STEP);
		bool ramp_zone = ramp_n(p) > RAMP_T || h < SEA + STEP;
		bool rp = ramp_zone || tv < TRACK_W * 1.6;

		// cliff wall above this pixel?
		float cover = 0.0;
		float wallf = 0.0;
		float shadowf = 0.0;
		float jd = 1000.0;
		int wlv = lv;
		if (!rp) {
			int dl;
			bool arp;
			jd = wall_scan(p, lv, dl, arp);
			if (dl > 0 && !arp) {
				float wh = float(min(dl, 3)) * WALL_UNIT;
				wlv = lv + dl;
				cover = 1.0 - smoothstep(wh - pxw, wh + pxw, jd);
				wallf = clamp(jd / wh, 0.0, 1.0);
				shadowf = (1.0 - cover) * (1.0 - smoothstep(0.0, SHADOW_LEN, jd - wh));
			}
		}

		// ---- top surface ----
		vec3 top = mix(
			mix3(vec3(0.80, 0.40, 0.18), vec3(0.27, 0.25, 0.27), vec3(0.33, 0.52, 0.17), wB, wG),
			mix3(vec3(0.93, 0.58, 0.32), vec3(0.45, 0.42, 0.42), vec3(0.56, 0.66, 0.28), wB, wG),
			clamp((h - SEA) / 0.6, 0.0, 1.0));
		float lj = h01(ivec2(lv, 0), 50);
		if (ramp_zone) {
			lj = mix(lj, h01(ivec2(lv + 1, 0), 50), smoothstep(0.0, 1.0, fr));
		}
		top *= 0.92 + 0.16 * lj;
		float g1 = vn(p * 0.2, 90) - 0.5;
		float g2 = vn(p * 0.9, 91) - 0.5;
		float g3 = vn(p * 3.0, 92) - 0.5;
		top *= 1.0 + g1 * 0.18 + g2 * 0.14 + g3 * 0.10;
		float speck = h01(ivec2(floor(p * 1.5)), 93);
		if (speck > 0.97) {
			top *= 0.75;
		}
		float pt = smoothstep(0.55, 0.7, vn(p * 0.03, 94));
		top = mix(top, mix3(vec3(0.70, 0.32, 0.15), vec3(0.42, 0.28, 0.14), vec3(0.50, 0.50, 0.24), wB, wG), pt * 0.6);
		top = mix(top, vec3(0.86, 0.70, 0.50), 0.8 * (1.0 - smoothstep(SEA, SEA + 0.06, h)));
		top = mix(top, vec3(0.30, 0.17, 0.10), cm * 0.6);

		// dirt track with tyre grooves
		float ta = 1.0 - smoothstep(TRACK_W * 0.75, TRACK_W, tv);
		if (ta > 0.0) {
			top = mix(top, mix(vec3(0.84, 0.70, 0.52), vec3(0.58, 0.53, 0.48), wB), ta * 0.85);
			float tq = (tv - TRACK_W * 0.45) / (TRACK_W * 0.1);
			top *= 1.0 - 0.18 * exp(-tq * tq) * ta;
		}

		// soft hillshade
		if (hillshade && cover < 1.0) {
			float cm2;
			float hx = terrain_h(p + vec2(1.5, 0.0), cm2);
			float hy = terrain_h(p + vec2(0.0, 1.5), cm2);
			vec2 g = vec2(hx - h, hy - h) / 1.5;
			float sh = clamp(-dot(g, SUN_DIR) * 30.0, -0.3, 0.3);
			if (sh > 0.0) {
				top = mix(top, vec3(1.0), sh * 0.5);
			} else {
				top *= 1.0 + sh;
			}
		}

		if (cover < 0.5) {
			top = props(top, p, wB, wG);
		}
		top *= 1.0 - 0.45 * shadowf;

		// ---- cliff wall ----
		col = top;
		if (cover > 0.0) {
			vec3 wc = mix3(vec3(0.48, 0.22, 0.13), vec3(0.20, 0.19, 0.21), vec3(0.42, 0.26, 0.15), wB, wG);
			wc *= 1.15 - 0.75 * wallf;
			wc *= 1.0 + (vn(vec2(p.x * 0.35, 0.5), 80) - 0.5) * 0.5;
			wc *= 0.88 + 0.24 * vn(vec2(0.5, p.y * 0.12), 81);
			wc *= 1.0 - 0.35 * smoothstep(0.78, 0.9, vn(vec2(p.x * 0.9, p.y * 0.05), 82));
			wc *= 1.0 + 0.08 * sin(p.y * 0.9 + float(wlv) * 2.0);
			wc *= 0.9 + 0.1 * smoothstep(0.0, 0.3, fract(jd / WALL_UNIT));
			wc += vec3(0.12, 0.08, 0.05) * (1.0 - smoothstep(0.0, 0.12, wallf));
			col = mix(top, wc, cover);
		}
	}
	COLOR = vec4(col, 1.0);
}
"""

# ---------------- constants mirrored from the shader ----------------
const SEA = 0.30
const STEP = 0.10
const WALL_UNIT = 7.0
const TRACK_W = 0.03
const RAMP_T = 0.62

var seed_i = 1
var zoom_level = 2.5
var min_zoom = 0.6
var max_zoom = 6.0
var rover_speed = 110.0
var rpos = Vector2.ZERO
var rover_angle = 0.0
var hillshade_on = true
var mat: ShaderMaterial
var label: Label
var rover_node: Node2D
var _cm = 0.0

func _ready() -> void:
	var layer = CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	var rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh = Shader.new()
	sh.code = SHADER_CODE
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect.material = mat
	layer.add_child(rect)

	var layer2 = CanvasLayer.new()
	add_child(layer2)
	rover_node = Node2D.new()
	layer2.add_child(rover_node)
	rover_node.draw.connect(_draw_rover)
	label = Label.new()
	label.position = Vector2(10, 10)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	layer2.add_child(label)
	new_world()

func new_world() -> void:
	seed_i = randi() % 100000
	mat.set_shader_parameter("wseed", seed_i)
	rpos = find_spawn()

func find_spawn() -> Vector2:
	for i in range(3000):
		var a = i * 2.4
		var rad = 8.0 * sqrt(float(i))
		var pos = Vector2(cos(a), sin(a)) * rad
		if not is_water(pos) and not is_wall(pos) and not is_water(pos + Vector2(0, 30)):
			return pos
	return Vector2.ZERO

# ---------------- CPU copy of the shader maths (for gameplay) ----------------
func hu(x: int, y: int, salt: int) -> int:
	var h = (x * 374761393 + y * 668265263 + seed_i * 1013904223 + salt * 2246822519) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return h ^ (h >> 16)

func h01(x: int, y: int, salt: int) -> float:
	return float(hu(x, y, salt) & 65535) / 65535.0

func vn(p: Vector2, salt: int) -> float:
	var fx = floorf(p.x)
	var fy = floorf(p.y)
	var ix = int(fx)
	var iy = int(fy)
	var fxr = p.x - fx
	var fyr = p.y - fy
	var ux = fxr * fxr * fxr * (fxr * (fxr * 6.0 - 15.0) + 10.0)
	var uy = fyr * fyr * fyr * (fyr * (fyr * 6.0 - 15.0) + 10.0)
	var a = h01(ix, iy, salt)
	var b = h01(ix + 1, iy, salt)
	var c = h01(ix, iy + 1, salt)
	var d = h01(ix + 1, iy + 1, salt)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)

func fbm3(p: Vector2, salt: int) -> float:
	var v = 0.0
	var a = 0.5
	var tot = 0.0
	for k in range(3):
		v += a * vn(p, salt + k)
		tot += a
		a *= 0.5
		p = Vector2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + Vector2(17.0, 31.0)
	return v / tot

func crater_layer(p: Vector2, cell: float, rmin: float, rmax: float, chance: float, salt: int) -> float:
	var cx = floori(p.x / cell)
	var cy = floori(p.y / cell)
	if h01(cx, cy, salt) > chance:
		return 0.0
	var r = lerpf(rmin, rmax, h01(cx, cy, salt + 1))
	var m = r * 1.5 / cell
	var ctr = Vector2(cx + lerpf(m, 1.0 - m, h01(cx, cy, salt + 2)), cy + lerpf(m, 1.0 - m, h01(cx, cy, salt + 3))) * cell
	var t = (p - ctr).length() / r
	if t > 2.0:
		return 0.0
	var q = (t - 1.0) / 0.12
	var dh = -0.17 * maxf(0.0, 1.0 - t * t) + 0.15 * exp(-q * q)
	if t > 1.0:
		dh += 0.04 * exp(-(t - 1.0) / 0.3)
	if r > 60.0 and t < 0.15:
		dh += 0.12 * (1.0 - t / 0.15)
	_cm = maxf(_cm, 1.0 - smoothstep(0.85, 1.05, t))
	return dh

func terrain_h(p: Vector2) -> float:
	var w = Vector2(vn(p * 0.004, 11), vn(p * 0.004, 12)) - Vector2(0.5, 0.5)
	var q = p + w * 90.0
	var h = 0.5 + (fbm3(q * 0.006, 20) - 0.5) * 2.6
	_cm = 0.0
	h += crater_layer(p, 700.0, 90.0, 170.0, 0.7, 30)
	h += crater_layer(p, 300.0, 32.0, 65.0, 0.75, 40)
	h += crater_layer(p, 120.0, 10.0, 22.0, 0.7, 50)
	return clampf(h, 0.0, 1.2)

func ramp_n(p: Vector2) -> float:
	return vn(p * 0.012, 70)

func track_n(p: Vector2) -> float:
	return absf(0.8 * vn(p * 0.003, 62) + 0.2 * vn(p * 0.012, 63) - 0.5)

func lite(p: Vector2) -> Array:
	var h = terrain_h(p)
	var lv = floori((h - SEA) / STEP)
	var rp = ramp_n(p) > RAMP_T or h < SEA + STEP
	return [lv, rp]

# returns [distance up to the next level change, level difference, above is ramp]
func wall_scan(p: Vector2, lv0: int) -> Array:
	for k in range(1, 11):
		var j = k * 3.0
		var lr = lite(p - Vector2(0.0, j))
		if lr[0] != lv0:
			var a = j - 3.0
			var b = j
			for m in range(4):
				var mid = 0.5 * (a + b)
				var lm = lite(p - Vector2(0.0, mid))
				if lm[0] != lv0:
					b = mid
				else:
					a = mid
			return [b, lr[0] - lv0, lr[1]]
	return [1000.0, 0, false]

# ---------------- gameplay helpers ----------------
func height_at(pos: Vector2) -> float:
	return terrain_h(pos)

func is_water(pos: Vector2) -> bool:
	return terrain_h(pos) < SEA

func on_track(pos: Vector2) -> bool:
	return track_n(pos) < TRACK_W * 0.75

# true where the shader draws a cliff wall
func is_wall(pos: Vector2) -> bool:
	var h = terrain_h(pos)
	if h < SEA:
		return false
	var lv = floori((h - SEA) / STEP)
	if ramp_n(pos) > RAMP_T or h < SEA + STEP or track_n(pos) < TRACK_W * 1.6:
		return false
	var w = wall_scan(pos, lv)
	if w[1] > 0 and not w[2]:
		return w[0] <= minf(float(w[1]), 3.0) * WALL_UNIT
	return false

func can_go(pos: Vector2) -> bool:
	return not is_water(pos) and not is_wall(pos)

# ---------------- main loop ----------------
func _process(delta: float) -> void:
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_D): dir.x += 1
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_S): dir.y += 1
	if Input.is_key_pressed(KEY_W): dir.y -= 1
	if dir != Vector2.ZERO:
		dir = dir.normalized()
		var spd = rover_speed
		if on_track(rpos):
			spd *= 1.4
		var move = dir * spd * delta
		if can_go(rpos + move):
			rpos += move
		elif can_go(rpos + Vector2(move.x, 0.0)):
			rpos.x += move.x
		elif can_go(rpos + Vector2(0.0, move.y)):
			rpos.y += move.y
		rover_angle = lerp_angle(rover_angle, dir.angle(), minf(1.0, 10.0 * delta))
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		set_zoom_level(zoom_level * (1.0 + 1.5 * delta))
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		set_zoom_level(zoom_level / (1.0 + 1.5 * delta))

	var vs = get_viewport().get_visible_rect().size
	mat.set_shader_parameter("cam_pos", rpos)
	mat.set_shader_parameter("view_size", vs)
	mat.set_shader_parameter("zoom", zoom_level)
	mat.set_shader_parameter("hillshade", hillshade_on)
	rover_node.position = vs * 0.5
	rover_node.queue_redraw()
	var surf = "track" if on_track(rpos) else "ground"
	label.text = "zoom %.2f   on %s   WASD drive | wheel zoom | N new world | H shade" % [zoom_level, surf]

func set_zoom_level(z: float) -> void:
	zoom_level = clampf(z, min_zoom, max_zoom)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_N:
			new_world()
		elif event.keycode == KEY_H:
			hillshade_on = not hillshade_on
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

# ---------------- placeholder rover ----------------
func _draw_rover() -> void:
	var s = Vector2(zoom_level, zoom_level)
	rover_node.draw_set_transform(Vector2(3.0, 3.5) * zoom_level, rover_angle, s)
	rover_node.draw_rect(Rect2(-12, -8, 24, 16), Color(0, 0, 0, 0.35))
	rover_node.draw_set_transform(Vector2.ZERO, rover_angle, s)
	for i in range(3):
		var wx = -10.0 + i * 8.0
		rover_node.draw_rect(Rect2(wx, -11, 6, 4), Color(0.1, 0.1, 0.1))
		rover_node.draw_rect(Rect2(wx, 7, 6, 4), Color(0.1, 0.1, 0.1))
	rover_node.draw_rect(Rect2(-12, -7, 24, 14), Color(0.82, 0.82, 0.84))
	rover_node.draw_rect(Rect2(-12, -7, 24, 14), Color(0.35, 0.35, 0.38), false, 1.0)
	rover_node.draw_rect(Rect2(2, -5, 8, 10), Color(0.2, 0.3, 0.45))
	rover_node.draw_circle(Vector2(-6, 0), 3.0, Color(0.5, 0.5, 0.55))
