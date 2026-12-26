class_name TrackBuilder
extends RefCounted

## Builds ultra-low-poly, vertex-colored, shadowless track and environment meshes
## optimised for Adreno 610 (GLES3 Compatibility). Uses baked vertex AO instead of
## dynamic shadows or lightmap textures, and MultiMeshInstance3D to minimize draw calls.

var mat_world: StandardMaterial3D
var mat_unshaded: StandardMaterial3D
var mat_boost: StandardMaterial3D


func _init() -> void:
	# Per-vertex shading without specular = very fast tile-GPU fragment cost on Adreno 610.
	mat_world = StandardMaterial3D.new()
	mat_world.vertex_color_use_as_albedo = true
	mat_world.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat_world.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat_world.roughness = 0.94
	mat_world.metallic = 0.0

	# Unshaded vertex-color material for sky, stripes, signs, lamp bulbs, and start banner.
	mat_unshaded = StandardMaterial3D.new()
	mat_unshaded.vertex_color_use_as_albedo = true
	mat_unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_unshaded.disable_fog = false

	# Animated tint material for cyan boost pads (modulated directly from main.gd).
	mat_boost = StandardMaterial3D.new()
	mat_boost.vertex_color_use_as_albedo = true
	mat_boost.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_boost.albedo_color = Color(0.2, 0.95, 1.0, 1.0)
	mat_boost.disable_fog = false


func build_environment(root: Node3D, track: TrackData) -> void:
	root.add_child(_create_sky_dome())
	root.add_child(_create_ground_and_mountains(track))
	root.add_child(_create_road_mesh(track))
	root.add_child(_create_stripes_and_markings(track))
	root.add_child(_create_kerbs_and_walls(track))
	root.add_child(_create_start_gantry(track))
	root.add_child(_create_boost_pads(track))
	_create_props_multimesh(root, track)


func _make_mesh_instance(mesh: ArrayMesh, mat: Material, node_name: String) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Adds a quad with automatic winding check so it always faces desired_normal.
func _add_quad(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	desired_normal: Vector3,
	c0: Color,
	c1: Color,
	c2: Color,
	c3: Color
) -> void:
	var n: Vector3 = desired_normal.normalized()
	# Godot front faces are clockwise when viewed from outside: (v1-v0)x(v2-v0) points opposite to outward normal.
	var test_n: Vector3 = (p1 - p0).cross(p2 - p0)
	var flip: bool = test_n.dot(n) > 0.0
	st.set_normal(n)
	if not flip:
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c1); st.add_vertex(p1)
		st.set_color(c2); st.add_vertex(p2)
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c2); st.add_vertex(p2)
		st.set_color(c3); st.add_vertex(p3)
	else:
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c2); st.add_vertex(p2)
		st.set_color(c1); st.add_vertex(p1)
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c3); st.add_vertex(p3)
		st.set_color(c2); st.add_vertex(p2)


func _add_quad_flat(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	desired_normal: Vector3,
	col: Color
) -> void:
	_add_quad(st, p0, p1, p2, p3, desired_normal, col, col, col, col)


func _add_box(st: SurfaceTool, center: Vector3, size: Vector3, basis: Basis, col: Color, ao_bottom: float = 0.72) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var c_top: Color = col
	var c_bot: Color = Color(col.r * ao_bottom, col.g * ao_bottom, col.b * ao_bottom, 1.0)
	var c_side_a: Color = Color(col.r * 0.88, col.g * 0.86, col.b * 0.90, 1.0)
	var c_side_b: Color = Color(col.r * 0.78, col.g * 0.77, col.b * 0.82, 1.0)

	var v000: Vector3 = center + basis * Vector3(-hx, -hy, -hz)
	var v100: Vector3 = center + basis * Vector3(hx, -hy, -hz)
	var v101: Vector3 = center + basis * Vector3(hx, -hy, hz)
	var v001: Vector3 = center + basis * Vector3(-hx, -hy, hz)
	var v010: Vector3 = center + basis * Vector3(-hx, hy, -hz)
	var v110: Vector3 = center + basis * Vector3(hx, hy, -hz)
	var v111: Vector3 = center + basis * Vector3(hx, hy, hz)
	var v011: Vector3 = center + basis * Vector3(-hx, hy, hz)

	_add_quad_flat(st, v010, v110, v111, v011, basis * Vector3.UP, c_top)
	_add_quad_flat(st, v001, v101, v100, v000, basis * Vector3.DOWN, c_bot)
	_add_quad(st, v000, v100, v110, v010, basis * Vector3.FORWARD, c_bot * 0.9, c_bot * 0.9, c_side_a, c_side_a)
	_add_quad(st, v101, v001, v011, v111, basis * Vector3.BACK, c_bot * 0.9, c_bot * 0.9, c_side_a, c_side_a)
	_add_quad(st, v001, v000, v010, v011, basis * Vector3.LEFT, c_bot * 0.85, c_bot * 0.85, c_side_b, c_side_b)
	_add_quad(st, v100, v101, v111, v110, basis * Vector3.RIGHT, c_bot * 0.85, c_bot * 0.85, c_side_b, c_side_b)


func _create_sky_dome() -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var radius: float = 520.0
	var rings: int = 8
	var segs: int = 18
	var center: Vector3 = Vector3(95.0, -25.0, -20.0)

	var c_zenith: Color = Color(0.04, 0.03, 0.12) # Deep AMOLED midnight indigo
	var c_mid: Color = Color(0.20, 0.09, 0.30)    # Twilight plum
	var c_horizon: Color = Color(0.95, 0.38, 0.22) # Warm sunset coral
	var c_low: Color = Color(0.10, 0.05, 0.14)

	for r in rings:
		var t0: float = float(r) / float(rings)
		var t1: float = float(r + 1) / float(rings)
		var phi0: float = lerpf(-0.12, PI * 0.49, t0)
		var phi1: float = lerpf(-0.12, PI * 0.49, t1)
		var col0: Color = _sky_color(t0, c_low, c_horizon, c_mid, c_zenith)
		var col1: Color = _sky_color(t1, c_low, c_horizon, c_mid, c_zenith)
		for s in segs:
			var a0: float = float(s) / float(segs) * TAU
			var a1: float = float(s + 1) / float(segs) * TAU
			var p00: Vector3 = center + Vector3(cos(a0) * cos(phi0), sin(phi0), sin(a0) * cos(phi0)) * radius
			var p10: Vector3 = center + Vector3(cos(a1) * cos(phi0), sin(phi0), sin(a1) * cos(phi0)) * radius
			var p11: Vector3 = center + Vector3(cos(a1) * cos(phi1), sin(phi1), sin(a1) * cos(phi1)) * radius
			var p01: Vector3 = center + Vector3(cos(a0) * cos(phi1), sin(phi1), sin(a0) * cos(phi1)) * radius
			var inward: Vector3 = (center - (p00 + p11) * 0.5).normalized()
			_add_quad(st, p00, p10, p11, p01, inward, col0, col0, col1, col1)

	# Stylized low-poly retro sunset sun disc on the northern horizon.
	var sun_center: Vector3 = center + Vector3(60.0, 74.0, -455.0)
	var sun_r: float = 52.0
	var sun_sides: int = 12
	var sun_top_col: Color = Color(1.0, 0.88, 0.40)
	var sun_bot_col: Color = Color(1.0, 0.34, 0.25)
	for i in sun_sides:
		var a0: float = float(i) / float(sun_sides) * TAU
		var a1: float = float(i + 1) / float(sun_sides) * TAU
		var p1: Vector3 = sun_center + Vector3(cos(a0) * sun_r, sin(a0) * sun_r, 0.0)
		var p2: Vector3 = sun_center + Vector3(cos(a1) * sun_r, sin(a1) * sun_r, 0.0)
		var c1: Color = sun_bot_col.lerp(sun_top_col, (sin(a0) + 1.0) * 0.5)
		var c2: Color = sun_bot_col.lerp(sun_top_col, (sin(a1) + 1.0) * 0.5)
		st.set_normal(Vector3(0, 0, 1))
		st.set_color(sun_top_col.lerp(sun_bot_col, 0.45)); st.add_vertex(sun_center)
		st.set_color(c2); st.add_vertex(p2)
		st.set_color(c1); st.add_vertex(p1)

	var sky_mat: StandardMaterial3D = StandardMaterial3D.new()
	sky_mat.vertex_color_use_as_albedo = true
	sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sky_mat.disable_fog = true
	sky_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mesh: ArrayMesh = st.commit()
	return _make_mesh_instance(mesh, sky_mat, "SkyDome")


func _sky_color(t: float, c_low: Color, c_horizon: Color, c_mid: Color, c_zenith: Color) -> Color:
	if t < 0.14:
		return c_low.lerp(c_horizon, t / 0.14)
	elif t < 0.45:
		return c_horizon.lerp(c_mid, (t - 0.14) / 0.31)
	return c_mid.lerp(c_zenith, (t - 0.45) / 0.55)


func _create_ground_and_mountains(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Flat deep twilight slate-sand plain sitting safely below track height.
	var mid_x: float = (track.min_xz.x + track.max_xz.x) * 0.5
	var mid_z: float = (track.min_xz.y + track.max_xz.y) * 0.5
	var extent: float = 540.0
	var base_y: float = -0.65

	var c_ground_in: Color = Color(0.11, 0.08, 0.16)
	var c_ground_out: Color = Color(0.08, 0.05, 0.13)
	_add_quad_flat(
		st,
		Vector3(mid_x - extent, base_y, mid_z + extent),
		Vector3(mid_x + extent, base_y, mid_z + extent),
		Vector3(mid_x + extent, base_y, mid_z - extent),
		Vector3(mid_x - extent, base_y, mid_z - extent),
		Vector3.UP,
		c_ground_in
	)

	# Distant faceted low-poly mountain ring framing the entire horizon.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42060
	var num_peaks: int = 28
	var ring_r: float = 340.0
	for i in num_peaks:
		var a0: float = float(i) / float(num_peaks) * TAU
		var a1: float = float(i + 1) / float(num_peaks) * TAU
		var am: float = (a0 + a1) * 0.5
		var r_in: float = ring_r + rng.randf_range(-20.0, 22.0)
		var r_peak: float = ring_r + rng.randf_range(35.0, 75.0)
		var h: float = rng.randf_range(32.0, 88.0)

		var p0: Vector3 = Vector3(mid_x + cos(a0) * r_in, base_y, mid_z + sin(a0) * r_in)
		var p1: Vector3 = Vector3(mid_x + cos(a1) * r_in, base_y, mid_z + sin(a1) * r_in)
		var peak: Vector3 = Vector3(mid_x + cos(am) * r_peak, base_y + h, mid_z + sin(am) * r_peak)
		var ridge_col: Color = Color(0.28, 0.13, 0.28).lerp(Color(0.55, 0.24, 0.26), rng.randf())

		var face_n: Vector3 = (p0 - peak).cross(p1 - peak).normalized()
		if face_n.dot((Vector3(mid_x, 20.0, mid_z) - peak)) < 0.0:
			face_n = -face_n
		# Left & right facets for crisp low-poly look.
		var p_mid: Vector3 = (p0 + p1) * 0.5 + Vector3(cos(am), 0.0, sin(am)) * -18.0
		var col_a: Color = ridge_col.lightened(0.08)
		var col_b: Color = ridge_col.darkened(0.22)
		_add_tri_facing(st, p0, p_mid, peak, Vector3(mid_x, 12.0, mid_z) - p_mid, c_ground_out, c_ground_out, col_a)
		_add_tri_facing(st, p_mid, p1, peak, Vector3(mid_x, 12.0, mid_z) - p_mid, c_ground_out, c_ground_out, col_b)

	return _make_mesh_instance(st.commit(), mat_world, "GroundAndMountains")


func _add_tri_facing(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	look_dir: Vector3,
	c0: Color,
	c1: Color,
	c2: Color
) -> void:
	var n: Vector3 = (p1 - p0).cross(p2 - p0)
	if n.dot(look_dir) > 0.0:
		var fn: Vector3 = -n.normalized()
		st.set_normal(fn)
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c1); st.add_vertex(p1)
		st.set_color(c2); st.add_vertex(p2)
	else:
		var fn: Vector3 = n.normalized()
		st.set_normal(fn)
		st.set_color(c0); st.add_vertex(p0)
		st.set_color(c2); st.add_vertex(p2)
		st.set_color(c1); st.add_vertex(p1)


func _create_road_mesh(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n: int = TrackData.NUM_SAMPLES
	var hw: float = TrackData.ROAD_HALF_WIDTH
	var wall_w: float = TrackData.WALL_OFFSET + 0.8

	# Baked-feel vertex AO: bright slightly worn center, darker edges under kerbs.
	var c_center: Color = Color(0.20, 0.20, 0.27)
	var c_edge: Color = Color(0.12, 0.12, 0.17)
	var c_apron: Color = Color(0.15, 0.12, 0.18)
	var c_skirt: Color = Color(0.09, 0.07, 0.12)

	for i in n:
		var i1: int = (i + 1) % n
		var p0: Vector3 = track.points[i]
		var p1: Vector3 = track.points[i1]
		var r0: Vector3 = track.rights[i]
		var r1: Vector3 = track.rights[i1]

		var alt: float = 0.015 if (i % 2 == 0) else -0.015
		var cc: Color = Color(c_center.r + alt, c_center.g + alt, c_center.b + alt)

		var l0: Vector3 = p0 - r0 * hw
		var m0: Vector3 = p0
		var rt0: Vector3 = p0 + r0 * hw
		var l1: Vector3 = p1 - r1 * hw
		var m1: Vector3 = p1
		var rt1: Vector3 = p1 + r1 * hw

		_add_quad(st, l0, l1, m1, m0, Vector3.UP, c_edge, c_edge, cc, cc)
		_add_quad(st, m0, m1, rt1, rt0, Vector3.UP, cc, cc, c_edge, c_edge)

		# Runoff shoulders outside road edges.
		var ol0: Vector3 = p0 - r0 * wall_w + Vector3(0, -0.05, 0)
		var ort0: Vector3 = p0 + r0 * wall_w + Vector3(0, -0.05, 0)
		var ol1: Vector3 = p1 - r1 * wall_w + Vector3(0, -0.05, 0)
		var ort1: Vector3 = p1 + r1 * wall_w + Vector3(0, -0.05, 0)
		_add_quad_flat(st, ol0, ol1, l1, l0, Vector3.UP, c_apron)
		_add_quad_flat(st, rt0, rt1, ort1, ort0, Vector3.UP, c_apron)

		# Embankment skirts down to terrain so elevated sections look solid.
		var sl0: Vector3 = Vector3(ol0.x, -0.8, ol0.z)
		var sl1: Vector3 = Vector3(ol1.x, -0.8, ol1.z)
		var sr0: Vector3 = Vector3(ort0.x, -0.8, ort0.z)
		var sr1: Vector3 = Vector3(ort1.x, -0.8, ort1.z)
		_add_quad_flat(st, sl0, sl1, ol1, ol0, -r0, c_skirt)
		_add_quad_flat(st, ort0, ort1, sr1, sr0, r0, c_skirt)

	return _make_mesh_instance(st.commit(), mat_world, "TrackRoad")


func _create_stripes_and_markings(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n: int = TrackData.NUM_SAMPLES
	var hw: float = TrackData.ROAD_HALF_WIDTH
	var lift: Vector3 = Vector3(0.0, 0.03, 0.0)
	var c_line: Color = Color(0.86, 0.88, 0.94)
	var c_dash: Color = Color(1.0, 0.72, 0.25)

	for i in n:
		var i1: int = (i + 1) % n
		var p0: Vector3 = track.points[i] + lift
		var p1: Vector3 = track.points[i1] + lift
		var r0: Vector3 = track.rights[i]
		var r1: Vector3 = track.rights[i1]

		# Crisp outer white track lines.
		var line_w: float = 0.24
		_add_quad_flat(st, p0 - r0 * (hw - 0.15), p1 - r1 * (hw - 0.15), p1 - r1 * (hw - 0.15 - line_w), p0 - r0 * (hw - 0.15 - line_w), Vector3.UP, c_line)
		_add_quad_flat(st, p0 + r0 * (hw - 0.15 - line_w), p1 + r1 * (hw - 0.15 - line_w), p1 + r1 * (hw - 0.15), p0 + r0 * (hw - 0.15), Vector3.UP, c_line)

		# Amber center dashed line (skip start/finish line area).
		if i % 2 == 0 and i > 1 and i < n - 1:
			var dw: float = 0.18
			_add_quad_flat(st, p0 - r0 * dw, p1 - r1 * dw, p1 + r1 * dw, p0 + r0 * dw, Vector3.UP, c_dash)

	# Checkered Start/Finish Line across the full road width.
	var sf_pos: Vector3 = track.points[0] + Vector3(0.0, 0.038, 0.0)
	var sf_t: Vector3 = track.tangents[0]
	var sf_r: Vector3 = track.rights[0]
	var cols: int = 12
	var rows: int = 2
	var cell_w: float = (hw * 2.0) / float(cols)
	var cell_l: float = 1.6
	for r_idx in rows:
		for c_idx in cols:
			var is_white: bool = ((r_idx + c_idx) % 2) == 0
			var col: Color = Color(0.95, 0.96, 1.0) if is_white else Color(0.08, 0.08, 0.12)
			var lat0: float = -hw + float(c_idx) * cell_w
			var lat1: float = lat0 + cell_w
			var lon0: float = (float(r_idx) - 1.0) * cell_l
			var lon1: float = lon0 + cell_l
			_add_quad_flat(
				st,
				sf_pos + sf_r * lat0 + sf_t * lon0,
				sf_pos + sf_r * lat0 + sf_t * lon1,
				sf_pos + sf_r * lat1 + sf_t * lon1,
				sf_pos + sf_r * lat1 + sf_t * lon0,
				Vector3.UP,
				col
			)

	return _make_mesh_instance(st.commit(), mat_unshaded, "TrackMarkings")


func _create_kerbs_and_walls(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n: int = TrackData.NUM_SAMPLES
	var hw: float = TrackData.ROAD_HALF_WIDTH
	var kw: float = TrackData.KERB_WIDTH
	var wall_d: float = TrackData.WALL_OFFSET

	var c_kerb_red: Color = Color(0.95, 0.22, 0.28)
	var c_kerb_wht: Color = Color(0.94, 0.94, 0.96)
	var c_wall_body: Color = Color(0.24, 0.24, 0.34)
	var c_wall_top_a: Color = Color(0.0, 0.86, 1.0)
	var c_wall_top_b: Color = Color(1.0, 0.45, 0.22)

	for i in n:
		var i1: int = (i + 1) % n
		var p0: Vector3 = track.points[i]
		var p1: Vector3 = track.points[i1]
		var r0: Vector3 = track.rights[i]
		var r1: Vector3 = track.rights[i1]

		var k_col: Color = c_kerb_red if (i % 2 == 0) else c_kerb_wht
		var curv: float = absf(track.curvatures[i])
		var draw_kerb: bool = curv > 0.04 or (i < 6 or i > n - 6)
		if draw_kerb:
			var kl_in0: Vector3 = p0 - r0 * hw + Vector3(0, 0.055, 0)
			var kl_out0: Vector3 = p0 - r0 * (hw + kw) + Vector3(0, 0.02, 0)
			var kl_in1: Vector3 = p1 - r1 * hw + Vector3(0, 0.055, 0)
			var kl_out1: Vector3 = p1 - r1 * (hw + kw) + Vector3(0, 0.02, 0)
			_add_quad_flat(st, kl_out0, kl_out1, kl_in1, kl_in0, Vector3.UP, k_col)

			var kr_in0: Vector3 = p0 + r0 * hw + Vector3(0, 0.055, 0)
			var kr_out0: Vector3 = p0 + r0 * (hw + kw) + Vector3(0, 0.02, 0)
			var kr_in1: Vector3 = p1 + r1 * hw + Vector3(0, 0.055, 0)
			var kr_out1: Vector3 = p1 + r1 * (hw + kw) + Vector3(0, 0.02, 0)
			_add_quad_flat(st, kr_in0, kr_in1, kr_out1, kr_out0, Vector3.UP, k_col)

		# Guardrails on both sides with high-contrast glowing-feel top cap.
		var h: float = 1.05
		var top_col: Color = c_wall_top_b if (curv > 0.075) else c_wall_top_a
		if curv <= 0.075 and i % 4 != 0:
			top_col = c_wall_body.lightened(0.28)
		var wall_ao: Color = c_wall_body.darkened(0.45)

		# Left wall (inner face points right).
		var wl_b0: Vector3 = p0 - r0 * wall_d + Vector3(0, -0.05, 0)
		var wl_b1: Vector3 = p1 - r1 * wall_d + Vector3(0, -0.05, 0)
		var wl_t0: Vector3 = wl_b0 + Vector3(0, h, 0)
		var wl_t1: Vector3 = wl_b1 + Vector3(0, h, 0)
		var wl_o0: Vector3 = wl_t0 - r0 * 0.45
		var wl_o1: Vector3 = wl_t1 - r1 * 0.45
		_add_quad(st, wl_b0, wl_b1, wl_t1, wl_t0, r0, wall_ao, wall_ao, c_wall_body, c_wall_body)
		_add_quad_flat(st, wl_o0, wl_o1, wl_t1, wl_t0, Vector3.UP, top_col)

		# Right wall (inner face points left).
		var wr_b0: Vector3 = p0 + r0 * wall_d + Vector3(0, -0.05, 0)
		var wr_b1: Vector3 = p1 + r1 * wall_d + Vector3(0, -0.05, 0)
		var wr_t0: Vector3 = wr_b0 + Vector3(0, h, 0)
		var wr_t1: Vector3 = wr_b1 + Vector3(0, h, 0)
		var wr_o0: Vector3 = wr_t0 + r0 * 0.45
		var wr_o1: Vector3 = wr_t1 + r1 * 0.45
		_add_quad(st, wr_b1, wr_b0, wr_t0, wr_t1, -r0, wall_ao, wall_ao, c_wall_body, c_wall_body)
		_add_quad_flat(st, wr_t0, wr_t1, wr_o1, wr_o0, Vector3.UP, top_col)

	return _make_mesh_instance(st.commit(), mat_world, "TrackKerbsAndWalls")


func _create_start_gantry(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var p: Vector3 = track.points[0]
	var t: Vector3 = track.tangents[0]
	var r: Vector3 = track.rights[0]
	var b: Basis = Basis(r, Vector3.UP, -t)
	var span: float = TrackData.WALL_OFFSET + 0.6

	var col_steel: Color = Color(0.18, 0.19, 0.27)
	var col_accent: Color = Color(1.0, 0.45, 0.18)
	var col_light: Color = Color(0.0, 0.92, 1.0)

	_add_box(st, p - r * span + Vector3(0, 4.4, 0), Vector3(1.1, 8.8, 1.1), b, col_steel)
	_add_box(st, p + r * span + Vector3(0, 4.4, 0), Vector3(1.1, 8.8, 1.1), b, col_steel)
	_add_box(st, p + Vector3(0, 8.0, 0), Vector3(span * 2.0 + 1.4, 1.8, 1.2), b, col_steel, 0.85)
	_add_box(st, p + Vector3(0, 8.95, 0), Vector3(span * 2.0 + 1.5, 0.28, 1.3), b, col_accent, 1.0)
	_add_box(st, p + Vector3(0, 7.05, 0), Vector3(span * 2.0 - 0.8, 0.24, 1.25), b, col_light, 1.0)

	# Overhead checkered stripe band.
	var cols: int = 12
	var cw: float = (span * 1.85) / float(cols)
	for i in cols:
		var c: Color = Color(0.95, 0.95, 0.98) if (i % 2 == 0) else Color(0.12, 0.12, 0.16)
		var x_off: float = -span * 0.925 + (float(i) + 0.5) * cw
		_add_box(st, p + r * x_off + Vector3(0, 8.0, 0), Vector3(cw * 0.98, 1.0, 1.26), b, c, 0.92)

	return _make_mesh_instance(st.commit(), mat_unshaded, "StartGantry")


func _create_boost_pads(track: TrackData) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for pad in track.boost_pads:
		var sample: Dictionary = track.get_sample_at_distance(float(pad["dist"]))
		var pos: Vector3 = sample["pos"]
		var t: Vector3 = sample["tangent"]
		var r: Vector3 = sample["right"]
		var lat: float = float(pad["lateral"])
		var hw: float = float(pad["half_w"])
		var hl: float = float(pad["half_l"])
		var center: Vector3 = pos + r * lat + Vector3(0, 0.045, 0)

		# Dark backing frame.
		_add_quad_flat(
			st,
			center - r * hw - t * hl,
			center - r * hw + t * hl,
			center + r * hw + t * hl,
			center + r * hw - t * hl,
			Vector3.UP,
			Color(0.05, 0.25, 0.35)
		)
		# 3 crisp glowing forward chevrons.
		for k in 3:
			var offset_l: float = -hl * 0.62 + float(k) * (hl * 0.62)
			var cc: Vector3 = center + t * offset_l + Vector3(0, 0.01, 0)
			var cw: float = hw * 0.82
			var cl: float = 1.65
			var tip: Vector3 = cc + t * cl
			var l_out: Vector3 = cc - r * cw - t * 0.7
			var l_in: Vector3 = cc - r * cw + t * 0.1
			var r_out: Vector3 = cc + r * cw - t * 0.7
			var r_in: Vector3 = cc + r * cw + t * 0.1
			var mid_back: Vector3 = cc + t * 0.35
			var col: Color = Color(0.75, 1.0, 1.0)
			_add_quad_flat(st, l_out, l_in, tip, mid_back, Vector3.UP, col)
			_add_quad_flat(st, mid_back, tip, r_in, r_out, Vector3.UP, col)

	return _make_mesh_instance(st.commit(), mat_boost, "BoostPads")


func _create_props_multimesh(root: Node3D, track: TrackData) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 202660

	# 1. Stylized low-poly trees scattered safely outside the track.
	var tree_transforms: Array[Transform3D] = []
	for i in 120:
		var s_idx: int = rng.randi_range(0, TrackData.NUM_SAMPLES - 1)
		var side: float = -1.0 if rng.randf() < 0.5 else 1.0
		var dist_out: float = TrackData.WALL_OFFSET + rng.randf_range(6.0, 42.0)
		var candidate: Vector3 = track.points[s_idx] + track.rights[s_idx] * (side * dist_out)
		if track.min_distance_to_track_xz(candidate) < TrackData.WALL_OFFSET + 4.5:
			continue
		var sc: float = rng.randf_range(0.85, 1.65)
		var basis: Basis = Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.25), sc))
		tree_transforms.append(Transform3D(basis, Vector3(candidate.x, -0.65, candidate.z)))
	if not tree_transforms.is_empty():
		root.add_child(_build_multimesh(_make_pine_mesh(), mat_world, tree_transforms, "TreesMM"))

	# 2. Trackside lamp poles + separate unshaded bulb caps (0 dynamic lights!).
	var pole_transforms: Array[Transform3D] = []
	var bulb_transforms: Array[Transform3D] = []
	for i in range(0, TrackData.NUM_SAMPLES, 12):
		var side: float = 1.0 if ((i / 12) % 2 == 0) else -1.0
		var p: Vector3 = track.points[i]
		var r: Vector3 = track.rights[i]
		var base_pos: Vector3 = p + r * (side * (TrackData.WALL_OFFSET + 0.9))
		var look_r: Vector3 = r * (-side)
		var b: Basis = Basis(look_r, Vector3.UP, look_r.cross(Vector3.UP).normalized())
		pole_transforms.append(Transform3D(b, base_pos))
		bulb_transforms.append(Transform3D(b, base_pos + look_r * 2.2 + Vector3(0, 7.6, 0)))
	root.add_child(_build_multimesh(_make_lamp_pole_mesh(), mat_world, pole_transforms, "LampPolesMM"))
	root.add_child(_build_multimesh(_make_lamp_bulb_mesh(), mat_unshaded, bulb_transforms, "LampBulbsMM"))

	# 3. Corner chevron turn signs on the OUTSIDE of tight bends.
	var sign_transforms: Array[Transform3D] = []
	for i in range(0, TrackData.NUM_SAMPLES, 4):
		var curv: float = track.curvatures[i]
		if absf(curv) < 0.095:
			continue
		# Curving right (curv > 0) -> outside is LEFT (-right).
		var out_side: float = -1.0 if curv > 0.0 else 1.0
		var p: Vector3 = track.points[i]
		var r: Vector3 = track.rights[i]
		var t: Vector3 = track.tangents[i]
		var sign_pos: Vector3 = p + r * (out_side * (TrackData.WALL_OFFSET + 0.65)) + Vector3(0, 1.85, 0)
		var facing: Vector3 = (-t + r * (-out_side * 0.5)).normalized()
		var b: Basis = Basis(Vector3.UP.cross(facing).normalized(), Vector3.UP, facing)
		sign_transforms.append(Transform3D(b, sign_pos))
	if not sign_transforms.is_empty():
		root.add_child(_build_multimesh(_make_chevron_sign_mesh(), mat_unshaded, sign_transforms, "ChevronSignsMM"))

	# 4. Grandstands along start/finish straight.
	var stand_transforms: Array[Transform3D] = []
	var stand_indices: Array[int] = [234, 2, 10]
	for idx in stand_indices:
		for side_val in [-1.0, 1.0]:
			var s_p: Vector3 = track.points[idx]
			var s_r: Vector3 = track.rights[idx]
			var s_t: Vector3 = track.tangents[idx]
			var pos: Vector3 = s_p + s_r * (side_val * (TrackData.WALL_OFFSET + 9.0))
			pos.y = -0.65
			var inward: Vector3 = s_r * (-side_val)
			var b: Basis = Basis(s_t, Vector3.UP, inward)
			stand_transforms.append(Transform3D(b, pos))
	root.add_child(_build_multimesh(_make_grandstand_mesh(), mat_world, stand_transforms, "GrandstandsMM"))


func _build_multimesh(mesh: ArrayMesh, mat: Material, transforms: Array[Transform3D], node_name: String) -> MultiMeshInstance3D:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = transforms.size()
	mm.mesh = mesh
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


func _make_pine_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, Vector3(0, 1.3, 0), Vector3(0.75, 2.6, 0.75), Basis.IDENTITY, Color(0.28, 0.16, 0.15), 0.65)
	_add_pyramid(st, Vector3(0, 2.3, 0), 2.8, 3.6, 5, Color(0.11, 0.34, 0.28), Color(0.16, 0.50, 0.36))
	_add_pyramid(st, Vector3(0, 4.3, 0), 2.0, 3.2, 5, Color(0.14, 0.42, 0.32), Color(0.24, 0.62, 0.42))
	return st.commit()


func _add_pyramid(st: SurfaceTool, base_center: Vector3, radius: float, height: float, sides: int, c_bot: Color, c_top: Color) -> void:
	var tip: Vector3 = base_center + Vector3(0, height, 0)
	for i in sides:
		var a0: float = float(i) / float(sides) * TAU
		var a1: float = float(i + 1) / float(sides) * TAU
		var p0: Vector3 = base_center + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1: Vector3 = base_center + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var mid: Vector3 = (p0 + p1) * 0.5 - base_center
		var tint: float = 0.85 if (i % 2 == 0) else 1.05
		_add_tri_facing(st, p0, p1, tip, mid + Vector3(0, 0.5, 0), c_bot * tint, c_bot * tint, c_top * tint)


func _make_lamp_pole_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col: Color = Color(0.22, 0.22, 0.30)
	_add_box(st, Vector3(0, 3.9, 0), Vector3(0.32, 7.8, 0.32), Basis.IDENTITY, col)
	_add_box(st, Vector3(1.1, 7.8, 0), Vector3(2.4, 0.26, 0.32), Basis.IDENTITY, col, 0.9)
	return st.commit()


func _make_lamp_bulb_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, Vector3.ZERO, Vector3(0.95, 0.24, 0.52), Basis.IDENTITY, Color(1.0, 0.84, 0.45), 1.0)
	return st.commit()


func _make_chevron_sign_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, Vector3(0, -0.5, 0), Vector3(0.2, 2.2, 0.2), Basis.IDENTITY, Color(0.22, 0.22, 0.28), 0.7)
	_add_box(st, Vector3(0, 0.35, 0), Vector3(2.4, 1.1, 0.16), Basis.IDENTITY, Color(0.08, 0.08, 0.13), 1.0)
	_add_box(st, Vector3(0, 0.35, 0.09), Vector3(1.9, 0.55, 0.05), Basis.IDENTITY, Color(1.0, 0.62, 0.15), 1.0)
	return st.commit()


func _make_grandstand_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_base: Color = Color(0.20, 0.19, 0.28)
	var c_tier: Color = Color(0.32, 0.26, 0.38)
	var c_roof: Color = Color(0.16, 0.16, 0.24)
	var c_strip: Color = Color(1.0, 0.42, 0.20)
	# 3 stepped spectator tiers.
	_add_box(st, Vector3(0, 0.8, 0), Vector3(18.0, 1.6, 8.0), Basis.IDENTITY, c_base, 0.7)
	_add_box(st, Vector3(0, 2.1, -1.3), Vector3(18.0, 1.4, 5.4), Basis.IDENTITY, c_tier, 0.8)
	_add_box(st, Vector3(0, 3.4, -2.5), Vector3(18.0, 1.4, 3.0), Basis.IDENTITY, c_tier.lightened(0.08), 0.85)
	# Roof canopy + glowing accent edge.
	_add_box(st, Vector3(0, 6.2, -3.5), Vector3(18.4, 0.45, 1.0), Basis.IDENTITY, c_roof, 0.8)
	_add_box(st, Vector3(0, 6.2, -1.0), Vector3(18.4, 0.45, 7.6), Basis.IDENTITY, c_roof, 0.85)
	_add_box(st, Vector3(0, 6.2, 2.85), Vector3(18.4, 0.35, 0.25), Basis.IDENTITY, c_strip, 1.0)
	return st.commit()
