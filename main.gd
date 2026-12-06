extends Node3D

const Cfg = preload("res://settings.gd")
const NetScript = preload("res://net.gd")
const MonkeyScript = preload("res://monkey.gd")
const BackroomsScript = preload("res://backrooms.gd")
const UIScript = preload("res://game_ui.gd")
const LobbyScript = preload("res://lobby.gd")
const VoiceScript = preload("res://voice.gd")
const SandboxScript = preload("res://sandbox.gd")
const MountainScript = preload("res://mountain.gd")

const ROUND_TIME := 120.0
const SANDBOX_POS := Vector3(400.0, 0.0, 400.0)   # arena de testes: longe do mapa e do lobby
# --- Modos de jogo ---
const MODE_TAG := 0       # pega-pega
const MODE_HIDE := 1      # esconde-esconde
const MODE_KOTH := 2      # rei da colina
const HIDE_TIME := 15.0   # esconde-esconde: o pegador fica vendado e parado esse tempo
const HIDE_ROUND := 135.0 # esconde-esconde: 15 s para se esconder + 120 s de caçada
const KOTH_TIME := 240.0  # rei da colina: tempo máximo da rodada
const HILL_TIME := 10.0   # rei da colina: segundos na zona sem ser agarrado
const SANDBOX_MONKEYS := 9                          # macacos parados na arena
const THIRD_DIST := 2.4   # distância da câmera em terceira pessoa
const SPAWN_SYNC := 2.0   # nos primeiros segundos (contagem) o dono da sala confirma onde cada um nasceu
const LASER_EVERY := 20.0     # de quantos em quantos segundos vem a visão laser
const LASER_TIME := 2.0       # quanto tempo ela dura
const JUMP_SOUND := "res://pulo.wav"   # som de sair do chão
const AIR_ON := 0.18          # pés acima disso = saiu do chão
const AIR_OFF := 0.06         # pés abaixo disso = voltou ao chão

# --- Agarrar e jogar (só jogadores pegadores) ---
const FREE := 0
const HELD := 1
const FLYING := 2
const DEAD := 3
const GRAB_RANGE := 2.2
const HOLD_MAX := 4.0         # depois disso a pessoa escapa
const THROW_SPEED := 16.0
const THROW_GRAVITY := 9.0
const KILL_SPEED := 5.0       # velocidade mínima na parede para matar
const DEAD_TIME := 2.0
const RIP_COOLDOWN := 0.5     # tempo entre um arranque e outro
const GORE_HEAL := 15.0       # braço arrancado volta depois disso (cabeça e meio só voltam ao renascer)
const GORE_DEAD_EXTRA := 4.0  # quem foi partido demora mais para renascer (dá para ver o estrago)

# --- Olhar ---
const GYRO_YAW_SIGN := 1.0    # se o olhar sair invertido, troque para -1.0
const GYRO_PITCH_SIGN := 1.0
const GYRO_BASE := 2.0
const MOUSE_BASE := 0.003
const LOOK_SPEED := 2.8       # analógico no modo "andar"

# --- VR Box (tela dividida) ---
const IPD := 0.064            # distância entre os olhos, em metros
const EYE_FOV := 95.0
const LENS_SHADER := """
shader_type canvas_item;
uniform float k = 0.45;
uniform vec4 tint = vec4(0.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 s = p * (1.0 + k * dot(p, p)) / (1.0 + k);
	float edge = max(abs(s.x), abs(s.y));
	float a = 1.0 - smoothstep(0.99, 1.0, edge);
	vec3 col = texture(TEXTURE, clamp(s * 0.5 + 0.5, 0.0, 1.0)).rgb;
	col = mix(col, tint.rgb, tint.a);
	COLOR = vec4(col * a, 1.0);
}
"""

# --- Modo andar ---
const WALK_SPEED := 5.2
const WALK_JUMP := 6.5

# --- Pega-pega ---
const MAX_ENTS := 8
const TAGGER_BOOST := 1.1     # o pegador é um pouco mais rápido
const CATCH_DIST := 1.1
const HAND_CATCH := 0.65
const TAG_COOLDOWN := 2.0     # quem foi pego espera isso antes de pegar
const FEET := 0.8             # do centro do corpo até os pés
const SEND_EVERY := 0.05
const RENDER_SCALE: Array[float] = [0.7, 0.85, 1.0, 1.0]
const BOT_NICKS: Array[String] = ["BANANINHA", "MACACO_BR", "PRIMATA", "COCO_YT", "JUNGLE", "TREPA", "PREGO"]

# --- Braços (estilo Gorilla Tag) ---
const SHOULDER := Vector3(0.3, 0.2, 0.0)  # ombro em relação ao centro do corpo
const REACH := 1.4        # alcance horizontal da mão
const ARM_DOWN := 0.88    # mão no nível do chão com o analógico parado
const HAND_R := 0.12
const LIFT := 0.4         # quanto a mão sobe quando volta para a frente
const MAX_SPEED := 18.0   # velocidade máxima ao empurrar
const PUSH_GAIN := 2.2    # força dos braços: maior = empurra mais forte
const GRAVITY := 14.0

# --- Pulo: levante os DOIS braços bem alto (analógicos todo para cima) e bata no chão ---
const RAISE := 2.2        # quanto a mão sobe com o analógico todo para cima
const ARM_SPEED := 18.0   # velocidade máxima do braço (m/s)
const SLAM_MIN := 4.0     # velocidade mínima da batida para contar como pulo
const SLAM_GAIN := 1.3    # força do pulo: maior = pula mais alto
const JUMP_MAX := 13.0

@onready var ui: UIScript = $GameUI
@onready var level: BackroomsScript = $Backrooms
@onready var cam: Camera3D = $Camera3D


# Analógico virtual: uma metade da tela cada (esquerda = mão esquerda)
class VStick extends Control:
	signal tapped
	const RADIUS := 110.0
	var _down_ms := 0
	var _moved := 0.0
	var value := Vector2.ZERO
	var show_hint := true
	var _idx := -1
	var _center := Vector2.ZERO

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed and _idx == -1:
				_idx = e.index
				_center = e.position
				value = Vector2.ZERO
				_down_ms = Time.get_ticks_msec()
				_moved = 0.0
			elif not e.pressed and e.index == _idx:
				_idx = -1
				value = Vector2.ZERO
				if Time.get_ticks_msec() - _down_ms < 220 and _moved < 0.2:
					tapped.emit()
			queue_redraw()
		elif e is InputEventScreenDrag and e.index == _idx:
			value = ((e.position - _center) / RADIUS).limit_length(1.0)
			_moved = maxf(_moved, value.length())
			queue_redraw()

	func reset() -> void:
		_idx = -1
		value = Vector2.ZERO
		queue_redraw()

	func _draw() -> void:
		if _idx == -1 and not show_hint:
			return
		var c := _center if _idx != -1 else Vector2(size.x * 0.5, size.y * 0.72)
		draw_arc(c, RADIUS, 0.0, TAU, 48, Color(1, 1, 0.6, 0.35), 4.0)
		draw_circle(c + value * RADIUS, 38.0, Color(1, 1, 0.6, 0.5))


var net: NetScript
var voice: VoiceScript
var lobby: LobbyScript
var mountain: MountainScript   # só existe no rei da colina
var mode := MODE_TAG
var round_time := ROUND_TIME
var _was_hiding := false
var sandbox: SandboxScript   # só existe enquanto você está no sandbox
var _last_me := ""
var ents := {}          # id -> dados de cada macaco (bots têm id negativo)
var in_round := false   # contagem + partida
var playing := false
var countdown := 0.0
var time_left := ROUND_TIME
var round_t := 0.0   # segundos desde o começo da rodada (o dono da sala manda nas posições iniciais)
var send_t := 0.0
var yaw := 0.0
var pitch := 0.0
var player: CharacterBody3D
var vel := Vector3.ZERO
var jump_wanted := false
var walk_phase := 0.0
var wave := 0            # só jogando sozinho: cada vitória traz mais bots
var _caught_t := 0.0     # em que segundo você foi pego

var stick_layer: CanvasLayer
var sticks: Array[VStick] = []
var lift: Array[float] = [0.0, 0.0]
var prev_stick: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var prev_local: Array[Vector3] = [Vector3(0, -ARM_DOWN, 0), Vector3(0, -ARM_DOWN, 0)]
var hand_local: Array[Vector3] = [Vector3(0, -ARM_DOWN, 0), Vector3(0, -ARM_DOWN, 0)]
var hand_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_contact: Array[bool] = [false, false]
var raised_t: Array[float] = [0.0, 0.0]
var down_v: Array[float] = [0.0, 0.0]

var flashlight: SpotLight3D
var vr_layer: CanvasLayer
var eye_cams: Array[Camera3D] = []
var ui_vp: SubViewport
var eye_boxes: Array[Control] = []
var vr_line: ColorRect
var lens_mat: ShaderMaterial
var jump_sound: AudioStream
var my_jump: AudioStreamPlayer
var _rt_down := false
var _my_last_st := 0
var laser_on := false
var laser_left := 0.0
var laser_cycle := 0
var my_beams: Array[MeshInstance3D] = []


func _ready() -> void:
	Cfg.load_file()
	if OS.has_feature("web"):   # celular no navegador: sem teto (acompanha a tela, 60/90/120), física estável a 60
		Engine.max_fps = 0
		Engine.physics_ticks_per_second = 60
		Engine.max_physics_steps_per_frame = 2
	net = NetScript.new()
	net.name = "Net"   # o mesmo caminho em todos os aparelhos
	add_child(net)
	voice = VoiceScript.new()
	voice.name = "Voice"
	voice.net = net
	add_child(voice)
	voice.status.connect(ui.set_status)
	ui.lobby_pressed.connect(_open_lobby)
	ui.sandbox_pressed.connect(_open_sandbox)
	ui.sandbox_it_pressed.connect(_sandbox_it)
	ui.sandbox_reset_pressed.connect(_sandbox_reset)
	_make_player(level.get_spawn(0))
	_build_sticks()
	flashlight = SpotLight3D.new()
	flashlight.light_color = Color(1.0, 0.95, 0.85)
	flashlight.light_energy = 2.0
	flashlight.spot_range = 18.0
	flashlight.spot_angle = 35.0
	cam.add_child(flashlight)
	if ResourceLoader.exists(JUMP_SOUND):
		jump_sound = load(JUMP_SOUND)
	else:
		push_warning("Falta o arquivo pulo.wav em res://")
	my_jump = AudioStreamPlayer.new()
	my_jump.stream = jump_sound
	add_child(my_jump)
	var ear := AudioListener3D.new()   # para ouvir os outros também no VR
	cam.add_child(ear)
	ear.make_current()
	for sd: float in [-1.0, 1.0]:   # os seus lasers saem de perto dos olhos
		var beam := MonkeyScript.make_beam(Vector3(sd * 0.1, -0.12, -0.35), false)
		beam.visible = false
		cam.add_child(beam)
		my_beams.append(beam)

	net.status.connect(ui.set_status)
	net.lobby_changed.connect(_on_lobby)
	net.dropped.connect(_on_dropped)
	net.round_started.connect(_on_round_started)
	net.state_received.connect(_on_state)
	net.snapshot_received.connect(_on_snapshot)
	net.tagged.connect(_on_tagged)
	net.player_left.connect(_on_player_left)
	net.round_ended.connect(_on_round_ended)
	net.action_received.connect(_on_action)
	net.died.connect(_on_died)
	net.hill_won.connect(_on_hill_won)
	net.rip_received.connect(_on_rip)
	net.gored.connect(_on_gore)

	ui.play_pressed.connect(_host_start)
	ui.quit_pressed.connect(_quit)
	ui.leave_pressed.connect(_quit)
	ui.host_pressed.connect(net.host)
	ui.join_pressed.connect(net.join)
	ui.settings_changed.connect(_apply_settings)
	ui.rip_pressed.connect(_rip_pressed)
	ui.menu_shown.connect(_end_view)
	ui.recenter_pressed.connect(_recenter)
	ui.grab_pressed.connect(_grab_pressed)
	get_viewport().size_changed.connect(_layout_eyes)
	_apply_settings()


func _third() -> bool:
	return bool(Cfg.data.get("third", false)) and vr_layer == null


# câmera atrás do macaco (gira em volta da cabeça e não atravessa paredes)
func _update_third_cam() -> void:
	var b := player.global_transform.basis
	var piv := Vector3(0.0, cam.position.y - 0.1, 0.0)
	var want := piv + Basis(Vector3.RIGHT, pitch) * Vector3(0.0, 0.0, THIRD_DIST)
	var from := player.global_position + b * piv
	var to := player.global_position + b * want
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var back := (from - to).normalized()
		var p: Vector3 = hit.position + back * 0.2
		want = piv + (want - piv).normalized() * maxf(from.distance_to(p), 0.3)
	cam.position = want


func _recenter() -> void:
	yaw = 0.0
	pitch = 0.0


func _apply_settings() -> void:
	var r: int = Cfg.data.realism
	level.apply_realism(r)
	flashlight.visible = r >= 2
	get_viewport().scaling_3d_scale = RENDER_SCALE[r]
	get_viewport().msaa_3d = _msaa(r)
	voice.set_enabled(Cfg.data.mic)
	if in_round and ents.has(net.my_id()):
		ents[net.my_id()].node.set_first_person(not _third())
	_hands_prep()
	var mine := str(Cfg.me())
	if mine != _last_me:
		_last_me = mine
		net.update_me()
	_refresh_lobby()


func _msaa(r: int) -> Viewport.MSAA:
	if r == 0:
		return Viewport.MSAA_DISABLED
	return Viewport.MSAA_4X if r == 3 else Viewport.MSAA_2X


# ---------- Sala e partida ----------

func _open_lobby() -> void:
	if in_round:
		return
	if lobby == null:
		lobby = LobbyScript.new()
		lobby.position = Vector3(-60.0, 0.0, -60.0)   # longe do mapa
		add_child(lobby)
	_refresh_lobby()
	lobby.cam.make_current()
	ui.show_lobby()


func _refresh_lobby() -> void:
	if lobby == null:
		return
	var people := net.players.duplicate()
	people[net.my_id()] = Cfg.me()
	lobby.refresh(people, net.my_id())


func _close_lobby() -> void:
	if lobby:
		lobby.queue_free()
		lobby = null
		cam.make_current()


# ---------- Sandbox (arena de testes) ----------

func _home() -> Vector3:
	if sandbox != null:
		return sandbox.player_spawn()
	if mountain != null:
		return mountain.spawn_points[0]
	return level.get_spawn(0)


func _spawns() -> Array:
	return mountain.spawn_points if mountain != null else level.spawn_points


# ambiente (céu, névoa, luz) da arena em que você está; null = Backrooms
func _arena_env() -> Environment:
	if sandbox != null:
		return sandbox.environment
	if mountain != null:
		return mountain.environment
	return null


func _make_mountain() -> void:
	mountain = MountainScript.new()
	mountain.position = MountainScript.WORLD_POS
	add_child(mountain)
	cam.environment = _arena_env()


func _free_mountain() -> void:
	if mountain == null:
		return
	mountain.queue_free()
	mountain = null
	cam.environment = _arena_env()


func _open_sandbox() -> void:
	if in_round:
		return
	if not net.is_host():
		ui.lobby_note.text = "Só o dono da sala abre o sandbox."
		return
	# todo mundo da sala entra junto (sozinho, só você) + macacos parados para agarrar
	var humans: Array = []
	if net.online:
		for id in net.players:
			var info: Dictionary = net.players[id]
			humans.append({"id": id, "nick": info.nick, "color": info.color, "outfit": info.outfit, "bot": false})
	else:
		var me := Cfg.me()
		me.merge({"id": 1, "bot": false})
		humans.append(me)
	var roster: Array = []
	for i in humans.size():
		var h: Dictionary = humans[i]
		h["spawn"] = SandboxScript.spawn_at(SANDBOX_POS, i, humans.size())
		roster.append(h)
	for i in SANDBOX_MONKEYS:
		var color := (int(Cfg.data.color) + 1 + i) % Cfg.COLORS.size()
		var outfit := [Cfg.HATS[color], randi() % 3, randi() % 3, randi() % 6, randi() % 3]
		roster.append({"id": -(i + 1), "nick": BOT_NICKS[i % BOT_NICKS.size()], "color": color,
			"outfit": outfit, "bot": true, "spawn": SandboxScript.monkey_at(SANDBOX_POS, i)})
	for r in roster:
		r["mode"] = MODE_TAG
		r["it"] = false
		r["sandbox"] = true
	net.send_start(roster)


func _free_sandbox() -> void:
	if sandbox == null:
		return
	sandbox.queue_free()
	sandbox = null
	cam.environment = _arena_env()
	ui.sandbox_box.hide()


func _sandbox_it() -> void:
	if sandbox == null or not in_round or not ents.has(net.my_id()):
		return
	var e: Dictionary = ents[net.my_id()]
	if e.it:
		return
	e.it = true
	e.node.make_monster()
	ui.set_role(true)
	ui.toast("VOCÊ É O PEGADOR!\nChegue perto de um macaco e toque à esquerda (B, RT ou E) para agarrar.\nToque de novo para jogar!")


func _sandbox_reset() -> void:
	if sandbox == null or not net.is_host():
		return
	_stop_round()
	_open_sandbox()


func _on_lobby() -> void:
	_refresh_lobby()
	var names: Array[String] = []
	for id in net.players:
		names.append(str(net.players[id].nick))
	var list := "Jogadores (%d): %s" % [names.size(), ", ".join(names)]
	if net.is_host():
		ui.set_lobby("CÓDIGO DA SALA: %s\n(ou IP: %s)\n%s" % [NetScript.code, NetScript.local_ip(), list], true)
	else:
		ui.set_lobby("CONECTADO · espere o dono começar\n%s" % list, false)


func _quit() -> void:
	wave = 0
	if _hands_on:
		_hands_on = false
		JavaScriptBridge.eval("window.NBH_stop&&window.NBH_stop()", true)
	net.leave()
	_stop_round()
	ui.set_lobby("", true)
	ui.show_menu()


func _on_dropped(text: String) -> void:
	net.leave()
	_stop_round()
	ui.set_lobby(text, true)
	ui.show_menu()


func _stop_round() -> void:
	in_round = false
	playing = false
	_clear_ents()
	_free_sandbox()
	_free_mountain()


func _end_view() -> void:
	_close_lobby()
	_set_vr(false)
	if stick_layer:
		stick_layer.visible = false


func _set_laser(on: bool) -> void:
	if not on:
		laser_left = 0.0
	if on == laser_on:
		return
	laser_on = on
	for beam in my_beams:
		beam.visible = on
	for id in ents:
		ents[id].node.set_laser(on)
	if on:
		ui.laser_flash(LASER_TIME)
	else:
		ui.stop_laser()
		if lens_mat:
			lens_mat.set_shader_parameter("tint", Color(0, 0, 0, 0))


# o horário vem do dono da sala, então todos ganham a visão juntos
func _update_laser(delta: float) -> void:
	var cycle := int((round_time - time_left) / LASER_EVERY)
	if cycle > laser_cycle and time_left > 0.0:
		laser_cycle = cycle
		laser_left = LASER_TIME
		_set_laser(true)
	elif laser_on:
		laser_left -= delta
		if laser_left <= 0.0:
			_set_laser(false)
	if lens_mat and laser_on:
		lens_mat.set_shader_parameter("tint", ui.laser_rect.color)


# toca o som quando um macaco sai do chão (o seu e o dos outros)
func _jump_sounds() -> void:
	for id in ents:
		var e: Dictionary = ents[id]
		var y: float = e.pos.y
		if not e.air and y > AIR_ON:
			e.air = true
			if jump_sound == null:
				continue
			if id == net.my_id():
				my_jump.play()
			else:
				var snd := AudioStreamPlayer3D.new()   # vem da direção do macaco
				snd.stream = jump_sound
				snd.unit_size = 6.0
				snd.max_distance = 30.0
				e.node.add_child(snd)
				snd.finished.connect(snd.queue_free)
				snd.play()
		elif e.air and y < AIR_OFF:
			e.air = false


func _clear_ents() -> void:
	_set_laser(false)
	get_tree().call_group("gore", "queue_free")
	ui.set_holding(false)
	for id in ents:
		ents[id].node.queue_free()
	ents.clear()


# só o dono da sala (ou você, sozinho) sorteia a partida
func _host_start() -> void:
	if in_round or not net.is_host():
		return
	var roster := []
	if net.online:
		for id in net.players:
			var info: Dictionary = net.players[id]
			roster.append({"id": id, "nick": info.nick, "color": info.color, "outfit": info.outfit, "bot": false})
	else:
		var solo := Cfg.me()
		solo.merge({"id": 1, "bot": false})
		roster.append(solo)
	var mode_pick := clampi(int(Cfg.data.get("mode", 0)), 0, 2)
	var humans := roster.size()
	var extra := 0 if net.online else wave
	var bots := mini(int(Cfg.data.bots) + extra, MAX_ENTS - humans)
	if mode_pick == MODE_KOTH:   # na colina os bots são só macacos parados para agarrar
		bots = 0 if net.online else mini(bots, 3)
	if humans + bots < 2:
		bots = 1
	for i in bots:
		var color: int = (int(Cfg.data.color) + 1 + i) % Cfg.COLORS.size()
		var outfit := [Cfg.HATS[color], randi() % 3, randi() % 3, randi() % 6, randi() % 3]
		roster.append({"id": -(i + 1), "nick": BOT_NICKS[i % BOT_NICKS.size()], "color": color, "outfit": outfit, "bot": true})
	for r in roster:
		r["mode"] = mode_pick
	if mode_pick == MODE_KOTH:   # ninguém é pegador; cada um nasce num ponto do círculo
		for i in roster.size():
			roster[i]["it"] = false
			roster[i]["spawn"] = MountainScript.ring_point(i, roster.size())
		net.send_start(roster)
		return
	# sozinho, um bot começa pegando; com amigos, sorteia qualquer um
	var pick := randi_range(1, roster.size() - 1) if humans == 1 else randi_range(0, roster.size() - 1)
	# cada um nasce num ponto DIFERENTE: pega os pontos mais espalhados do mapa e embaralha
	var pts: Array = level.spawn_points.duplicate()
	var slots: Array = pts.slice(0, mini(roster.size(), pts.size()))
	slots.shuffle()
	# o pegador nasce no ponto mais longe dos outros
	var it_slot := 0
	var it_best := -1.0
	for k in slots.size():
		var sum := 0.0
		for o in slots.size():
			sum += slots[k].distance_to(slots[o])
		if sum > it_best:
			it_best = sum
			it_slot = k
	var order: Array = []
	for k in slots.size():
		if k != it_slot:
			order.append(slots[k])
	for i in roster.size():
		roster[i]["it"] = i == pick
		var sp: Vector3
		if i == pick:
			sp = slots[it_slot]
		elif not order.is_empty():
			sp = order.pop_back()
		else:
			sp = slots[i % slots.size()] + Vector3(0.5 * float(i), 0.0, 0.0)   # sem ponto sobrando
		roster[i]["spawn"] = sp
	net.send_start(roster)


func _on_round_started(roster: Array) -> void:
	_close_lobby()
	_clear_ents()
	mode = int(roster[0].get("mode", MODE_TAG)) if not roster.is_empty() else MODE_TAG
	round_time = [ROUND_TIME, HIDE_ROUND, KOTH_TIME][clampi(mode, 0, 2)]
	_free_mountain()
	var is_sandbox := not roster.is_empty() and bool(roster[0].get("sandbox", false))
	if is_sandbox:
		if sandbox == null:
			sandbox = SandboxScript.new()
			sandbox.position = SANDBOX_POS
			add_child(sandbox)
			cam.environment = sandbox.environment
	else:
		_free_sandbox()
	if mode == MODE_KOTH:
		_make_mountain()
	var me := net.my_id()
	MonkeyScript.set_fur(Cfg.FUR[Cfg.data.realism])
	for r in roster:
		var id: int = r.id
		var mine := id == me
		var c := clampi(r.color, 0, Cfg.COLORS.size() - 1)
		var m := MonkeyScript.new()
		m.fur_color = Cfg.COLORS[c]
		m.set_outfit(r.outfit)
		m.nick = r.nick
		m.is_local = mine
		m.first_person = not _third()
		m.puppet = not mine and (not r.bot or not net.is_host())
		m.glow_allowed = not mine and Cfg.data.realism >= 1
		add_child(m)
		var sp: Vector3 = r.spawn
		var feet := Vector3(sp.x, 0.0, sp.z)
		m.place(feet)
		ents[id] = {"node": m, "nick": r.nick, "bot": r.bot, "it": r.it, "cool": 0.0,
			"pos": feet, "yaw": 0.0, "pitch": 0.0, "hands": [], "air": false,
			"st": FREE, "holder": 0, "t": 0.0, "fv": Vector3.ZERO, "hill": 0.0,
			"gore": 0, "gore_t": 0.0, "rip_t": 0.0}
		if r.it:
			m.make_monster()
		if mine:
			player.global_position = Vector3(sp.x, 0.9, sp.z)
			if mode == MODE_KOTH:   # nasce olhando para a montanha
				var d := MountainScript.WORLD_POS - sp
				yaw = atan2(-d.x, -d.z)
				pitch = 0.15
	if not ents.has(me):
		_clear_ents()
		return
	vel = Vector3.ZERO
	jump_wanted = false
	for i in 2:
		lift[i] = 0.0
		raised_t[i] = 0.0
		down_v[i] = 0.0
		prev_stick[i] = Vector2.ZERO
		prev_local[i] = Vector3(0, -ARM_DOWN, 0)
		hand_local[i] = prev_local[i]
		hand_contact[i] = false
		sticks[i].reset()
	in_round = true
	playing = false
	round_t = 0.0
	countdown = 3.0
	time_left = round_time
	laser_cycle = 0
	_set_vr(bool(Cfg.data.vr) and sandbox == null)   # no sandbox os botões precisam de toque, então sem VR
	stick_layer.visible = not _hands_mode()
	ui.start_countdown()
	ui.set_time(time_left)
	ui.set_role(ents[me].it)
	ui.set_mode(mode)
	_my_last_st = FREE
	_caught_t = 0.0
	if ents[me].it:
		ui.toast("VOCÊ É O PEGADOR!\nToque à esquerda (B ou RT) para agarrar")
	elif not bool(Cfg.data.get("tutorial", false)):
		Cfg.put("tutorial", true)
		Cfg.save_file()
		ui.toast("DICA: cada analógico move um braço.\nEmpurre o chão com as mãos para correr.\nLevante os 2 braços e bata no chão para pular!")
	elif wave > 0 and not net.online:
		ui.toast("ONDA %d · %d macacos atrás de você" % [wave + 1, ents.size() - 1])
	if mode == MODE_KOTH:
		ui.toast("REI DA COLINA!\nSuba a montanha e fique %d s na zona dourada sem ser agarrado.\nTodo mundo pode agarrar e jogar!" % int(HILL_TIME))
	elif mode == MODE_HIDE:
		ui.toast("ESCONDE-ESCONDE!\nO pegador fica vendado por %d s. Esconda-se!" % int(HIDE_TIME))
	_was_hiding = mode == MODE_HIDE
	_update_alive()
	if sandbox != null:
		for id in ents:
			ents[id]["home"] = ents[id].pos
			if id != me and ents[id].bot:   # macacos parados, de frente para você
				ents[id].yaw = PI
				ents[id].node.rotation.y = PI
		countdown = 0.5
		ui.start_sandbox()
		ui.toast("SANDBOX\nTodo mundo pode agarrar e jogar.\nSegurando alguém: arranque braço, cabeça ou parta ao meio!")


func _count(it: bool) -> int:
	var n := 0
	for id in ents:
		if ents[id].it == it:
			n += 1
	return n


func _update_alive() -> void:
	ui.set_alive(_count(false), ents.size())


func _on_tagged(id: int, by: int) -> void:
	if not in_round or not ents.has(id) or ents[id].it:
		return
	ents[id].it = true
	ents[id].cool = TAG_COOLDOWN
	ents[id].node.make_monster()
	_update_alive()
	if id == net.my_id():
		_caught_t = round_time - time_left
		ui.flash_infected()
	elif by == net.my_id():
		ui.toast("VOCÊ PEGOU %s!" % ents[id].nick)
	else:
		ui.toast("%s FOI PEGO!" % ents[id].nick)


func _on_round_ended(all_caught: bool) -> void:
	if not in_round:
		return
	_set_laser(false)
	in_round = false
	playing = false
	stick_layer.visible = false
	for id in ents:
		ents[id].node.active = false
	if mode == MODE_KOTH:   # acabou o tempo e ninguém chegou aos 10 s
		ui.show_result("TEMPO ESGOTADO!", false)
		return
	var it: bool = ents[net.my_id()].it
	var survived := not it
	var secs := round_time if survived else _caught_t
	var info := "Você durou %d s" % int(secs)
	if secs > float(Cfg.data.get("best_time", 0.0)):
		Cfg.put("best_time", secs)
		info += "  ·  NOVO RECORDE!"
	else:
		info += "  ·  recorde: %d s" % int(float(Cfg.data.get("best_time", 0.0)))
	if not net.online:   # sozinho: vencer sobe a onda, perder volta ao começo
		if survived:
			wave += 1
			if wave > int(Cfg.data.get("best_wave", 0)):
				Cfg.put("best_wave", wave)
			info += "\nPRÓXIMA: ONDA %d" % (wave + 1)
		else:
			info += "\nVocê chegou na onda %d (melhor: %d)" % [wave + 1, maxi(int(Cfg.data.get("best_wave", 0)), wave) + 1]
			wave = 0
	Cfg.save_file()
	if all_caught:
		ui.show_result("TODOS PEGOS!", it)
	elif it:
		ui.show_result("ELES ESCAPARAM!", false)
	else:
		ui.show_result("VOCÊ SOBREVIVEU!", true)
	ui.toast(info)


func _on_player_left(id: int) -> void:
	if not ents.has(id):
		return
	ents[id].node.queue_free()
	ents.erase(id)
	if not in_round:
		return
	_update_alive()
	# se o único pegador saiu, sorteia outro
	if net.is_host() and mode != MODE_KOTH and _count(true) == 0 and not ents.is_empty():
		net.send_tag(ents.keys().pick_random(), 0)


# ---------- Regras (rodam no dono da sala) ----------

func _nearest(from: Vector3, it: bool) -> Dictionary:
	var best := {}
	var best_d := INF
	for id in ents:
		var e: Dictionary = ents[id]
		if e.it == it and e.st == FREE:
			var d := from.distance_squared_to(e.pos)
			if d < best_d:
				best_d = d
				best = e
	return best


func _touches(a: Dictionary, b: Dictionary) -> bool:
	var pa: Vector3 = a.pos
	var pb: Vector3 = b.pos
	if Vector2(pa.x - pb.x, pa.z - pb.z).length() < CATCH_DIST and absf(pa.y - pb.y) < 1.8:
		return true
	for h in a.hands:
		var hp: Vector3 = h
		if hp.distance_to(pb + Vector3(0.0, 1.0, 0.0)) < HAND_CATCH:
			return true
	return false


# ---------- Agarrar, jogar e morrer ----------

# no sandbox e na colina todo mundo agarra; no pega-pega só o pegador
func _ffa() -> bool:
	return mode == MODE_KOTH or sandbox != null


func _can_grab(e: Dictionary) -> bool:
	return e.it or _ffa()


func _grab_pressed() -> void:
	if in_round and playing and ents.has(net.my_id()) and _can_grab(ents[net.my_id()]):
		net.send_action(yaw, pitch)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


# ---------- Arrancar pedaços ----------

func _rip_pressed(kind: int) -> void:
	if in_round and playing and ents.has(net.my_id()):
		net.send_rip(kind)


# dono da sala: quem está segurando alguém arranca braço (0), cabeça (1) ou parte ao meio (2)
func _on_rip(id: int, kind: int) -> void:
	if not in_round or not playing or not ents.has(id):
		return
	var h: Dictionary = ents[id]
	if float(h.rip_t) > 0.0:
		return
	var vid := 0
	for k in ents:
		if ents[k].st == HELD and ents[k].holder == id:
			vid = k
	if vid == 0:
		return
	var gore: int = ents[vid].gore
	var part := 0
	match kind:
		0:
			if (gore & MonkeyScript.R_ARM_L) == 0:
				part = MonkeyScript.R_ARM_L
			elif (gore & MonkeyScript.R_ARM_R) == 0:
				part = MonkeyScript.R_ARM_R
		1:
			if (gore & MonkeyScript.R_HEAD) == 0:
				part = MonkeyScript.R_HEAD
		2:
			if (gore & MonkeyScript.R_BODY_LOW) == 0:
				part = MonkeyScript.R_BODY_LOW
	if part == 0:
		return
	h.rip_t = RIP_COOLDOWN
	net.send_gore(vid, part)
	if part == MonkeyScript.R_HEAD or part == MonkeyScript.R_BODY_LOW:
		_kill(vid, id)
		ents[vid].t = -GORE_DEAD_EXTRA


# todos os aparelhos: aplica o arranque (part 0 = tudo volta ao normal)
func _on_gore(id: int, part: int) -> void:
	if not ents.has(id):
		return
	var e: Dictionary = ents[id]
	if part == 0:
		e.gore = 0
		e.gore_t = 0.0
		e.node.heal()
		return
	e.gore = int(e.gore) | part
	e.gore_t = 0.0
	if bool(Cfg.data.get("gore", true)):
		e.node.dismember(part)
	if id == net.my_id():
		ui.toast("VOCÊ PERDEU %s!" % ("A CABEÇA" if part == MonkeyScript.R_HEAD else ("O CORPO" if part == MonkeyScript.R_BODY_LOW else "UM BRAÇO")))


# dono da sala: se já está segurando alguém, joga; senão, tenta agarrar
func _on_action(id: int, aim_yaw: float, aim_pitch: float) -> void:
	if not in_round or not playing or not ents.has(id) or _hiding():
		return
	var h: Dictionary = ents[id]
	if not _can_grab(h) or h.st != FREE:
		return
	for vid in ents:
		var v: Dictionary = ents[vid]
		if v.st == HELD and v.holder == id:
			var dir := Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0.0)) * Vector3.FORWARD
			v.st = FLYING
			v.t = 0.0
			v.fv = dir * THROW_SPEED + Vector3(0.0, 1.5, 0.0)
			h.cool = 1.5
			return
	if h.cool > 0.0:
		return
	var from: Vector3 = h.pos
	var fwd := Basis(Vector3.UP, aim_yaw) * Vector3.FORWARD
	var best := 0
	var best_d := GRAB_RANGE
	for vid in ents:
		var v: Dictionary = ents[vid]
		if vid == id or (v.it and not _ffa()) or v.st != FREE:
			continue
		var to: Vector3 = v.pos
		var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
		var d := flat.length()
		if d < best_d and absf(to.y - from.y) < 1.8 and (d < 1.1 or fwd.dot(flat.normalized()) > 0.2):
			if _ray(from + Vector3(0.0, 1.0, 0.0), to + Vector3(0.0, 1.0, 0.0)).is_empty():
				best = vid
				best_d = d
	if best != 0:
		ents[best].st = HELD
		ents[best].holder = id
		ents[best].t = 0.0


func _sim_victims(delta: float) -> void:
	for id in ents.keys():
		if not in_round:
			return
		var e: Dictionary = ents[id]
		if e.st == FREE:
			continue
		e.t += delta
		var pos: Vector3 = e.pos
		if e.st == HELD:
			if not ents.has(e.holder):
				_release(id)
				continue
			var h: Dictionary = ents[e.holder]
			var from: Vector3 = h.pos + Vector3(0.0, 1.2, 0.0)
			var to := from + Basis(Vector3.UP, float(h.yaw)) * Vector3(0.25, 0.3, -0.9)
			var wall := _ray(from, to)
			if not wall.is_empty():
				to = from.lerp(wall.position, 0.6)
			e.pos = to - Vector3(0.0, 0.8, 0.0)
			e.yaw = float(h.yaw) + PI
			if e.t > HOLD_MAX:
				h.cool = 1.5
				_release(id)
				continue
		elif e.st == FLYING:
			var from := pos + Vector3(0.0, 0.8, 0.0)
			var fv: Vector3 = e.fv
			fv.y -= THROW_GRAVITY * delta
			e.fv = fv
			var step := fv * delta
			var hit := _ray(from, from + step + step.normalized() * 0.35)
			if hit.is_empty():
				e.pos = pos + step
				if pos.y + step.y <= 0.0 or e.t > 3.0:
					_release(id)
					continue
			else:
				var n: Vector3 = hit.normal
				var point: Vector3 = hit.position
				if absf(n.y) < 0.5:   # parede
					e.pos = point + n * 0.4 - Vector3(0.0, 0.8, 0.0)
					if Vector2(fv.x, fv.z).length() > KILL_SPEED:
						_kill(id, e.holder)
					else:
						_release(id)
					continue
				elif n.y < 0.0:       # teto: só cai
					e.fv = Vector3(fv.x, 0.0, fv.z)
				else:                 # chão: sobreviveu
					_release(id)
					continue
		elif e.t > DEAD_TIME:
			_respawn(id)
			continue
		_place_victim(id)


# altura do chão (ou da caixa / degrau) logo abaixo de p
func _ground_y(p: Vector3) -> float:
	var hit := _ray(p + Vector3(0.0, 0.6, 0.0), p + Vector3(0.0, -60.0, 0.0))
	return float(hit.position.y) if not hit.is_empty() else 0.0


func _release(id: int) -> void:
	var e: Dictionary = ents[id]
	var p: Vector3 = e.pos
	p.y = _ground_y(p)
	e.pos = p
	e.st = FREE
	e.holder = 0
	_place_victim(id)


func _kill(id: int, by: int) -> void:
	var e: Dictionary = ents[id]
	var p: Vector3 = e.pos
	p.y = _ground_y(p) + 0.1
	e.pos = p
	e.st = DEAD
	e.t = 0.0
	_place_victim(id)
	net.send_death(id, by)


# renasce longe de quem ainda está fugindo
func _respawn(id: int) -> void:
	if int(ents[id].gore) != 0:
		net.send_gore(id, 0)
	if sandbox != null and ents[id].has("home"):   # sandbox: volta para onde estava parado
		ents[id].pos = ents[id].home
		ents[id].yaw = PI
		ents[id].cool = 0.0
		_release(id)
		return
	var best: Vector3 = _spawns()[0]
	var best_d := -1.0
	for spot in _spawns():
		var near := 1e9
		for other in ents:
			if not ents[other].it and ents[other].st == FREE:
				near = minf(near, spot.distance_to(ents[other].pos))
		if near > best_d:
			best_d = near
			best = spot
	ents[id].pos = Vector3(best.x, 0.0, best.z)
	ents[id].cool = 1.0
	_release(id)


func _place_victim(id: int) -> void:
	var e: Dictionary = ents[id]
	var p: Vector3 = e.pos
	e.hands = []
	if id == net.my_id():
		player.global_position = p + Vector3(0.0, FEET, 0.0)
		vel = Vector3.ZERO
		return
	var m: MonkeyScript = e.node
	m.set_net(p, e.yaw, e.pitch, [])
	if e.bot:
		m.global_position = p
		m.rotation.y = e.yaw
		m.reset_path()
		m.active = false


func _on_died(id: int, by: int) -> void:
	if not in_round or not ents.has(id):
		return
	var e: Dictionary = ents[id]
	if bool(Cfg.data.get("gore", true)):
		e.node.splat()
	if sandbox != null or mode == MODE_KOTH:   # sandbox e colina: ninguém vira pegador, só cai e volta
		e.st = DEAD
		e.cool = 0.0
		if by == net.my_id():
			ui.toast("VOCÊ MATOU %s!" % e.nick)
		return
	e.st = DEAD
	e.it = true
	e.cool = DEAD_TIME + 2.0
	e.node.make_monster()
	_update_alive()
	if id == net.my_id():
		_caught_t = round_time - time_left
		ui.flash_death()
	elif by == net.my_id():
		ui.toast("VOCÊ MATOU %s!" % e.nick)
	else:
		ui.toast("%s BATEU NA PAREDE!" % e.nick)


func _host_logic(delta: float) -> void:
	if sandbox != null:   # sem IA, sem pega-pega e sem fim de rodada
		return
	if mode == MODE_KOTH:
		_koth_logic(delta)
		return
	for id in ents:
		var e: Dictionary = ents[id]
		if not e.bot:
			continue
		var m: MonkeyScript = e.node
		if e.st != FREE:
			m.active = false
			continue
		e.pos = m.global_position
		e.yaw = m.rotation.y
		m.active = e.cool <= 0.0 and not (e.it and _hiding())   # pegador espera os outros se esconderem
		var other := _nearest(e.pos, not e.it)
		m.has_goal = not other.is_empty()
		if m.has_goal:
			m.goal_pos = other.pos
	for a in ents.keys():
		# jogadores precisam agarrar e jogar; só os bots pegam encostando
		if not ents[a].it or not ents[a].bot or ents[a].cool > 0.0 or ents[a].st != FREE or _hiding():
			continue
		for b in ents.keys():
			if not ents[b].it and ents[b].st == FREE and _touches(ents[a], ents[b]):
				net.send_tag(b, a)
	if _count(false) == 0:
		net.send_end(true)
	elif time_left <= 0.0:
		net.send_end(false)


# ---------- Rede ----------

# rei da colina: cada jogador tem o seu cronômetro na zona; agarrado ou fora da zona zera
func _koth_logic(delta: float) -> void:
	for id in ents:
		var e: Dictionary = ents[id]
		if e.bot:
			continue
		if e.st == FREE and mountain != null and mountain.in_zone(e.pos):
			e.hill += delta
			if e.hill >= HILL_TIME:
				net.send_win(id)
				return
		else:
			e.hill = 0.0
	if time_left <= 0.0:
		net.send_end(false)


func _on_hill_won(id: int) -> void:
	if not in_round or not ents.has(id):
		return
	in_round = false
	playing = false
	stick_layer.visible = false
	for k in ents:
		ents[k].node.active = false
	var mine: bool = id == net.my_id()
	ui.show_result("VOCÊ É O REI!" if mine else "%s É O REI!" % ents[id].nick, mine)


# ---------- Esconde-esconde ----------

func _hide_left() -> float:
	return HIDE_TIME - (round_time - time_left) if mode == MODE_HIDE else 0.0


func _hiding() -> bool:
	return _hide_left() > 0.0


# o pegador (você) fica parado e vendado durante a contagem
func _hide_lock(e: Dictionary) -> bool:
	return e.it and _hiding()


func _update_hide() -> void:
	var blind := false
	var text := ""
	if _hiding():
		blind = ents[net.my_id()].it
		text = ("VENDADO! %d" if blind else "ESCONDA-SE! %d") % ceili(_hide_left())
		_was_hiding = true
	elif _was_hiding:
		_was_hiding = false
		ui.toast("O PEGADOR FOI SOLTO!")
	ui.set_hide(text, blind)
	if lens_mat and mode == MODE_HIDE and not laser_on:   # no VR a tela preta vai na lente
		lens_mat.set_shader_parameter("tint", Color(0, 0, 0, 1.0 if blind else 0.0))


func _update_hill() -> void:
	if mode != MODE_KOTH:
		return
	var me := net.my_id()
	var text := "SUBA A COLINA!"
	var mine: float = ents[me].hill
	if mine > 0.0:
		text = "VOCÊ: %.1f / %d s" % [mine, int(HILL_TIME)]
	else:
		var best := 0.0
		var best_id := 0
		for id in ents:
			if id != me and float(ents[id].hill) > best:
				best = ents[id].hill
				best_id = id
		if best_id != 0:
			text = "%s: %.1f / %d s" % [ents[best_id].nick, best, int(HILL_TIME)]
	ui.set_hill(text)


func _apply_remote(id: int, s: Array) -> void:
	var e: Dictionary = ents[id]
	e.pos = s[0]
	e.yaw = s[1]
	e.pitch = s[2]
	e.hands = s[3]
	e.node.set_net(s[0], s[1], s[2], s[3])


func _on_state(id: int, s: Array) -> void:
	if in_round and ents.has(id) and s.size() == 5:
		if round_t < SPAWN_SYNC:
			return   # no começo, a posição inicial é a que o dono da sala sorteou
		# enquanto está agarrado/morto, quem manda na posição é o dono da sala
		if ents[id].st == FREE and int(s[4]) == FREE:
			_apply_remote(id, s)


func _on_snapshot(list: Array, t: float) -> void:
	if not in_round:
		return
	time_left = t
	for item in list:
		var id: int = item[0]
		if not ents.has(id):
			continue
		var st: int = item[5]
		if id != net.my_id():
			_apply_remote(id, item.slice(1))
		elif round_t < SPAWN_SYNC or st != FREE or ents[id].st != FREE:
			var p: Vector3 = item[1]
			player.global_position = p + Vector3(0.0, FEET, 0.0)
			vel = Vector3.ZERO
		ents[id].st = st
		if item.size() > 6:
			ents[id].hill = item[6]


func _send(delta: float) -> void:
	send_t -= delta
	if send_t > 0.0:
		return
	send_t = SEND_EVERY
	if net.is_host():
		var list := []
		for id in ents:
			var e: Dictionary = ents[id]
			list.append([id, e.pos, e.yaw, e.pitch, e.hands, e.st, e.hill])
		net.send_snapshot(list, time_left)
	else:
		var me: Dictionary = ents[net.my_id()]
		net.send_state([me.pos, me.yaw, me.pitch, me.hands, me.st])


# ---------- Jogador ----------

func _make_player(spawn: Vector3) -> void:
	player = CharacterBody3D.new()
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.6
	col.shape = cap
	player.add_child(col)
	add_child(player)
	player.global_position = Vector3(spawn.x, 0.9, spawn.z)
	cam.reparent(player, false)
	cam.position = Vector3(0, 0.6, 0)
	cam.near = 0.03


func _build_sticks() -> void:
	stick_layer = CanvasLayer.new()
	stick_layer.layer = 5  # abaixo da interface (layer 10)
	stick_layer.visible = false
	add_child(stick_layer)
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	stick_layer.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 2:
		var s := VStick.new()
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(s)
		sticks.append(s)
	sticks[0].tapped.connect(_grab_pressed)
	sticks[1].tapped.connect(func():
		if Cfg.data.control == 1:
			jump_wanted = true)


# ---------- VR Box: tela dividida ----------

func _set_vr(on: bool) -> void:
	if on == (vr_layer != null):
		return
	if on:
		_build_vr()
	else:
		ui.hud_layer.reparent(ui)
		vr_layer.queue_free()
		ui_vp.queue_free()
		vr_layer = null
		ui_vp = null
		vr_line = null
		lens_mat = null
		eye_cams.clear()
		eye_boxes.clear()
		cam.make_current()
	ui.laser_rect.visible = not on   # no VR o brilho vai na própria lente
	for s in sticks:
		s.show_hint = not on
		s.queue_redraw()


func _build_vr() -> void:
	vr_layer = CanvasLayer.new()
	vr_layer.layer = 1
	add_child(vr_layer)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vr_layer.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# O HUD é desenhado uma vez e mostrado em cada olho
	ui_vp = SubViewport.new()
	ui_vp.size = Vector2i(800, 800)
	ui_vp.transparent_bg = true
	ui_vp.disable_3d = true
	ui_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(ui_vp)
	ui.hud_layer.reparent(ui_vp)

	var shader := Shader.new()
	shader.code = LENS_SHADER
	var lens := ShaderMaterial.new()
	lens.shader = shader
	lens.set_shader_parameter("k", float(Cfg.data.vr_lens))
	lens_mat = lens

	var r: int = Cfg.data.realism
	for i in 2:
		var eye := Control.new()
		eye.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vr_layer.add_child(eye)
		eye_boxes.append(eye)

		var holder := SubViewportContainer.new()
		holder.stretch = true
		holder.material = lens   # formato curvo de lente
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		eye.add_child(holder)
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var vp := SubViewport.new()
		vp.msaa_3d = _msaa(r)
		vp.scaling_3d_scale = RENDER_SCALE[r]
		holder.add_child(vp)

		var ec := Camera3D.new()
		ec.fov = EYE_FOV
		ec.near = 0.03
		ec.environment = _arena_env() if _arena_env() != null else level.environment
		vp.add_child(ec)
		ec.current = true
		eye_cams.append(ec)

		# HUD um pouco para dentro, para a curva não cortar os cantos
		var overlay := TextureRect.new()
		overlay.texture = ui_vp.get_texture()
		overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		overlay.stretch_mode = TextureRect.STRETCH_SCALE
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		eye.add_child(overlay)
		overlay.anchor_left = 0.1
		overlay.anchor_top = 0.1
		overlay.anchor_right = 0.9
		overlay.anchor_bottom = 0.9

	# risco no meio, para alinhar o celular no VR Box
	vr_line = ColorRect.new()
	vr_line.color = Color(0.65, 0.65, 0.65)
	vr_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vr_layer.add_child(vr_line)
	_layout_eyes()

	cam.clear_current(false)  # a câmera da tela cheia não desenha mais


# duas telas quadradas, juntas no centro
func _layout_eyes() -> void:
	if vr_layer == null:
		return
	var s := get_viewport().get_visible_rect().size
	var gap: float = s.x * float(Cfg.data.vr_gap)
	var side := minf(s.y, (s.x - gap) * 0.5) * float(Cfg.data.vr_size)
	var top := (s.y - side) * 0.5
	for i in 2:
		var x := s.x * 0.5 - gap * 0.5 - side if i == 0 else s.x * 0.5 + gap * 0.5
		eye_boxes[i].position = Vector2(x, top)
		eye_boxes[i].size = Vector2(side, side)
	vr_line.position = Vector2(s.x * 0.5 - 2.0, top + side * 0.65)
	vr_line.size = Vector2(4.0, side * 0.35)


func _update_eyes() -> void:
	var t := cam.global_transform
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		eye_cams[i].global_transform = t * Transform3D(Basis(), Vector3(side * IPD * 0.5, 0.0, 0.0))


# ---------- Mãos ----------

func _shoulder_pos(i: int) -> Vector3:
	var side := -1.0 if i == 0 else 1.0
	return player.global_position + player.global_transform.basis * Vector3(SHOULDER.x * side, SHOULDER.y, SHOULDER.z)


func _pad_stick(i: int) -> Vector2:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return Vector2.ZERO
	if Cfg.data.swap_sticks:
		i = 1 - i
	var ax := JOY_AXIS_LEFT_X if i == 0 else JOY_AXIS_RIGHT_X
	var ay := JOY_AXIS_LEFT_Y if i == 0 else JOY_AXIS_RIGHT_Y
	var p := Vector2(Input.get_joy_axis(pads[0], ax), Input.get_joy_axis(pads[0], ay))
	var dz: float = Cfg.data.deadzone
	return p.limit_length(1.0) if p.length() > dz else Vector2.ZERO


# Toque na tela ou controle (esquerdo = mão esquerda, direito = mão direita)
var hand_v: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]   # posição de cada mão vista pela câmera (-1..1)
var _hand_pinch := [false, false]
var _hands_on := false


# Hand tracking (só no Web/Nebula): o hands.js escreve window.NBH.p = "lx,ly,lp,rx,ry,rp" e sobe window.NBH.v a cada mudança
var _nbh: JavaScriptObject = null
var _nbh_v: Variant = -1.0
var _hand_tgt: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _hands_prepped := false


func _nbh_obj() -> JavaScriptObject:
	if _nbh == null and OS.has_feature("web"):
		_nbh = JavaScriptBridge.get_interface("NBH")   # uma vez só: sem eval() a cada quadro
	return _nbh


# carrega e aquece o modelo das mãos no MENU, para a câmera abrir sem travar na partida
func _hands_prep() -> void:
	if not OS.has_feature("web"):
		return
	var want: bool = _hands_mode()
	if want and not _hands_prepped:
		_hands_prepped = true
		JavaScriptBridge.eval("window.NBH_preload&&window.NBH_preload()", true)
	elif not want and _hands_prepped:
		_hands_prepped = false
		JavaScriptBridge.eval("window.NBH_release&&window.NBH_release()", true)


# 3 = MÃOS (suave) · 4 = MÃOS ROBÓTICO (preciso, sem atraso, com zona morta)
func _hands_mode() -> bool:
	return Cfg.data.control == 3 or Cfg.data.control == 4


var _hand_vel: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _hand_age := 0.0


# zona morta de 7% (a mão no centro = braço parado) e alcance total um pouco antes do fim
func _robo_shape(v: Vector2) -> Vector2:
	var m := v.length()
	if m < 0.07:
		return Vector2.ZERO
	return v / m * minf((m - 0.07) / 0.93 * 1.08, 1.0)


func _poll_hands(delta: float) -> void:
	var want: bool = _hands_mode() and OS.has_feature("web")
	if want != _hands_on:
		_hands_on = want
		JavaScriptBridge.eval("window.NBH_start&&window.NBH_start()" if want else "window.NBH_stop&&window.NBH_stop()", true)
		_nbh_v = -1.0
	if not want:
		for i in 2:
			hand_v[i] = Vector2.ZERO
			_hand_tgt[i] = Vector2.ZERO
			_hand_vel[i] = Vector2.ZERO
		return
	var robo: bool = Cfg.data.control == 4
	_hand_age += delta
	var nb := _nbh_obj()
	if nb != null:
		var ver: Variant = nb.v
		if ver != _nbh_v:   # só processa quando o JS mandou uma leitura nova
			_nbh_v = ver
			var s: Variant = nb.r if robo else nb.p
			var a: PackedStringArray = s.split(",") if typeof(s) == TYPE_STRING and s != "" else PackedStringArray()
			var ok := a.size() >= 6
			var dt := clampf(_hand_age, 0.016, 0.12)
			for i in 2:
				var nt := Vector2.ZERO
				if ok:
					nt = Vector2(float(a[i * 3]), float(a[i * 3 + 1]))
					var pn: bool = a[i * 3 + 2] == "1"
					if pn and not _hand_pinch[i] and playing:
						_grab_pressed()   # beliscar = agarrar
					_hand_pinch[i] = pn
				else:
					_hand_pinch[i] = false
				# velocidade da mão (para prever entre uma leitura e outra)
				var vel := (nt - _hand_tgt[i]) / dt if ok else Vector2.ZERO
				if vel.length() > 4.0:
					vel = vel.normalized() * 4.0
				_hand_vel[i] = _hand_vel[i].lerp(vel, 0.6)
				_hand_tgt[i] = nt
			_hand_age = 0.0
	if robo:
		# robótico: segue a mão quase direto e prevê até 50 ms à frente (a câmera só dá ~30 leituras/s)
		var k := 1.0 - exp(-50.0 * delta)
		for i in 2:
			var pred := _hand_tgt[i] + _hand_vel[i] * minf(_hand_age, 0.05) * 0.7
			if pred.length() > 1.0:
				pred = pred.normalized()
			hand_v[i] = hand_v[i].lerp(_robo_shape(pred), k)
	else:
		# a câmera dá ~30 leituras por segundo: suaviza entre elas para a mão andar lisa em 60-120 FPS
		var k2 := 1.0 - exp(-35.0 * delta)
		for i in 2:
			hand_v[i] = hand_v[i].lerp(_hand_tgt[i], k2)


func _stick_value(i: int) -> Vector2:
	if _hands_mode():
		return hand_v[i]
	var v := sticks[i].value
	return v if v.length() >= 0.05 else _pad_stick(i)


func _boost() -> float:
	var me := net.my_id()
	return TAGGER_BOOST if ents.has(me) and ents[me].it else 1.0


# Modo "andar": analógico esquerdo anda, A (ou toque rápido à direita) pula
func _move_walk(delta: float) -> void:
	var move := Vector2.ZERO
	if playing:
		move = _stick_value(0)
		if move == Vector2.ZERO or move.length() < 0.05:   # teclado, para testar no PC
			move = Vector2(
				float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
				float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))).limit_length(1.0)
	var b := player.global_transform.basis
	var top := WALK_SPEED * _boost()
	var want := b * Vector3(move.x, 0.0, move.y) * top
	var k := minf(delta * (10.0 if player.is_on_floor() else 2.0), 1.0)
	vel.x = lerpf(vel.x, want.x, k)
	vel.z = lerpf(vel.z, want.z, k)
	vel.y -= GRAVITY * delta
	if jump_wanted and playing and player.is_on_floor():
		vel.y = WALK_JUMP
	jump_wanted = false
	player.velocity = vel
	player.move_and_slide()
	vel = player.velocity
	var sp := Vector2(vel.x, vel.z).length()
	walk_phase += sp * delta * 1.8
	var amt := clampf(sp / top, 0.0, 1.0)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var a := walk_phase + float(i) * PI
		hand_local[i] = Vector3(side * 0.12, -ARM_DOWN + maxf(sin(a), 0.0) * 0.3 * amt, -0.45 - cos(a) * 0.35 * amt)
		prev_local[i] = hand_local[i]
		hand_contact[i] = false


func _physics_process(delta: float) -> void:
	if not in_round:
		return
	if playing and net.is_host():
		_sim_victims(delta)
		if not in_round:
			return
	var mine: Dictionary = ents.get(net.my_id(), {})
	if not mine.is_empty() and (mine.st != FREE or _hide_lock(mine)):   # agarrado, voando, morto ou vendado
		vel = Vector3.ZERO
		jump_wanted = false
		for i in 2:
			hand_contact[i] = false
			prev_local[i] = hand_local[i]
		return
	if player.global_position.y < -5.0:   # caiu para fora do mapa
		var home := _home()
		player.global_position = Vector3(home.x, 0.9, home.z)
		vel = Vector3.ZERO
	if Cfg.data.control == 1:
		_move_walk(delta)
	else:
		_move_arms(delta)


func _move_arms(delta: float) -> void:
	var basis := player.global_transform.basis
	var space := get_world_3d().direct_space_state
	var push := Vector3.ZERO
	var boost := 0.0
	var jump_ready: bool = raised_t[0] > 0.0 and raised_t[1] > 0.0

	for i in 2:
		var stick := Vector2.ZERO
		if playing:
			# modo 2: o analógico esquerdo move as duas mãos juntas
			stick = _stick_value(0 if Cfg.data.control == 2 else i)
		var side := -1.0 if i == 0 else 1.0
		var shoulder := _shoulder_pos(i)

		# Mão indo para a frente ou para fora = "recuperando": sobe e não agarra
		var fwd_speed := -(stick.y - prev_stick[i].y) / delta
		var out_speed := side * (stick.x - prev_stick[i].x) / delta
		var recovering := fwd_speed > 0.6 or out_speed > 0.6
		lift[i] = move_toward(lift[i], LIFT if recovering else 0.0, 8.0 * delta)

		# Analógico todo para cima = braço levantado bem alto
		var raise_amt := smoothstep(0.7, 0.95, -stick.y)
		if raise_amt > 0.8:
			raised_t[i] = 0.7
		else:
			raised_t[i] = maxf(raised_t[i] - delta, 0.0)

		# O braço tem velocidade máxima: soltar o analógico faz a mão despencar rápido
		var desired := Vector3(stick.x * REACH, -ARM_DOWN + lift[i] + raise_amt * RAISE, stick.y * REACH)
		var local := prev_local[i].move_toward(desired, ARM_SPEED * delta)
		var target := shoulder + basis * local
		var dh := basis * (local - prev_local[i])
		# velocidade da mão descendo (guarda a maior dos últimos quadros)
		down_v[i] = maxf(-dh.y / delta, down_v[i] * 0.85)

		var hand_w := target
		var contact := false
		var dir := (target - shoulder).normalized()
		var q := PhysicsRayQueryParameters3D.create(shoulder, target + dir * (HAND_R + 0.03))
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			var hp: Vector3 = hit["position"]
			var pen := HAND_R - (target - hp).dot(n)
			if pen > -0.03:
				contact = true
				if pen > 0.0:
					hand_w = target + n * pen
					push += n * pen  # a parede/chão te empurra
				# Batida forte no chão com os dois braços levantados = pulo
				if n.y > 0.6 and jump_ready and down_v[i] > SLAM_MIN:
					boost += down_v[i] * SLAM_GAIN
				if lift[i] < 0.05 and not recovering:
					push -= dh - n * dh.dot(n)  # mão presa na superfície: o corpo se arrasta

		hand_local[i] = local
		hand_world[i] = hand_w
		hand_contact[i] = contact
		prev_stick[i] = stick
		prev_local[i] = local

	if push.length() > 0.002:
		vel = (push / delta * PUSH_GAIN * _boost()).limit_length(MAX_SPEED * _boost())
	else:
		vel.y -= GRAVITY * delta
		var f := 5.0 if player.is_on_floor() else 0.4
		var k := exp(-f * delta)
		vel.x *= k
		vel.z *= k
	if boost > 0.0:
		vel.y = maxf(vel.y, minf(boost, JUMP_MAX))
		raised_t[0] = 0.0
		raised_t[1] = 0.0
		down_v[0] = 0.0
		down_v[1] = 0.0
	player.velocity = vel
	player.move_and_slide()
	vel = player.velocity


# ---------- Olhar e visual ----------

func _turn(dx: float, dy: float) -> void:
	yaw -= dx
	var inv := -1.0 if Cfg.data.invert_y else 1.0
	pitch = clampf(pitch - dy * inv, -1.4, 1.4)


func _input(event: InputEvent) -> void:
	# Teste no PC: botão direito + arrastar
	if in_round and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		var s: float = MOUSE_BASE * Cfg.data.sens_touch
		_turn(event.relative.x * s, event.relative.y * s)


func _unhandled_input(event: InputEvent) -> void:
	if not in_round:
		return
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_B:
				_grab_pressed()
			JOY_BUTTON_Y:
				ui.toggle_mic()
			JOY_BUTTON_X:
				_recenter()
			JOY_BUTTON_A:
				jump_wanted = true
			JOY_BUTTON_LEFT_SHOULDER:
				yaw += deg_to_rad(30.0)
			JOY_BUTTON_RIGHT_SHOULDER:
				yaw -= deg_to_rad(30.0)
			JOY_BUTTON_DPAD_LEFT:
				_rip_pressed(0)
			JOY_BUTTON_DPAD_UP:
				_rip_pressed(1)
			JOY_BUTTON_DPAD_DOWN:
				_rip_pressed(2)
			JOY_BUTTON_BACK:
				_sandbox_it()
			JOY_BUTTON_START:
				_quit()
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_TRIGGER_RIGHT:
		if event.axis_value > 0.6 and not _rt_down:
			_rt_down = true
			_grab_pressed()
		elif event.axis_value < 0.3:
			_rt_down = false
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E:
			_grab_pressed()
		elif event.keycode == KEY_SPACE:
			jump_wanted = true
		elif event.keycode == KEY_1:
			_rip_pressed(0)
		elif event.keycode == KEY_2:
			_rip_pressed(1)
		elif event.keycode == KEY_3:
			_rip_pressed(2)
		elif event.keycode == KEY_T:
			_sandbox_it()
		elif event.keycode == KEY_R:
			_sandbox_reset()
		elif event.keycode == KEY_ESCAPE:
			_quit()


func _look(delta: float) -> void:
	if Cfg.data.gyro:
		var g := Input.get_gyroscope()
		if g.length() < 0.0001 and OS.has_feature("web"):   # o Godot web às vezes não recebe o giroscópio: lê direto do navegador
			var nb := _nbh_obj()
			var t: Variant = nb.g if nb != null else ""
			if typeof(t) == TYPE_STRING and t != "":
				var p: PackedStringArray = t.split(",")
				if p.size() >= 3:
					g = Vector3(float(p[0]), float(p[1]), float(p[2]))
		# O Godot já entrega o giroscópio no sentido da tela: y = lados, x = cima/baixo
		var s: float = GYRO_BASE * Cfg.data.sens_gyro * delta
		yaw += g.y * GYRO_YAW_SIGN * s
		pitch = clampf(pitch + g.x * GYRO_PITCH_SIGN * s, -1.4, 1.4)
	if Cfg.data.control == 1 or Cfg.data.control == 2:
		var pad_s: float = Cfg.data.sens_pad
		var touch_s: float = Cfg.data.sens_touch
		var look := _pad_stick(1) * pad_s + sticks[1].value * touch_s
		_turn(look.x * LOOK_SPEED * delta, look.y * LOOK_SPEED * delta)


# posiciona o seu corpo de macaco e as mãos
func _update_local() -> void:
	var e: Dictionary = ents[net.my_id()]
	var b := player.global_transform.basis
	var feet := player.global_position - Vector3(0.0, FEET, 0.0)
	var hands := []
	for i in 2:
		hands.append(hand_world[i] if hand_contact[i] else _shoulder_pos(i) + b * hand_local[i])
	var m: MonkeyScript = e.node
	var back_z := 0.0 if _third() else 0.22   # em 1ª pessoa fica um pouco atrás da câmera
	m.global_position = feet + b * Vector3(0.0, -0.08, back_z)
	m.rotation.y = yaw
	m.hand_targets = hands
	e.pos = feet
	e.yaw = yaw
	e.pitch = pitch
	e.hands = hands if e.st == FREE else []


func _process(delta: float) -> void:
	if not in_round:
		return
	round_t += delta
	_poll_hands(delta)
	_look(delta)
	player.rotation.y = yaw
	cam.rotation.x = pitch
	# balanço da cabeça no realismo alto (desligado no VR para não enjoar)
	var bob := 0.0
	if Cfg.data.realism >= 2 and vr_layer == null and player.is_on_floor():
		bob = sin(Time.get_ticks_msec() * 0.012) * 0.006 * minf(vel.length(), 5.0)
	cam.position.y = 0.6 + bob
	var my_st: int = ents[net.my_id()].st
	if my_st == DEAD:
		cam.position.y = -0.4   # caído no chão
	var third := _third()
	if third:
		_update_third_cam()
	else:
		cam.position.x = 0.0
		cam.position.z = 0.0
	if my_st == HELD and _my_last_st != HELD:
		ui.toast("VOCÊ FOI AGARRADO!")
	_my_last_st = my_st
	for id in ents:
		if id != net.my_id():
			ents[id].node.set_pose(ents[id].st)
	if vr_layer:
		_update_eyes()
	_update_local()
	_jump_sounds()
	_update_hill()
	_update_hide()

	if not playing:
		countdown -= delta
		if countdown <= 0.0:
			playing = true
	else:
		if sandbox == null:   # o sandbox não tem tempo nem visão laser
			time_left = maxf(time_left - delta, 0.0)
			ui.set_time(time_left)
			if mode == MODE_TAG:
				_update_laser(delta)
		for id in ents:
			ents[id].cool = maxf(ents[id].cool - delta, 0.0)
			ents[id].rip_t = maxf(float(ents[id].rip_t) - delta, 0.0)
			if net.is_host() and int(ents[id].gore) != 0 and ents[id].st == FREE:
				ents[id].gore_t = float(ents[id].gore_t) + delta
				if ents[id].gore_t > GORE_HEAL:
					ents[id].gore_t = 0.0
					net.send_gore(id, 0)
		var holding := false
		for id in ents:
			if ents[id].st == HELD and ents[id].holder == net.my_id():
				holding = true
		ui.set_holding(holding)
		if net.is_host():
			_host_logic(delta)
	if in_round and net.online:
		_send(delta)
