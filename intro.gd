extends CanvasLayer
# Abertura do jogo: GILLA TRAINING MOBILE. Toque na tela para pular.
# Usa a foto res://intro.png de fundo (se não existir, fica só o fundo escuro).

signal finished

const RED := Color(1.0, 0.18, 0.12)
const CREAM := Color(1.0, 0.93, 0.6)
const PHOTO := "res://intro.png"
const TITLE_TEXT := "GILLA"
const SUB_TEXT := "TRAINING MOBILE"
const CREDIT_TEXT := "TIKTOK  @APLE"
const TOTAL := 6.2

const VIGNETTE := """
shader_type canvas_item;
uniform float pulse = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = smoothstep(0.2, 1.5, dot(p, p));
	COLOR = vec4(mix(vec3(0.0), vec3(0.45, 0.0, 0.0), pulse), a);
}
"""
const GRAIN := """
shader_type canvas_item;
uniform float t = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + t) * 43758.5453); }
void fragment() {
	float g = hash(floor(FRAGCOORD.xy * 0.5));
	float scan = 0.5 + 0.5 * sin(FRAGCOORD.y * 2.0);
	COLOR = vec4(vec3(g), 0.07 + 0.05 * scan);
}
"""

var _root: Control
var _photo: TextureRect
var _dim: ColorRect
var _title: Label
var _sub: Label
var _credit: Label
var _hint: Label
var _flash: ColorRect
var _vig_mat: ShaderMaterial
var _grain_mat: ShaderMaterial
var _boom: AudioStreamPlayer
var _shake := 0.0
var _glitch := 0.0
var _title_in := false
var _done := false


func _full(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _shader_rect(code: String) -> Array:
	var r := ColorRect.new()
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	r.material = m
	_full(r)
	return [r, m]


func _label(text: String, size: int, color: Color, outline: Color, outline_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", outline)
	l.add_theme_constant_override("outline_size", outline_size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _ready() -> void:
	layer = 30
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # segura os toques: o menu só aparece depois
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.gui_input.connect(_on_input)

	var bg := ColorRect.new()
	bg.color = Color.BLACK
	_full(bg)

	if ResourceLoader.exists(PHOTO):
		_photo = TextureRect.new()
		_photo.texture = load(PHOTO) as Texture2D
		_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_photo.modulate = Color(0.6, 0.55, 0.5, 0.0)
		_full(_photo)

	_dim = ColorRect.new()   # escurece e pisca como lâmpada ruim
	_dim.color = Color(0, 0, 0, 0.55)
	_full(_dim)

	var v := _shader_rect(VIGNETTE)
	_vig_mat = v[1]

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	_full(box)
	_title = _label(TITLE_TEXT, 170, CREAM, RED, 22)
	_title.modulate.a = 0.0
	box.add_child(_title)
	_sub = _label(" ".join(SUB_TEXT.split("")), 40, Color(1, 1, 1), Color(0, 0, 0, 0.9), 8)
	_sub.visible_ratio = 0.0
	box.add_child(_sub)
	_credit = _label(CREDIT_TEXT, 34, CREAM, Color(0, 0, 0, 0.9), 8)
	_credit.modulate.a = 0.0
	box.add_child(_credit)

	_flash = ColorRect.new()
	_flash.color = Color(1.0, 0.1, 0.05, 0.0)
	_full(_flash)

	var g := _shader_rect(GRAIN)
	_grain_mat = g[1]

	_hint = _label("toque para pular", 22, Color(1, 1, 1, 0.6), Color(0, 0, 0, 0.8), 5)
	_root.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -24
	_hint.modulate.a = 0.0

	_boom = AudioStreamPlayer.new()
	_boom.stream = _make_boom()
	add_child(_boom)
	_play()


func _play() -> void:
	# foto aparece devagar e chega mais perto
	if _photo:
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_photo, "modulate:a", 1.0, 1.4)
		tw.tween_property(_photo, "scale", Vector2(1.28, 1.28), TOTAL).set_trans(Tween.TRANS_SINE)
	# a luz falha antes do título
	var fl := create_tween()
	fl.tween_interval(0.9)
	for i in 9:
		fl.tween_property(_dim, "color:a", randf_range(0.2, 0.85), randf_range(0.03, 0.14))
	fl.tween_property(_dim, "color:a", 0.45, 0.4)
	create_tween().tween_property(_hint, "modulate:a", 1.0, 0.6).set_delay(1.2)
	# título bate na tela, depois o subtítulo é escrito
	var seq := create_tween()
	seq.tween_interval(2.1)
	seq.tween_callback(_slam)
	seq.tween_interval(0.55)
	seq.tween_property(_sub, "visible_ratio", 1.0, 1.1)
	seq.tween_property(_credit, "modulate:a", 1.0, 0.6)
	seq.tween_interval(1.3)
	seq.tween_callback(_finish)


func _slam() -> void:
	_title_in = true
	_title.modulate.a = 1.0
	_title.scale = Vector2(3.4, 3.4)
	create_tween().tween_property(_title, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_flash.color.a = 0.85
	create_tween().tween_property(_flash, "color:a", 0.0, 0.5)
	create_tween().tween_method(func(x: float): _vig_mat.set_shader_parameter("pulse", x), 1.0, 0.15, 1.4)
	_shake = 26.0
	_boom.play()


func _process(delta: float) -> void:
	_grain_mat.set_shader_parameter("t", randf() * 10.0)
	_title.pivot_offset = _title.size / 2.0
	if _photo:
		_photo.pivot_offset = _photo.size / 2.0
	if _shake > 0.0:
		_root.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = maxf(_shake - delta * 50.0, 0.0)
		if _shake == 0.0:
			_root.position = Vector2.ZERO
	if _title_in:
		_glitch -= delta
		if _glitch > 0.0:
			_title.modulate = Color(1.0, 0.35, 0.35) if randf() < 0.5 else Color(0.5, 1.0, 1.0)
			_title.rotation = randf_range(-0.03, 0.03)
		else:
			_title.modulate = Color.WHITE
			_title.rotation = 0.0
			if randf() < 0.03:
				_glitch = 0.07


func _on_input(e: InputEvent) -> void:
	if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed) or (e is InputEventKey and e.pressed):
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func():
		finished.emit()
		queue_free())


# batida grave feita no código (não precisa de arquivo de som)
func _make_boom() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.9)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(rate)
		phase += TAU * (38.0 + 90.0 * exp(-t * 6.0)) / float(rate)
		var v := sin(phase) * exp(-t * 3.5) * 0.9 + randf_range(-1.0, 1.0) * exp(-t * 30.0) * 0.5
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
