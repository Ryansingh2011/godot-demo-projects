class_name CarMeshBuilder
extends RefCounted

## Builds low-poly vertex-colored sports coupe visuals plus a soft radial blob shadow.
## Total per-car draw cost is minimal (~300 tris) with zero dynamic shadows.

static var _shared_car_mat: StandardMaterial3D = null
static var _shared_wheel_mesh: ArrayMesh = null
static var _shared_shadow_mat: StandardMaterial3D = null
static var _shared_shadow_mesh: QuadMesh = null
static var _shared_tail_mat_off: StandardMaterial3D = null
static var _shared_tail_mat_on: StandardMaterial3D = null
static var _shared_flame_mat: StandardMaterial3D = null


static func _ensure_shared() -> void:
	if _shared_car_mat != null:
		return

	_shared_car_mat = StandardMaterial3D.new()
	_shared_car_mat.vertex_color_use_as_albedo = true
	_shared_car_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_shared_car_mat.roughness = 0.35
	_shared_car_mat.metallic = 0.15

	_shared_wheel_mesh = _build_wheel_mesh()

	# Soft radial blob shadow generated once into a tiny 64x64 RGBA texture.
	var img: Image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var nx: float = (float(x) - 31.5) / 31.5
			var ny: float = (float(y) - 31.5) / 31.5
			# Slightly stretched along car length (Y axis of quad when rotated flat).
			var d: float = sqrt(nx * nx * 1.18 + ny * ny * 0.92)
			var a: float = clampf(1.0 - smoothstep(0.28, 0.96, d), 0.0, 1.0)
			img.set_pixel(x, y, Color(0.02, 0.01, 0.05, a * 0.62))
	var tex: ImageTexture = ImageTexture.create_from_image(img)

	_shared_shadow_mat = StandardMaterial3D.new()
	_shared_shadow_mat.albedo_texture = tex
	_shared_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shared_shadow_mat.disable_fog = false
	_shared_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_shared_shadow_mat.render_priority = 1

	_shared_shadow_mesh = QuadMesh.new()
	_shared_shadow_mesh.size = Vector2(2.75, 4.95)
	_shared_shadow_mesh.orientation = PlaneMesh.FACE_Y

	_shared_tail_mat_off = StandardMaterial3D.new()
	_shared_tail_mat_off.albedo_color = Color(0.65, 0.08, 0.14)
	_shared_tail_mat_off.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_shared_tail_mat_on = StandardMaterial3D.new()
	_shared_tail_mat_on.albedo_color = Color(1.0, 0.25, 0.30)
	_shared_tail_mat_on.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_shared_flame_mat = StandardMaterial3D.new()
	_shared_flame_mat.albedo_color = Color(0.15, 0.95, 1.0)
	_shared_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


static func smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t: float = clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func build_car_rig(paint: Color, stripe: Color) -> Dictionary:
	_ensure_shared()

	var root: Node3D = Node3D.new()

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "BodyPivot"
	root.add_child(body_pivot)

	var body_mi: MeshInstance3D = MeshInstance3D.new()
	body_mi.name = "BodyMesh"
	body_mi.mesh = _build_body_mesh(paint, stripe)
	body_mi.material_override = _shared_car_mat
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(body_mi)

	# 4 wheels (front pair pivots for steering).
	var wheel_offsets: Array[Vector3] = [
		Vector3(-0.96, 0.36, -1.28), # FL
		Vector3(0.96, 0.36, -1.28),  # FR
		Vector3(-0.98, 0.36, 1.24),  # RL
		Vector3(0.98, 0.36, 1.24),   # RR
	]
	var wheels: Array[MeshInstance3D] = []
	var front_pivots: Array[Node3D] = []
	for i in 4:
		var wp: Node3D = Node3D.new()
		wp.position = wheel_offsets[i]
		root.add_child(wp)
		var wm: MeshInstance3D = MeshInstance3D.new()
		wm.mesh = _shared_wheel_mesh
		wm.material_override = _shared_car_mat
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wp.add_child(wm)
		wheels.append(wm)
		if i < 2:
			front_pivots.append(wp)

	# Tail / brake lights bar.
	var tail_mesh: BoxMesh = BoxMesh.new()
	tail_mesh.size = Vector3(1.56, 0.16, 0.10)
	var tail_mi: MeshInstance3D = MeshInstance3D.new()
	tail_mi.mesh = tail_mesh
	tail_mi.material_override = _shared_tail_mat_off
	tail_mi.position = Vector3(0.0, 0.72, 2.09)
	tail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(tail_mi)

	# Twin cyan nitro flame cones behind exhaust.
	var flame_group: Node3D = Node3D.new()
	flame_group.visible = false
	flame_group.position = Vector3(0.0, 0.38, 2.15)
	body_pivot.add_child(flame_group)
	var cone: CylinderMesh = CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 0.16
	cone.height = 1.25
	cone.radial_segments = 6
	for sx in [-0.46, 0.46]:
		var fm: MeshInstance3D = MeshInstance3D.new()
		fm.mesh = cone
		fm.material_override = _shared_flame_mat
		fm.position = Vector3(sx, 0.0, 0.55)
		fm.rotation.x = PI * 0.5
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame_group.add_child(fm)

	# Soft unshaded blob shadow grounded to track plane.
	var shadow_mi: MeshInstance3D = MeshInstance3D.new()
	shadow_mi.name = "BlobShadow"
	shadow_mi.mesh = _shared_shadow_mesh
	shadow_mi.material_override = _shared_shadow_mat
	shadow_mi.position = Vector3(0.0, 0.045, 0.0)
	shadow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow_mi)

	return {
		"root": root,
		"body_pivot": body_pivot,
		"body_mesh": body_mi,
		"wheels": wheels,
		"front_pivots": front_pivots,
		"tail_mi": tail_mi,
		"tail_off": _shared_tail_mat_off,
		"tail_on": _shared_tail_mat_on,
		"flame_group": flame_group,
		"shadow": shadow_mi,
	}


static func _build_body_mesh(paint: Color, stripe: Color) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var dark: Color = Color(0.11, 0.11, 0.16)
	var glass: Color = Color(0.08, 0.18, 0.28)
	var head_glow: Color = Color(1.0, 0.96, 0.78)
	var paint_ao: Color = paint.darkened(0.32)

	# Lower chassis slab.
	_add_box(st, Vector3(0.0, 0.50, 0.0), Vector3(1.94, 0.44, 4.16), paint, 0.65)
	# Front splitter & dark side skirts.
	_add_box(st, Vector3(0.0, 0.28, -2.02), Vector3(1.98, 0.12, 0.28), dark, 0.6)
	_add_box(st, Vector3(0.0, 0.30, 2.02), Vector3(1.88, 0.16, 0.24), dark, 0.6)
	# Center racing stripe along hood & roof.
	_add_box(st, Vector3(0.0, 0.73, -1.25), Vector3(0.46, 0.04, 1.55), stripe, 1.0)
	_add_box(st, Vector3(0.0, 0.73, 1.48), Vector3(0.46, 0.04, 1.05), stripe, 1.0)

	# Upper cabin block (chamfered feel via slightly narrower box).
	_add_box(st, Vector3(0.0, 0.96, 0.18), Vector3(1.48, 0.48, 1.88), glass, 0.8)
	# Roof cap painted to match body + stripe.
	_add_box(st, Vector3(0.0, 1.22, 0.22), Vector3(1.42, 0.09, 1.48), paint.lightened(0.06), 0.95)
	_add_box(st, Vector3(0.0, 1.27, 0.22), Vector3(0.42, 0.03, 1.46), stripe, 1.0)

	# Rear spoiler wing & twin struts.
	_add_box(st, Vector3(-0.62, 0.92, 1.84), Vector3(0.10, 0.44, 0.24), dark, 0.7)
	_add_box(st, Vector3(0.62, 0.92, 1.84), Vector3(0.10, 0.44, 0.24), dark, 0.7)
	_add_box(st, Vector3(0.0, 1.15, 1.86), Vector3(1.98, 0.10, 0.44), paint_ao, 0.85)
	_add_box(st, Vector3(-0.98, 1.16, 1.86), Vector3(0.06, 0.28, 0.50), stripe, 1.0)
	_add_box(st, Vector3(0.98, 1.16, 1.86), Vector3(0.06, 0.28, 0.50), stripe, 1.0)

	# Dual bright headlights on nose (-Z).
	_add_box(st, Vector3(-0.66, 0.58, -2.09), Vector3(0.42, 0.14, 0.06), head_glow, 1.0)
	_add_box(st, Vector3(0.66, 0.58, -2.09), Vector3(0.42, 0.14, 0.06), head_glow, 1.0)

	return st.commit()


static func _build_wheel_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var tire_col: Color = Color(0.10, 0.10, 0.13)
	var rim_col: Color = Color(0.76, 0.80, 0.88)
	var r: float = 0.36
	var hw: float = 0.18
	var segs: int = 8

	for i in segs:
		var a0: float = float(i) / float(segs) * TAU
		var a1: float = float(i + 1) / float(segs) * TAU
		var y0: float = cos(a0) * r
		var z0: float = sin(a0) * r
		var y1: float = cos(a1) * r
		var z1: float = sin(a1) * r
		var n_out: Vector3 = Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5).normalized()

		_add_quad(
			st,
			Vector3(-hw, y0, z0),
			Vector3(hw, y0, z0),
			Vector3(hw, y1, z1),
			Vector3(-hw, y1, z1),
			n_out,
			tire_col
		)
		# Side caps with alternating spoke contrast so wheel rotation reads clearly!
		var spoke: Color = rim_col if (i % 2 == 0) else tire_col.lightened(0.15)
		_add_tri(st, Vector3(hw, 0, 0), Vector3(hw, y0, z0), Vector3(hw, y1, z1), Vector3.RIGHT, spoke)
		_add_tri(st, Vector3(-hw, 0, 0), Vector3(-hw, y1, z1), Vector3(-hw, y0, z0), Vector3.LEFT, spoke)

	return st.commit()


static func _add_box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color, ao: float) -> void:
	var hx: float = s.x * 0.5
	var hy: float = s.y * 0.5
	var hz: float = s.z * 0.5
	var c_top: Color = col
	var c_bot: Color = col * ao
	var c_side: Color = col * 0.88

	var v000: Vector3 = c + Vector3(-hx, -hy, -hz)
	var v100: Vector3 = c + Vector3(hx, -hy, -hz)
	var v101: Vector3 = c + Vector3(hx, -hy, hz)
	var v001: Vector3 = c + Vector3(-hx, -hy, hz)
	var v010: Vector3 = c + Vector3(-hx, hy, -hz)
	var v110: Vector3 = c + Vector3(hx, hy, -hz)
	var v111: Vector3 = c + Vector3(hx, hy, hz)
	var v011: Vector3 = c + Vector3(-hx, hy, hz)

	_add_quad(st, v010, v110, v111, v011, Vector3.UP, c_top)
	_add_quad(st, v001, v101, v100, v000, Vector3.DOWN, c_bot)
	_add_quad(st, v000, v100, v110, v010, Vector3.FORWARD, c_side)
	_add_quad(st, v101, v001, v011, v111, Vector3.BACK, c_side)
	_add_quad(st, v001, v000, v010, v011, Vector3.LEFT, c_side * 0.92)
	_add_quad(st, v100, v101, v111, v110, Vector3.RIGHT, c_side * 0.92)


static func _add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, col: Color) -> void:
	var test_n: Vector3 = (p1 - p0).cross(p2 - p0)
	var flip: bool = test_n.dot(n) > 0.0
	st.set_normal(n)
	st.set_color(col)
	if not flip:
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
	else:
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)


static func _add_tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3, col: Color) -> void:
	var test_n: Vector3 = (p1 - p0).cross(p2 - p0)
	var flip: bool = test_n.dot(n) > 0.0
	st.set_normal(n)
	st.set_color(col)
	if not flip:
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	else:
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
