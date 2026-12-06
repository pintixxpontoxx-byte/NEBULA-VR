extends Node3D
# REI DA COLINA: montanha de verdade no meio da arena (relevo, neve, rochas, árvores e mato).
# Quem ficar 10 s na zona dourada do topo, sem ser agarrado, ganha.

const Cfg = preload("res://settings.gd")

const WORLD_POS := Vector3(-400.0, 0.0, 400.0)   # longe do mapa, do lobby e do sandbox
const HALF := 60.0       # arena de 120 x 120 m
const WALL_H := 36.0
const TOP_Y := 16.0      # altura do topo
const ZONE_R := 5.0      # raio da zona dourada
const SPAWN_R := 46.0    # os jogadores nascem num círculo em volta da montanha
const GRID := 124        # terreno de 124 x 124 m, 1 m por quadradinho
const PLATEAU_R := 7.0   # topo plano
const FOOT_R := 34.0     # onde a montanha encontra o chão
const TREE_LINE := 9.5   # acima disso não nasce árvore

var environment: Environment
var spawn_points: Array[Vector3] = []   # posições no mundo
var _top := Vector3(0.0, TOP_Y, 0.0)    # centro do topo (local)
var _rng := RandomNumberGenerator.new()
var _q := 1                              # qualidade (realismo 0..3)
var _hs := PackedFloat32Array()

var _n_warp: FastNoiseLite
var _n_rock: FastNoiseLite
var _n_ground: FastNoiseLite
var _n_color: FastNoiseLite
var _n_fine: FastNoiseLite

var _mat_terrain: StandardMaterial3D
var _mat_rock: StandardMaterial3D
var _mat_bark: StandardMaterial3D
var _mat_conifer: StandardMaterial3D
var _mat_leaf: StandardMaterial3D
var _mat_grass: StandardMaterial3D


# ponto de nascimento i de n (estático: o dono da sala sorteia antes de a montanha existir)
static func ring_point(i: int, n: int) -> Vector3:
	var a := TAU * float(i) / float(maxi(n, 1))
	return WORLD_POS + Vector3(cos(a) * SPAWN_R, 0.0, sin(a) * SPAWN_R)


func _ready() -> void:
	_rng.seed = 77
	_q = clampi(int(Cfg.data.realism), 0, 3)
	for i in 8:
		spawn_points.append(ring_point(i, 8))
	_make_noises()
	_make_materials()
	_make_environment()
	_build_terrain()
	_build_cliffs()
	_build_boulders()
	_build_trees()
	if _q >= 1:
		_build_grass()
	_build_zone()


# está em cima da montanha, dentro da zona dourada? (p = pés, em coordenadas do mundo)
func in_zone(p: Vector3) -> bool:
	var c := position + _top
	return Vector2(p.x - c.x, p.z - c.z).length() < ZONE_R and p.y > TOP_Y - 1.0


# ---------- Relevo ----------

func _noise(seed_v: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	return n


func _make_noises() -> void:
	_n_warp = _noise(11, 0.03, 2)
	_n_rock = _noise(23, 0.09, 4)
	_n_ground = _noise(37, 0.05, 3)
	_n_color = _noise(41, 0.045, 3)
	_n_fine = _noise(53, 0.4, 2)


# altura do chão em (x, z), local: topo plano, encostas com saliências de rocha, chão liso em volta
func ground_h(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var warp := _n_warp.get_noise_2d(x, z) * 6.0 * smoothstep(6.0, 16.0, r)
	var t := clampf((r + warp - PLATEAU_R) / (FOOT_R - PLATEAU_R), 0.0, 1.0)
	var h := TOP_Y * (1.0 - smoothstep(0.0, 1.0, t))
	var mask := sin(PI * t)   # zero no topo e no pé da montanha
	h += _n_rock.get_noise_2d(x, z) * 3.2 * mask
	var step := h / 2.6
	var fl := floorf(step)
	var snapped := (fl + smoothstep(0.55, 1.0, step - fl)) * 2.6   # degraus suaves de rocha
	h = lerpf(h, snapped, 0.45 * mask)
	var amp := 0.25 * clampf(absf(r - SPAWN_R) / 6.0, 0.0, 1.0) * smoothstep(FOOT_R - 2.0, FOOT_R + 6.0, r)
	h += _n_ground.get_noise_2d(x, z) * amp
	return h


func _normal_at(x: float, z: float) -> Vector3:
	var e := 0.6
	var dx := ground_h(x + e, z) - ground_h(x - e, z)
	var dz := ground_h(x, z + e) - ground_h(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


func _terrain_color(x: float, z: float, h: float, nv: Vector3) -> Color:
	var nz := _n_color.get_noise_2d(x, z) * 0.5 + 0.5
	var nf := _n_fine.get_noise_2d(x, z) * 0.5 + 0.5
	var grass := Color(0.15, 0.27, 0.07).lerp(Color(0.30, 0.39, 0.12), nz)
	grass = grass.lerp(Color(0.38, 0.35, 0.16), smoothstep(0.55, 0.9, nf) * 0.5)
	var dirt := Color(0.30, 0.23, 0.14).lerp(Color(0.42, 0.33, 0.21), nf)
	var rock := Color(0.33, 0.31, 0.28).lerp(Color(0.46, 0.43, 0.39), nf)
	var slope := 1.0 - nv.y
	var alt := smoothstep(5.0, 11.0, h + (nz - 0.5) * 3.0)
	var c := grass.lerp(dirt, alt * 0.7)
	c = c.lerp(dirt, smoothstep(0.12, 0.22, slope) * 0.8)
	c = c.lerp(rock, smoothstep(0.2, 0.38, slope + (nf - 0.5) * 0.12))
	var snow := smoothstep(13.2, 14.6, h + (nz - 0.5) * 2.0) * (1.0 - smoothstep(0.38, 0.6, slope))
	return c.lerp(Color(0.78, 0.81, 0.87), snow)


func _build_terrain() -> void:
	var n := GRID + 1
	var half := GRID / 2
	_hs.resize(n * n)
	for j in n:
		for i in n:
			_hs[j * n + i] = ground_h(float(i - half), float(j - half))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in n:
		for i in n:
			var x := float(i - half)
			var z := float(j - half)
			var hc := _hs[j * n + i]
			var hl := _hs[j * n + maxi(i - 1, 0)]
			var hr := _hs[j * n + mini(i + 1, n - 1)]
			var hd := _hs[maxi(j - 1, 0) * n + i]
			var hu := _hs[mini(j + 1, n - 1) * n + i]
			var nv := Vector3(hl - hr, 2.0, hd - hu).normalized()
			st.set_normal(nv)
			st.set_color(_terrain_color(x, z, hc, nv))
			st.set_uv(Vector2(x, z) * 0.1)
			st.add_vertex(Vector3(x, hc, z))
	for j in GRID:
		for i in GRID:
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(d)
			st.add_index(c)
	var mesh := st.commit()
	mesh.surface_set_material(0, _mat_terrain)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var hm := HeightMapShape3D.new()
	hm.map_width = n
	hm.map_depth = n
	hm.map_data = _hs
	cs.shape = hm
	body.add_child(cs)
	add_child(body)


# paredões de pedra em volta da arena (a colisão é uma caixa invisível, a pedra é só visual)
func _build_cliffs() -> void:
	var nx := 90
	var ny := 22
	var span := HALF * 2.0 + 4.0
	var hh := WALL_H + 6.0
	var rn := _noise(91, 0.05, 4)
	var n2 := _noise(93, 0.02, 2)
	var n3 := _noise(95, 0.12, 2)
	var span_edge := span * 0.5
	for side in 4:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var off := float(side) * 500.0
		for j in ny + 1:
			for i in nx + 1:
				var u := -span_edge + span * float(i) / float(nx)
				var v := hh * float(j) / float(ny)
				var nr := rn.get_noise_2d(u + off, v * 1.6)
				var d := (nr * 0.5 + 0.5) * 7.0 + n2.get_noise_2d(u + off, v) * 3.0 + absf(n3.get_noise_2d(u + off, v * 0.35)) * 3.0 + 0.2
				d = maxf(d, 0.05)
				var strata := n3.get_noise_2d(u * 0.3 + off, v * 1.8) * 0.5 + 0.5
				var g := 0.25 + 0.16 * (nr * 0.5 + 0.5) + 0.1 * strata
				var col := Color(g * 1.05, g, g * 0.92).lerp(Color(0.75, 0.78, 0.84), smoothstep(0.8, 0.97, v / hh) * 0.5)
				st.set_color(col)
				st.add_vertex(Vector3(u, v, HALF + d))
		for j in ny:
			for i in nx:
				var a := j * (nx + 1) + i
				var b := a + 1
				var c := a + nx + 1
				var d2 := c + 1
				st.add_index(a)
				st.add_index(b)
				st.add_index(c)
				st.add_index(b)
				st.add_index(d2)
				st.add_index(c)
		st.generate_normals()
		var mesh := st.commit()
		mesh.surface_set_material(0, _mat_rock)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.rotation.y = float(side) * PI * 0.5
		add_child(mi)
	# colisão invisível
	var wall_body := StaticBody3D.new()
	var sizes: Array[Vector3] = [Vector3(span, WALL_H, 2.0), Vector3(span, WALL_H, 2.0), Vector3(2.0, WALL_H, span), Vector3(2.0, WALL_H, span)]
	var poss: Array[Vector3] = [Vector3(0.0, WALL_H * 0.5, -HALF - 1.0), Vector3(0.0, WALL_H * 0.5, HALF + 1.0),
		Vector3(-HALF - 1.0, WALL_H * 0.5, 0.0), Vector3(HALF + 1.0, WALL_H * 0.5, 0.0)]
	for k in 4:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sizes[k]
		cs.shape = bs
		cs.position = poss[k]
		wall_body.add_child(cs)
	add_child(wall_body)


# ---------- Texturas feitas por código ----------

# ruído que repete sem emenda (mistura as bordas)
func _sn(n: FastNoiseLite, x: float, y: float, w: float, h: float, sx: float, sy: float) -> float:
	var a := n.get_noise_2d(x * sx, y * sy)
	var b := n.get_noise_2d((x - w) * sx, y * sy)
	var c := n.get_noise_2d(x * sx, (y - h) * sy)
	var d := n.get_noise_2d((x - w) * sx, (y - h) * sy)
	return (a * (w - x) * (h - y) + b * x * (h - y) + c * (w - x) * y + d * x * y) / (w * h)


func _height_field(n: FastNoiseLite, w: int, h: int, sx: float, sy: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(w * h)
	for y in h:
		for x in w:
			out[y * w + x] = _sn(n, float(x), float(y), float(w), float(h), sx, sy)
	return out


func _normal_tex(hf: PackedFloat32Array, w: int, h: int, strength: float) -> ImageTexture:
	var img := Image.create(w, h, true, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var l := hf[y * w + (x - 1 + w) % w]
			var r := hf[y * w + (x + 1) % w]
			var u := hf[((y - 1 + h) % h) * w + x]
			var d := hf[((y + 1) % h) * w + x]
			var nv := Vector3((l - r) * strength, (u - d) * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _tri_mat(albedo: Texture2D, normal: Texture2D, scale: float, nscale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = albedo
	m.normal_enabled = true
	m.normal_texture = normal
	m.normal_scale = nscale
	m.vertex_color_use_as_albedo = true
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.95
	return m


func _line(img: Image, x0: float, y0: float, x1: float, y1: float, c: Color, w: int) -> void:
	var steps := int(maxf(absf(x1 - x0), absf(y1 - y0))) + 1
	for s in steps + 1:
		var t := float(s) / float(steps)
		var x := int(lerpf(x0, x1, t))
		var y := int(lerpf(y0, y1, t))
		for ox in w:
			for oy in w:
				var px := x + ox
				var py := y + oy
				if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
					img.set_pixel(px, py, c)


func _ellipse(img: Image, cx: float, cy: float, a: float, b: float, rot: float, c: Color) -> void:
	var cr := cos(rot)
	var sr := sin(rot)
	var ext := int(maxf(a, b)) + 2
	for py in range(int(cy) - ext, int(cy) + ext + 1):
		for px in range(int(cx) - ext, int(cx) + ext + 1):
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
				continue
			var dx := float(px) - cx
			var dy := float(py) - cy
			var u := dx * cr + dy * sr
			var v := -dx * sr + dy * cr
			var q := (u / a) * (u / a) + (v / b) * (v / b)
			if q <= 1.0:
				var shade := 1.0 - 0.35 * q
				img.set_pixel(px, py, Color(c.r * shade, c.g * shade, c.b * shade, 1.0))


func _make_materials() -> void:
	# chão: detalhe de grama/terra
	var w := 256
	var tn := _noise(61, 0.03, 4)
	var hf := _height_field(tn, w, w, 1.0, 1.0)
	var img := Image.create(w, w, true, Image.FORMAT_RGB8)
	var grain := RandomNumberGenerator.new()
	grain.seed = 3
	for y in w:
		for x in w:
			var v := clampf(0.82 + hf[y * w + x] * 0.3 + grain.randf_range(-0.03, 0.03), 0.4, 1.0)
			img.set_pixel(x, y, Color(v, v, v * 0.97))
	img.generate_mipmaps()
	_mat_terrain = _tri_mat(ImageTexture.create_from_image(img), _normal_tex(hf, w, w, 1.6), 0.18, 0.9)

	# rocha: manchas e rachaduras
	var nr := _noise(71, 0.02, 4)
	var nc := _noise(73, 0.012, 2)
	var hr := _height_field(nr, w, w, 1.0, 1.0)
	var hc := _height_field(nc, w, w, 1.0, 1.0)
	var rimg := Image.create(w, w, true, Image.FORMAT_RGB8)
	var rh := PackedFloat32Array()
	rh.resize(w * w)
	for y in w:
		for x in w:
			var crack := smoothstep(0.0, 0.06, absf(hc[y * w + x]))
			var g := (0.5 + 0.25 * hr[y * w + x]) * (0.8 + 0.2 * crack)
			rimg.set_pixel(x, y, Color(g * 1.04, g * 0.98, g * 0.9))
			rh[y * w + x] = hr[y * w + x] * 0.6 + crack * 0.4
	rimg.generate_mipmaps()
	_mat_rock = _tri_mat(ImageTexture.create_from_image(rimg), _normal_tex(rh, w, w, 2.2), 0.3, 1.0)

	# casca de árvore: listras verticais
	var bw := 128
	var bh := 256
	var nb := _noise(81, 0.05, 3)
	var hb := _height_field(nb, bw, bh, 2.5, 0.3)
	var bimg := Image.create(bw, bh, true, Image.FORMAT_RGB8)
	for y in bh:
		for x in bw:
			var k := clampf(0.5 + hb[y * bw + x] * 0.7, 0.0, 1.0)
			var g := 0.35 + 0.75 * pow(k, 1.4)
			bimg.set_pixel(x, y, Color(0.36 * g, 0.26 * g, 0.17 * g))
	bimg.generate_mipmaps()
	_mat_bark = StandardMaterial3D.new()
	_mat_bark.albedo_texture = ImageTexture.create_from_image(bimg)
	_mat_bark.normal_enabled = true
	_mat_bark.normal_texture = _normal_tex(hb, bw, bh, 2.5)
	_mat_bark.vertex_color_use_as_albedo = true
	_mat_bark.roughness = 0.95
	_mat_bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	_mat_conifer = _card_mat(_conifer_card())
	_mat_leaf = _card_mat(_leaf_card())
	_mat_grass = _card_mat(_grass_card())


func _card_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.roughness = 0.85
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


# galho de pinheiro: caule no meio e agulhas dos dois lados
func _conifer_card() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.10, 0.22, 0.06, 0.0))
	_line(img, 0.0, 64.0, 122.0, 64.0, Color(0.25, 0.17, 0.1, 1.0), 2)
	for k in 78:
		var x := 8.0 + float(k) * 1.45
		var prog := (x - 8.0) / 114.0
		var ln := 8.0 + 30.0 * pow(1.0 - prog, 0.6) * rng.randf_range(0.75, 1.25)
		for side in 2:
			var sg := -1.0 if side == 0 else 1.0
			var ang := deg_to_rad(rng.randf_range(36.0, 62.0))
			var x1 := x + cos(ang) * ln
			var y1 := 64.0 + sg * sin(ang) * ln
			var shade := rng.randf_range(0.8, 1.25)
			var c := Color(0.09 * shade, 0.26 * shade, 0.08 * shade, 1.0).lerp(Color(0.2, 0.42, 0.14, 1.0), prog * 0.5)
			_line(img, x, 64.0, x1, y1, c, 2)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# punhado de folhas de árvore frondosa
func _leaf_card() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.14, 0.34, 0.08, 0.0))
	var placed := 0
	var tries := 0
	while placed < 46 and tries < 400:
		tries += 1
		var cx := 64.0 + rng.randf_range(-46.0, 46.0)
		var cy := 64.0 + rng.randf_range(-46.0, 46.0)
		if Vector2(cx - 64.0, cy - 64.0).length() > 46.0:
			continue
		var a := rng.randf_range(7.0, 12.0)
		var b := a * rng.randf_range(0.5, 0.72)
		var s := rng.randf_range(0.8, 1.25)
		var c := Color(0.17 * s, 0.4 * s, 0.09 * s, 1.0).lerp(Color(0.32, 0.5, 0.14, 1.0), clampf((64.0 - cy) / 90.0 + 0.3, 0.0, 0.7))
		_ellipse(img, cx, cy, a, b, rng.randf() * PI, c)
		placed += 1
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# tufo de capim
func _grass_card() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var img := Image.create(64, 64, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.35, 0.1, 0.0))
	for k in 22:
		var x0 := rng.randf_range(8.0, 56.0)
		var x1 := x0 + rng.randf_range(-14.0, 14.0)
		var y1 := rng.randf_range(4.0, 34.0)
		var steps := 28
		var shade := rng.randf_range(0.8, 1.2)
		for s in steps + 1:
			var t := float(s) / float(steps)
			var bend := t * t
			var x := lerpf(x0, x1, bend)
			var y := lerpf(63.0, y1, t)
			var c := Color(0.12 * shade, 0.28 * shade, 0.06 * shade, 1.0).lerp(Color(0.38, 0.55, 0.16, 1.0), t * 0.9)
			var wd := 2 if t < 0.7 else 1
			for ox in wd:
				var px := int(x) + ox
				var py := int(y)
				if px >= 0 and px < 64 and py >= 0 and py < 64:
					img.set_pixel(px, py, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------- Céu, luz e névoa ----------

func _make_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.78)
	sky_mat.sky_horizon_color = Color(0.68, 0.79, 0.9)
	sky_mat.ground_horizon_color = Color(0.68, 0.79, 0.9)
	sky_mat.ground_bottom_color = Color(0.35, 0.42, 0.35)
	sky_mat.sky_curve = 0.18
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.77, 0.78)
	env.ambient_light_energy = 0.85
	env.tonemap_exposure = 0.95
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.79, 0.9)
	env.fog_density = 0.0016
	env.fog_sun_scatter = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.light_energy = 1.05
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = _q >= 1
	sun.directional_shadow_max_distance = 110.0
	add_child(sun)


# ---------- Pedras ----------

func _rock_mesh(rng: RandomNumberGenerator, size: float) -> ArrayMesh:
	var rings := 10
	var segs := 14
	var nz := _noise(rng.randi() % 10000, 0.7, 3)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings + 1:
		var th := PI * float(i) / float(rings)
		for j in segs:
			var ph := TAU * float(j) / float(segs)
			var dir := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			var disp := 1.0 + nz.get_noise_3d(dir.x * 1.5, dir.y * 1.5, dir.z * 1.5) * 0.38
			var p := dir * disp * size
			p.y = maxf(p.y, -size * 0.4)   # fundo achatado para assentar no chão
			var g := 0.85 + nz.get_noise_3d(dir.x * 4.0, dir.y * 4.0, dir.z * 4.0) * 0.2
			st.set_color(Color(g, g, g))
			st.add_vertex(p)
	for i in rings:
		for j in segs:
			var a := i * segs + j
			var b := i * segs + (j + 1) % segs
			var c := (i + 1) * segs + j
			var d := (i + 1) * segs + (j + 1) % segs
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)
			st.add_index(b)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, _mat_rock)
	return mesh


func _near_spawn(x: float, z: float, dist: float) -> bool:
	for p in spawn_points:
		var sp := p - WORLD_POS
		if Vector2(sp.x - x, sp.z - z).length() < dist:
			return true
	return false


# pedras grandes: nas encostas (para apoiar as mãos) e espalhadas pelo chão
func _build_boulders() -> void:
	var count := 16 + _q * 6
	var tries := 0
	var n := 0
	while n < count and tries < 500:
		tries += 1
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(12.0, 56.0)
		var x := cos(a) * r
		var z := sin(a) * r
		if absf(x) > HALF - 4.0 or absf(z) > HALF - 4.0 or _near_spawn(x, z, 7.0):
			continue
		var s := _rng.randf_range(1.0, 3.0) * (1.5 if r > FOOT_R else 1.0)
		var mesh := _rock_mesh(_rng, s)
		var body := StaticBody3D.new()
		body.position = Vector3(x, ground_h(x, z) + s * 0.05, z)
		body.rotation.y = _rng.randf() * TAU
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
		var cs := CollisionShape3D.new()
		cs.shape = mesh.create_convex_shape()
		body.add_child(cs)
		add_child(body)
		n += 1


# ---------- Árvores ----------

func _vtx(st: SurfaceTool, p: Vector3, uv: Vector2, nrm: Vector3, col: float) -> void:
	st.set_normal(nrm)
	st.set_uv(uv)
	st.set_color(Color(col, col, col))
	st.add_vertex(p)


# cartão de folhagem: faixa curva que sai de 'base' na direção 'azim'
func _card(st: SurfaceTool, base: Vector3, azim: float, length: float, width: float, pitch: float,
		roll: float, droop: float, nrm: Vector3, dark: float, segs: int) -> void:
	var f := Vector3(cos(azim) * cos(pitch), sin(pitch), sin(azim) * cos(pitch))
	var s := f.cross(Vector3.UP)
	if s.length() < 0.001:
		s = Vector3.RIGHT
	s = s.normalized().rotated(f, roll)
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for k in segs + 1:
		var t := float(k) / float(segs)
		var c := base + f * length * t + Vector3.DOWN * droop * length * t * t
		var pl := c - s * width * 0.5
		var pr := c + s * width * 0.5
		if k > 0:
			var t0 := float(k - 1) / float(segs)
			var c0 := lerpf(dark, 1.0, t0)
			var c1 := lerpf(dark, 1.0, t)
			_vtx(st, prev_l, Vector2(t0, 0.0), nrm, c0)
			_vtx(st, prev_r, Vector2(t0, 1.0), nrm, c0)
			_vtx(st, pl, Vector2(t, 0.0), nrm, c1)
			_vtx(st, prev_r, Vector2(t0, 1.0), nrm, c0)
			_vtx(st, pr, Vector2(t, 1.0), nrm, c1)
			_vtx(st, pl, Vector2(t, 0.0), nrm, c1)
		prev_l = pl
		prev_r = pr


# tronco / galho: tubo que passa pelos pontos 'pts' com raios 'rads'
func _tube(st: SurfaceTool, pts: Array[Vector3], rads: Array[float], sides: int) -> void:
	var axis := (pts[pts.size() - 1] - pts[0]).normalized()
	var refv := Vector3.RIGHT if absf(axis.y) > 0.9 else Vector3.UP
	var t1 := axis.cross(refv).normalized()
	var t2 := t1.cross(axis)
	var run := 0.0
	for k in pts.size() - 1:
		var seg := pts[k + 1] - pts[k]
		var v0 := run * 0.35
		var v1 := (run + seg.length()) * 0.35
		run += seg.length()
		for a in sides:
			var a0 := TAU * float(a) / float(sides)
			var a1 := TAU * float(a + 1) / float(sides)
			var d0 := t1 * cos(a0) + t2 * sin(a0)
			var d1 := t1 * cos(a1) + t2 * sin(a1)
			var p0 := pts[k] + d0 * rads[k]
			var p1 := pts[k] + d1 * rads[k]
			var p2 := pts[k + 1] + d0 * rads[k + 1]
			var p3 := pts[k + 1] + d1 * rads[k + 1]
			var u0 := float(a) / float(sides) * 2.0
			var u1 := float(a + 1) / float(sides) * 2.0
			_vtx(st, p0, Vector2(u0, v0), d0, 1.0)
			_vtx(st, p1, Vector2(u1, v0), d1, 1.0)
			_vtx(st, p2, Vector2(u0, v1), d0, 1.0)
			_vtx(st, p1, Vector2(u1, v0), d1, 1.0)
			_vtx(st, p3, Vector2(u1, v1), d1, 1.0)
			_vtx(st, p2, Vector2(u0, v1), d0, 1.0)


func _trunk(st: SurfaceTool, height: float, r0: float, r1: float, lean: Vector3) -> void:
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	var rings := 8
	for k in rings + 1:
		var t := float(k) / float(rings)
		pts.append(Vector3(lean.x * t * t, height * t, lean.z * t * t))
		rads.append(lerpf(r0, r1, pow(t, 0.8)) * (1.0 + 0.45 * exp(-t * 14.0)))   # base mais larga
	_tube(st, pts, rads, 8)


func _limb(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float) -> void:
	var mid := (a + b) * 0.5 + Vector3(0.0, 0.25, 0.0)
	var pts: Array[Vector3] = [a, mid, b]
	var rads: Array[float] = [r0, (r0 + r1) * 0.5, r1]
	_tube(st, pts, rads, 6)


func _segs() -> int:
	return 2 if _q <= 1 else 3


# abeto (0) e pinheiro (1)
func _conifer_mesh(kind: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + kind
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf := SurfaceTool.new()
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := 13.0 if kind == 0 else 15.0
	_trunk(bark, height, 0.42 if kind == 0 else 0.36, 0.04, Vector3(rng.randf_range(-0.4, 0.4), 0.0, rng.randf_range(-0.4, 0.4)))
	var y := 1.7 if kind == 0 else 6.0
	var spacing := (0.5 if kind == 0 else 0.85) * (1.35 if _q == 0 else 1.0)
	while y < height - 0.3:
		var tt := y / height
		var count := 6 if kind == 0 else 4
		var az0 := rng.randf() * TAU
		for b in count:
			var az := az0 + TAU * float(b) / float(count) + rng.randf_range(-0.3, 0.3)
			var length := 0.0
			if kind == 0:
				length = (3.6 * pow(1.0 - tt, 0.85) + 0.7) * rng.randf_range(0.85, 1.15)
			else:
				length = rng.randf_range(1.8, 3.3) * (1.0 - tt * 0.45)
			var out := Vector3(cos(az), 0.0, sin(az))
			var nrm := (out * 0.6 + Vector3.UP * 0.8).normalized()
			var base := Vector3(0.0, y + rng.randf_range(-0.15, 0.15), 0.0) + out * 0.25
			var pitch := rng.randf_range(-0.35, -0.1) if kind == 0 else rng.randf_range(-0.1, 0.25)
			for r in 2:
				var roll := (-0.5 if r == 0 else 0.5) + rng.randf_range(-0.15, 0.15)
				_card(leaf, base, az, length, length, pitch, roll, 0.2, nrm, 0.5, _segs())
		y += spacing
	for k in 2:   # ponta da árvore
		_card(leaf, Vector3(0.0, height - 1.7, 0.0), float(k) * PI * 0.5, 2.0, 1.2, 1.35, 0.0, 0.0, Vector3.UP, 0.8, 2)
	var mesh := bark.commit()
	leaf.commit(mesh)
	mesh.surface_set_material(0, _mat_bark)
	mesh.surface_set_material(1, _mat_conifer)
	return mesh


# árvore frondosa (carvalho): tronco grosso, galhos e copa de folhas
func _oak_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 400
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf := SurfaceTool.new()
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	_trunk(bark, 4.8, 0.52, 0.26, Vector3(0.3, 0.0, -0.2))
	var crown := Vector3(0.0, 7.6, 0.0)
	for k in 5:
		var az := TAU * float(k) / 5.0 + rng.randf_range(-0.3, 0.3)
		var tip := Vector3(cos(az) * rng.randf_range(2.2, 3.4), rng.randf_range(6.4, 8.0), sin(az) * rng.randf_range(2.2, 3.4))
		_limb(bark, Vector3(0.0, rng.randf_range(3.6, 4.6), 0.0), tip, 0.24, 0.08)
	var n := 34 + _q * 12
	for k in n:
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.6, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
		var p := crown + Vector3(dir.x * 4.4, dir.y * 3.0, dir.z * 4.4) * rng.randf_range(0.55, 1.0)
		var nrm := (dir * 0.7 + Vector3.UP * 0.5).normalized()
		var sz := rng.randf_range(2.2, 3.0)
		var az := rng.randf() * TAU
		var pitch := rng.randf_range(-0.9, 0.9)
		var f := Vector3(cos(az) * cos(pitch), sin(pitch), sin(az) * cos(pitch))
		_card(leaf, p - f * sz * 0.5, az, sz, sz, pitch, rng.randf() * TAU, 0.0, nrm, 0.55, 2)
	var mesh := bark.commit()
	leaf.commit(mesh)
	mesh.surface_set_material(0, _mat_bark)
	mesh.surface_set_material(1, _mat_leaf)
	return mesh


func _multimesh(mesh: Mesh, items: Array[Dictionary], range_end: float) -> void:
	if items.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		var it: Dictionary = items[i]
		var b := Basis(Vector3.UP, float(it.yaw)).scaled(Vector3.ONE * float(it.scale))
		var pos: Vector3 = it.pos
		mm.set_instance_transform(i, Transform3D(b, pos))
		var g := float(it.tint)
		mm.set_instance_color(i, Color(g, g, g))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if range_end > 0.0:
		mmi.visibility_range_end = range_end
	add_child(mmi)


func _build_trees() -> void:
	var want: int = [40, 75, 125, 170][_q]
	var items: Array[Array] = [[], [], []]
	var all: Array[Vector2] = []
	var tries := 0
	var placed := 0
	var body := StaticBody3D.new()
	while placed < want and tries < want * 40:
		tries += 1
		var x := _rng.randf_range(-HALF + 4.0, HALF - 4.0)
		var z := _rng.randf_range(-HALF + 4.0, HALF - 4.0)
		var r := Vector2(x, z).length()
		if r < PLATEAU_R + 4.0 or _near_spawn(x, z, 6.0):
			continue
		var h := ground_h(x, z)
		if h > TREE_LINE or _normal_at(x, z).y < 0.74:
			continue
		var close := false
		for o in all:
			if o.distance_to(Vector2(x, z)) < 4.2:
				close = true
				break
		if close:
			continue
		all.append(Vector2(x, z))
		var roll := _rng.randf()
		var kind := 0 if roll < 0.5 else (1 if roll < 0.75 else 2)
		if h > 6.0:
			kind = 0
		var s := _rng.randf_range(0.8, 1.35)
		var item := {"pos": Vector3(x, h - 0.15, z), "yaw": _rng.randf() * TAU, "scale": s, "tint": _rng.randf_range(0.82, 1.1)}
		items[kind].append(item)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.38 * s
		cyl.height = 5.0 * s
		cs.shape = cyl
		cs.position = Vector3(x, h + 2.4 * s, z)
		body.add_child(cs)
		placed += 1
	add_child(body)
	var meshes: Array[Mesh] = [_conifer_mesh(0), _conifer_mesh(1), _oak_mesh()]
	for k in 3:
		var typed: Array[Dictionary] = []
		for v in items[k]:
			typed.append(v)
		_multimesh(meshes[k], typed, 0.0)


# ---------- Mato ----------

func _build_grass() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := PI * float(k) / 3.0
		var d := Vector3(cos(a), 0.0, sin(a)) * 0.45
		var up := Vector3.UP * 0.6
		_vtx(st, -d, Vector2(0.0, 1.0), Vector3.UP, 0.6)
		_vtx(st, d, Vector2(1.0, 1.0), Vector3.UP, 0.6)
		_vtx(st, -d + up, Vector2(0.0, 0.0), Vector3.UP, 1.0)
		_vtx(st, d, Vector2(1.0, 1.0), Vector3.UP, 0.6)
		_vtx(st, d + up, Vector2(1.0, 0.0), Vector3.UP, 1.0)
		_vtx(st, -d + up, Vector2(0.0, 0.0), Vector3.UP, 1.0)
	var mesh := st.commit()
	mesh.surface_set_material(0, _mat_grass)
	var want: int = [0, 1500, 3200, 4800][_q]
	var items: Array[Dictionary] = []
	var tries := 0
	while items.size() < want and tries < want * 6:
		tries += 1
		var x := _rng.randf_range(-HALF + 2.0, HALF - 2.0)
		var z := _rng.randf_range(-HALF + 2.0, HALF - 2.0)
		var h := ground_h(x, z)
		if h > 8.5 or _normal_at(x, z).y < 0.86:
			continue
		items.append({"pos": Vector3(x, h - 0.03, z), "yaw": _rng.randf() * TAU,
			"scale": _rng.randf_range(0.8, 1.5), "tint": _rng.randf_range(0.8, 1.15)})
	_multimesh(mesh, items, 50.0)


# ---------- Zona dourada ----------

# disco dourado no topo + coluna de luz para enxergar de longe
func _build_zone() -> void:
	var dm := CylinderMesh.new()
	dm.top_radius = ZONE_R
	dm.bottom_radius = ZONE_R
	dm.height = 0.1
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.85, 0.2, 0.8)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.8, 0.1)
	m.emission_energy_multiplier = 1.5
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.material = m
	var disc := MeshInstance3D.new()
	disc.mesh = dm
	disc.position = _top + Vector3(0.0, 0.06, 0.0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(disc)

	var bm := CylinderMesh.new()
	bm.top_radius = ZONE_R
	bm.bottom_radius = ZONE_R
	bm.height = 60.0
	bm.radial_segments = 24
	bm.rings = 1
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(1.0, 0.85, 0.2, 0.14)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.material = bmat
	var beam := MeshInstance3D.new()
	beam.mesh = bm
	beam.position = _top + Vector3(0.0, 30.0, 0.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)

	var light := OmniLight3D.new()
	light.position = _top + Vector3(0.0, 3.0, 0.0)
	light.light_color = Color(1.0, 0.85, 0.3)
	light.omni_range = 14.0
	light.light_energy = 2.0
	add_child(light)
