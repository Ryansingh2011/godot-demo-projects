class_name GameHUD
extends CanvasLayer

## High-contrast AMOLED HUD, Title overlay, Pause menu (with live GLES3 render-scale
## and auto-gas toggles), and Finish summary screen.

signal start_requested()
signal resume_requested()
signal restart_requested()
signal menu_requested()
signal pause_requested()
signal color_selected(idx: int)
signal scale_selected(scale_val: float)
signal audio_toggled()
signal autogas_toggled()

const COLOR_SWATCHES: Array[Color] = [
	Color(1.0, 0.40, 0.14), # Solar Orange
	Color(0.0, 0.85, 1.0),  # Cyber Cyan
	Color(0.55, 1.0, 0.22), # Lime Pulse
]

var touch_controls: TouchControls
var minimap: Minimap

var _race_root: Control
var _menu_root: Control
var _pause_root: Control
var _finish_root: Control

var _pos_label: Label
var _lap_label: Label
var _time_label: Label
var _best_label: Label
var _speed_label: Label
var _nitro_bar: ProgressBar
var _countdown_label: Label
var _perf_label: Label

var _finish_pos_label: Label
var _finish_stats_label: Label
var _menu_best_label: Label
var _audio_btn: Button
var _autogas_btn: Button
var _scale_btns: Array[Button] = []
var _swatch_btns: Array[Button] = []

var _selected_color: int = 0
var _selected_scale: float = 1.0
var _audio_on: bool = true
var _autogas_on: bool = false


func _ready() -> void:
	layer = 10
	_build_touch_layer()
	_build_race_hud()
	_build_menu_overlay()
	_build_pause_overlay()
	_build_finish_overlay()
	show_menu(0.0)


func _build_touch_layer() -> void:
	touch_controls = TouchControls.new()
	touch_controls.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_controls.visible = false
	add_child(touch_controls)


func _make_panel_style(bg: Color, border: Color, radius: int = 12, border_w: int = 1) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _make_button(text: String, bg: Color, border: Color, min_size: Vector2, font_size: int = 18) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	btn.add_theme_stylebox_override("normal", _make_panel_style(bg, border, 12, 2))
	btn.add_theme_stylebox_override("hover", _make_panel_style(bg.lightened(0.18), border.lightened(0.2), 12, 2))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(border, Color.WHITE, 12, 2))
	return btn


func _make_label(text: String, size_px: int, col: Color) -> Label:
	var lb: Label = Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size_px)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.72))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	return lb


func _build_race_hud() -> void:
	_race_root = Control.new()
	_race_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_race_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_race_root)

	# Top-left: Position + Lap + Perf pill.
	var tl_panel: PanelContainer = PanelContainer.new()
	tl_panel.position = Vector2(26, 16)
	tl_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.04, 0.09, 0.65), Color(1.0, 0.45, 0.18, 0.40), 12, 1))
	tl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_race_root.add_child(tl_panel)

	var tl_vbox: VBoxContainer = VBoxContainer.new()
	tl_vbox.add_theme_constant_override("separation", 2)
	tl_panel.add_child(tl_vbox)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 18)
	tl_vbox.add_child(top_row)

	_pos_label = _make_label("1/4", 26, Color(1.0, 0.62, 0.16))
	_lap_label = _make_label("LAP 1/3", 20, Color(0.95, 0.96, 1.0))
	top_row.add_child(_pos_label)
	top_row.add_child(_lap_label)

	_perf_label = _make_label("60 FPS · 16.6ms", 12, Color(0.45, 0.95, 0.72))
	tl_vbox.add_child(_perf_label)

	# Top-center: Race Timer & Best lap.
	var tc_panel: PanelContainer = PanelContainer.new()
	tc_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc_panel.position = Vector2(-112, 16)
	tc_panel.custom_minimum_size = Vector2(224, 0)
	tc_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.04, 0.09, 0.62), Color(0.0, 0.85, 1.0, 0.30), 12, 1))
	tc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_race_root.add_child(tc_panel)

	var tc_v: VBoxContainer = VBoxContainer.new()
	tc_v.alignment = BoxContainer.ALIGNMENT_CENTER
	tc_v.add_theme_constant_override("separation", 0)
	tc_panel.add_child(tc_v)

	_time_label = _make_label("00:00.00", 22, Color(0.97, 0.98, 1.0))
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_best_label = _make_label("BEST --:--.--", 12, Color(0.65, 0.78, 0.92))
	_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc_v.add_child(_time_label)
	tc_v.add_child(_best_label)

	# Top-right: Pause button + Minimap.
	var tr_box: HBoxContainer = HBoxContainer.new()
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.position = Vector2(-214, 16)
	tr_box.add_theme_constant_override("separation", 10)
	_race_root.add_child(tr_box)

	var pause_btn: Button = _make_button("II", Color(0.06, 0.06, 0.12, 0.68), Color(0.75, 0.82, 0.95, 0.45), Vector2(46, 46), 18)
	pause_btn.pressed.connect(func() -> void: pause_requested.emit())
	tr_box.add_child(pause_btn)

	minimap = Minimap.new()
	minimap.custom_minimum_size = Vector2(132, 118)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(minimap)

	# Bottom-center: Speedometer + Nitro Gauge (clear of both thumb zones).
	var bc_panel: PanelContainer = PanelContainer.new()
	bc_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_panel.position = Vector2(-115, -92)
	bc_panel.custom_minimum_size = Vector2(230, 0)
	bc_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.04, 0.09, 0.66), Color(0.0, 0.90, 1.0, 0.35), 14, 1))
	bc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_race_root.add_child(bc_panel)

	var bc_v: VBoxContainer = VBoxContainer.new()
	bc_v.add_theme_constant_override("separation", 4)
	bc_panel.add_child(bc_v)

	_speed_label = _make_label("0 KM/H", 26, Color(0.98, 0.98, 1.0))
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bc_v.add_child(_speed_label)

	_nitro_bar = ProgressBar.new()
	_nitro_bar.custom_minimum_size = Vector2(190, 12)
	_nitro_bar.max_value = 1.0
	_nitro_bar.value = 0.5
	_nitro_bar.show_percentage = false
	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.12, 0.14, 0.22, 0.95)
	bar_bg.set_corner_radius_all(6)
	var bar_fg: StyleBoxFlat = StyleBoxFlat.new()
	bar_fg.bg_color = Color(0.0, 0.92, 1.0, 1.0)
	bar_fg.set_corner_radius_all(6)
	_nitro_bar.add_theme_stylebox_override("background", bar_bg)
	_nitro_bar.add_theme_stylebox_override("fill", bar_fg)
	bc_v.add_child(_nitro_bar)

	# Big centered countdown banner.
	_countdown_label = _make_label("", 86, Color(1.0, 0.82, 0.22))
	_countdown_label.set_anchors_preset(Control.PRESET_CENTER)
	_countdown_label.position = Vector2(-140, -68)
	_countdown_label.custom_minimum_size = Vector2(280, 110)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.visible = false
	_race_root.add_child(_countdown_label)


func _build_menu_overlay() -> void:
	_menu_root = Control.new()
	_menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu_root)

	var card: PanelContainer = PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.position = Vector2(-235, -165)
	card.custom_minimum_size = Vector2(470, 0)
	card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.04, 0.11, 0.82), Color(1.0, 0.45, 0.18, 0.55), 18, 2))
	_menu_root.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	var title: Label = _make_label("APEX 60", 48, Color(1.0, 0.55, 0.18))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var sub: Label = _make_label("GLES3 LOW-POLY ARCADE · 20:9 · 60 FPS TARGET", 13, Color(0.0, 0.90, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)

	_menu_best_label = _make_label("BEST LAP  --:--.--", 14, Color(0.84, 0.88, 0.96))
	_menu_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_menu_best_label)

	# Car paint swatch selector.
	var sw_row: HBoxContainer = HBoxContainer.new()
	sw_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sw_row.add_theme_constant_override("separation", 14)
	vb.add_child(sw_row)
	var names: Array[String] = ["SOLAR", "CYAN", "LIME"]
	for i in COLOR_SWATCHES.size():
		var col: Color = COLOR_SWATCHES[i]
		var idx: int = i
		var sb: Button = _make_button(names[i], Color(col.r * 0.35, col.g * 0.35, col.b * 0.35, 0.95), col, Vector2(96, 40), 14)
		sb.pressed.connect(func() -> void:
			_selected_color = idx
			_refresh_swatch_buttons()
			color_selected.emit(idx)
		)
		sw_row.add_child(sb)
		_swatch_btns.append(sb)
	_refresh_swatch_buttons()

	var play_btn: Button = _make_button("RACE", Color(0.95, 0.36, 0.14, 0.96), Color(1.0, 0.78, 0.32, 0.95), Vector2(220, 56), 26)
	play_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	play_btn.pressed.connect(func() -> void: start_requested.emit())
	vb.add_child(play_btn)

	var hint: Label = _make_label("TOUCH: L/R Slide Steer · GAS · BRK · DRIFT · NITRO   |   KEYS: WASD / Arrows · Space · Shift", 11, Color(0.66, 0.72, 0.84))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(hint)


func _build_pause_overlay() -> void:
	_pause_root = Control.new()
	_pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_root.visible = false
	add_child(_pause_root)

	var card: PanelContainer = PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.position = Vector2(-215, -172)
	card.custom_minimum_size = Vector2(430, 0)
	card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.04, 0.11, 0.88), Color(0.0, 0.88, 1.0, 0.50), 16, 2))
	_pause_root.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	var t: Label = _make_label("PAUSED", 30, Color(0.96, 0.97, 1.0))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	var sc_lbl: Label = _make_label("3D RENDER SCALE (Adreno 610 Tuning)", 12, Color(0.65, 0.80, 0.95))
	sc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sc_lbl)

	var sc_row: HBoxContainer = HBoxContainer.new()
	sc_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sc_row.add_theme_constant_override("separation", 8)
	vb.add_child(sc_row)
	var scales: Array[float] = [0.75, 0.85, 1.0]
	var slabels: Array[String] = ["0.75× LOW", "0.85× BAL", "1.0× HIGH"]
	for i in scales.size():
		var sv: float = scales[i]
		var sb: Button = _make_button(slabels[i], Color(0.08, 0.10, 0.18, 0.9), Color(0.35, 0.55, 0.78, 0.7), Vector2(114, 38), 13)
		sb.pressed.connect(func() -> void:
			_selected_scale = sv
			_refresh_scale_buttons()
			scale_selected.emit(sv)
		)
		sc_row.add_child(sb)
		_scale_btns.append(sb)
	_refresh_scale_buttons()

	var tog_row: HBoxContainer = HBoxContainer.new()
	tog_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tog_row.add_theme_constant_override("separation", 10)
	vb.add_child(tog_row)

	_autogas_btn = _make_button("AUTO-GAS: OFF", Color(0.10, 0.12, 0.20, 0.9), Color(0.22, 1.0, 0.62, 0.65), Vector2(170, 40), 14)
	_autogas_btn.pressed.connect(func() -> void: autogas_toggled.emit())
	tog_row.add_child(_autogas_btn)

	_audio_btn = _make_button("AUDIO: ON", Color(0.10, 0.12, 0.20, 0.9), Color(0.0, 0.88, 1.0, 0.65), Vector2(170, 40), 14)
	_audio_btn.pressed.connect(func() -> void: audio_toggled.emit())
	tog_row.add_child(_audio_btn)

	var res_btn: Button = _make_button("RESUME", Color(0.95, 0.36, 0.14, 0.95), Color(1.0, 0.78, 0.32, 0.9), Vector2(220, 46), 19)
	res_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	res_btn.pressed.connect(func() -> void: resume_requested.emit())
	vb.add_child(res_btn)

	var bot_row: HBoxContainer = HBoxContainer.new()
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_row.add_theme_constant_override("separation", 12)
	vb.add_child(bot_row)

	var rst_btn: Button = _make_button("RESTART", Color(0.12, 0.14, 0.22, 0.92), Color(0.70, 0.78, 0.92, 0.65), Vector2(140, 40), 15)
	rst_btn.pressed.connect(func() -> void: restart_requested.emit())
	bot_row.add_child(rst_btn)

	var mnu_btn: Button = _make_button("MENU", Color(0.12, 0.14, 0.22, 0.92), Color(0.70, 0.78, 0.92, 0.65), Vector2(140, 40), 15)
	mnu_btn.pressed.connect(func() -> void: menu_requested.emit())
	bot_row.add_child(mnu_btn)


func _build_finish_overlay() -> void:
	_finish_root = Control.new()
	_finish_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_finish_root.visible = false
	add_child(_finish_root)

	var card: PanelContainer = PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.position = Vector2(-215, -148)
	card.custom_minimum_size = Vector2(430, 0)
	card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.04, 0.11, 0.88), Color(1.0, 0.72, 0.22, 0.72), 18, 2))
	_finish_root.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	_finish_pos_label = _make_label("1ST PLACE!", 44, Color(1.0, 0.80, 0.22))
	_finish_pos_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_finish_pos_label)

	_finish_stats_label = _make_label("", 17, Color(0.92, 0.94, 0.98))
	_finish_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_finish_stats_label)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	vb.add_child(row)

	var again_btn: Button = _make_button("RACE AGAIN", Color(0.95, 0.36, 0.14, 0.96), Color(1.0, 0.78, 0.32, 0.95), Vector2(168, 48), 18)
	again_btn.pressed.connect(func() -> void: restart_requested.emit())
	row.add_child(again_btn)

	var menu_btn: Button = _make_button("MENU", Color(0.12, 0.14, 0.22, 0.92), Color(0.70, 0.78, 0.92, 0.70), Vector2(130, 48), 18)
	menu_btn.pressed.connect(func() -> void: menu_requested.emit())
	row.add_child(menu_btn)


func _refresh_swatch_buttons() -> void:
	for i in _swatch_btns.size():
		var col: Color = COLOR_SWATCHES[i]
		var sel: bool = (i == _selected_color)
		var bg: Color = col.darkened(0.32 if sel else 0.65)
		var bd: Color = Color.WHITE if sel else col
		_swatch_btns[i].add_theme_stylebox_override("normal", _make_panel_style(bg, bd, 10, 3 if sel else 1))


func _refresh_scale_buttons() -> void:
	var vals: Array[float] = [0.75, 0.85, 1.0]
	for i in _scale_btns.size():
		var sel: bool = absf(vals[i] - _selected_scale) < 0.02
		var bg: Color = Color(0.0, 0.45, 0.60, 0.95) if sel else Color(0.08, 0.10, 0.18, 0.9)
		var bd: Color = Color(0.45, 1.0, 1.0) if sel else Color(0.35, 0.55, 0.78, 0.6)
		_scale_btns[i].add_theme_stylebox_override("normal", _make_panel_style(bg, bd, 10, 2 if sel else 1))


func sync_settings(audio_on: bool, autogas_on: bool, scale_val: float) -> void:
	_audio_on = audio_on
	_autogas_on = autogas_on
	_selected_scale = scale_val
	_audio_btn.text = "AUDIO: ON" if audio_on else "AUDIO: OFF"
	_autogas_btn.text = "AUTO-GAS: ON" if autogas_on else "AUTO-GAS: OFF"
	touch_controls.auto_gas = autogas_on
	touch_controls.queue_redraw()
	_refresh_scale_buttons()


func show_menu(saved_best: float) -> void:
	_menu_root.visible = true
	_race_root.visible = false
	_pause_root.visible = false
	_finish_root.visible = false
	touch_controls.visible = false
	touch_controls.clear_touches()
	_menu_best_label.text = "BEST LAP  " + format_time(saved_best)


func show_race() -> void:
	_menu_root.visible = false
	_race_root.visible = true
	_pause_root.visible = false
	_finish_root.visible = false
	touch_controls.visible = true


func show_paused() -> void:
	_pause_root.visible = true
	touch_controls.visible = false
	touch_controls.clear_touches()


func show_finish(rank: int, total_time: float, best_lap: float, saved_best: float) -> void:
	_pause_root.visible = false
	_finish_root.visible = true
	touch_controls.visible = false
	touch_controls.clear_touches()
	var suffix: String = "TH"
	if rank == 1:
		suffix = "ST"
	elif rank == 2:
		suffix = "ND"
	elif rank == 3:
		suffix = "RD"
	_finish_pos_label.text = "%d%s PLACE!" % [rank, suffix]
	_finish_pos_label.add_theme_color_override("font_color", Color(1.0, 0.80, 0.22) if rank == 1 else Color(0.0, 0.90, 1.0))
	_finish_stats_label.text = "TIME  %s\nRACE BEST  %s\nALL-TIME BEST  %s" % [
		format_time(total_time),
		format_time(best_lap),
		format_time(saved_best),
	]


func set_countdown(text: String) -> void:
	_countdown_label.visible = text != ""
	_countdown_label.text = text
	if text == "GO!":
		_countdown_label.add_theme_color_override("font_color", Color(0.22, 1.0, 0.58))
	else:
		_countdown_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.22))


func update_race_hud(rank: int, lap_num: int, total_laps: int, race_time: float, best_lap: float, speed_kmh: int, nitro_val: float, fps: int, frame_ms: float) -> void:
	_pos_label.text = "%d/4" % rank
	_lap_label.text = "LAP %d/%d" % [mini(lap_num, total_laps), total_laps]
	_time_label.text = format_time(race_time)
	_best_label.text = "BEST " + format_time(best_lap)
	_speed_label.text = "%d KM/H" % speed_kmh
	_nitro_bar.value = nitro_val
	touch_controls.nitro_ready = nitro_val
	_perf_label.text = "%d FPS · %.1fms · %.2f×" % [fps, frame_ms, _selected_scale]
	minimap.queue_redraw()


static func format_time(sec: float) -> String:
	if sec <= 0.0:
		return "--:--.--"
	var mins: int = int(sec) / 60
	var rem: float = fmod(sec, 60.0)
	return "%02d:%05.2f" % [mins, rem]
