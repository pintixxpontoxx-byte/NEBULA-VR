extends CanvasLayer

const Cfg = preload("res://settings.gd")
const IntroScript = preload("res://intro.gd")

signal play_pressed
signal recenter_pressed
signal grab_pressed
signal quit_pressed
signal host_pressed
signal join_pressed(ip: String)
signal leave_pressed
signal settings_changed
signal menu_shown
signal lobby_pressed
signal sandbox_pressed
signal sandbox_it_pressed
signal sandbox_reset_pressed
signal rip_pressed(kind: int)

const YELLOW := Color(1.0, 0.92, 0.55)
const TEAL := Color(0.3, 0.95, 0.9)
const RED := Color(1.0, 0.25, 0.2)

var menu: Control
var hud: Control
var title: Label
var play_btn: Button
var timer_label: Label
var role_label: Label
var alive_label: Label
var banner: Label
var red_flash: ColorRect
var laser_rect: ColorRect
var _laser_tween: Tween

var lobby_panel: Control
var lobby_play: Button
var lobby_note: Label        # avisos na aba do lobby
var sandbox_box: VBoxContainer   # botões do sandbox no HUD
var it_btn: Button
var hill_label: Label        # rei da colina: quanto falta na zona
var hide_label: Label        # esconde-esconde: contagem
var blind_rect: ColorRect    # tela preta do pegador vendado
var _all_grab := false       # rei da colina: todo mundo agarra
var grab_btn: Button
var rip_box: VBoxContainer   # arrancar braço / cabeça / partir ao meio (só aparece segurando alguém)
var _it := false             # você é o pegador (só ele vê o botão de agarrar)
var _choices: Array = []     # botões de opção, para manter os textos iguais
var _lobby_first: Button
var hud_layer: CanvasLayer   # separado para ir aos dois olhos no VR
var toast_label: Label
var status_label: Label
var online_label: Label   # código/IP da sala, visível na própria página ONLINE
var pages := {}
var first_focus := {}

var _title_tween: Tween
var _breathe_tween: Tween
var _banner_tween: Tween
var _toast_tween: Tween
var _last_sec := -1
var _gen := 0


func _ready() -> void:
	layer = 10
	Cfg.load_file()
	_build_menu()
	_build_lobby()
	_build_hud()
	hud.hide()
	lobby_panel.hide()
	var intro := IntroScript.new()   # abertura; o menu aparece quando ela acaba
	add_child(intro)
	intro.finished.connect(show_menu)


# ---------- Construção ----------

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, size: Vector2, font: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.add_theme_font_size_override("font_size", font)
	b.add_theme_color_override("font_color", Color(0.1, 0.08, 0.02))
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.draw_center = state != "focus"   # foco = borda branca (para o controle)
		sb.bg_color = YELLOW if state != "pressed" else Color(0.85, 0.75, 0.35)
		sb.set_corner_radius_all(14)
		sb.border_color = Color.WHITE if state == "focus" else Color(0.4, 0.33, 0.1)
		sb.set_border_width_all(6 if state == "focus" else 4)
		b.add_theme_stylebox_override(state, sb)
	for c in ["font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color(0.1, 0.08, 0.02))
	return b


func _build_menu() -> void:
	menu = Control.new()
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.02, 0.92)
	menu.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var main := _page("main")
	title = _label("GILLA", 96, YELLOW)
	main.add_child(title)
	main.add_child(_label("TRAINING MOBILE", 34, Color(0.8, 0.7, 0.35)))
	play_btn = _menu_button(main, "JOGAR", func(): play_pressed.emit())
	first_focus["main"] = play_btn
	_menu_button(main, "LOBBY", func(): lobby_pressed.emit())
	_menu_button(main, "ONLINE", func(): _show_page("online"))
	_menu_button(main, "CONFIGURAÇÕES", func(): _show_page("config"))
	_choice(main, "Modo", "mode", ["PEGA-PEGA", "ESCONDE-ESCONDE", "REI DA COLINA"], [0, 1, 2])
	status_label = _label("", 22, TEAL)
	main.add_child(status_label)

	var on := _page("online")
	on.add_child(_label("ONLINE", 48, YELLOW))
	online_label = _label("", 26, TEAL)
	online_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	online_label.custom_minimum_size.x = 560
	on.add_child(online_label)
	_field(on, "Seu nome", "nick")
	first_focus["online"] = _menu_button(on, "CRIAR SALA", func():
		host_pressed.emit())   # fica nesta página para você ver o código
	var ip := _field(on, "Código da sala", "ip")
	_menu_button(on, "ENTRAR NA SALA", func():
		join_pressed.emit(ip.text.strip_edges()))
	_choice(on, "Microfone", "mic", ["DESLIGADO", "LIGADO"], [false, true])
	_menu_button(on, "SAIR DA SALA", func():
		leave_pressed.emit())
	_menu_button(on, "VOLTAR", func(): _show_page("main"))

	var cf := _page("config")
	cf.add_child(_label("CÂMERA", 36, YELLOW))
	first_focus["config"] = _slider(cf, "Sensibilidade toque/mouse", "sens_touch", 0.2, 3.0)
	_slider(cf, "Sensibilidade giroscópio", "sens_gyro", 0.2, 10.0)
	_slider(cf, "Sensibilidade controle", "sens_pad", 0.2, 3.0)
	_choice(cf, "Giroscópio", "gyro", ["DESLIGADO", "LIGADO"], [false, true])
	_choice(cf, "Botão agarrar/soltar", "grab_btn", ["DESLIGADO", "LIGADO"], [false, true])
	_choice(cf, "Sangue e membros arrancados", "gore", ["DESLIGADO", "LIGADO"], [false, true])
	_choice(cf, "Inverter cima/baixo", "invert_y", ["NÃO", "SIM"], [false, true])
	cf.add_child(_label("VISUAL", 36, YELLOW))
	_choice(cf, "Nível de realismo", "realism", ["BAIXO", "MÉDIO", "ALTO", "EXTREMO"], [0, 1, 2, 3])
	_choice(cf, "VR Box", "vr", ["DESLIGADO", "LIGADO"], [false, true])
	_slider(cf, "VR: tamanho das telas", "vr_size", 0.5, 1.0, 0.05)
	_slider(cf, "VR: espaço no meio", "vr_gap", 0.0, 0.2, 0.01)
	_slider(cf, "VR: curva da lente", "vr_lens", 0.0, 0.6, 0.05)
	_choice(cf, "Bots", "bots", ["0", "1", "2", "3", "4", "5", "6", "7"], range(8))
	cf.add_child(_label("CONTROLE", 36, YELLOW))
	_choice(cf, "Modo de controle", "control", ["BRAÇOS", "ANDAR (CLÁSSICO)", "2 BRAÇOS + CÂMERA", "MÃOS (CÂMERA)", "MÃOS ROBÓTICO"], [0, 1, 2, 3, 4])
	_slider(cf, "Zona morta do analógico", "deadzone", 0.05, 0.5, 0.05)
	_choice(cf, "Trocar analógicos", "swap_sticks", ["NÃO", "SIM"], [false, true])
	cf.add_child(_label("Braços: cada analógico move uma mão. LB/RB giram.\n2 braços + câmera: esquerdo move as duas mãos, direito mexe a tela.\nAndar: um analógico anda, outro olha, A pula.\nX centraliza · START sai", 20, TEAL))
	_menu_button(cf, "VOLTAR", func(): _show_page("main"))


func _page(id: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	menu.add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 14)
	sc.add_child(box)
	pages[id] = sc
	return box


func _show_page(id: String) -> void:
	for k in pages:
		pages[k].visible = k == id
	first_focus[id].grab_focus()


func _menu_button(box: Control, text: String, action: Callable) -> Button:
	var b := _button(text, Vector2(400, 72), 32)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(b)
	b.pressed.connect(action)
	return b


func _row(box: Control, text: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	r.add_theme_constant_override("separation", 16)
	box.add_child(r)
	var l := _label(text, 24, YELLOW)
	l.custom_minimum_size.x = 330
	r.add_child(l)
	return r


func _save(key: String, value: Variant) -> void:
	Cfg.put(key, value)
	Cfg.save_file()
	for c in _choices:   # [botão, chave, nomes, valores]
		c[0].text = c[2][maxi(c[3].find(Cfg.data[c[1]]), 0)]
	_refresh_grab()
	settings_changed.emit()


func _field(box: Control, text: String, key: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(Cfg.data[key])
	e.custom_minimum_size = Vector2(340, 56)
	e.add_theme_font_size_override("font_size", 28)
	e.max_length = 12 if key == "nick" else 40
	_row(box, text).add_child(e)
	e.text_changed.connect(func(t: String): _save(key, t.strip_edges()))
	return e


func _slider(box: Control, text: String, key: String, lo: float, hi: float, step: float = 0.1) -> HSlider:
	var r := _row(box, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Cfg.data[key]
	s.custom_minimum_size = Vector2(260, 56)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(s)
	var v := _label("%.2f" % s.value, 24, TEAL)
	v.custom_minimum_size.x = 70
	r.add_child(v)
	s.value_changed.connect(func(x: float):
		v.text = "%.2f" % x
		_save(key, x))
	return s


# botão que troca de opção a cada toque
func _choice(box: Control, text: String, key: String, names: Array, values: Array, label_w: float = 330.0, button_w: float = 340.0) -> Button:
	var b := _cycle_button(key, names, values, Vector2(button_w, 56), 24)
	var r := _row(box, text)
	var l: Label = r.get_child(0)
	l.custom_minimum_size.x = label_w
	r.add_child(b)
	return b


func _cycle_button(key: String, names: Array, values: Array, size: Vector2, font: int) -> Button:
	var b := _button(names[maxi(values.find(Cfg.data[key]), 0)], size, font)
	_choices.append([b, key, names, values])
	b.pressed.connect(func():
		var n: int = (values.find(Cfg.data[key]) + 1) % values.size()
		_save(key, values[n]))
	return b


# pisca duas vezes e deixa a tela avermelhada enquanto durar
func laser_flash(duration: float) -> void:
	_pop_text("VISÃO LASER!", RED)
	stop_laser()
	_laser_tween = create_tween()
	for i in 2:
		_laser_tween.tween_property(laser_rect, "color:a", 0.6, 0.08)
		_laser_tween.tween_property(laser_rect, "color:a", 0.0, 0.18)
	_laser_tween.tween_property(laser_rect, "color:a", 0.18, 0.1)
	_laser_tween.tween_interval(maxf(duration - 0.92, 0.0))
	_laser_tween.tween_property(laser_rect, "color:a", 0.0, 0.3)


func stop_laser() -> void:
	if _laser_tween:
		_laser_tween.kill()
	laser_rect.color.a = 0.0


func toggle_mic() -> void:
	_save("mic", not Cfg.data.mic)
	toast("MICROFONE LIGADO" if Cfg.data.mic else "MICROFONE DESLIGADO")


# ---------- Lobby (escolher roupa) ----------

func _build_lobby() -> void:
	lobby_panel = Control.new()
	lobby_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lobby_panel)
	lobby_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.02, 0.85)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	for c in [bg, sc]:
		lobby_panel.add_child(c)
		c.anchor_left = 0.54
		c.anchor_right = 1.0
		c.anchor_bottom = 1.0
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	sc.add_child(box)
	box.add_child(_label("LOBBY", 44, YELLOW))
	var cloth := ["VERMELHO", "AZUL", "PRETO", "AMARELO", "ROSA", "BRANCO"]
	var rows := [
		["Chapéu", "hat", ["NENHUM", "CARTOLA", "GORRO", "BONÉ", "COROA"]],
		["Óculos", "glasses", ["NENHUM", "ESCUROS", "REDONDOS"]],
		["Roupa", "shirt", ["NENHUMA", "CAMISETA", "LISTRADA", "CAPA"]],
		["Cor da roupa", "shirt_color", cloth],
		["Pescoço", "neck", ["NADA", "GRAVATA", "COLAR"]],
		["Cor do macaco", "color", Cfg.COLOR_NAMES],
	]
	for row in rows:
		var b := _choice(box, row[0], row[1], row[2], range(row[2].size()), 170.0, 240.0)
		if _lobby_first == null:
			_lobby_first = b
	_choice(box, "Modo", "mode", ["PEGA-PEGA", "ESCONDE-ESCONDE", "REI DA COLINA"], [0, 1, 2], 170.0, 240.0)
	_choice(box, "Microfone", "mic", ["DESLIGADO", "LIGADO"], [false, true], 170.0, 240.0)
	lobby_note = _label("", 20, TEAL)
	lobby_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_note.custom_minimum_size.x = 380
	box.add_child(lobby_note)
	_menu_button(box, "SANDBOX", func(): sandbox_pressed.emit())
	lobby_play = _menu_button(box, "JOGAR", func(): play_pressed.emit())
	_menu_button(box, "VOLTAR", show_menu)
	lobby_panel.hide()


func show_lobby() -> void:
	_gen += 1
	menu.hide()
	hud.hide()
	lobby_panel.show()
	lobby_note.text = ""
	_lobby_first.grab_focus()


func set_status(text: String) -> void:
	status_label.text = text
	online_label.text = text


func set_lobby(text: String, can_play: bool) -> void:
	status_label.text = text
	online_label.text = text
	play_btn.disabled = not can_play
	lobby_play.disabled = not can_play
	play_btn.text = "JOGAR" if can_play else "ESPERANDO..."


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 11
	add_child(hud_layer)
	hud = Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	role_label = _label("FUGINDO", 30, TEAL)
	hud.add_child(role_label)
	role_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	role_label.offset_left = 28
	role_label.offset_top = 20

	timer_label = _label("02:00", 56, YELLOW)
	hud.add_child(timer_label)
	timer_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	timer_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	timer_label.offset_top = 10

	alive_label = _label("VIVOS 8/8", 30, YELLOW)
	hud.add_child(alive_label)
	alive_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	alive_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	alive_label.offset_right = -28
	alive_label.offset_top = 20

	banner = _label("", 70, YELLOW)
	banner.modulate.a = 0.0
	hud.add_child(banner)
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.grow_vertical = Control.GROW_DIRECTION_BOTH

	toast_label = _label("", 30, YELLOW)
	toast_label.modulate.a = 0.0
	hud.add_child(toast_label)
	toast_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toast_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_label.offset_top = 100

	var quit := _button("SAIR", Vector2(120, 56), 24)
	quit.focus_mode = Control.FOCUS_NONE
	hud.add_child(quit)
	quit.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	quit.offset_left = 24
	quit.offset_top = 76
	quit.modulate.a = 0.7
	quit.pressed.connect(func(): quit_pressed.emit())

	var mic := _cycle_button("mic", ["MIC: NÃO", "MIC: SIM"], [false, true], Vector2(160, 56), 22)
	mic.focus_mode = Control.FOCUS_NONE
	hud.add_child(mic)
	mic.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	mic.offset_left = 156
	mic.offset_top = 76
	mic.modulate.a = 0.7

	var view := _cycle_button("third", ["VISÃO: 1ª", "VISÃO: 3ª"], [false, true], Vector2(170, 56), 22)
	view.focus_mode = Control.FOCUS_NONE
	hud.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	view.offset_left = 328
	view.offset_top = 76
	view.modulate.a = 0.7

	grab_btn = _button("AGARRAR / SOLTAR", Vector2(300, 80), 28)
	grab_btn.focus_mode = Control.FOCUS_NONE
	hud.add_child(grab_btn)
	grab_btn.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	grab_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	grab_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	grab_btn.offset_bottom = -100
	grab_btn.modulate.a = 0.85
	grab_btn.pressed.connect(func(): grab_pressed.emit())
	_refresh_grab()

	var recenter := _button("CENTRALIZAR", Vector2(220, 60), 24)
	recenter.focus_mode = Control.FOCUS_NONE
	hud.add_child(recenter)
	recenter.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	recenter.grow_horizontal = Control.GROW_DIRECTION_BOTH
	recenter.grow_vertical = Control.GROW_DIRECTION_BEGIN
	recenter.offset_bottom = -20
	recenter.modulate.a = 0.7
	recenter.pressed.connect(func(): recenter_pressed.emit())

	# esconde-esconde: tela preta do pegador e contagem
	blind_rect = ColorRect.new()
	blind_rect.color = Color.BLACK
	blind_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(blind_rect)
	hud.move_child(blind_rect, 0)   # atrás dos textos
	blind_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blind_rect.hide()

	hide_label = _label("", 64, YELLOW)
	hud.add_child(hide_label)
	hide_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	hide_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hide_label.offset_top = 190
	hide_label.hide()

	# rei da colina: progresso na zona
	hill_label = _label("", 34, YELLOW)
	hud.add_child(hill_label)
	hill_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hill_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hill_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hill_label.offset_bottom = -190
	hill_label.hide()

	# arrancar pedaços de quem você está segurando
	rip_box = VBoxContainer.new()
	rip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rip_box.add_theme_constant_override("separation", 10)
	hud.add_child(rip_box)
	rip_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	rip_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	rip_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	rip_box.offset_right = -24
	var rip_names := ["ARRANCAR BRAÇO", "ARRANCAR CABEÇA", "PARTIR AO MEIO"]
	for k in 3:
		var rb := _button(rip_names[k], Vector2(320, 64), 24)
		rb.focus_mode = Control.FOCUS_NONE
		rb.modulate = Color(1.0, 0.55, 0.5, 0.9)
		rb.pressed.connect(func(): rip_pressed.emit(k))
		rip_box.add_child(rb)
	rip_box.hide()

	# botões do sandbox (só aparecem lá)
	sandbox_box = VBoxContainer.new()
	sandbox_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sandbox_box.add_theme_constant_override("separation", 10)
	hud.add_child(sandbox_box)
	sandbox_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	sandbox_box.offset_left = 24
	sandbox_box.offset_top = 148
	it_btn = _button("VIRAR PEGADOR", Vector2(320, 64), 26)
	it_btn.focus_mode = Control.FOCUS_NONE
	it_btn.pressed.connect(func(): sandbox_it_pressed.emit())
	sandbox_box.add_child(it_btn)
	var reset_btn := _button("RESETAR", Vector2(320, 64), 26)
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.pressed.connect(func(): sandbox_reset_pressed.emit())
	sandbox_box.add_child(reset_btn)
	sandbox_box.hide()

	red_flash = ColorRect.new()
	red_flash.color = Color(0.8, 0.0, 0.0, 0.0)
	red_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(red_flash)
	red_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	laser_rect = ColorRect.new()
	laser_rect.color = Color(1.0, 0.1, 0.05, 0.0)
	laser_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(laser_rect)
	laser_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ---------- Menu ----------

func show_menu() -> void:
	_gen += 1
	hud.hide()
	lobby_panel.hide()
	menu.show()
	_show_page("main")
	menu.modulate.a = 0.0
	menu.position.y = 80.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(menu, "modulate:a", 1.0, 0.5)
	tw.tween_property(menu, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_flicker_title()
	_breathe(play_btn)
	menu_shown.emit()


func _flicker_title() -> void:
	if _title_tween:
		_title_tween.kill()
	_title_tween = create_tween().set_loops()
	for i in 6:
		_title_tween.tween_property(title, "modulate:a", randf_range(0.3, 1.0), randf_range(0.03, 0.12))
	_title_tween.tween_property(title, "modulate:a", 1.0, 1.2)


func _breathe(c: Control) -> void:
	c.pivot_offset = c.size / 2.0
	if _breathe_tween:
		_breathe_tween.kill()
	var tw := create_tween().set_loops()
	_breathe_tween = tw
	tw.tween_property(c, "scale", Vector2(1.04, 1.04), 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "scale", Vector2.ONE, 0.9).set_trans(Tween.TRANS_SINE)


# ---------- HUD ----------

func start_countdown(n: int = 3) -> void:
	_gen += 1
	var gen := _gen
	if _banner_tween:
		_banner_tween.kill()
	menu.hide()
	lobby_panel.hide()
	hud.show()
	sandbox_box.hide()
	for i in range(n, 0, -1):
		_pop_text(str(i), YELLOW)
		await get_tree().create_timer(1.0).timeout
		if gen != _gen:
			return
	_pop_text("CORRA!", RED)


# ajusta a tela para o modo da rodada (0 pega-pega · 1 esconde-esconde · 2 rei da colina)
func set_mode(m: int) -> void:
	_all_grab = m == 2   # na colina todo mundo agarra
	_refresh_grab()
	alive_label.visible = m != 2
	hill_label.visible = m == 2
	hill_label.text = ""
	hide_label.hide()
	blind_rect.hide()
	if m == 2:
		role_label.text = "REI DA COLINA"
		role_label.add_theme_color_override("font_color", YELLOW)


func set_hide(text: String, blind: bool) -> void:
	hide_label.visible = text != ""
	hide_label.text = text
	blind_rect.visible = blind


func set_hill(text: String) -> void:
	hill_label.text = text


# entra no sandbox: sem tempo, sem contagem de vivos, com os botões de teste
func set_holding(on: bool) -> void:
	if rip_box != null and rip_box.visible != on:
		rip_box.visible = on


func start_sandbox() -> void:
	_all_grab = true   # no sandbox todo mundo agarra
	_refresh_grab()
	_gen += 1
	if _banner_tween:
		_banner_tween.kill()
	menu.hide()
	lobby_panel.hide()
	hud.show()
	sandbox_box.show()
	timer_label.text = "SANDBOX"
	_last_sec = -1
	timer_label.add_theme_color_override("font_color", TEAL)
	alive_label.text = ""
	_pop_text("SANDBOX", TEAL)


func toast(text: String) -> void:
	if _toast_tween:
		_toast_tween.kill()
	toast_label.text = text
	toast_label.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.5).set_delay(2.0)


func set_time(seconds: float) -> void:
	var s := maxi(0, ceili(seconds))
	if s == _last_sec:   # o texto só muda 1x por segundo (antes refazia o texto todo quadro)
		return
	timer_label.text = "%02d:%02d" % [floori(s / 60.0), s % 60]
	if s <= 10 and s != _last_sec:
		timer_label.add_theme_color_override("font_color", RED)
		timer_label.pivot_offset = timer_label.size / 2.0
		timer_label.scale = Vector2(1.3, 1.3)
		create_tween().tween_property(timer_label, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif s > 10:
		timer_label.add_theme_color_override("font_color", YELLOW)
	_last_sec = s


func set_alive(alive: int, total: int) -> void:
	alive_label.text = "VIVOS %d/%d" % [alive, total]


# o botão só aparece para o pegador e se estiver ligado nas configurações
func _refresh_grab() -> void:
	if grab_btn != null:
		grab_btn.visible = (_it or _all_grab) and bool(Cfg.data.get("grab_btn", true))


func set_role(infected: bool) -> void:
	_it = infected
	_refresh_grab()
	if it_btn != null:
		it_btn.disabled = infected
		it_btn.text = "VOCÊ É PEGADOR" if infected else "VIRAR PEGADOR"
	role_label.text = "PEGADOR" if infected else "FUGINDO"
	role_label.add_theme_color_override("font_color", RED if infected else TEAL)
	role_label.pivot_offset = role_label.size / 2.0
	role_label.scale = Vector2(1.5, 1.5)
	create_tween().tween_property(role_label, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func flash_death() -> void:
	_it = true   # quem morre volta como pegador
	_refresh_grab()
	red_flash.color.a = 0.85
	create_tween().tween_property(red_flash, "color:a", 0.0, 2.0)
	_pop_text("VOCÊ MORREU!", RED)
	toast("VOCÊ VOLTA COMO PEGADOR!\nToque à esquerda (B ou RT) para agarrar")
	_shake()


func flash_infected() -> void:
	red_flash.color.a = 0.6
	create_tween().tween_property(red_flash, "color:a", 0.0, 0.9)
	_pop_text("FOI PEGO!", RED)
	toast("PEGUE QUEM SOBROU!\nToque à esquerda (B ou RT) para agarrar")
	_shake()
	set_role(true)


func show_result(text: String, win: bool) -> void:
	hud.show()
	banner.text = text
	banner.add_theme_color_override("font_color", TEAL if win else RED)
	banner.reset_size()
	banner.pivot_offset = banner.size / 2.0
	banner.modulate.a = 1.0
	banner.scale = Vector2(0.3, 0.3)
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(banner, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(2.5)
	_banner_tween.tween_property(banner, "modulate:a", 0.0, 0.4)
	_banner_tween.tween_callback(show_menu)


func _pop_text(text: String, color: Color) -> void:
	banner.text = text
	banner.add_theme_color_override("font_color", color)
	banner.reset_size()
	banner.pivot_offset = banner.size / 2.0
	banner.modulate.a = 1.0
	banner.scale = Vector2(1.9, 1.9)
	if _banner_tween:
		_banner_tween.kill()
	var tw := create_tween()
	_banner_tween = tw
	tw.tween_property(banner, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "modulate:a", 0.0, 0.4).set_delay(0.35)


func _shake(strength: float = 14.0) -> void:
	var tw := create_tween()
	for i in 8:
		tw.tween_property(hud, "position", Vector2(randf_range(-strength, strength), randf_range(-strength, strength)), 0.04)
	tw.tween_property(hud, "position", Vector2.ZERO, 0.05)
