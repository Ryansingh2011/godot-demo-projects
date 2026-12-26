class_name Minimap
extends Control

## Ultra-lightweight 2D track minimap drawn in a single CanvasItem pass.

var _poly: PackedVector2Array = PackedVector2Array()
var _track: TrackData
var _cars: Array[CarController] = []
var _min_xz: Vector2 = Vector2.ZERO
var _scale: float = 1.0
var _offset: Vector2 = Vector2.ZERO


func setup(track: TrackData, cars: Array[CarController]) -> void:
	_track = track
	_cars = cars
	_rebuild_poly()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _track != null:
		_rebuild_poly()
		queue_redraw()


func _rebuild_poly() -> void:
	if _track == null:
		return
	var pad: float = 12.0
	var avail: Vector2 = Vector2(maxf(20.0, size.x - pad * 2.0), maxf(20.0, size.y - pad * 2.0))
	var span: Vector2 = _track.max_xz - _track.min_xz
	_min_xz = _track.min_xz
	_scale = minf(avail.x / maxf(1.0, span.x), avail.y / maxf(1.0, span.y))
	var drawn_size: Vector2 = span * _scale
	_offset = (size - drawn_size) * 0.5

	_poly.resize(TrackData.NUM_SAMPLES / 2 + 1)
	var out_i: int = 0
	for i in range(0, TrackData.NUM_SAMPLES, 2):
		var p: Vector3 = _track.points[i]
		_poly[out_i] = _to_map(Vector2(p.x, p.z))
		out_i += 1
	_poly[out_i] = _poly[0]


func _to_map(xz: Vector2) -> Vector2:
	return _offset + (xz - _min_xz) * _scale


func _draw() -> void:
	if _poly.size() < 3:
		return
	# Translucent obsidian card background.
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.04, 0.09, 0.62)
	sb.border_color = Color(0.25, 0.78, 1.0, 0.28)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	draw_style_box(sb, Rect2(Vector2.ZERO, size))

	# Track loop outline + inner core.
	draw_polyline(_poly, Color(0.18, 0.20, 0.30, 0.95), 7.0, true)
	draw_polyline(_poly, Color(0.62, 0.68, 0.82, 0.85), 2.5, true)

	# Start/finish tick.
	var sf: Vector2 = _to_map(Vector2(_track.points[0].x, _track.points[0].z))
	draw_circle(sf, 3.8, Color(1.0, 1.0, 1.0, 0.95))

	# Rival dots first, then player chevron on top.
	var player_car: CarController = null
	for c in _cars:
		if c.is_player:
			player_car = c
			continue
		var mp: Vector2 = _to_map(Vector2(c.global_position.x, c.global_position.z))
		draw_circle(mp, 4.0, Color(1.0, 0.36, 0.48, 0.95))

	if player_car != null:
		var pp: Vector2 = _to_map(Vector2(player_car.global_position.x, player_car.global_position.z))
		draw_circle(pp, 6.2, Color(0.0, 0.92, 1.0, 0.35))
		draw_circle(pp, 4.3, Color(1.0, 0.62, 0.16, 1.0))
