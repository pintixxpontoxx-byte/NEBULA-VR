extends Node3D

const BackroomsScript = preload("res://backrooms.gd")
# Macaco colorido (modelo res://macaco.glb): SEM PERNAS, tronco, cabeça e dois braços compridos.
# O corpo é uma malha com ESQUELETO (6 ossos: raiz, cabeça e 2 ossos em cada braço).
# O código move os ossos do jeito do macaco antigo: anda de mão em mão, a cabeça olha
# para você, pisca e dá para agarrar com as mãos de verdade.
# O main.gd usa: bots (IA), puppet (jogador da rede) e is_local (o seu próprio corpo).

# ---------- O main.gd preenche estes ----------
var fur_color := Color(0.55, 0.3, 0.12)
var hat := 0                  # 0 sem chapéu, 1 cartola, 2 gorro, 3 boné, 4 coroa
var glasses := 0              # 0 sem, 1 escuros, 2 redondos
var shirt := 0                # 0 sem, 1 camiseta, 2 listrada, 3 capa
var shirt_color := 0
var neck := 0                 # 0 nada, 1 gravata, 2 colar
const CLOTHES: Array[Color] = [Color(0.85, 0.08, 0.08), Color(0.1, 0.25, 0.8), Color(0.06, 0.06, 0.07),
	Color(0.95, 0.8, 0.1), Color(0.95, 0.35, 0.65), Color(0.92, 0.92, 0.9)]
const GOLD := Color(1.0, 0.76, 0.15)
var nick := "MACACO"
var first_person := true      # só vale para o seu corpo: false = câmera em terceira pessoa (corpo inteiro)
var _body_inst: MeshInstance3D
var _full_mesh: Mesh
var _arms_mesh: Mesh
var is_local := false         # é o seu corpo: sem cabeça e sem nome
var puppet := false           # movido pela rede
var active := false           # IA ligada (só no dono da sala)
var glow_allowed := true
var has_goal := false         # bot pegador: quem perseguir / bot fugindo: de quem fugir
var goal_pos := Vector3.ZERO
var hand_targets: Array = []  # posições das mãos no mundo (jogadores de verdade)
var look_pitch := 0.0
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_hands: Array = []
var _beams: Array[MeshInstance3D] = []

# Quanto maior, mais detalhado é o modelo (0.3 baixo ... 1.4 extremo). O main.gd chama set_fur.
static var fur_quality := 0.7


static func set_fur(quality: float) -> void:
	fur_quality = quality


const FUR_TINT := Color(1.0, 1.04, 1.35)   # compensa a luz amarela das Backrooms
const MODEL_PATH := "res://macaco.glb"

# ---------- Medidas do modelo (metros, espaço do tronco) ----------
const NECK := Vector3(0.0, 0.33, 0.05)          # onde a cabeça gira (osso "head")
const HEAD_C := Vector3(0.0, 0.53, 0.01)        # centro da cabeça
const EYE_L := Vector3(-0.104, 0.529, -0.2)     # olhos (frente do rosto é -Z)
const EYE_R := Vector3(0.086, 0.535, -0.2)
const SHOULDER := Vector3(0.27, 0.187, 0.073)   # ombro direito (o esquerdo é o espelho)
const ARM_DIR := Vector3(0.585, -0.811, 0.021)  # direção do braço no modelo parado
const UPPER := 0.37                             # braço
const FORE := 0.37                              # antebraço (a mão vem depois do pulso)
const HAND_REACH := 0.2                         # do pulso até o meio da mão
const BODY_Y := 0.88                            # altura da origem do tronco (flutua, sem pernas)
const LEAN := -0.12                             # tronco inclinado para a frente
const WRIST_H := 0.34                           # altura do pulso quando a mão está no chão
const STRIDE := 0.28                            # passo da mão
const DUTY := 0.6                               # fração do ciclo com a mão no chão
# fio do colar na frente do peito
const CHAIN: Array[Vector3] = [
	Vector3(-0.166, 0.271, -0.049), Vector3(-0.156, 0.256, -0.055), Vector3(-0.14, 0.242, -0.061),
	Vector3(-0.119, 0.229, -0.077), Vector3(-0.093, 0.219, -0.089), Vector3(-0.064, 0.211, -0.097),
	Vector3(-0.033, 0.207, -0.102), Vector3(0.0, 0.205, -0.098), Vector3(0.033, 0.207, -0.101),
	Vector3(0.064, 0.211, -0.1), Vector3(0.093, 0.219, -0.09), Vector3(0.119, 0.229, -0.076),
	Vector3(0.14, 0.242, -0.061), Vector3(0.156, 0.256, -0.057), Vector3(0.166, 0.271, -0.049)]

# ---------- Movimento ----------
const WALK_SPEED := 2.3
const FLEE_SPEED := 4.2
const CHASE_SPEED := 5.0

static var _astar: AStarGrid2D
static var _astar_for: BackroomsScript
static var _prims := {}
static var _scene: PackedScene
static var _shader: Shader

var is_monster := false
var level: BackroomsScript
var speed := 0.0
var phase := 0.0

var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _seed := 0.0
var _blink := 2.0
var _blink_on := false
var _head_yaw := 0.0
var _head_pitch := 0.0

var _wps: Array[Vector3] = []
var _wait := 0.0
var _repath := 0.0

var mat: ShaderMaterial
var acc_mat: StandardMaterial3D
var torso: Node3D
var head: Node3D
var model: Node3D
var skel: Skeleton3D
var bones := {}
var fangs: Node3D
var spikes: Node3D
var sleeves: Array[Node3D] = []
var glow: OmniLight3D
var tag: Label3D

# ---------- Desmembramento e sangue ----------
# Regiões da malha (cada triângulo é classificado pela posição do centro, no modelo parado).
const R_BODY_UP := 1     # tronco de cima
const R_BODY_LOW := 2    # tronco de baixo (o que sai quando parte ao meio)
const R_ARM_L := 4
const R_ARM_R := 8
const R_HEAD := 16
const R_ALL := 31
const GORE_ARM_X := 0.40     # |x| maior que isso = braço
const GORE_HEAD_Y := 0.36    # y maior que isso = cabeça
const GORE_CUT_Y := 0.0      # altura do corte ao partir ao meio
const BLEED_TIME := 10.0     # quanto tempo o toco sangra
const PIECE_LIFE := 30.0     # quanto tempo os pedaços ficam no chão
const MAX_PUDDLES := 24
const MAX_PIECES := 16
static var _reg := {}
static var _reg_meshes := {}
static var _blood_material: StandardMaterial3D
static var _blood_drop: Mesh
static var _puddles: Array = []
static var _pieces: Array = []
var _lod := 0
var _removed := 0
var _bleed_left := 0.0
var _drip := 0.0
var _stumps: Array[Node3D] = []


# ======================================================================
#  Shader: cores por grupo (a malha traz cores-código) + pelinho de feltro.
#  magenta = pelo colorido, ciano = peito, amarelo = rosto/pontas dos dedos, verde = orelha,
#  branco = olho, quase preto = pupila. As cores cinza ficam iguais em todos os macacos.
# ======================================================================
const SHADER_CODE := """
shader_type spatial;
render_mode cull_disabled;

uniform vec4 fur_col = vec4(0.38, 0.63, 0.22, 1.0);
uniform vec3 tint = vec3(1.0, 1.04, 1.35);
uniform float monster = 0.0;
uniform float blink = 0.0;

const vec3 CHEST = vec3(0.71, 0.72, 0.73);
const vec3 FACE = vec3(0.62, 0.64, 0.66);
const vec3 EAR = vec3(0.68, 0.69, 0.71);

varying vec3 v_col;
varying vec3 v_p;
varying float v_emit;
varying float v_fuzz;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec3 c = COLOR.rgb;
	float e = 0.0;
	float fz = 1.0;
	if (c.r > 0.8 && c.g < 0.2 && c.b > 0.8) {
		c = fur_col.rgb;
	} else if (c.r < 0.2 && c.g > 0.8 && c.b > 0.8) {
		c = CHEST;
	} else if (c.r > 0.8 && c.g > 0.8 && c.b < 0.2) {
		c = FACE;
	} else if (c.r < 0.2 && c.g > 0.8 && c.b < 0.2) {
		c = EAR;
	} else if (c.r > 0.95 && c.g > 0.95 && c.b > 0.95) {
		fz = 0.0;
		c = mix(c, FACE, blink);
		c = mix(c, vec3(1.0, 0.12, 0.08), monster * (1.0 - blink));
		e = monster * (1.0 - blink);
	} else if (c.r < 0.08 && c.g < 0.08 && c.b < 0.08) {
		fz = 0.0;
		c = mix(c, FACE, blink);
	}
	// sombra "assada": em cima mais claro, embaixo mais escuro (o nível quase não tem luz)
	float k = 0.62 + 0.5 * clamp(NORMAL.y * 0.5 + 0.5, 0.0, 1.0);
	v_col = c * k;
	v_emit = e;
	v_fuzz = fz;
	v_p = vec3(UV, UV2.x);   // posição do vértice parado: o pelinho acompanha o corpo
}

void fragment() {
	vec3 q = v_p * 190.0;
	float n1 = hash13(floor(q));
	float n2 = hash13(floor(q * 0.22) + 11.0);
	float f = 1.0 + v_fuzz * ((n1 - 0.5) * 0.30 + (n2 - 0.5) * 0.14);
	ALBEDO = pow(max(v_col * f, vec3(0.0)), vec3(2.2)) * tint;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
	EMISSION = vec3(1.0, 0.08, 0.04) * 3.5 * v_emit;
}
"""


static func _get_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	return _shader


static func _lod_for(q: float) -> int:
	if q < 0.5:
		return 3
	if q < 0.85:
		return 2
	if q < 1.2:
		return 1
	return 0


# acha todos os nós de um tipo (o importador põe as malhas dentro do Skeleton3D)
static func _collect(n: Node, out: Array, want_skel: bool) -> void:
	if want_skel and n is Skeleton3D:
		out.append(n)
	elif (not want_skel) and n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out, want_skel)


static var _arms_cache := {}
const ARM_MIN_X := 0.38   # só ficam os triângulos com |x| maior que isso (fora do tronco)


# cópia da malha só com os braços. O osso do "braço" também pega metade do peito,
# por isso o corte é por posição (no modelo parado) e não por osso.
static func _arms_only(src: Mesh, lod: int) -> Mesh:
	if _arms_cache.has(lod):
		return _arms_cache[lod]
	var out := ArrayMesh.new()
	for sidx in src.get_surface_count():
		var arr := src.surface_get_arrays(sidx)
		var vtx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var arm := PackedByteArray()
		arm.resize(vtx.size())
		for v in vtx.size():
			arm[v] = 1 if absf(vtx[v].x) > ARM_MIN_X else 0
		var keep_idx := PackedInt32Array()
		for t in range(0, idx.size() - 2, 3):
			if arm[idx[t]] == 1 and arm[idx[t + 1]] == 1 and arm[idx[t + 2]] == 1:
				keep_idx.append(idx[t])
				keep_idx.append(idx[t + 1])
				keep_idx.append(idx[t + 2])
		arr[Mesh.ARRAY_INDEX] = keep_idx
		var flags := 0
		var bn = arr[Mesh.ARRAY_BONES]
		if bn != null and vtx.size() > 0 and bn.size() / vtx.size() == 8:
			flags = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	_arms_cache[lod] = out
	return out


# cria o corpo: instancia o macaco.glb e deixa só o nível de detalhe escolhido (LOD0 ... LOD3)
func _make_model(lod: int) -> Node3D:
	_lod = lod
	if _scene == null:
		_scene = load(MODEL_PATH) as PackedScene
	if _scene == null:
		push_warning("monkey.gd: não achei %s (coloque o macaco.glb na pasta do projeto)" % MODEL_PATH)
		var fallback := Node3D.new()
		var sp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.3
		sm.height = 0.6
		sp.mesh = sm
		sp.position = Vector3(0.0, 0.2, 0.0)
		fallback.add_child(sp)
		return fallback
	var root := _scene.instantiate() as Node3D
	var meshes: Array = []
	_collect(root, meshes, false)
	var keep: MeshInstance3D = null
	for m in meshes:
		if str(m.name) == "LOD%d" % lod:
			keep = m
	if keep == null and not meshes.is_empty():
		keep = meshes[0]
	for m in meshes:
		if m != keep:
			m.get_parent().remove_child(m)
			m.free()
	if keep != null:
		keep.material_override = mat
		keep.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# os braços esticam e a cabeça gira: sem isso o macaco poderia sumir nas bordas da tela
		keep.custom_aabb = AABB(Vector3(-1.8, -1.6, -1.8), Vector3(3.6, 3.6, 3.6))
		_body_inst = keep
		_full_mesh = keep.mesh
		if is_local:
			# primeira pessoa: só os braços (o tronco/barriga ficaria na frente da câmera)
			_arms_mesh = _arms_only(keep.mesh, lod)
			if first_person:
				keep.mesh = _arms_mesh
	var skels: Array = []
	_collect(root, skels, true)
	if not skels.is_empty():
		skel = skels[0]
		for bn in ["up_l", "fore_l", "up_r", "fore_r", "head"]:
			var bi := skel.find_bone(bn)
			if bi >= 0:
				bones[bn] = bi
	return root


class MB:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()

	func _vert(p: Vector3, nr: Vector3, col: Color) -> int:
		# sombra "assada": em cima mais claro, embaixo mais escuro (o nível quase não tem luz)
		var k := 0.62 + 0.5 * clampf(nr.y * 0.5 + 0.5, 0.0, 1.0)
		v.append(p)
		n.append(nr)
		c.append(Color(col.r * k, col.g * k, col.b * k, col.a))
		return v.size() - 1

	func _tri(a: int, b: int, d: int) -> void:
		var f := (v[b] - v[a]).cross(v[d] - v[a])
		if f.dot(n[a] + n[b] + n[d]) > 0.0:
			idx.append(a)
			idx.append(d)
			idx.append(b)
		else:
			idx.append(a)
			idx.append(b)
			idx.append(d)

	# esfera ou caixa pronta, com transformação e cor
	func add_prim(arrs: Array, xf: Transform3D, col: Color) -> void:
		var pv: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
		var pidx: PackedInt32Array = arrs[Mesh.ARRAY_INDEX]
		var base := v.size()
		var nb := xf.basis.inverse().transposed()
		for i in pv.size():
			_vert(xf * pv[i], (nb * pn[i]).normalized(), col)
		for i in pidx.size():
			idx.append(base + pidx[i])

	# tubo que afina de a até b (dedos, braços, rabo, presas, espinhos)
	func tube(a: Vector3, b: Vector3, r0: float, r1: float, col: Color, sides: int = 8, col_b: Color = Color.TRANSPARENT) -> void:
		var d := (b - a).normalized()
		var ref := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
		var u := d.cross(ref).normalized()
		var w := d.cross(u)
		var cb := col if col_b.a == 0.0 else col_b
		var i0 := v.size()
		for k in sides:
			var an := TAU * float(k) / float(sides)
			var r := u * cos(an) + w * sin(an)
			_vert(a + r * r0, r, col)
		for k in sides:
			var an := TAU * float(k) / float(sides)
			var r := u * cos(an) + w * sin(an)
			_vert(b + r * r1, r, cb)
		for k in sides:
			var k2 := (k + 1) % sides
			_tri(i0 + k, i0 + k2, i0 + sides + k)
			_tri(i0 + k2, i0 + sides + k2, i0 + sides + k)

	# um fio de pelo: pontinha fina, dobrado para baixo, raiz escura e ponta clara
	func strand(base: Vector3, dir: Vector3, length: float, thick: float, c0: Color, c1: Color, bend: Vector3) -> void:
		var d := dir.normalized()
		var ref := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
		var u := d.cross(ref).normalized()
		var w := d.cross(u)
		var mid := base + d * length * 0.5 + bend * 0.3
		var tip := base + d * length + bend
		var cm := c0.lerp(c1, 0.5)
		var i0 := v.size()
		for k in 3:
			var an := TAU * float(k) / 3.0
			var r := u * cos(an) + w * sin(an)
			_vert(base + r * thick, (r * 0.85 + d * 0.15).normalized(), c0)
		for k in 3:
			var an := TAU * float(k) / 3.0
			var r := u * cos(an) + w * sin(an)
			_vert(mid + r * thick * 0.6, (r * 0.85 + d * 0.15).normalized(), cm)
		_vert(tip, d, c1)
		for k in 3:
			var k2 := (k + 1) % 3
			_tri(i0 + k, i0 + k2, i0 + 3 + k)
			_tri(i0 + k2, i0 + 3 + k2, i0 + 3 + k)
			_tri(i0 + 3 + k, i0 + 3 + k2, i0 + 6)

	# calota de elipsoide (gorro, boné): do topo até max_polar
	func cap(c: Vector3, r: Vector3, max_polar: float, col: Color, rings: int = 8, seg: int = 20, tilt: float = 0.0) -> void:
		var rot := Basis(Vector3.RIGHT, tilt)
		var i0 := v.size()
		for ri in rings + 1:
			var th := max_polar * float(ri) / float(rings)
			for k in seg:
				var ph := TAU * float(k) / float(seg)
				var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
				var p := c + rot * Vector3(d.x * r.x, d.y * r.y, d.z * r.z)
				var nr := (rot * Vector3(d.x / r.x, d.y / r.y, d.z / r.z)).normalized()
				_vert(p, nr, col)
		for ri in rings:
			for k in seg:
				var k2 := (k + 1) % seg
				var a := i0 + ri * seg + k
				var b := i0 + ri * seg + k2
				var cc := i0 + (ri + 1) * seg + k
				var dd := i0 + (ri + 1) * seg + k2
				_tri(a, b, cc)
				_tri(b, dd, cc)

	# anel de tubo em volta da borda de uma calota (barra do gorro)
	func ring(c: Vector3, r: Vector3, polar: float, w: float, col: Color, seg: int = 24, tilt: float = 0.0) -> void:
		var rot := Basis(Vector3.RIGHT, tilt)
		var s := sin(polar)
		var co := cos(polar)
		for k in seg:
			var a0 := TAU * float(k) / float(seg)
			var a1 := TAU * float(k + 1) / float(seg)
			var p0 := c + rot * Vector3(r.x * s * cos(a0), r.y * co, r.z * s * sin(a0))
			var p1 := c + rot * Vector3(r.x * s * cos(a1), r.y * co, r.z * s * sin(a1))
			tube(p0, p1, w, w, col, 6)

	func commit(mesh: ArrayMesh, mat: Material) -> void:
		if v.is_empty():
			return
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


# ======================================================================
#  Pronto
# ======================================================================
func _ready() -> void:
	_rng.seed = hash(nick) + int(fur_color.r * 997.0) + int(fur_color.b * 313.0)
	_seed = _rng.randf() * 10.0
	_t = _rng.randf() * 10.0
	_blink = _rng.randf_range(1.5, 4.0)
	if get_parent() != null:
		level = get_parent().get_node_or_null("Backrooms") as BackroomsScript
	_ensure_astar()

	_make_materials()
	_build_body()
	_build_head_extras()
	_build_clothes()
	_build_extras()
	if is_local:
		head.visible = not first_person
		tag.visible = false
	_animate(0.016)


func _make_materials() -> void:
	mat = ShaderMaterial.new()
	mat.shader = _get_shader()
	mat.set_shader_parameter("fur_col", fur_color)
	acc_mat = _mat(0.55, FUR_TINT)


func _mat(rough: float, tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.albedo_color = tint
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ======================================================================
#  Ferramentas de modelagem (só para roupas e enfeites; o corpo vem do macaco.glb)
# ======================================================================
static func _prim(kind: String) -> Array:
	if _prims.has(kind):
		return _prims[kind]
	var m: PrimitiveMesh
	if kind == "sphere":
		var s := SphereMesh.new()
		s.radius = 1.0
		s.height = 2.0
		s.radial_segments = 12
		s.rings = 6
		m = s
	else:
		var b := BoxMesh.new()
		b.size = Vector3.ONE
		m = b
	var arrs := m.get_mesh_arrays()
	_prims[kind] = arrs
	return arrs


func _sph(mb: MB, p: Vector3, radii: Vector3, col: Color, rot: Basis = Basis.IDENTITY) -> void:
	mb.add_prim(_prim("sphere"), Transform3D(rot * Basis.from_scale(radii), p), col)


func _box(mb: MB, p: Vector3, size: Vector3, col: Color, rot: Basis = Basis.IDENTITY) -> void:
	mb.add_prim(_prim("box"), Transform3D(rot * Basis.from_scale(size), p), col)


func _chunk(parent: Node3D, parts: Array, mats: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for i in parts.size():
		var mb: MB = parts[i]
		mb.commit(mesh, mats[i])
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ======================================================================
#  Corpo: a malha do macaco.glb (LOD pelo nível de realismo)
# ======================================================================
func _build_body() -> void:
	torso = Node3D.new()
	torso.position = Vector3(0.0, BODY_Y, 0.0)
	torso.rotation.x = LEAN
	add_child(torso)

	model = _make_model(_lod_for(fur_quality))
	torso.add_child(model)

	# a cabeça é um nó que gira em volta do pescoço, igual ao osso "head" (leva chapéu, óculos, presas)
	head = Node3D.new()
	head.position = NECK
	torso.add_child(head)

	# espinhos de pegador (só aparecem no monstro)
	spikes = Node3D.new()
	spikes.visible = false
	torso.add_child(spikes)
	var sp := MB.new()
	for i in 9:
		var t := float(i) / 8.0
		var a := Vector3(0.0, lerpf(-0.18, 0.28, t), 0.2)
		var b := a + Vector3(0.0, lerpf(0.12, 0.08, t), 0.17)
		sp.tube(a, b, lerpf(0.04, 0.025, t), 0.0, Color(0.95, 0.12, 0.08), 5)
	_chunk(spikes, [sp], [acc_mat])


# ======================================================================
#  Roupa, capa e enfeites de pescoço (no tronco)
# ======================================================================
func _build_clothes() -> void:
	var dressed := shirt == 1 or shirt == 2
	var cl := MB.new()
	var col: Color = CLOTHES[shirt_color]
	if dressed:
		var r := Vector3(0.30, 0.335, 0.185)
		var mid := Vector3(0.0, 0.0, 0.07)
		_sph(cl, mid, r, col)
		if shirt == 2:   # listras
			var stripe := Color(0.1, 0.1, 0.12) if shirt_color == 5 else Color(0.95, 0.95, 0.92)
			for y: float in [-0.2, -0.08, 0.04, 0.16, 0.26]:
				var k := sqrt(1.0 - pow(y / r.y, 2.0)) * 1.025
				_sph(cl, mid + Vector3(0.0, y, 0.0), Vector3(r.x * k, 0.024, r.z * k), stripe)
		# mangas: seguem o braço (sleeves[i] acompanha o osso do braço)
		for i in 2:
			var node := Node3D.new()
			torso.add_child(node)
			var sm := MB.new()
			sm.tube(Vector3.ZERO, Vector3(0.0, 0.33, 0.0), 0.125, 0.112, col, 10)
			_sph(sm, Vector3.ZERO, Vector3.ONE * 0.14, col)
			_chunk(node, [sm], [acc_mat])
			sleeves.append(node)
	elif shirt == 3:   # capa
		_box(cl, Vector3(0.0, -0.1, 0.3), Vector3(0.5, 0.75, 0.015), col, Basis(Vector3.RIGHT, -0.22))
		_sph(cl, Vector3(0.0, 0.27, 0.08), Vector3(0.3, 0.05, 0.2), col)
	if neck == 1:      # gravata borboleta
		var tie := CLOTHES[2] if shirt_color != 2 else CLOTHES[0]
		var c := Vector3(0.0, 0.25, -0.088)
		for sd: float in [-1.0, 1.0]:
			cl.tube(c + Vector3(sd * 0.11, 0.0, 0.012), c, 0.055, 0.008, tie, 6)
		_sph(cl, c, Vector3.ONE * 0.025, tie)
	elif neck == 2:    # colar de ouro
		for p in CHAIN:
			_sph(cl, p, Vector3.ONE * 0.017, GOLD)
		_sph(cl, Vector3(0.0, 0.18, -0.108), Vector3(0.04, 0.04, 0.014), GOLD)
	_chunk(torso, [cl], [acc_mat])


# ======================================================================
#  Chapéu, óculos e presas (na cabeça: giram junto)
# ======================================================================
func _build_head_extras() -> void:
	var s := MB.new()
	var hc := HEAD_C
	var hue := Color.from_hsv(fposmod(fur_color.h + 0.5, 1.0), 0.8, 0.85)

	if hat == 1:      # cartola
		var black := Color(0.07, 0.07, 0.09)
		var hb := Vector3(0.0, 0.655, 0.07)
		_sph(s, hb, Vector3(0.3, 0.016, 0.3), black)
		s.tube(hb, hb + Vector3(0.0, 0.24, 0.0), 0.185, 0.175, black, 16)
		_sph(s, hb + Vector3(0.0, 0.24, 0.0), Vector3(0.175, 0.01, 0.175), black)
		s.tube(hb, hb + Vector3(0.0, 0.05, 0.0), 0.188, 0.188, hue, 16)
	elif hat == 2:    # gorro
		var cloth := Color.from_hsv(fposmod(fur_color.h + 0.5, 1.0), 0.75, 0.9)
		var c := hc + Vector3(0.0, 0.015, 0.0)
		var r := Vector3(0.268, 0.2, 0.274)
		s.cap(c, r, 1.25, cloth)
		s.ring(c, r * 1.01, 1.25, 0.03, cloth.darkened(0.2))
		_sph(s, c + Vector3(0.0, r.y + 0.03, 0.0), Vector3.ONE * 0.05, cloth.lightened(0.3))
	elif hat == 3:    # boné
		var cap := Color.from_hsv(fposmod(fur_color.h + 0.5, 1.0), 0.85, 0.85)
		var c := hc + Vector3(0.0, 0.005, 0.0)
		s.cap(c, Vector3(0.262, 0.2, 0.268), 1.3, cap)
		_sph(s, Vector3(0.0, 0.58, -0.29), Vector3(0.15, 0.012, 0.12), cap.darkened(0.2), Basis(Vector3.RIGHT, -0.2))
	elif hat == 4:    # coroa
		var base := Vector3(0.0, 0.655, 0.075)
		s.tube(base, base + Vector3(0.0, 0.06, 0.0), 0.185, 0.2, GOLD, 16)
		for i in 7:
			var a := TAU * float(i) / 7.0
			var p := base + Vector3(cos(a) * 0.19, 0.055, sin(a) * 0.19)
			s.tube(p, p + Vector3(0.0, 0.09, 0.0), 0.03, 0.0, GOLD, 5)
	_build_glasses(s)
	var hmi := _chunk(head, [s], [acc_mat])
	hmi.position = -NECK

	# boca aberta com presas (só no pegador)
	fangs = Node3D.new()
	fangs.visible = false
	fangs.position = Vector3(0.0, 0.395, -0.255) - NECK
	head.add_child(fangs)
	var fg := MB.new()
	_sph(fg, Vector3.ZERO, Vector3(0.085, 0.04, 0.022), Color(0.35, 0.04, 0.05))
	var tooth := Color(0.96, 0.94, 0.86)
	for k in 2:
		var sd := -1.0 if k == 0 else 1.0
		fg.tube(Vector3(sd * 0.05, 0.022, -0.012), Vector3(sd * 0.05, -0.03, -0.025), 0.012, 0.0, tooth, 5)
		fg.tube(Vector3(sd * 0.032, -0.03, -0.012), Vector3(sd * 0.032, 0.0, -0.022), 0.01, 0.0, tooth, 5)
	_chunk(fangs, [fg], [acc_mat])


func _build_glasses(s: MB) -> void:
	if glasses == 0:
		return
	var frame := Color(0.03, 0.03, 0.04) if glasses == 1 else GOLD
	for k in 2:
		var sd := -1.0 if k == 0 else 1.0
		var c := EYE_L if k == 0 else EYE_R
		if glasses == 1:
			_sph(s, c, Vector3(0.078, 0.056, 0.012), frame)
		else:
			for i in 14:
				var a := TAU * float(i) / 14.0
				var b := TAU * float(i + 1) / 14.0
				s.tube(c + Vector3(cos(a), sin(a), 0.0) * 0.066, c + Vector3(cos(b), sin(b), 0.0) * 0.066, 0.0065, 0.0065, frame, 5)
		# haste até a orelha
		s.tube(c + Vector3(sd * 0.07, 0.0, 0.0), Vector3(sd * 0.246, 0.545, -0.04), 0.0065, 0.0065, frame, 5)
	# ponte do nariz
	s.tube(EYE_L + Vector3(0.07, 0.0, 0.0), EYE_R + Vector3(-0.07, 0.0, 0.0), 0.0065, 0.0065, frame, 5)


# ======================================================================
#  Nome flutuante e luz vermelha do pegador
# ======================================================================
func _build_extras() -> void:
	tag = Label3D.new()
	tag.text = nick
	tag.font_size = 56
	tag.pixel_size = 0.005
	tag.outline_size = 14
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0.0, 2.05, 0.0)
	add_child(tag)

	glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.1, 0.05)
	glow.light_energy = 1.5
	glow.omni_range = 6.0
	glow.position = Vector3(0.0, 1.2, 0.0)
	glow.visible = false
	add_child(glow)


# ======================================================================
#  Vira o pegador: olhos vermelhos brilhando, presas, espinhos, luz vermelha
# ======================================================================
func make_monster() -> void:
	if is_monster:
		return
	is_monster = true
	mat.set_shader_parameter("tint", Vector3(1.15, 0.62, 0.58))
	mat.set_shader_parameter("monster", 1.0)
	fangs.visible = true
	spikes.visible = true
	glow.visible = glow_allowed
	tag.text = "PEGADOR\n" + nick
	tag.modulate = Color(1.0, 0.25, 0.2)
	if not is_local:
		scale = Vector3.ONE * 1.12


# [chapéu, óculos, roupa, cor da roupa, pescoço]
func set_outfit(o: Array) -> void:
	if o.size() != 5:
		return
	hat = int(o[0])
	glasses = int(o[1])
	shirt = int(o[2])
	shirt_color = clampi(int(o[3]), 0, CLOTHES.size() - 1)
	neck = int(o[4])



# ======================================================================
#  Gore: arrancar braço / cabeça, partir ao meio, sangue
# ======================================================================
static func _region_of(c: Vector3) -> int:
	if c.x < -GORE_ARM_X:
		return R_ARM_L
	if c.x > GORE_ARM_X:
		return R_ARM_R
	if c.y > GORE_HEAD_Y:
		return R_HEAD
	return R_BODY_UP if c.y >= GORE_CUT_Y else R_BODY_LOW


static func _bit_idx(bit: int) -> int:
	for k in 5:
		if bit == (1 << k):
			return k
	return 0


# separa os triângulos da malha por região (uma vez por LOD)
static func _region_data(src: Mesh, lod: int) -> Dictionary:
	if _reg.has(lod):
		return _reg[lod]
	var surfs: Array = []
	var sums: Array = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var cnts: Array = [0, 0, 0, 0, 0]
	for sidx in src.get_surface_count():
		var arr := src.surface_get_arrays(sidx)
		var vtx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var lists: Array = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for t in range(0, idx.size() - 2, 3):
			var i0 := idx[t]
			var i1 := idx[t + 1]
			var i2 := idx[t + 2]
			var c := (vtx[i0] + vtx[i1] + vtx[i2]) / 3.0
			var k := _bit_idx(_region_of(c))
			var l: PackedInt32Array = lists[k]
			l.append(i0)
			l.append(i1)
			l.append(i2)
			lists[k] = l
			sums[k] = sums[k] + c
			cnts[k] += 1
		var flags := 0
		var bn = arr[Mesh.ARRAY_BONES]
		if bn != null and vtx.size() > 0 and bn.size() / vtx.size() == 8:
			flags = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		surfs.append({"arr": arr, "lists": lists, "flags": flags})
	var centers: Array = []
	for k in 5:
		centers.append(sums[k] / maxf(float(cnts[k]), 1.0))
	var data := {"surfs": surfs, "centers": centers}
	_reg[lod] = data
	return data


# malha só com as regiões do mask. skinned = false tira os ossos (peça solta)
static func _region_mesh(src: Mesh, lod: int, mask: int, skinned: bool) -> Mesh:
	var key := lod * 1000 + mask * 2 + (1 if skinned else 0)
	if _reg_meshes.has(key):
		return _reg_meshes[key]
	var data := _region_data(src, lod)
	var out := ArrayMesh.new()
	for sf in data.surfs:
		var idx := PackedInt32Array()
		for k in 5:
			if (mask & (1 << k)) != 0:
				idx.append_array(sf.lists[k])
		if idx.is_empty():
			continue
		var arr: Array = (sf.arr as Array).duplicate()
		arr[Mesh.ARRAY_INDEX] = idx
		var flags := 0
		if skinned:
			flags = int(sf.flags)
		else:
			arr[Mesh.ARRAY_BONES] = null
			arr[Mesh.ARRAY_WEIGHTS] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	_reg_meshes[key] = out
	return out


static func _blood_mat() -> StandardMaterial3D:
	if _blood_material == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.45, 0.0, 0.0)
		m.roughness = 0.25
		m.emission_enabled = true
		m.emission = Color(0.2, 0.0, 0.0)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_blood_material = m
	return _blood_material


static func _blood_mesh() -> Mesh:
	if _blood_drop == null:
		var sm := SphereMesh.new()
		sm.radius = 0.022
		sm.height = 0.044
		sm.radial_segments = 5
		sm.rings = 3
		sm.material = _blood_mat()
		_blood_drop = sm
	return _blood_drop


static func _free_later(n: Node, seconds: float) -> void:
	var tm := Timer.new()
	tm.wait_time = seconds
	tm.one_shot = true
	tm.autostart = true
	n.add_child(tm)
	tm.timeout.connect(n.queue_free)


# duration > 0: jorra continuamente por esse tempo · duration <= 0: um jato só
func _bleed(parent: Node3D, pos: Vector3, dir: Vector3, duration: float, amount: int = 26) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _blood_mesh()
	p.amount = amount
	p.lifetime = 0.9
	p.randomness = 0.5
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
	p.direction = dir
	p.spread = 30.0 if duration > 0.0 else 60.0
	p.gravity = Vector3(0.0, -9.0, 0.0)
	p.initial_velocity_min = 1.0 if duration > 0.0 else 2.0
	p.initial_velocity_max = 2.6 if duration > 0.0 else 5.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.5
	p.position = pos
	if duration <= 0.0:
		p.one_shot = true
		p.explosiveness = 1.0
	parent.add_child(p)
	p.emitting = true
	if duration > 0.0:
		var tm := Timer.new()
		tm.wait_time = duration
		tm.one_shot = true
		tm.autostart = true
		p.add_child(tm)
		tm.timeout.connect(p.set.bind("emitting", false))
	else:
		_free_later(p, 2.0)
	return p


# poça de sangue no chão logo abaixo de pos
func _puddle(pos: Vector3, radius: float) -> void:
	if not is_inside_tree():
		return
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0.0, 0.5, 0.0), pos + Vector3(0.0, -4.0, 0.0))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or float(hit.normal.y) < 0.6:
		return
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.008
	cm.radial_segments = 14
	cm.rings = 1
	cm.material = _blood_mat()
	var m := MeshInstance3D.new()
	m.mesh = cm
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_to_group("gore")
	get_parent().add_child(m)
	m.global_position = hit.position + Vector3(0.0, 0.012 + randf() * 0.004, 0.0)
	m.scale = Vector3(0.1, 1.0, 0.1)
	m.create_tween().tween_property(m, "scale", Vector3(radius, 1.0, radius), 3.0)
	_free_later(m, 45.0)
	_puddles.append(m)
	while _puddles.size() > MAX_PUDDLES:
		var old = _puddles.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _bleed_tick(delta: float) -> void:
	if _bleed_left <= 0.0:
		return
	_bleed_left -= delta
	_drip -= delta
	if _drip <= 0.0:
		_drip = 0.8
		_puddle(global_position + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2)), randf_range(0.15, 0.4))


func _apply_head_visible() -> void:
	if head != null:
		head.visible = (_removed & R_HEAD) == 0 and not (is_local and first_person)


func _update_body_mesh() -> void:
	if _body_inst == null or _full_mesh == null:
		return
	var fp := is_local and first_person
	if _removed == 0:
		_body_inst.mesh = _arms_mesh if (fp and _arms_mesh != null) else _full_mesh
		return
	var keep := (R_ARM_L | R_ARM_R) if fp else R_ALL
	keep &= ~_removed
	_body_inst.mesh = _region_mesh(_full_mesh, _lod, keep, true)


func _stump_pos(part: int) -> Vector3:
	match part:
		R_ARM_L:
			return Vector3(-(GORE_ARM_X - 0.015), 0.007, 0.078)
		R_ARM_R:
			return Vector3(GORE_ARM_X - 0.015, 0.007, 0.078)
		R_HEAD:
			return Vector3(0.0, 0.345, 0.05)
	return Vector3(0.0, GORE_CUT_Y, 0.07)


# bolinha / disco vermelho que tampa o buraco do corte (mesmo espaço da malha)
func _cap_node(part: int) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 10
	sm.rings = 5
	sm.material = _blood_mat()
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	match part:
		R_BODY_LOW:
			mi.scale = Vector3(0.78, 0.05, 0.38)
		R_HEAD:
			mi.scale = Vector3(0.22, 0.12, 0.22)
		_:
			mi.scale = Vector3(0.2, 0.2, 0.2)
	return mi


func _piece_shape(part: int) -> Shape3D:
	match part:
		R_HEAD:
			var s := SphereShape3D.new()
			s.radius = 0.2
			return s
		R_BODY_LOW:
			var b := BoxShape3D.new()
			b.size = Vector3(0.6, 0.3, 0.35)
			return b
	var c := CapsuleShape3D.new()
	c.radius = 0.07
	c.height = 0.8
	return c


func _spawn_piece(part: int, xf: Transform3D) -> void:
	var parent := get_parent()
	if parent == null or _full_mesh == null:
		return
	var data := _region_data(_full_mesh, _lod)
	var center: Vector3 = data.centers[_bit_idx(part)]
	var sc := xf.basis.get_scale()
	var rb := RigidBody3D.new()
	rb.collision_layer = 0    # ninguém esbarra nem agarra o pedaço
	rb.collision_mask = 1     # mas ele bate no chão e nas paredes
	rb.linear_damp = 0.15
	rb.angular_damp = 0.7
	rb.add_to_group("gore")
	parent.add_child(rb)
	rb.global_transform = Transform3D(xf.basis.orthonormalized(), xf * center)
	var mi := MeshInstance3D.new()
	mi.mesh = _region_mesh(_full_mesh, _lod, part, false)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis.from_scale(sc), -(sc * center))
	rb.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = _piece_shape(part)
	if part == R_ARM_L or part == R_ARM_R:
		var dir := ARM_DIR if part == R_ARM_R else Vector3(-ARM_DIR.x, ARM_DIR.y, ARM_DIR.z)
		cs.basis = Basis(Quaternion(Vector3.UP, dir.normalized()))
	rb.add_child(cs)
	# o corte vermelho na ponta do pedaço
	var cap := _cap_node(part)
	cap.transform = Transform3D(Basis.from_scale(sc) * Basis.from_scale(cap.scale), sc * (_stump_pos(part) - center))
	rb.add_child(cap)
	if part == R_HEAD and head != null:   # a cabeça leva o chapéu, os óculos e as presas
		var hd := head.duplicate() as Node3D
		hd.visible = true
		rb.add_child(hd)
		hd.global_transform = head.global_transform
	var out := (xf.basis * Vector3(-1.0 if part == R_ARM_L else (1.0 if part == R_ARM_R else 0.0), 0.0, 0.0))
	if part == R_BODY_LOW:
		out = -xf.basis.z * 0.5
	rb.linear_velocity = out.normalized() * randf_range(1.5, 3.0) + Vector3(0.0, randf_range(2.0, 4.0), 0.0)
	rb.angular_velocity = Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))
	_bleed(rb, _stump_pos(part) - center, Vector3.UP, 3.0, 20)
	_free_later(rb, PIECE_LIFE)
	_pieces.append(rb)
	while _pieces.size() > MAX_PIECES:
		var old = _pieces.pop_front()
		if is_instance_valid(old):
			old.queue_free()


# arranca um pedaço: R_ARM_L, R_ARM_R, R_HEAD ou R_BODY_LOW (partir ao meio). part 0 = cura tudo
func dismember(part: int) -> void:
	if part == 0:
		heal()
		return
	if _body_inst == null or (_removed & part) != 0:
		return
	var xf := _body_inst.global_transform   # antes de mudar a malha
	_removed |= part
	_spawn_piece(part, xf)
	_update_body_mesh()
	_apply_head_visible()
	var host: Node3D = skel if skel != null else model
	var cap := _cap_node(part)
	cap.position = _stump_pos(part)
	host.add_child(cap)
	_stumps.append(cap)
	var dir := Vector3.UP
	if part == R_ARM_L:
		dir = Vector3(-0.6, 0.6, 0.0)
	elif part == R_ARM_R:
		dir = Vector3(0.6, 0.6, 0.0)
	var jet := _bleed(host, _stump_pos(part), dir, BLEED_TIME, 30)
	_stumps.append(jet)
	_bleed(host, _stump_pos(part), dir, 0.0, 50)   # jato forte na hora do corte
	if part == R_ARM_L or part == R_ARM_R:
		var i := 0 if part == R_ARM_L else 1
		if sleeves.size() == 2:
			sleeves[i].visible = false
		if skel != null:   # ossos do braço voltam para o repouso (o corte fica parado)
			for bn in (["up_l", "fore_l"] if i == 0 else ["up_r", "fore_r"]):
				if bones.has(bn):
					skel.reset_bone_pose(bones[bn])
	if tag != null and part == R_HEAD:
		tag.visible = false
	_bleed_left = BLEED_TIME
	_drip = 0.2


# volta ao normal (renasceu ou o braço "cresceu" de novo)
func heal() -> void:
	if _removed == 0:
		return
	_removed = 0
	_update_body_mesh()
	_apply_head_visible()
	for s in sleeves:
		s.visible = true
	for n in _stumps:
		if is_instance_valid(n):
			n.queue_free()
	_stumps.clear()
	if tag != null and not is_local:
		tag.visible = true
	_bleed_left = 0.0


# morreu batendo: jato de sangue e poça (sem arrancar nada)
func splat() -> void:
	if torso == null:
		return
	_bleed(torso, Vector3(0.0, 0.1, 0.0), Vector3.UP, 0.0, 40)
	_puddle(global_position, 0.45)


# ---------- Visão laser ----------
static func make_beam(from: Vector3, through_walls: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.012
	mesh.bottom_radius = 0.012
	mesh.height = 12.0
	mesh.radial_segments = 6
	mesh.rings = 1
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(4.0, 0.15, 0.1, 0.9)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.no_depth_test = through_walls
	bm.render_priority = 10
	mesh.material = bm
	var beam := MeshInstance3D.new()
	beam.mesh = mesh
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = from + Vector3(0.0, 0.0, -6.0)
	beam.rotation.x = PI / 2.0
	return beam


# alterna entre primeira pessoa (só braços) e terceira pessoa (corpo inteiro)
func set_first_person(fp: bool) -> void:
	first_person = fp
	if not is_local:
		return
	_update_body_mesh()
	_apply_head_visible()


func set_laser(on: bool) -> void:
	if _beams.is_empty():
		for eye in [EYE_L, EYE_R]:
			var beam := make_beam(Vector3(eye.x, eye.y, -0.19) - NECK, true)   # true = aparece através das paredes
			head.add_child(beam)
			_beams.append(beam)
	for beam in _beams:
		beam.visible = on


# 0 solto, 1 agarrado, 2 voando, 3 morto
func set_pose(st: int) -> void:
	var tilt: Array[float] = [0.0, 0.8, 1.4, -1.45]
	rotation.x = tilt[clampi(st, 0, 3)]


func reset_path() -> void:
	_wps.clear()
	speed = 0.0


func place(p: Vector3) -> void:
	global_position = p
	net_pos = p


func set_net(p: Vector3, yw: float, pt: float, hands: Array) -> void:
	net_pos = p
	net_yaw = yw
	look_pitch = pt
	net_hands = hands


# ======================================================================
#  Cérebro: anda pelo mapa (A*), foge do pegador ou persegue os outros
# ======================================================================
func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_t += delta
	if puppet:
		_puppet_move(delta)
	elif not is_local:
		if active:
			_ai(delta)
		else:
			speed = move_toward(speed, 0.0, 12.0 * delta)
	_animate(delta)
	_bleed_tick(delta)


func _puppet_move(delta: float) -> void:
	var old := global_position
	var k := minf(delta * 14.0, 1.0)
	global_position = net_pos if old.distance_to(net_pos) > 6.0 else old.lerp(net_pos, k)
	rotation.y = lerp_angle(rotation.y, net_yaw, k)
	speed = move_toward(speed, minf(Vector2(global_position.x - old.x, global_position.z - old.z).length() / maxf(delta, 0.001), 6.0), 20.0 * delta)
	if net_hands.size() != 2:
		hand_targets = []
	else:
		if hand_targets.size() != 2:
			hand_targets = net_hands.duplicate()
		for i in 2:
			var from: Vector3 = hand_targets[i]
			var to: Vector3 = net_hands[i]
			hand_targets[i] = from.lerp(to, k)


func _ensure_astar() -> void:
	if level == null:
		return
	if _astar != null and is_instance_valid(_astar_for) and _astar_for == level:
		return
	var a := AStarGrid2D.new()
	a.size = Vector2i(level.grid_w, level.grid_h)
	a.cell_size = Vector2.ONE
	a.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	a.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	a.update()
	for y in level.grid_h:
		for x in level.grid_w:
			if not level.is_open(x, y):
				a.set_point_solid(Vector2i(x, y), true)
	_astar = a
	_astar_for = level


func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / level.cell), floori(p.z / level.cell))


func _center_of(c: Vector2i) -> Vector3:
	return Vector3((float(c.x) + 0.5) * level.cell, 0.0, (float(c.y) + 0.5) * level.cell)


func _open_at(p: Vector3) -> bool:
	var c := _cell_of(p)
	return level.is_open(c.x, c.y)


# linha reta livre (com folga dos dois lados) entre a e b?
func _los(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	d.y = 0.0
	var l := d.length()
	if l < 0.1:
		return true
	var dir := d / l
	var side := Vector3(-dir.z, 0.0, dir.x) * 0.4
	var cnt := int(l / 0.7) + 1
	for i in cnt + 1:
		var p := a + d * (float(i) / float(cnt))
		if not _open_at(p) or not _open_at(p + side) or not _open_at(p - side):
			return false
	return true


func _set_path(goal: Vector2i) -> bool:
	var start := _cell_of(global_position)
	_wps.clear()
	if not level.is_open(goal.x, goal.y) or not level.is_open(start.x, start.y):
		return false
	var p: Array = _astar.get_id_path(start, goal)
	for i in range(1, p.size()):
		var c: Vector2i = p[i]
		_wps.append(_center_of(c))
	return not _wps.is_empty()


func _step_to(tgt: Vector3, spd: float, delta: float) -> void:
	var d := tgt - global_position
	d.y = 0.0
	var dist := d.length()
	if dist < 0.05:
		speed = move_toward(speed, 0.0, 12.0 * delta)
		return
	var dir := d / dist
	var np := global_position + dir * minf(spd * delta, dist)
	var ok := _open_at(np + dir * 0.35)
	if ok:
		global_position = Vector3(np.x, 0.0, np.z)
	speed = move_toward(speed, spd if ok else 0.0, 14.0 * delta)
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), minf(delta * 8.0, 1.0))


func _follow(spd: float, delta: float) -> void:
	if _wps.is_empty():
		speed = move_toward(speed, 0.0, 12.0 * delta)
		return
	var tgt: Vector3 = _wps[0]
	var d := tgt - global_position
	d.y = 0.0
	if d.length() < 0.5:
		_wps.pop_front()
		return
	_step_to(tgt, spd, delta)


func _ai(delta: float) -> void:
	if level == null or _astar == null:
		speed = move_toward(speed, 0.0, 10.0 * delta)
		return
	if is_monster and has_goal:
		_chase(delta)
	else:
		_wander(delta)


func _chase(delta: float) -> void:
	var me := global_position
	var flat := Vector3(goal_pos.x, 0.0, goal_pos.z)
	var dist := Vector2(goal_pos.x - me.x, goal_pos.z - me.z).length()
	if dist < 14.0 and _los(me, flat):
		_wps.clear()
		_step_to(flat, CHASE_SPEED, delta)
		return
	_repath -= delta
	if _repath <= 0.0 or _wps.is_empty():
		_repath = 0.35
		_set_path(_cell_of(goal_pos))
	_follow(CHASE_SPEED, delta)


func _wander(delta: float) -> void:
	if has_goal and not is_monster:
		if Vector2(goal_pos.x - global_position.x, goal_pos.z - global_position.z).length() < 8.0:
			_repath -= delta
			if _repath <= 0.0 or _wps.is_empty():
				_repath = 0.8
				_flee(goal_pos)
			_follow(FLEE_SPEED, delta)
			return
	if _wps.is_empty():
		speed = move_toward(speed, 0.0, 12.0 * delta)
		_wait -= delta
		if _wait <= 0.0:
			_wait = _rng.randf_range(1.0, 3.5)
			_pick_wander()
		return
	_follow(WALK_SPEED, delta)


func _pick_wander() -> void:
	var me := _cell_of(global_position)
	for _i in 10:
		var c := Vector2i(me.x + _rng.randi_range(-7, 7), me.y + _rng.randi_range(-7, 7))
		if c != me and level.is_open(c.x, c.y) and _set_path(c):
			return


func _flee(from: Vector3) -> void:
	var me := _cell_of(global_position)
	var best := Vector2i(-1, -1)
	var best_d := -1.0
	for _i in 12:
		var c := Vector2i(me.x + _rng.randi_range(-10, 10), me.y + _rng.randi_range(-10, 10))
		if not level.is_open(c.x, c.y):
			continue
		var dd := _center_of(c).distance_to(from)
		if dd > best_d:
			best_d = dd
			best = c
	if best.x >= 0:
		_set_path(best)


# ======================================================================
#  Animação: anda de mão em mão, cabeça olha para você, pisca
# ======================================================================
# referencial de um osso: origem em a, eixo Y de a até b (esticado por stretch)
func _frame(a: Vector3, b: Vector3, side: float, stretch: float = 1.0) -> Transform3D:
	var y := b - a
	if y.length() < 0.001:
		return Transform3D(Basis.IDENTITY, a)
	y = y.normalized()
	var ref := Vector3(side, 0.0, 0.0)
	if absf(y.dot(ref)) > 0.95:
		ref = Vector3.BACK
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x, y * stretch, z), a)


# põe um osso do esqueleto no referencial dado (stretch estica o osso no sentido do comprimento)
func _pose_bone(bone_name: String, frame: Transform3D, stretch: float) -> void:
	if skel == null or not bones.has(bone_name):
		return
	var b: int = bones[bone_name]
	skel.set_bone_pose_position(b, frame.origin)
	skel.set_bone_pose_rotation(b, frame.basis.orthonormalized().get_rotation_quaternion())
	skel.set_bone_pose_scale(b, Vector3(1.0, stretch, 1.0))


# braço de dois ossos: devolve [cotovelo, pulso]
func _ik(s: Vector3, t: Vector3, pole: Vector3) -> Array:
	var d := t - s
	var dist := clampf(d.length(), 0.2, UPPER + FORE - 0.002)
	var dir := d.normalized()
	var cos_a := (UPPER * UPPER + dist * dist - FORE * FORE) / (2.0 * UPPER * dist)
	var ang := acos(clampf(cos_a, -1.0, 1.0))
	var p := (pole - dir * pole.dot(dir)).normalized()
	var elbow := s + dir * (cos(ang) * UPPER) + p * (sin(ang) * UPPER)
	return [elbow, s + dir * dist]


func _animate(delta: float) -> void:
	var mv := clampf(speed / 1.6, 0.0, 1.0)
	phase = fposmod(phase + delta * minf(speed * 0.9, 3.4), 1.0)
	var sw := sin(phase * TAU)
	var bob := -cos(phase * TAU * 2.0) * 0.025 * mv
	torso.position = Vector3(sw * 0.02 * mv, BODY_Y + bob + sin(_t * 2.2) * 0.006, 0.0)
	torso.rotation = Vector3(LEAN + sin(_t * 1.3) * 0.02, 0.0, sw * 0.07 * mv)
	var tinv := torso.transform.affine_inverse()
	var real := hand_targets.size() == 2

	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		if (_removed & (R_ARM_L if i == 0 else R_ARM_R)) != 0:
			continue   # braço arrancado: os ossos ficam parados na pose de repouso
		var f := fposmod(phase + (0.0 if i == 0 else 0.5), 1.0)
		var z := -0.1
		var lift := 0.0
		if mv > 0.01:
			var zz: float
			if f < DUTY:
				zz = lerpf(-STRIDE, STRIDE, f / DUTY)          # mão no chão, o corpo passa por cima
			else:
				var t := smoothstep(0.0, 1.0, (f - DUTY) / (1.0 - DUTY))
				zz = lerpf(STRIDE, -STRIDE, t)                  # mão no ar, voltando para a frente
				lift = sin(t * PI)
			z = lerpf(-0.1, -0.1 + zz, mv)
		var sh := Vector3(side * SHOULDER.x, SHOULDER.y, SHOULDER.z)
		var wrist := tinv * Vector3(side * 0.34, WRIST_H + lift * 0.3 * mv, z)
		if real:
			# mão de verdade: o meio da mão fica em cima do ponto que o jogador está segurando
			var tl: Vector3 = tinv * to_local(hand_targets[i])
			wrist = tl - (tl - sh).normalized() * HAND_REACH
		var res := _ik(sh, wrist, Vector3(side, 0.3, 0.75))
		var elbow: Vector3 = res[0]
		var wr: Vector3 = res[1]
		var stretch := 1.0
		var far := sh.distance_to(wrist)
		if real and far > UPPER + FORE - 0.002:   # braço estica até a mão
			stretch = far / (UPPER + FORE)
			elbow = sh.lerp(wrist, UPPER / (UPPER + FORE))
			wr = wrist
		var fu := _frame(sh, elbow, side, stretch)
		_pose_bone("up_l" if i == 0 else "up_r", _frame(sh, elbow, side), stretch)
		_pose_bone("fore_l" if i == 0 else "fore_r", _frame(elbow, wr, side), stretch)
		if sleeves.size() == 2:
			sleeves[i].transform = fu

	# cabeça olha para o alvo (ou passeia o olhar)
	var want_yaw := sin(_t * 0.6 + _seed) * 0.4
	var want_pitch := 0.0
	if puppet:
		want_yaw = 0.0
		want_pitch = clampf(look_pitch, -0.8, 0.8)
	elif has_goal:
		var to := goal_pos + Vector3(0.0, 1.2, 0.0) - head.global_position
		if to.length() < 14.0:
			var loc := global_transform.basis.inverse() * to
			want_yaw = clampf(atan2(-loc.x, -loc.z), -0.8, 0.8)
			want_pitch = clampf(atan2(loc.y, Vector2(loc.x, loc.z).length()), -0.5, 0.6)
	if is_local:
		want_yaw = 0.0   # em terceira pessoa a cabeça olha para a frente
		want_pitch = 0.0
	var k := minf(delta * 6.0, 1.0)
	_head_yaw = lerp_angle(_head_yaw, want_yaw, k)
	_head_pitch = lerpf(_head_pitch, clampf(want_pitch, -0.7, 0.7) - LEAN, k)
	var hb := Basis.from_euler(Vector3(_head_pitch, _head_yaw, 0.0))
	head.basis = hb
	if skel != null and bones.has("head"):
		var hs := 0.01 if (is_local and first_person) else 1.0   # no seu próprio corpo a cabeça encolhe (some)
		skel.set_bone_pose_position(bones["head"], NECK)
		skel.set_bone_pose_rotation(bones["head"], hb.get_rotation_quaternion())
		skel.set_bone_pose_scale(bones["head"], Vector3(hs, hs, hs))

	# piscar
	_blink -= delta
	var closed := false
	if _blink < 0.0:
		closed = true
		if _blink < -0.13:
			_blink = _rng.randf_range(1.8, 5.0)
			closed = false
	if closed != _blink_on:
		_blink_on = closed
		mat.set_shader_parameter("blink", 1.0 if closed else 0.0)

	# luz vermelha do pegador piscando
	if is_monster:
		glow.light_energy = 1.4 + sin(_t * 18.0) * 0.25 + randf() * 0.2
