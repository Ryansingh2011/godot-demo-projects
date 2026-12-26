class_name CarController
extends Node3D

## Lightweight, deterministic arcade racing physics for player & AI cars.
## Zero VehicleBody3D overhead: uses fast O(1) TrackData spline queries for height,
## kerbs, boost pads, and smooth glancing barrier bounces.

signal lap_completed(car: CarController, lap: int)
signal boost_triggered(car: CarController)

const MAX_SPEED: float = 54.0          # ~194 km/h base top speed
const NITRO_BONUS_SPEED: float = 19.0  # ~263 km/h on nitro/boost
const ACCEL_RATE: float = 28.0
const BRAKE_RATE: float = 42.0
const REVERSE_MAX: float = 14.0
const DRAG_COAST: float = 11.0
const STEER_RATE: float = 2.35
const DRIFT_STEER_MULT: float = 1.38
const CAR_HALF_W: float = 1.05

var racer_name: String = "PLAYER"
var is_player: bool = false
var ai_skill: float = 1.0
var ai_target_lane: float = 0.0
var ai_lane_timer: float = 0.0

var track: TrackData
var rig: Dictionary = {}
var track_idx: int = 0
var track_dist: float = 0.0
var lateral: float = 0.0

var heading: float = 0.0 # Radians, 0 points along -Z
var speed: float = 0.0
var slip_angle: float = 0.0
var visual_steer: float = 0.0
var body_roll: float = 0.0
var body_pitch: float = 0.0
var wheel_spin: float = 0.0

var nitro: float = 0.45      # 0..1 gauge
var boost_timer: float = 0.0 # Seconds left from boost pad / burst
var is_drifting: bool = false
var is_braking: bool = false
var is_boosting: bool = false
var can_drive: bool = false

# Race progress (checkpoint-validated to prevent reverse-lap exploits).
var lap: int = 1
var checkpoint_mask: int = 0 # bits 0,1,2 for 25%, 50%, 75%
var total_progress: float = 0.0
var lap_start_time: float = 0.0
var best_lap_time: float = 0.0
var finished: bool = false
var finish_time: float = 0.0

var _prev_dist: float = 0.0


func setup(p_track: TrackData, paint: Color, stripe: Color, player_flag: bool, p_name: String) -> void:
	track = p_track
	is_player = player_flag
	racer_name = p_name
	rig = CarMeshBuilder.build_car_rig(paint, stripe)
	add_child(rig["root"])


func set_body_colors(paint: Color, stripe: Color) -> void:
	if rig.is_empty():
		return
	var body_mi: MeshInstance3D = rig["body_mesh"]
	body_mi.mesh = CarMeshBuilder._build_body_mesh(paint, stripe)


func place_on_grid(start_dist: float, lane_offset: float) -> void:
	var sample: Dictionary = track.get_sample_at_distance(start_dist)
	var pos: Vector3 = sample["pos"]
	var tang: Vector3 = sample["tangent"]
	var right: Vector3 = sample["right"]

	global_position = pos + right * lane_offset
	heading = atan2(-tang.x, -tang.z)
	track_idx = int(sample["index"])
	track_dist = float(sample["dist"])
	_prev_dist = track_dist
	lateral = lane_offset

	speed = 0.0
	slip_angle = 0.0
	visual_steer = 0.0
	body_roll = 0.0
	body_pitch = 0.0
	nitro = 0.50 if is_player else 0.35
	boost_timer = 0.0
	is_drifting = false
	is_braking = false
	is_boosting = false
	can_drive = false
	lap = 1
	checkpoint_mask = 0
	total_progress = -0.02 + (start_dist - track.total_length) / track.total_length * 0.01
	if start_dist < track.total_length * 0.5:
		total_progress = start_dist / track.total_length - 1.0
	else:
		total_progress = (start_dist - track.total_length) / track.total_length
	lap_start_time = 0.0
	best_lap_time = 0.0
	finished = false
	finish_time = 0.0
	ai_target_lane = lane_offset

	_apply_visual_transform(0.0, tang, pos.y)


func step_physics(
	dt: float,
	steer_in: float,
	throttle_in: float,
	brake_in: float,
	drift_in: bool,
	nitro_in: bool,
	race_time: float,
	player_progress: float
) -> void:
	if not is_player and can_drive and not finished:
		var ai_ctrl: Dictionary = _compute_ai_input(dt, player_progress)
		steer_in = float(ai_ctrl["steer"])
		throttle_in = float(ai_ctrl["throttle"])
		brake_in = float(ai_ctrl["brake"])
		drift_in = bool(ai_ctrl["drift"])
		nitro_in = bool(ai_ctrl["nitro"])
	elif not can_drive or finished:
		if finished:
			# Gentle autopilot cruise across finish line.
			var finish_ctrl: Dictionary = _compute_ai_input(dt, total_progress)
			steer_in = float(finish_ctrl["steer"])
			throttle_in = 0.25
			brake_in = 0.0
			drift_in = false
			nitro_in = false
		else:
			steer_in = 0.0
			throttle_in = 0.0
			brake_in = 0.0
			drift_in = false
			nitro_in = false

	# Boost & Nitro logic.
	var want_nitro: bool = nitro_in and nitro > 0.05 and can_drive and not finished and speed > 8.0
	if want_nitro:
		nitro = maxf(0.0, nitro - dt * 0.42)
	if boost_timer > 0.0:
		boost_timer = maxf(0.0, boost_timer - dt)
	is_boosting = want_nitro or boost_timer > 0.0

	var max_spd: float = (MAX_SPEED if is_player else MAX_SPEED * ai_skill)
	if not is_player and can_drive and not finished:
		# Subtle rubber-banding keeps the pack exciting without feeling fake.
		var diff: float = player_progress - total_progress
		max_spd += clampf(diff * 28.0, -5.5, 6.5)

	if is_boosting:
		max_spd += NITRO_BONUS_SPEED

	# Acceleration / braking.
	is_braking = brake_in > 0.1 and speed > 2.0
	if throttle_in > 0.05:
		var accel: float = ACCEL_RATE * (1.55 if is_boosting else 1.0)
		speed += accel * throttle_in * dt
	if brake_in > 0.05:
		if speed > 0.5:
			speed -= BRAKE_RATE * brake_in * dt
		else:
			speed -= ACCEL_RATE * 0.55 * brake_in * dt
	if throttle_in <= 0.05 and brake_in <= 0.05:
		speed = move_toward(speed, 0.0, DRAG_COAST * dt)

	# Soft kerb slowdown when wheels touch outside white line.
	if absf(lateral) > TrackData.ROAD_HALF_WIDTH - 0.35 and speed > 18.0:
		speed = move_toward(speed, max_spd * 0.84, 16.0 * dt)

	speed = clampf(speed, -REVERSE_MAX, max_spd)
	if speed > max_spd - 0.2 and not is_boosting:
		speed = move_toward(speed, max_spd, 18.0 * dt)

	# Steering & arcade drift feel.
	var speed_factor: float = clampf(absf(speed) / 16.0, 0.0, 1.0)
	var reverse_sign: float = -1.0 if speed < -0.5 else 1.0
	is_drifting = drift_in and speed > 18.0 and absf(steer_in) > 0.1

	var steer_mult: float = DRIFT_STEER_MULT if is_drifting else 1.0
	# Taper steer slightly at top speed so 20:9 thumb controls feel crisp & stable.
	var high_spd_damp: float = lerpf(1.0, 0.72, clampf(absf(speed) / 62.0, 0.0, 1.0))
	heading -= steer_in * STEER_RATE * steer_mult * high_spd_damp * speed_factor * reverse_sign * dt

	var target_slip: float = steer_in * (0.30 if is_drifting else 0.06) * speed_factor
	slip_angle = lerpf(slip_angle, target_slip, clampf(dt * 8.0, 0.0, 1.0))
	if is_drifting:
		nitro = minf(1.0, nitro + dt * 0.24)
		speed = move_toward(speed, max_spd * 0.94, 4.0 * dt)

	# Move car along velocity vector (heading minus subtle drift lag).
	var move_angle: float = heading + slip_angle * 0.38
	var move_dir: Vector3 = Vector3(-sin(move_angle), 0.0, -cos(move_angle))
	global_position += move_dir * speed * dt

	# Spatial track query for elevation, walls, boost pads, and laps.
	var q: Dictionary = track.query_closest(global_position, track_idx)
	track_idx = int(q["index"])
	_prev_dist = track_dist
	track_dist = float(q["dist"])
	lateral = float(q["lateral"])
	var road_y: float = float(q["height"])
	var tang: Vector3 = q["tangent"]
	var right: Vector3 = q["right"]
	var closest: Vector3 = q["closest"]

	# Guardrail containment with smooth arcade wall-scrape (never lose all momentum or get stuck!).
	var max_lat: float = TrackData.WALL_OFFSET - CAR_HALF_W
	if absf(lateral) > max_lat:
		var sign_l: float = signf(lateral)
		lateral = sign_l * (max_lat - 0.08)
		global_position.x = closest.x + right.x * lateral
		global_position.z = closest.z + right.z * lateral
		# Nudge heading gently back toward track tangent and apply mild scrape drag.
		var track_yaw: float = atan2(-tang.x, -tang.z)
		heading = lerp_angle(heading, track_yaw, clampf(dt * 10.0, 0.0, 0.35))
		if speed > max_spd * 0.58:
			speed = move_toward(speed, max_spd * 0.58, 24.0 * dt)

	global_position.y = lerpf(global_position.y, road_y, clampf(dt * 18.0, 0.0, 1.0))

	# Check boost pads.
	if can_drive and boost_timer < 0.9 and track.is_on_boost_pad(track_dist, lateral):
		boost_timer = 1.15
		nitro = minf(1.0, nitro + 0.18)
		speed = maxf(speed, MAX_SPEED + 10.0)
		boost_triggered.emit(self)

	# Lap / checkpoint progression.
	if can_drive and not finished:
		var prog: float = track_dist / track.total_length
		if prog > 0.20 and prog < 0.42:
			checkpoint_mask |= 1
		elif prog > 0.45 and prog < 0.68 and (checkpoint_mask & 1) != 0:
			checkpoint_mask |= 2
		elif prog > 0.72 and prog < 0.95 and (checkpoint_mask & 3) == 3:
			checkpoint_mask |= 4

		# Wrapped forward across start/finish line.
		if _prev_dist > track.total_length * 0.82 and track_dist < track.total_length * 0.18:
			if checkpoint_mask == 7:
				var lap_time: float = race_time - lap_start_time
				if best_lap_time <= 0.0 or lap_time < best_lap_time:
					best_lap_time = lap_time
				lap_start_time = race_time
				checkpoint_mask = 0
				lap += 1
				lap_completed.emit(self, lap)

		# Continuous race progress for ranking (handles starting slightly behind line).
		var effective_prog: float = prog
		if checkpoint_mask == 0 and prog > 0.75:
			effective_prog = prog - 1.0
		total_progress = float(lap - 1) + effective_prog

	# Update visuals (wheel spin, steering, chassis roll/pitch, brake lights, flames, blob shadow).
	visual_steer = lerpf(visual_steer, steer_in, clampf(dt * 12.0, 0.0, 1.0))
	var target_roll: float = -steer_in * clampf(speed / 45.0, 0.0, 1.0) * (0.09 if is_drifting else 0.055)
	body_roll = lerpf(body_roll, target_roll, clampf(dt * 10.0, 0.0, 1.0))
	var target_pitch: float = 0.0
	if is_boosting:
		target_pitch = -0.045
	elif is_braking:
		target_pitch = 0.04
	elif throttle_in > 0.5 and speed < 22.0:
		target_pitch = -0.025
	body_pitch = lerpf(body_pitch, target_pitch, clampf(dt * 9.0, 0.0, 1.0))
	wheel_spin -= (speed / 0.36) * dt

	_apply_visual_transform(dt, tang, road_y)


func _apply_visual_transform(_dt: float, tang: Vector3, road_y: float) -> void:
	rotation = Vector3(0.0, heading, 0.0)
	if rig.is_empty():
		return
	var slope_pitch: float = asin(clampf(tang.y, -0.35, 0.35))
	var body_pivot: Node3D = rig["body_pivot"]
	body_pivot.rotation = Vector3(slope_pitch * 0.7 + body_pitch, -slip_angle * 0.85, body_roll)

	var front_pivots: Array = rig["front_pivots"]
	for fp in front_pivots:
		(fp as Node3D).rotation.y = -visual_steer * 0.42

	var wheels: Array = rig["wheels"]
	for w in wheels:
		(w as MeshInstance3D).rotation.x = wheel_spin

	var tail_mi: MeshInstance3D = rig["tail_mi"]
	tail_mi.material_override = rig["tail_on"] if is_braking else rig["tail_off"]

	var flames: Node3D = rig["flame_group"]
	flames.visible = is_boosting
	if is_boosting:
		flames.scale = Vector3(1.0, 1.0, 0.85 + randf() * 0.45)

	var shadow: MeshInstance3D = rig["shadow"]
	shadow.global_position = Vector3(global_position.x, road_y + 0.045, global_position.z)


func _compute_ai_input(dt: float, _player_progress: float) -> Dictionary:
	ai_lane_timer -= dt
	if ai_lane_timer <= 0.0:
		ai_lane_timer = randf_range(2.2, 4.8)
		ai_target_lane = randf_range(-4.5, 4.5)

	var look_dist: float = 16.0 + clampf(speed * 0.35, 0.0, 14.0)
	var sample: Dictionary = track.get_sample_at_distance(track_dist + look_dist)
	var target_pos: Vector3 = (sample["pos"] as Vector3) + (sample["right"] as Vector3) * ai_target_lane
	var to_target: Vector3 = target_pos - global_position
	var target_yaw: float = atan2(-to_target.x, -to_target.z)
	var yaw_err: float = wrapf(target_yaw - heading, -PI, PI)

	var steer: float = clampf(-yaw_err * 2.1, -1.0, 1.0)
	var curv: float = absf(float(sample["curvature"]))
	var throttle: float = 1.0
	var brake: float = 0.0
	var drift: bool = false
	if curv > 0.11 and speed > 36.0:
		throttle = 0.45
		brake = 0.35
		drift = true
	elif curv > 0.075 and speed > 44.0:
		throttle = 0.72
		drift = absf(yaw_err) > 0.22

	var use_nitro: bool = curv < 0.03 and nitro > 0.82 and absf(yaw_err) < 0.12
	return {
		"steer": steer,
		"throttle": throttle,
		"brake": brake,
		"drift": drift,
		"nitro": use_nitro,
	}


func get_speed_kmh() -> int:
	return int(round(absf(speed) * 3.6))
