extends Node3D
# SANDBOX: arena grande para testar agarrar, jogar e parkour.
# Tudo aqui é sólido: as mãos empurram / se agarram em qualquer caixa, quina ou parede.

const HALF := 40.0       # a arena tem 80 x 80 metros
const WALL_H := 16.0

var environment: Environment

var _mats := {}
var _grid: ImageTexture
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 2024
	_make_environment()
	_build_arena()
	_build_corners()
	_build_pillars()
	_build_ramps()
	_build_climb_wall()
	_build_pyramids()
	_build_crates()


# onde você nasce (de frente para os macacos); origin = posição do sandbox no mundo
static func spawn_at(origin: Vector3, i: int = 0, total: int = 1) -> Vector3:
	return origin + Vector3((float(i) - float(total - 1) / 2.0) * 1.6, 0.0, HALF - 6.0)


# grade 3x3 de macacos parados na frente de você
static func monkey_at(origin: Vector3, i: int) -> Vector3:
	var gx := float(i % 3 - 1) * 3.5
	var gz := float(i / 3 - 1) * 3.5
	return origin + Vector3(gx, 0.0, 18.0 + gz)


func player_spawn() -> Vector3:
	return spawn_at(position)


func monkey_spot(i: int) -> Vector3:
	return monkey_at(position, i)


# ---------- Visual ----------

func _make_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.58, 0.78)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.9, 1.0)
	env.ambient_light_energy = 0.75
	env.fog_enabled = true
	env.fog_light_color = Color(0.42, 0.58, 0.78)
	env.fog_density = 0.006
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	sun.light_energy = 1.1
	add_child(sun)


func _grid_tex() -> ImageTexture:
	if _grid == null:
		var img := Image.create(64, 64, true, Image.FORMAT_RGB8)
		img.fill(Color(1, 1, 1))
		for i in 64:
			for k in 2:
				img.set_pixel(i, k, Color(0.62, 0.62, 0.62))
				img.set_pixel(k, i, Color(0.62, 0.62, 0.62))
		img.generate_mipmaps()
		_grid = ImageTexture.create_from_image(img)
	return _grid


func _mat(color: Color) -> StandardMaterial3D:
	var key := str(color)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = _grid_tex()
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.5   # um quadradinho = 2 metros
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.9
	_mats[key] = m
	return m


# caixa sólida (malha + colisão); center é o meio da caixa
func _box(center: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color)
	mi.mesh = bm
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	return body


# caixa apoiada no chão
func _block(x: float, z: float, w: float, h: float, d: float, color: Color) -> StaticBody3D:
	return _box(Vector3(x, h * 0.5, z), Vector3(w, h, d), color)


# ---------- Arena ----------

func _build_arena() -> void:
	var span := HALF * 2.0 + 4.0
	_box(Vector3(0.0, -0.5, 0.0), Vector3(span, 1.0, span), Color(0.55, 0.6, 0.55))   # chão
	var wall := Color(0.38, 0.42, 0.5)
	_box(Vector3(0.0, WALL_H * 0.5, -HALF - 1.0), Vector3(span, WALL_H, 2.0), wall)
	_box(Vector3(0.0, WALL_H * 0.5, HALF + 1.0), Vector3(span, WALL_H, 2.0), wall)
	_box(Vector3(-HALF - 1.0, WALL_H * 0.5, 0.0), Vector3(2.0, WALL_H, span), wall)
	_box(Vector3(HALF + 1.0, WALL_H * 0.5, 0.0), Vector3(2.0, WALL_H, span), wall)


# bloco medido a partir do canto: u = distância da parede lateral, v = da parede do fundo
func _cblock(sx: float, sz: float, u0: float, u1: float, v0: float, v1: float, h: float, color: Color) -> void:
	var x := sx * (HALF - (u0 + u1) * 0.5)
	var z := sz * (HALF - (v0 + v1) * 0.5)
	_block(x, z, u1 - u0, h, v1 - v0, color)


# 4 cantos de parkour: plataforma alta + escadas dos dois lados + pilares para pular
func _build_corners() -> void:
	var colors: Array[Color] = [Color(0.9, 0.45, 0.35), Color(0.35, 0.7, 0.9), Color(0.55, 0.85, 0.45), Color(0.92, 0.78, 0.3)]
	var i := 0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var c: Color = colors[i]
			i += 1
			_cblock(sx, sz, 0.0, 8.0, 0.0, 8.0, 8.0, c)               # plataforma do canto
			for k in range(1, 4):                                      # degraus de 2 m
				var a := 8.0 + 4.0 * float(k - 1)
				var h := 8.0 - 2.0 * float(k)
				_cblock(sx, sz, a, a + 4.0, 0.0, 8.0, h, c.darkened(0.12 * float(k)))
				_cblock(sx, sz, 0.0, 8.0, a, a + 4.0, h, c.darkened(0.12 * float(k)))
			_cblock(sx, sz, 16.5, 19.5, 16.5, 19.5, 5.0, c.lightened(0.15))   # pilares soltos
			_cblock(sx, sz, 22.5, 25.5, 22.5, 25.5, 3.0, c.lightened(0.15))
			_cblock(sx, sz, 13.0, 14.0, 26.0, 36.0, 4.0, c.darkened(0.2))     # parede fina para escalar


# duas fileiras de pilares de alturas diferentes
func _build_pillars() -> void:
	var tall: Array[float] = [3.0, 5.0, 7.0, 4.0, 6.0, 8.0, 5.0]
	for i in 7:
		_block(-24.0 + 8.0 * float(i), -28.0, 2.5, tall[i], 2.5, Color(0.62, 0.45, 0.85))
		_block(-20.0 + 8.0 * float((i + 3) % 6), -18.0, 2.0, 1.5 + float(i % 3) * 1.5, 2.0, Color(0.8, 0.5, 0.75))


# rampas para pegar velocidade
func _build_ramps() -> void:
	var r := _box(Vector3(28.0, 2.4, 0.0), Vector3(16.0, 1.0, 10.0), Color(0.95, 0.6, 0.3))
	r.rotation.z = 0.32
	var r2 := _box(Vector3(-28.0, 2.4, -6.0), Vector3(16.0, 1.0, 10.0), Color(0.3, 0.75, 0.7))
	r2.rotation.z = -0.32
	_block(-35.0, -6.0, 6.0, 5.0, 10.0, Color(0.3, 0.75, 0.7).darkened(0.2))


# parede de escalada: caixinhas em zigue-zague para se agarrar e subir
func _build_climb_wall() -> void:
	for j in 9:
		for c in 3:
			var z := -4.0 + 4.0 * float(c) + (-1.0 if j % 2 == 0 else 1.0) + 14.0
			_box(Vector3(-HALF + 0.5, 1.2 + float(j) * 1.3, z), Vector3(1.0, 0.5, 1.0), Color(0.95, 0.85, 0.3))


# pirâmides de caixotes: dá para escalar e pular de cima
func _build_pyramids() -> void:
	for p: Vector3 in [Vector3(-20.0, 0.0, 8.0), Vector3(20.0, 0.0, 12.0), Vector3(0.0, 0.0, -8.0)]:
		var s := 1.6
		var wood := Color(0.72, 0.5, 0.25)
		for i in 3:
			_block(p.x + (float(i) - 1.0) * s, p.z, s, s, s, wood)
		for i in 2:
			_block(p.x + (float(i) - 0.5) * s, p.z, s, s, s, wood.lightened(0.08)).position.y = s * 1.5
		_block(p.x, p.z, s, s, s, wood.lightened(0.16)).position.y = s * 2.5


# caixas espalhadas pela arena (tamanhos e giros diferentes)
func _build_crates() -> void:
	var sizes: Array[float] = [1.0, 1.4, 2.0, 2.5]
	var placed := 0
	var tries := 0
	while placed < 30 and tries < 400:
		tries += 1
		var x := _rng.randf_range(-36.0, 36.0)
		var z := _rng.randf_range(-36.0, 36.0)
		if absf(x) < 11.0 and z > 7.0 and z < 29.0:    # onde ficam os macacos
			continue
		if absf(x) < 7.0 and z > 27.0:                  # onde você nasce
			continue
		if absf(x) > 15.0 and absf(z) > 15.0:           # cantos de parkour
			continue
		if z < -14.0 and z > -32.0:                     # fileiras de pilares
			continue
		if x < -24.0 or (x > 18.0 and absf(z) < 8.0):  # parede de escalada / rampas
			continue
		var s: float = sizes[_rng.randi() % sizes.size()]
		var b := _block(x, z, s, s, s, Color(0.72, 0.5, 0.25).lightened(_rng.randf_range(-0.08, 0.1)))
		b.rotation.y = _rng.randf() * PI
		placed += 1
