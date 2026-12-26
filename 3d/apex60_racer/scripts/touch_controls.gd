class_name TouchControls
extends Control

## Ergonomic 20:9 multi-touch racing overlay with safe-area notch padding,
## independent finger-index tracking, and slide-steering between LEFT/RIGHT.
## Drawn in a single _draw() pass for minimal UI overhead.

var steer_value: float = 0.0
var throttle_value: float = 0.0
var brake_value: float = 0.0
var drift_pressed: bool = false
var nitro_pressed: bool = false
var auto_gas: bool = false
var nitro_ready: float = 0.0

var _left_rect: Rect2 = Rect2()
var _right_rect: Rect2 = Rect2()
var _gas_rect: Rect2 = Rect2()
var _brake_rect: Rect2 = Rect2()
var _drift_rect: Rect2 = Rect2()
var _nitro_rect: Rect2 = Rect2()

var _safe_pad_l: float = 18.0
var _safe_pad_r: float = 18.0
var _safe_pad_b: float = 16.0

## Maps finger index -> action string ("left", "right", "gas", "brake", "drift", "nitro")
var _touches: Dictionary = {}
var _mouse_down: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_layout()


func _update_layout() -> void:
	_compute_safe_margins()
	var w: float = size.x
	var h: float = size.y

	# Left thumb cluster: wide steer pads comfortable on 6.44" 20:9 screen.
	var steer_w: float = clampf(w * 0.115, 108.0, 152.0)
	var steer_h: float = clampf(h * 0.24, 102.0, 144.0)
	var gap: float = 14.0
	var by: float = h - _safe_pad_b - steer_h

	_left_rect = Rect2(_safe_pad_l, by, steer_w, steer_h)
	_right_rect = Rect2(_safe_pad_l + steer_w + gap, by, steer_w, steer_h)

	# Right thumb cluster: tall GAS pedal on far edge, BRAKE beside it, DRIFT & NITRO above.
	var gas_w: float = clampf(w * 0.11, 104.0, 146.0)
	var gas_h: float = clampf(h * 0.26, 112.0, 156.0)
	var brk_w: float = clampf(w * 0.088, 84.0, 118.0)
	var brk_h: float = clampf(h * 0.19, 82.0, 114.0)

	_gas_rect = Rect2(w - _safe_pad_r - gas_w, h - _safe_pad_b - gas_h, gas_w, gas_h)
	_brake_rect = Rect2(_gas_rect.position.x - gap - brk_w, h - _safe_pad_b - brk_h, brk_w, brk_h)

	var pill_h: float = clampf(h * 0.125, 54.0, 74.0)
	var pill_w: float = gas_w
	_nitro_rect = Rect2(_gas_rect.position.x, _gas_rect.position.y - gap - pill_h, pill_w, pill_h)
	_drift_rect = Rect2(_brake_rect.position.x, _brake_rect.position.y - gap - pill_h, brk_w, pill_h)
	queue_redraw()


func _compute_safe_margins() -> void:
	_safe_pad_l = 22.0
	_safe_pad_r = 22.0
	_safe_pad_b = 18.0

	if OS.has_feature("mobile"):
		var win_size: Vector2i = DisplayServer.window_get_size()
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		if win_size.x > 0 and win_size.y > 0 and safe.size.x > 0:
			var sx: float = size.x / float(win_size.x)
			var sy: float = size.y / float(win_size.y)
			_safe_pad_l = maxf(22.0, float(safe.position.x) * sx + 10.0)
			_safe_pad_r = maxf(22.0, float(win_size.x - safe.end.x) * sx + 10.0)
			_safe_pad_b = maxf(18.0, float(win_size.y - safe.end.y) * sy + 8.0)


func _input(event: InputEvent) -> void:
	if not visible:
		if not _touches.is_empty():
			_touches.clear()
			_recompute_outputs()
		return

	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event
		var lp: Vector2 = make_input_local(te).position
		if te.pressed:
			var hit: String = _hit_test(lp)
			if hit != "":
				_touches[te.index] = hit
				_recompute_outputs()
		else:
			if _touches.erase(te.index):
				_recompute_outputs()
	elif event is InputEventScreenDrag:
		var de: InputEventScreenDrag = event
		if _touches.has(de.index):
			var lp: Vector2 = make_input_local(de).position
			var hit: String = _hit_test(lp)
			if hit != "":
				_touches[de.index] = hit
				_recompute_outputs()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var me: InputEventMouseButton = event
		var lp: Vector2 = make_input_local(me).position
		if me.pressed:
			var hit: String = _hit_test(lp)
			if hit != "":
				_mouse_down = true
				_touches[-1] = hit
				_recompute_outputs()
		else:
			_mouse_down = false
			if _touches.erase(-1):
				_recompute_outputs()
	elif event is InputEventMouseMotion and _mouse_down:
		var mm: InputEventMouseMotion = event
		var lp: Vector2 = make_input_local(mm).position
		var hit: String = _hit_test(lp)
		if hit != "":
			_touches[-1] = hit
			_recompute_outputs()


func _hit_test(pt: Vector2) -> String:
	# Generous 10px touch halo so frantic thumbs never miss!
	if _left_rect.grow(10.0).has_point(pt):
		return "left"
	if _right_rect.grow(10.0).has_point(pt):
		return "right"
	if _gas_rect.grow(10.0).has_point(pt):
		return "gas"
	if _brake_rect.grow(10.0).has_point(pt):
		return "brake"
	if _drift_rect.grow(10.0).has_point(pt):
		return "drift"
	if _nitro_rect.grow(10.0).has_point(pt):
		return "nitro"
	return ""


func _recompute_outputs() -> void:
	var has_l: bool = false
	var has_r: bool = false
	var has_g: bool = false
	var has_b: bool = false
	var has_d: bool = false
	var has_n: bool = false
	for action in _touches.values():
		match action:
			"left": has_l = true
			"right": has_r = true
			"gas": has_g = true
			"brake": has_b = true
			"drift": has_d = true
			"nitro": has_n = true

	steer_value = (1.0 if has_r else 0.0) - (1.0 if has_l else 0.0)
	throttle_value = 1.0 if (has_g or (auto_gas and not has_b)) else 0.0
	brake_value = 1.0 if has_b else 0.0
	drift_pressed = has_d
	nitro_pressed = has_n
	queue_redraw()


func sample_combined_input() -> Dictionary:
	# Merge touch input with keyboard controls smoothly for desktop testing.
	var kb_steer: float = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var kb_gas: float = Input.get_action_strength("throttle")
	var kb_brake: float = Input.get_action_strength("brake")
	var kb_drift: bool = Input.is_action_pressed("drift")
	var kb_nitro: bool = Input.is_action_pressed("nitro")

	var has_touch_steer: bool = absf(steer_value) > 0.01
	var has_touch_brake: bool = brake_value > 0.01
	var has_touch_gas: bool = false
	for act in _touches.values():
		if act == "gas":
			has_touch_gas = true
			break

	var final_gas: float = maxf(kb_gas, 1.0 if has_touch_gas else 0.0)
	var final_brake: float = maxf(kb_brake, 1.0 if has_touch_brake else 0.0)
	if auto_gas and final_brake < 0.1:
		final_gas = 1.0

	return {
		"steer": steer_value if has_touch_steer else kb_steer,
		"throttle": final_gas,
		"brake": final_brake,
		"drift": drift_pressed or kb_drift,
		"nitro": nitro_pressed or kb_nitro,
	}


func clear_touches() -> void:
	_touches.clear()
	_mouse_down = false
	_recompute_outputs()


func _draw() -> void:
	var has_l: bool = _is_active("left")
	var has_r: bool = _is_active("right")
	var has_g: bool = _is_active("gas") or auto_gas
	var has_b: bool = _is_active("brake")
	var has_d: bool = _is_active("drift")
	var has_n: bool = _is_active("nitro")

	_draw_button(_left_rect, "◀", has_l, Color(0.95, 0.96, 1.0))
	_draw_button(_right_rect, "▶", has_r, Color(0.95, 0.96, 1.0))
	_draw_button(_gas_rect, "GAS" if not auto_gas else "AUTO", has_g, Color(0.22, 1.0, 0.62))
	_draw_button(_brake_rect, "BRK", has_b, Color(1.0, 0.32, 0.38))
	_draw_button(_drift_rect, "DRIFT", has_d, Color(1.0, 0.70, 0.18))

	var n_col: Color = Color(0.0, 0.92, 1.0) if nitro_ready > 0.12 else Color(0.45, 0.52, 0.65)
	_draw_button(_nitro_rect, "NITRO", has_n and nitro_ready > 0.05, n_col)


func _is_active(id: String) -> bool:
	for v in _touches.values():
		if v == id:
			return true
	return false


func _draw_button(r: Rect2, label: String, active: bool, accent: Color) -> void:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.62) if active else Color(0.06, 0.06, 0.12, 0.38)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.92 if active else 0.42)
	sb.set_border_width_all(3 if active else 2)
	sb.set_corner_radius_all(18)
	draw_style_box(sb, r)

	var font: Font = ThemeDB.fallback_font
	var fsize: int = 24 if label.length() == 1 else 16
	var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
	var pos: Vector2 = r.position + Vector2((r.size.x - ts.x) * 0.5, (r.size.y + float(fsize) * 0.72) * 0.5)
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(accent.r, accent.g, accent.b, 0.98 if active else 0.82))
