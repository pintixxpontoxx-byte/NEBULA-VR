extends Node3D

@export var map_seed: int = 12345
@export var grid_w: int = 24
@export var grid_h: int = 24
@export var cell: float = 3.0
@export var wall_h: float = 6.0
@export var room_attempts: int = 400
@export var min_rooms: int = 9
@export var max_rooms: int = 10
@export var auto_generate: bool = true

var grid := PackedByteArray()
var rooms: Array[Rect2i] = []
var spawn_points: Array[Vector3] = []

const LIGHT_COLOR := Color(5.0, 4.6, 3.4)  # acima de 1.0 = brilha (glow)

var environment: Environment
var _flicker_mat: StandardMaterial3D
var _flicker_timer := 0.0
var realism := 1
var _wall_mat: StandardMaterial3D
var _wall_mat2: StandardMaterial3D
var _floor_mat: StandardMaterial3D


class Surf:
	var st := SurfaceTool.new()
	var count := 0

	func _init(mat: Material) -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(mat)

	# grad < 1.0 escurece a base (y = 0) e clareia até o teto: dá profundidade
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, grad: float = 1.0) -> void:
		var pts := [a, b, c, d]
		if (b - a).cross(c - a).dot(n) > 0.0:
			pts = [a, d, c, b]
		for i in [0, 1, 2, 0, 2, 3]:
			var p: Vector3 = pts[i]
			var k := lerpf(grad, 1.0, clampf(p.y / 3.0, 0.0, 1.0))
			st.set_color(Color(k, k, k))
			st.set_normal(n)
			st.add_vertex(p)
		count += 1


func _ready() -> void:
	if auto_generate:
		generate(map_seed)


func generate(seed_value: int) -> void:
	for c in get_children():
		c.queue_free()
	map_seed = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_carve(rng)
	_build_meshes(rng)
	_add_environment()


func get_spawn(i: int) -> Vector3:
	return spawn_points[i % spawn_points.size()]


func is_open(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= grid_w or y >= grid_h:
		return false
	return grid[y * grid_w + x] == 1


# ---------- Geração do mapa ----------

func _carve(rng: RandomNumberGenerator) -> void:
	grid = PackedByteArray()
	grid.resize(grid_w * grid_h)
	rooms.clear()
	spawn_points.clear()

	for retry in 30:
		grid.fill(0)
		rooms.clear()
		for i in room_attempts:
			if rooms.size() >= max_rooms:
				break
			var w := rng.randi_range(3, 6)
			var h := rng.randi_range(3, 6)
			w = mini(w, grid_w - 4)
			h = mini(h, grid_h - 4)
			var x := rng.randi_range(1, grid_w - w - 2)
			var y := rng.randi_range(1, grid_h - h - 2)
			var r := Rect2i(x, y, w, h)
			var ok := true
			for o in rooms:
				if r.grow(1).intersects(o):
					ok = false
					break
			if not ok:
				continue
			rooms.append(r)
			_fill(r)
		if rooms.size() >= min_rooms:
			break

	for i in range(1, rooms.size()):
		_corridor(_center(rooms[i - 1]), _center(rooms[i]), rng)
	for i in rooms.size():
		if rng.randf() < 0.5:
			_corridor(_center(rooms[i]), _center(rooms[rng.randi_range(0, rooms.size() - 1)]), rng)

	for r in rooms:
		if r.size.x >= 8 and r.size.y >= 8:
			# salão de pilares
			for x in range(r.position.x + 2, r.end.x - 1, 3):
				for y in range(r.position.y + 2, r.end.y - 1, 3):
					grid[y * grid_w + x] = 0
		elif r.size.x >= 5 and r.size.y >= 5:
			for x in range(r.position.x + 1, r.end.x - 1):
				for y in range(r.position.y + 1, r.end.y - 1):
					if rng.randf() < 0.1:
						grid[y * grid_w + x] = 0

	for r in rooms:
		var c := _center(r)
		if is_open(c.x, c.y):
			spawn_points.append(Vector3((c.x + 0.5) * cell, 1.0, (c.y + 0.5) * cell))
	if spawn_points.is_empty() and not rooms.is_empty():
		var c0 := _center(rooms[0])
		grid[c0.y * grid_w + c0.x] = 1
		spawn_points.append(Vector3((c0.x + 0.5) * cell, 1.0, (c0.y + 0.5) * cell))

	# espalha os spawns: mapa pequeno tem poucas salas, então usa células abertas
	# escolhendo sempre a mais longe das já escolhidas
	var open_cells: Array[Vector3] = []
	for y in grid_h:
		for x in grid_w:
			if grid[y * grid_w + x] == 1:
				open_cells.append(Vector3((x + 0.5) * cell, 1.0, (y + 0.5) * cell))
	var spread: Array[Vector3] = []
	if not spawn_points.is_empty():
		spread.append(spawn_points[0])
	elif not open_cells.is_empty():
		spread.append(open_cells[0])
	while spread.size() < mini(open_cells.size(), 16):
		var best: Vector3 = open_cells[0]
		var best_d := -1.0
		for c in open_cells:
			var d := 1e9
			for p in spread:
				d = minf(d, c.distance_to(p))
			if d > best_d:
				best_d = d
				best = c
		spread.append(best)
	if not spread.is_empty():
		spawn_points = spread


func _center(r: Rect2i) -> Vector2i:
	return r.position + r.size / 2


func _fill(r: Rect2i) -> void:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			grid[y * grid_w + x] = 1


func _corridor(a: Vector2i, b: Vector2i, rng: RandomNumberGenerator) -> void:
	var p := a
	var horizontal_first := rng.randf() < 0.5
	for step in 2:
		var do_x := (step == 0) == horizontal_first
		if do_x:
			while p.x != b.x:
				p.x += signi(b.x - p.x)
				grid[p.y * grid_w + p.x] = 1
		else:
			while p.y != b.y:
				p.y += signi(b.y - p.y)
				grid[p.y * grid_w + p.x] = 1


# ---------- Malha, colisão e materiais ----------

func _build_meshes(rng: RandomNumberGenerator) -> void:
	_wall_mat = _wall_material()
	_wall_mat2 = _wall_dots_material()
	_floor_mat = _floor_material()
	var walls := Surf.new(_wall_mat)
	var walls_x := Surf.new(_wall_mat2)
	var floor_s := Surf.new(_floor_mat)
	var ceil_s := Surf.new(_ceiling_material())
	var lights := Surf.new(_light_material())
	_flicker_mat = _light_material()
	var flick := Surf.new(_flicker_mat)
	var H := wall_h

	for y in grid_h:
		for x in grid_w:
			var x0 := x * cell
			var x1 := x0 + cell
			var z0 := y * cell
			var z1 := z0 + cell
			if is_open(x, y):
				floor_s.quad(Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1), Vector3.UP)
				ceil_s.quad(Vector3(x0, H, z0), Vector3(x1, H, z0), Vector3(x1, H, z1), Vector3(x0, H, z1), Vector3.DOWN)
				if x % 2 == 0 and y % 2 == 0:
					var cx := x0 + cell * 0.5
					var cz := z0 + cell * 0.5
					var s := 0.6
					var target: Surf = flick if rng.randf() < 0.1 else lights
					target.quad(Vector3(cx - s, H - 0.02, cz - s), Vector3(cx + s, H - 0.02, cz - s), Vector3(cx + s, H - 0.02, cz + s), Vector3(cx - s, H - 0.02, cz + s), Vector3.DOWN)
			else:
				if is_open(x + 1, y):
					walls_x.quad(Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x1, H, z1), Vector3(x1, H, z0), Vector3.RIGHT, 0.6)
				if is_open(x - 1, y):
					walls_x.quad(Vector3(x0, 0, z0), Vector3(x0, 0, z1), Vector3(x0, H, z1), Vector3(x0, H, z0), Vector3.LEFT, 0.6)
				if is_open(x, y + 1):
					walls.quad(Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(x1, H, z1), Vector3(x0, H, z1), Vector3.BACK, 0.6)
				if is_open(x, y - 1):
					walls.quad(Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, H, z0), Vector3(x0, H, z0), Vector3.FORWARD, 0.6)

	var mesh := ArrayMesh.new()
	for s in [walls, walls_x, floor_s, ceil_s, lights, flick]:
		if s.count > 0:
			s.st.commit(mesh)

	var mi := MeshInstance3D.new()
	mi.name = "LevelMesh"
	mi.mesh = mesh
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "LevelBody"
	body.add_to_group("level")
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	add_child(body)


func _noise_tex(freq: float) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	var t := NoiseTexture2D.new()
	t.noise = n
	t.width = 256
	t.height = 256
	t.seamless = true
	return t


func _normal_tex(freq: float) -> NoiseTexture2D:
	var t := _noise_tex(freq)
	t.as_normal_map = true
	return t


# 0 baixo · 1 médio · 2 alto · 3 extremo
func apply_realism(r: int) -> void:
	realism = clampi(r, 0, 3)
	if environment == null:
		return
	environment.glow_enabled = realism >= 1
	environment.adjustment_enabled = realism >= 1
	environment.ambient_light_energy = [0.95, 0.9, 0.6, 0.3][realism]
	environment.fog_density = [0.035, 0.04, 0.05, 0.07][realism]
	environment.adjustment_saturation = [1.1, 1.1, 1.0, 0.9][realism]
	for m in [_wall_mat, _wall_mat2, _floor_mat]:
		m.normal_enabled = realism >= 2
		m.roughness = 0.85 if realism >= 2 else 1.0
	_flicker_mat.albedo_color = LIGHT_COLOR


func _tile_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.84, 0.72))
	for i in 64:
		for k in 2:
			img.set_pixel(i, k, Color(0.5, 0.48, 0.38))
			img.set_pixel(k, i, Color(0.5, 0.48, 0.38))
	return ImageTexture.create_from_image(img)


func _finish_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# papel de parede amarelo com listras e setinhas (parede de frente)
func _wallpaper_tex() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var u := x % 32
			var t := fposmod(float(y) + absf(float(u) - 15.5) * 0.9, 16.0)
			var c := Color(0.94, 0.93, 0.45)
			if t < 3.2:
				c = Color(0.82, 0.8, 0.33)
			if u == 0 or u == 31:
				c = Color(0.86, 0.84, 0.38)
			var n := rng.randf_range(-0.015, 0.015)
			img.set_pixel(x, y, Color(c.r + n, c.g + n, c.b + n))
	return _finish_tex(img)


# papel de parede de bolinhas (parede do lado)
func _dots_tex() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var row := y / 16
			var cx := 8.0 + (8.0 if row % 2 == 1 else 0.0)
			var lx := fposmod(float(x) - cx + 8.0, 16.0) - 8.0
			var ly := float(y % 16) - 8.0
			var c := Color(0.97, 0.96, 0.62)
			if lx * lx + ly * ly < 3.2:
				c = Color(0.84, 0.82, 0.42)
			var n := rng.randf_range(-0.012, 0.012)
			img.set_pixel(x, y, Color(c.r + n, c.g + n, c.b + n))
	return _finish_tex(img)


# carpete verde-oliva
func _carpet_tex() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var n := rng.randf_range(-0.05, 0.05)
			img.set_pixel(x, y, Color(0.45 + n, 0.41 + n, 0.07 + n * 0.4))
	return _finish_tex(img)


func _wall_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _wallpaper_tex()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.5
	m.normal_texture = _normal_tex(0.08)
	m.normal_scale = 0.3
	m.roughness = 1.0
	return m


func _wall_dots_material() -> StandardMaterial3D:
	var m := _wall_material()
	m.albedo_texture = _dots_tex()
	return m


func _floor_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.albedo_texture = _carpet_tex()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 1.0
	m.normal_texture = _normal_tex(0.3)
	m.normal_scale = 0.5
	m.roughness = 1.0
	return m


func _ceiling_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tile_texture()
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 1.67
	m.roughness = 1.0
	return m


func _light_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = LIGHT_COLOR
	return m


func _add_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.07, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.9, 0.55)
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.3, 0.26, 0.1)
	env.fog_density = 0.04
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# brilho nas luzes
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.2
	env.glow_intensity = 1.0
	env.glow_strength = 1.1
	env.glow_bloom = 0.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for lvl in [2, 3, 4, 5]:
		env.set_glow_level(lvl, 1.0)
	# cor mais viva
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.1
	environment = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _process(delta: float) -> void:
	if _flicker_mat == null or realism == 0:
		return
	_flicker_timer -= delta
	if _flicker_timer <= 0.0:
		_flicker_timer = randf_range(0.03, 0.25)
		var k := 1.0 if randf() > 0.35 else randf_range(0.0, 0.5)
		_flicker_mat.albedo_color = LIGHT_COLOR * k
