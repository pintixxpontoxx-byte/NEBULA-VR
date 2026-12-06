extends Node

const Cfg = preload("res://settings.gd")
# Online: um jogador cria a sala (é o servidor) e os outros entram pelo IP dele.

signal status(text: String)
signal lobby_changed
signal dropped(text: String)
signal round_started(roster: Array)
signal state_received(id: int, state: Array)
signal snapshot_received(list: Array, time_left: float)
signal tagged(id: int, by: int)
signal player_left(id: int)
signal round_ended(all_caught: bool)
signal action_received(id: int, yaw: float, pitch: float)
signal died(id: int, by: int)
signal hill_won(id: int)
signal rip_received(id: int, kind: int)
signal gored(id: int, part: int)

const PORT := 20000
const MAX_PLAYERS := 8

static var port := PORT   # porta da sala (sorteada a cada sala nova)
static var code := ""      # código da sala (muda toda vez)
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var online := false
var players := {}   # id -> {"nick", "color"}


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): dropped.emit.call_deferred("Não conectou. Confira o IP e o Wi-Fi."))
	multiplayer.server_disconnected.connect(func(): dropped.emit.call_deferred("O dono da sala saiu."))
	multiplayer.peer_disconnected.connect(_on_peer_left)


func my_id() -> int:
	return multiplayer.get_unique_id() if online else 1


func is_host() -> bool:
	return not online or multiplayer.is_server()


static func _all_ips() -> Array[String]:
	var found: Array[String] = []
	for prefix: String in ["192.168.", "172.", "10.", "100."]:   # Wi-Fi primeiro
		for a in IP.get_local_addresses():
			if a.begins_with(prefix):
				found.append(a)
	return found


static func local_ip() -> String:
	var list: Array[String] = []
	for a in _all_ips():
		list.append("%s:%d" % [a, port])
	return " ou ".join(list) if not list.is_empty() else "não encontrado"


static func _mix(off: int) -> int:
	return ((off + 1) * 2654435761) & 0xFFFFFFFF


# o código guarda o IP e a porta embaralhados em 9 letras
static func make_code(ip: String, p: int) -> String:
	var n := 0
	for part in ip.split("."):
		n = (n << 8) | int(part)
	var off := p - PORT
	var value := ((n ^ _mix(off)) << 13) | (off << 3) | ((n + off) % 8)
	var out := ""
	for i in 9:
		out += CODE_CHARS[(value >> (40 - i * 5)) & 31]
	return out.insert(5, "-")


static func read_code(text: String) -> Array:
	var t := text.to_upper().replace("-", "").replace(" ", "")
	if t.length() != 9:
		return []
	var value := 0
	for i in 9:
		var k := CODE_CHARS.find(t[i])
		if k < 0:
			return []
		value = (value << 5) | k
	var off := (value >> 3) & 1023
	var n := (value >> 13) ^ _mix(off)
	if (value & 7) != (n + off) % 8:
		return []
	return ["%d.%d.%d.%d" % [(n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255], PORT + off]


func host() -> void:
	leave()
	if not ClassDB.can_instantiate("ENetMultiplayerPeer"):
		status.emit("Online não funciona na versão do Nebula. Jogue offline com bots.")
		return
	var peer = ClassDB.instantiate("ENetMultiplayerPeer")
	var err := ERR_CANT_CREATE
	var last := port
	for i in 10:   # porta sorteada; se estiver ocupada, sorteia outra
		var p := PORT + randi() % 1024
		if p == last:
			continue
		err = peer.create_server(p, MAX_PLAYERS - 1)
		if err == OK:
			port = p
			break
		peer = ClassDB.instantiate("ENetMultiplayerPeer")
	if err != OK:
		status.emit("Não deu para criar a sala (%s). Feche o jogo e abra de novo; se continuar, falta a permissão Internet no APK." % error_string(err))
		return
	var ips := _all_ips()
	code = make_code(ips[0], port) if not ips.is_empty() else "SEM WI-FI"
	multiplayer.multiplayer_peer = peer
	online = true
	players = {1: Cfg.me()}
	lobby_changed.emit()


func join(text: String) -> void:
	leave()
	if not ClassDB.can_instantiate("ENetMultiplayerPeer"):
		status.emit("Online não funciona na versão do Nebula. Jogue offline com bots.")
		return
	var peer = ClassDB.instantiate("ENetMultiplayerPeer")
	var target := read_code(text)
	if target.is_empty() and text.contains(":"):   # também aceita IP:porta
		var parts := text.split(":")
		target = [parts[0], int(parts[1])]
	if target.is_empty():
		status.emit("Código errado. Confira as letras.")
		return
	var err: int = peer.create_client(target[0], target[1])
	if err != OK:
		status.emit("Não deu para entrar (%s)." % error_string(err))
		return
	multiplayer.multiplayer_peer = peer
	online = true
	status.emit("Conectando...")


func leave() -> void:
	if online:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	players.clear()


func _on_connected() -> void:
	_register.rpc_id(1, Cfg.me())


# avisa a sala que você trocou de roupa ou nome
func update_me() -> void:
	if not online or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if multiplayer.is_server():
		players[1] = Cfg.me()
		_lobby.rpc(players)
		lobby_changed.emit()
	else:
		_register.rpc_id(1, Cfg.me())


func _on_peer_left(id: int) -> void:
	if online and multiplayer.is_server():
		players.erase(id)
		_lobby.rpc(players)
		lobby_changed.emit()
		_left.rpc(id)


# ---------- Envio (funciona também jogando sozinho) ----------

func send_start(roster: Array) -> void:
	if online:
		_start.rpc(roster)
	else:
		_start(roster)


func send_tag(id: int, by: int) -> void:
	if online:
		_tag.rpc(id, by)
	else:
		_tag(id, by)


func send_end(all_caught: bool) -> void:
	if online:
		_end.rpc(all_caught)
	else:
		_end(all_caught)


func send_state(state: Array) -> void:
	if multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_state.rpc_id(1, state)


func send_snapshot(list: Array, time_left: float) -> void:
	_snapshot.rpc(list, time_left)


# pedido para agarrar ou jogar (quem decide é o dono da sala)
func send_action(yaw: float, pitch: float) -> void:
	if is_host():
		action_received.emit(my_id(), yaw, pitch)
	elif multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_action.rpc_id(1, yaw, pitch)


# pedido para arrancar um pedaço de quem você está segurando (quem decide é o dono da sala)
func send_rip(kind: int) -> void:
	if is_host():
		rip_received.emit(my_id(), kind)
	elif multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_rip.rpc_id(1, kind)


# o dono da sala manda todo mundo arrancar o pedaço (part 0 = tudo volta ao normal)
func send_gore(id: int, part: int) -> void:
	if online:
		_gore.rpc(id, part)
	else:
		_gore(id, part)


func send_death(id: int, by: int) -> void:
	if online:
		_death.rpc(id, by)
	else:
		_death(id, by)


# rei da colina: alguém ficou o tempo todo na zona
func send_win(id: int) -> void:
	if online:
		_win.rpc(id)
	else:
		_win(id)


# ---------- RPCs ----------

@rpc("any_peer", "call_remote", "reliable")
func _action(yaw: float, pitch: float) -> void:
	if multiplayer.is_server():
		action_received.emit(multiplayer.get_remote_sender_id(), yaw, pitch)


@rpc("any_peer", "call_remote", "reliable")
func _rip(kind: int) -> void:
	if multiplayer.is_server():
		rip_received.emit(multiplayer.get_remote_sender_id(), kind)


@rpc("authority", "call_local", "reliable")
func _gore(id: int, part: int) -> void:
	gored.emit(id, part)


@rpc("authority", "call_local", "reliable")
func _death(id: int, by: int) -> void:
	died.emit(id, by)

@rpc("any_peer", "call_remote", "reliable")
func _register(info: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var outfit: Variant = info.get("outfit", [])
	players[multiplayer.get_remote_sender_id()] = {"nick": str(info.get("nick", "MACACO")).left(12),
		"color": int(info.get("color", 0)), "outfit": outfit if outfit is Array else []}
	_lobby.rpc(players)
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _lobby(list: Dictionary) -> void:
	players = list
	lobby_changed.emit()


@rpc("authority", "call_local", "reliable")
func _start(roster: Array) -> void:
	round_started.emit(roster)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(state: Array) -> void:
	if multiplayer.is_server():
		state_received.emit(multiplayer.get_remote_sender_id(), state)


@rpc("authority", "call_remote", "unreliable_ordered")
func _snapshot(list: Array, time_left: float) -> void:
	snapshot_received.emit(list, time_left)


@rpc("authority", "call_local", "reliable")
func _tag(id: int, by: int) -> void:
	tagged.emit(id, by)


@rpc("authority", "call_local", "reliable")
func _left(id: int) -> void:
	player_left.emit(id)


@rpc("authority", "call_local", "reliable")
func _end(all_caught: bool) -> void:
	round_ended.emit(all_caught)


@rpc("authority", "call_local", "reliable")
func _win(id: int) -> void:
	hill_won.emit(id)
