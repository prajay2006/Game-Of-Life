extends Node2D

var noise_scale = 0.05
var chunk_size = 16
var load_radius = 3
var tile_px = 16

var deepwater_treshold = 0.4
var water_treshold = 0.5
var beach_treshold = 0.55
var grass_treshold = 0.65
var hill_treshold = 0.75
var mountain_treshold = 0.8

@onready var tile_map: TileMapLayer = $TileMapLayer
@onready var camera: Camera2D = $Camera2D
var noise = FastNoiseLite.new()
var loaded_chunks = {}

func _ready() -> void:
	$CanvasLayer/Button.pressed.connect(new_world)
	new_world()

func new_world() -> void:
	noise.seed = randi()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = noise_scale
	tile_map.clear()
	loaded_chunks.clear()
	update_chunks()

func _process(delta: float) -> void:
	var dir = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	camera.position += dir * 500 * delta
	update_chunks()

func update_chunks() -> void:
	var cam_chunk = Vector2i((camera.position / (chunk_size * tile_px)).floor())
	for cx in range(cam_chunk.x - load_radius, cam_chunk.x + load_radius + 1):
		for cy in range(cam_chunk.y - load_radius, cam_chunk.y + load_radius + 1):
			var c = Vector2i(cx, cy)
			if not loaded_chunks.has(c):
				loaded_chunks[c] = true
				generate_chunk(c)

var zoom_level = 1.0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom_level * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom_level / 1.1)

func set_zoom_level(z: float) -> void:
	zoom_level = clamp(z, 0.5, 4.0)
	camera.zoom = Vector2(zoom_level, zoom_level)
	
func generate_chunk(c: Vector2i) -> void:
	for x in range(chunk_size):
		for y in range(chunk_size):
			var pos = c * chunk_size + Vector2i(x, y)
			var v = (noise.get_noise_2d(pos.x, pos.y) + 1) / 2
			var atlas = Vector2i(0, 0)
			if v < deepwater_treshold: atlas = Vector2i(6, 0)
			elif v < water_treshold: atlas = Vector2i(5, 0)
			elif v < beach_treshold: atlas = Vector2i(4, 0)
			elif v < grass_treshold: atlas = Vector2i(3, 0)
			elif v < hill_treshold: atlas = Vector2i(2, 0)
			elif v < mountain_treshold: atlas = Vector2i(1, 0)
			tile_map.set_cell(pos, 1, atlas)
