extends Node3D

## Root game controller for Apex 60.
## Optimised for iQOO Z6 44W (Snapdragon 680 / Adreno 610 / 2400x1080 60Hz AMOLED):
## - GLES3 Compatibility renderer, zero dynamic shadows, zero heavy post-processing
## - Shared vertex-color materials + MultiMesh props + radial blob shadows
## - Smooth 60Hz arcade physics & responsive 20:9 multi-touch controls

enum GameState { MENU, COUNTDOWN, RACING, PAUSED, FINISHED }

const TOTAL_LAPS: int = 3
const SAVE_PATH: String = "user://apex60_save.cfg"

const PLAYER_PAINTS: Array[Array] = [
	[Color(1.0, 0.40, 0.14), Color(0.96, 0.96, 1.0)], # Solar Orange
	[Color(0.0, 0.82, 0.98), Color(1.0, 0.86, 0.25)], # Cyber Cyan
	[Color(0.50, 0.96, 0.20), Color(0.10, 0.12, 0.18)], # Lime Pulse
]

var _state: GameState = GameState.MENU
var _track: TrackData
var _builder: TrackBuilder
var _cars: Array[CarController] = []
var _player: CarController
var _camera: Camera3D
var _hud: GameHUD
var _audio: AudioSynth

var _race_time: float = 0.0
var _countdown_timer: float = 0.0
var _last_countdown_step: int = 4
var _saved_best_lap: float = 0.0
var _player_color_idx: int = 0
var _audio_on: bool = true
var _autogas_on: bool = false
var _render_scale: float = 1.0

var _cam_pos: Vector3 = Vector3.ZERO
var _cam_look: Vector3 = Vector3.ZERO
var _menu_orbit_angle: float = 0.0
var _boost_pulse_t: float = 0.0
var _hud_accum: float = 0.0


func _ready() -> void:
	_load_save()
	_render_scale = 0.85 if OS.has_feature("mobile") else 1.0
	get_viewport().scaling_3d_scale = _render_scale

	_setup_world_environment()
	_setup_track()
	_setup_cars()
	_setup_camera()
	_setup_audio()
	_setup_hud()
	_reset_grid()


func _setup_world_environment() -> void:
	# Strictly zero glow, zero SSAO, zero SSR, zero volumetric fog, linear tonemapper!
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.05, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.54, 0.48, 0.66)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.32, 0.14, 0.28)
	env.fog_depth_begin = 95.0
	env.fog_depth_end = 360.0
	env.fog_depth_curve = 1.1

	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	# Single shadowless DirectionalLight3D for cheap per-vertex sun shading.
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.shadow_enabled = false
	sun.light_bake_mode = Light3D.BAKE_STATIC
	sun.light_color = Color(1.0, 0.78, 0.58)
	sun.light_energy = 1.15
	sun.rotation_degrees = Vector3(-28.0, 26.0, 0.0)
	add_child(sun)


func _setup_track() -> void:
	_track = TrackData.new()
	_builder = TrackBuilder.new()
	var env_root: Node3D = Node3D.new()
	env_root.name = "TrackEnvironment"
	add_child(env_root)
	_builder.build_environment(env_root, _track)


func _setup_cars() -> void:
	var roster: Array[Dictionary] = [
		{"name": "PLAYER", "player": true, "paint": PLAYER_PAINTS[0][0], "stripe": PLAYER_PAINTS[0][1], "skill": 1.0},
		{"name": "NOVA", "player": false, "paint": Color(0.95, 0.18, 0.36), "stripe": Color(0.98, 0.92, 0.95), "skill": 0.96},
		{"name": "VOLT", "player": false, "paint": Color(0.20, 0.56, 1.0), "stripe": Color(0.95, 0.98, 1.0), "skill": 0.93},
		{"name": "APEX", "player": false, "paint": Color(0.98, 0.80, 0.14), "stripe": Color(0.14, 0.14, 0.20), "skill": 0.90},
	]
	for info in roster:
		var car: CarController = CarController.new()
		car.name = String(info["name"])
		car.setup(_track, info["paint"], info["stripe"], bool(info["player"]), String(info["name"]))
		car.ai_skill = float(info["skill"])
		car.lap_completed.connect(_on_car_lap_completed)
		car.boost_triggered.connect(_on_car_boost_triggered)
		add_child(car)
		_cars.append(car)
		if car.is_player:
			_player = car


func _setup_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "ChaseCamera"
	_camera.fov = 68.0
	_camera.near = 0.4
	_camera.far = 620.0
	_camera.current = true
	add_child(_camera)


func _setup_audio() -> void:
	_audio = AudioSynth.new()
	_audio.name = "AudioSynth"
	add_child(_audio)


func _setup_hud() -> void:
	_hud = GameHUD.new()
	_hud.name = "GameHUD"
	add_child(_hud)
	_hud.minimap.setup(_track, _cars)
	_hud.start_requested.connect(_start_race)
	_hud.resume_requested.connect(_resume_race)
	_hud.restart_requested.connect(_start_race)
	_hud.menu_requested.connect(_go_to_menu)
	_hud.pause_requested.connect(_toggle_pause)
	_hud.color_selected.connect(_on_color_selected)
	_hud.scale_selected.connect(_on_scale_selected)
	_hud.audio_toggled.connect(_on_audio_toggled)
	_hud.autogas_toggled.connect(_on_autogas_toggled)
	_hud.sync_settings(_audio_on, _autogas_on, _render_scale)
	_hud.show_menu(_saved_best_lap)


func _reset_grid() -> void:
	# Staggered 2x2 starting grid just behind start/finish line.
	var start_dists: Array[float] = [
		_track.total_length - 16.0, # Player starts P4 for exciting overtakes!
		_track.total_length - 11.5,
		_track.total_length - 8.5,
		_track.total_length - 5.0,
	]
	var lanes: Array[float] = [2.8, -2.8, 2.8, -2.8]
	for i in _cars.size():
		_cars[i].place_on_grid(start_dists[i], lanes[i])
	_race_time = 0.0
	_snap_chase_camera()


func _start_race() -> void:
	_reset_grid()
	_state = GameState.COUNTDOWN
	_countdown_timer = 3.25
	_last_countdown_step = 4
	_hud.show_race()
	_hud.set_countdown("3")
	_audio.play_countdown_beep(false)


func _go_to_menu() -> void:
	_reset_grid()
	_state = GameState.MENU
	_audio.update_engine(false, 0.0, false)
	_hud.show_menu(_saved_best_lap)


func _toggle_pause() -> void:
	if _state == GameState.RACING or _state == GameState.COUNTDOWN:
		_state = GameState.PAUSED
		_audio.update_engine(false, 0.0, false)
		_hud.show_paused()
	elif _state == GameState.PAUSED:
		_resume_race()


func _resume_race() -> void:
	if _state != GameState.PAUSED:
		return
	_state = GameState.RACING if _countdown_timer <= 0.0 else GameState.COUNTDOWN
	_hud.show_race()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_toggle_pause()
	elif event.is_action_pressed("restart") and (_state == GameState.RACING or _state == GameState.FINISHED):
		_start_race()


func _physics_process(dt: float) -> void:
	# Animate boost pad brightness cheaply without any shader uniforms.
	_boost_pulse_t += dt * 5.0
	var glow_v: float = 0.72 + sin(_boost_pulse_t) * 0.28
	_builder.mat_boost.albedo_color = Color(0.18 * glow_v, 0.92 * glow_v, 1.0, 1.0)

	if _state == GameState.MENU:
		_update_menu_camera(dt)
		return
	if _state == GameState.PAUSED:
		return

	if _state == GameState.COUNTDOWN:
		_countdown_timer -= dt
		var step: int = int(ceil(_countdown_timer))
		if step != _last_countdown_step:
			_last_countdown_step = step
			if step == 3 or step == 2 or step == 1:
				_hud.set_countdown(str(step))
				_audio.play_countdown_beep(false)
			elif step <= 0:
				_hud.set_countdown("GO!")
				_audio.play_countdown_beep(true)
				_state = GameState.RACING
				for c in _cars:
					c.can_drive = true
					c.lap_start_time = 0.0
		_update_chase_camera(dt)
		_audio.update_engine(true, 0.12, false)
		return

	# Active RACING or FINISHED coasting.
	if _state == GameState.RACING:
		_race_time += dt
		if _race_time > 0.85:
			_hud.set_countdown("")

	var inp: Dictionary = _hud.touch_controls.sample_combined_input()
	var p_prog: float = _player.total_progress
	for c in _cars:
		if c.is_player:
			c.step_physics(
				dt,
				float(inp["steer"]),
				float(inp["throttle"]),
				float(inp["brake"]),
				bool(inp["drift"]),
				bool(inp["nitro"]),
				_race_time,
				p_prog
			)
		else:
			c.step_physics(dt, 0.0, 0.0, 0.0, false, false, _race_time, p_prog)

	_resolve_car_collisions()
	_update_chase_camera(dt)

	var spd_ratio: float = clampf(absf(_player.speed) / CarController.MAX_SPEED, 0.0, 1.35)
	_audio.update_engine(_state == GameState.RACING, spd_ratio, _player.is_boosting)

	# Throttle text HUD updates slightly (~20Hz) to minimize String/Label redraw overhead.
	_hud_accum += dt
	if _hud_accum >= 0.05:
		_hud_accum = 0.0
		var fps: int = int(Engine.get_frames_per_second())
		var frame_ms: float = 1000.0 / maxf(1.0, float(fps))
		_hud.update_race_hud(
			_get_player_rank(),
			_player.lap,
			TOTAL_LAPS,
			_race_time,
			_player.best_lap_time if _player.best_lap_time > 0.0 else _saved_best_lap,
			_player.get_speed_kmh(),
			_player.nitro,
			fps,
			frame_ms
		)


func _resolve_car_collisions() -> void:
	var min_sep: float = 2.45
	var min_sep2: float = min_sep * min_sep
	for i in _cars.size():
		for j in range(i + 1, _cars.size()):
			var a: CarController = _cars[i]
			var b: CarController = _cars[j]
			var dx: float = b.global_position.x - a.global_position.x
			var dz: float = b.global_position.z - a.global_position.z
			var d2: float = dx * dx + dz * dz
			if d2 < min_sep2 and d2 > 0.0001:
				var d: float = sqrt(d2)
				var push: float = (min_sep - d) * 0.5
				var nx: float = dx / d
				var nz: float = dz / d
				a.global_position.x -= nx * push
				a.global_position.z -= nz * push
				b.global_position.x += nx * push
				b.global_position.z += nz * push
				# Mild single-frame rub drag instead of exponential per-tick slowdown.
				a.speed = move_toward(a.speed, 0.0, 6.0 * get_physics_process_delta_time())
				b.speed = move_toward(b.speed, 0.0, 6.0 * get_physics_process_delta_time())


func _get_player_rank() -> int:
	var rank: int = 1
	for c in _cars:
		if not c.is_player and c.total_progress > _player.total_progress:
			rank += 1
	return rank


func _on_car_lap_completed(car: CarController, new_lap: int) -> void:
	if not car.is_player:
		if new_lap > TOTAL_LAPS:
			car.finished = true
		return

	if car.best_lap_time > 0.0 and (_saved_best_lap <= 0.0 or car.best_lap_time < _saved_best_lap):
		_saved_best_lap = car.best_lap_time
		_save_settings()

	if new_lap > TOTAL_LAPS:
		car.finished = true
		car.finish_time = _race_time
		_state = GameState.FINISHED
		_audio.play_finish()
		_hud.set_countdown("")
		_hud.show_finish(_get_player_rank(), _race_time, car.best_lap_time, _saved_best_lap)
	else:
		_audio.play_lap()


func _on_car_boost_triggered(car: CarController) -> void:
	if car.is_player:
		_audio.play_boost()


func _snap_chase_camera() -> void:
	var fwd: Vector3 = Vector3(-sin(_player.heading), 0.0, -cos(_player.heading))
	_cam_pos = _player.global_position - fwd * 9.8 + Vector3(0.0, 4.4, 0.0)
	_cam_look = _player.global_position + fwd * 8.0 + Vector3(0.0, 1.4, 0.0)
	_camera.global_position = _cam_pos
	_camera.look_at(_cam_look, Vector3.UP)


func _update_chase_camera(dt: float) -> void:
	var move_yaw: float = _player.heading + _player.slip_angle * 0.25
	var fwd: Vector3 = Vector3(-sin(move_yaw), 0.0, -cos(move_yaw))
	var boost_pull: float = 1.6 if _player.is_boosting else 0.0
	var desired_pos: Vector3 = _player.global_position - fwd * (9.8 + boost_pull) + Vector3(0.0, 4.35, 0.0)
	var desired_look: Vector3 = _player.global_position + fwd * 9.0 + Vector3(0.0, 1.35, 0.0)

	_cam_pos = _cam_pos.lerp(desired_pos, clampf(dt * 8.5, 0.0, 1.0))
	_cam_look = _cam_look.lerp(desired_look, clampf(dt * 12.0, 0.0, 1.0))
	_camera.global_position = _cam_pos
	_camera.look_at(_cam_look, Vector3.UP)

	var target_fov: float = 68.0 + clampf(absf(_player.speed) / CarController.MAX_SPEED, 0.0, 1.0) * 10.0
	if _player.is_boosting:
		target_fov += 8.0
	_camera.fov = lerpf(_camera.fov, target_fov, clampf(dt * 6.0, 0.0, 1.0))


func _update_menu_camera(dt: float) -> void:
	_menu_orbit_angle += dt * 0.28
	var pivot: Vector3 = _player.global_position + Vector3(0.0, 1.2, 0.0)
	var offset: Vector3 = Vector3(sin(_menu_orbit_angle) * 11.5, 4.6, cos(_menu_orbit_angle) * 11.5)
	_camera.global_position = pivot + offset
	_camera.look_at(pivot + Vector3(0.0, 0.4, -2.0), Vector3.UP)
	_camera.fov = 58.0


func _on_color_selected(idx: int) -> void:
	_player_color_idx = clampi(idx, 0, PLAYER_PAINTS.size() - 1)
	_player.set_body_colors(PLAYER_PAINTS[_player_color_idx][0], PLAYER_PAINTS[_player_color_idx][1])
	_save_settings()


func _on_scale_selected(scale_val: float) -> void:
	_render_scale = clampf(scale_val, 0.5, 1.0)
	get_viewport().scaling_3d_scale = _render_scale
	_hud.sync_settings(_audio_on, _autogas_on, _render_scale)
	_save_settings()


func _on_audio_toggled() -> void:
	_audio_on = not _audio_on
	_audio.set_muted(not _audio_on)
	_hud.sync_settings(_audio_on, _autogas_on, _render_scale)
	_save_settings()


func _on_autogas_toggled() -> void:
	_autogas_on = not _autogas_on
	_hud.sync_settings(_audio_on, _autogas_on, _render_scale)
	_save_settings()


func _load_save() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		_saved_best_lap = float(cfg.get_value("records", "best_lap", 0.0))
		_autogas_on = bool(cfg.get_value("prefs", "auto_gas", false))
		_audio_on = bool(cfg.get_value("prefs", "audio_on", true))


func _save_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("records", "best_lap", _saved_best_lap)
	cfg.set_value("prefs", "auto_gas", _autogas_on)
	cfg.set_value("prefs", "audio_on", _audio_on)
	cfg.save(SAVE_PATH)
