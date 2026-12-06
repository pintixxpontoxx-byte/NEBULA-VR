extends Node3D

const Cfg = preload("res://settings.gd")
const MonkeyScript = preload("res://monkey.gd")
# Cantinho sem pegador para escolher a roupa. Quem está na sala online aparece junto.

const SPOTS: Array[Vector3] = [
	Vector3(-1.2, 0, -0.5), Vector3(-2.4, 0, -0.9), Vector3(-0.6, 0, -1.7), Vector3(-1.8, 0, -1.9),
	Vector3(-3.2, 0, -0.2), Vector3(-3.2, 0, -1.8), Vector3(0.6, 0, -1.8),
]

var cam: Camera3D
var monkeys := {}   # id -> Monkey
var looks := {}     # id -> texto da roupa (para só refazer quem mudou)


func _ready() -> void:
	_block(Vector3(0, -0.1, 0), Vector3(14, 0.2, 7), Color(0.35, 0.2, 0.1))        # chão
	_block(Vector3(0, 1.8, -2.8), Vector3(14, 3.8, 0.2), Color(0.15, 0.35, 0.45))  # parede
	_block(Vector3(0, 0.01, 0), Vector3(1.4, 0.02, 1.2), Color(0.7, 0.1, 0.1))     # tapete
	var light := OmniLight3D.new()
	light.position = Vector3(0.3, 2.6, 1.6)
	light.omni_range = 8.0
	light.light_energy = 1.2
	add_child(light)
	cam = Camera3D.new()
	cam.position = Vector3(0.9, 1.35, 3.0)
	cam.rotation.x = -0.08
	cam.fov = 60.0
	add_child(cam)


func _block(pos: Vector3, size: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)


func refresh(people: Dictionary, me: int) -> void:
	for id in monkeys.keys():
		if not people.has(id):
			monkeys[id].queue_free()
			monkeys.erase(id)
			looks.erase(id)
	var spot := 0
	for id in people:
		var info: Dictionary = people[id]
		var look := str(info)
		if looks.get(id, "") != look:
			if monkeys.has(id):
				monkeys[id].queue_free()
			var c := clampi(info.color, 0, Cfg.COLORS.size() - 1)
			var m := MonkeyScript.new()
			m.fur_color = Cfg.COLORS[c]
			m.nick = info.nick
			m.set_outfit(info.outfit)
			add_child(m)
			m.rotation.y = PI   # de frente para a câmera
			monkeys[id] = m
			looks[id] = look
		if id == me:
			monkeys[id].position = Vector3.ZERO
		else:
			monkeys[id].position = SPOTS[spot % SPOTS.size()]
			spot += 1
