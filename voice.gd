extends Node

const NetScript = preload("res://net.gd")
# Microfone no online: grava, comprime (8 bits, 16 kHz) e manda para a sala.

signal status(text: String)

const RATE := 16000
const CHUNK := 640   # 40 ms de voz

var net: NetScript
var _enabled := false
var _capture: AudioEffectCapture
var _pending := PackedByteArray()
var _pos := 0.0
var _speakers := {}   # id -> AudioStreamPlayer


func _ready() -> void:
	get_tree().on_request_permissions_result.connect(func(_perm: String, granted: bool):
		if granted and _enabled:
			_start_mic())


func set_enabled(on: bool) -> void:
	if on == _enabled:
		return
	_enabled = on
	if on:
		_start_mic()


func _start_mic() -> void:
	if _capture != null:
		return
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		status.emit("Microfone: ligue 'Enable Input' nas Configurações do Projeto.")
		return
	if OS.get_name() == "Android" and not OS.request_permission("android.permission.RECORD_AUDIO"):
		status.emit("Permita o uso do microfone.")
		return
	var bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "Mic")
	AudioServer.set_bus_mute(bus, true)   # você não ouve a própria voz
	_capture = AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, _capture)
	var mic := AudioStreamPlayer.new()
	mic.stream = AudioStreamMicrophone.new()
	mic.bus = "Mic"
	add_child(mic)
	mic.play()


func _process(_delta: float) -> void:
	for id in _speakers.keys():
		if not net.players.has(id):
			_speakers[id].queue_free()
			_speakers.erase(id)
	if _capture == null:
		return
	var count := _capture.get_frames_available()
	if count <= 0:
		return
	var frames := _capture.get_buffer(count)
	var connected := net.online and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	if not _enabled or not connected:
		_pending.clear()   # mic desligado: nada é enviado
		return
	var step := AudioServer.get_mix_rate() / float(RATE)
	while _pos < frames.size():
		var f: Vector2 = frames[int(_pos)]
		var v := clampf((f.x + f.y) * 0.5, -1.0, 1.0)
		var y := signf(v) * log(1.0 + 255.0 * absf(v)) / log(256.0)
		_pending.append(roundi((y + 1.0) * 127.5))
		_pos += step
	_pos -= frames.size()
	while _pending.size() >= CHUNK:
		var chunk := _pending.slice(0, CHUNK)
		_pending = _pending.slice(CHUNK)
		for b in chunk:
			if absi(b - 128) > 36:   # só envia quando tem som
				_voice.rpc(chunk)
				break


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _voice(data: PackedByteArray) -> void:
	var id := multiplayer.get_remote_sender_id()
	if data.size() != CHUNK or not net.players.has(id):
		return
	if not _speakers.has(id):
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = RATE
		gen.buffer_length = 0.5
		var p := AudioStreamPlayer.new()
		p.stream = gen
		add_child(p)
		_speakers[id] = p
	var speaker: AudioStreamPlayer = _speakers[id]
	if not speaker.playing:
		speaker.play()
	var out := PackedVector2Array()
	out.resize(CHUNK)
	for i in CHUNK:
		var y: float = data[i] / 127.5 - 1.0
		var v := signf(y) * (pow(256.0, absf(y)) - 1.0) / 255.0
		out[i] = Vector2(v, v)
	var playback: AudioStreamGeneratorPlayback = speaker.get_stream_playback()
	if playback.can_push_buffer(CHUNK):
		playback.push_buffer(out)
