class_name TrackData
extends RefCounted

## Closed Catmull-Rom racing circuit resampled uniformly by arc length.
## Provides fast O(1)-window spatial queries for arcade car physics, AI, and procedural meshes.

const ROAD_HALF_WIDTH: float = 9.2
const KERB_WIDTH: float = 1.15
const WALL_OFFSET: float = 11.4
const NUM_SAMPLES: int = 240

var points: PackedVector3Array = PackedVector3Array()
var tangents: PackedVector3Array = PackedVector3Array()
var rights: PackedVector3Array = PackedVector3Array()
var cum_lengths: PackedFloat32Array = PackedFloat32Array()
var curvatures: PackedFloat32Array = PackedFloat32Array()
var total_length: float = 0.0

## Each pad: { "dist": float, "lateral": float, "half_w": float, "half_l": float }
var boost_pads: Array[Dictionary] = []

## Bounding box in XZ for minimap normalization.
var min_xz: Vector2 = Vector2.ZERO
var max_xz: Vector2 = Vector2.ZERO


func _init() -> void:
	_build_circuit()
	_build_boost_pads()
	_compute_bounds()


func _build_circuit() -> void:
	# Clockwise flowing Grand Prix-style loop (~990m lap), starting along -Z.
	var ctrl: Array[Vector3] = [
		Vector3(0.0, 0.0, 12.0),
		Vector3(0.0, 0.0, -78.0),
		Vector3(16.0, 1.0, -158.0),
		Vector3(82.0, 3.0, -196.0),
		Vector3(156.0, 4.2, -166.0),
		Vector3(192.0, 2.2, -92.0),
		Vector3(158.0, 0.6, -24.0),
		Vector3(186.0, 0.2, 48.0),
		Vector3(164.0, 1.2, 118.0),
		Vector3(102.0, 2.0, 152.0),
		Vector3(44.0, 0.8, 126.0),
		Vector3(6.0, 0.1, 74.0),
	]

	# Oversample first for accurate arc-length table.
	var dense_count: int = ctrl.size() * 40
	var dense_pts: PackedVector3Array = PackedVector3Array()
	var dense_len: PackedFloat32Array = PackedFloat32Array()
	dense_pts.resize(dense_count)
	dense_len.resize(dense_count + 1)
	dense_len[0] = 0.0

	var n: int = ctrl.size()
	for i in dense_count:
		var t_all: float = float(i) / float(dense_count) * float(n)
		var seg: int = int(floor(t_all)) % n
		var u: float = t_all - floor(t_all)
		var p0: Vector3 = ctrl[(seg - 1 + n) % n]
		var p1: Vector3 = ctrl[seg]
		var p2: Vector3 = ctrl[(seg + 1) % n]
		var p3: Vector3 = ctrl[(seg + 2) % n]
		dense_pts[i] = _catmull_rom(p0, p1, p2, p3, u)
		if i > 0:
			dense_len[i] = dense_len[i - 1] + dense_pts[i].distance_to(dense_pts[i - 1])

	total_length = dense_len[dense_count - 1] + dense_pts[0].distance_to(dense_pts[dense_count - 1])
	dense_len[dense_count] = total_length

	# Resample uniformly along total_length.
	points.resize(NUM_SAMPLES)
	tangents.resize(NUM_SAMPLES)
	rights.resize(NUM_SAMPLES)
	cum_lengths.resize(NUM_SAMPLES)
	curvatures.resize(NUM_SAMPLES)

	var dense_idx: int = 0
	for i in NUM_SAMPLES:
		var target_d: float = float(i) / float(NUM_SAMPLES) * total_length
		cum_lengths[i] = target_d
		while dense_idx < dense_count - 1 and dense_len[dense_idx + 1] < target_d:
			dense_idx += 1
		var d0: float = dense_len[dense_idx]
		var d1: float = dense_len[dense_idx + 1]
		var frac: float = 0.0
		if d1 > d0:
			frac = clampf((target_d - d0) / (d1 - d0), 0.0, 1.0)
		var a: Vector3 = dense_pts[dense_idx]
		var b: Vector3 = dense_pts[(dense_idx + 1) % dense_count]
		points[i] = a.lerp(b, frac)

	# Compute smooth tangents, horizontal right vectors, and signed XZ curvature.
	for i in NUM_SAMPLES:
		var prev_p: Vector3 = points[(i - 1 + NUM_SAMPLES) % NUM_SAMPLES]
		var next_p: Vector3 = points[(i + 1) % NUM_SAMPLES]
		var tang: Vector3 = (next_p - prev_p).normalized()
		tangents[i] = tang
		var flat_tang: Vector3 = Vector3(tang.x, 0.0, tang.z).normalized()
		rights[i] = flat_tang.cross(Vector3.UP).normalized()

	for i in NUM_SAMPLES:
		var t_prev: Vector3 = tangents[(i - 2 + NUM_SAMPLES) % NUM_SAMPLES]
		var t_next: Vector3 = tangents[(i + 2) % NUM_SAMPLES]
		var f_prev: Vector3 = Vector3(t_prev.x, 0.0, t_prev.z).normalized()
		var f_next: Vector3 = Vector3(t_next.x, 0.0, t_next.z).normalized()
		var cross_y: float = f_prev.cross(f_next).y
		# Negative cross_y in right-handed Y-up means curving right; store signed right curvature.
		curvatures[i] = -cross_y


func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	var t3: float = t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _build_boost_pads() -> void:
	boost_pads = [
		{"dist": total_length * 0.085, "lateral": -2.6, "half_w": 2.2, "half_l": 7.0},
		{"dist": total_length * 0.34, "lateral": 2.8, "half_w": 2.2, "half_l": 7.0},
		{"dist": total_length * 0.62, "lateral": -2.0, "half_w": 2.2, "half_l": 7.0},
		{"dist": total_length * 0.89, "lateral": 0.0, "half_w": 2.5, "half_l": 7.5},
	]


func _compute_bounds() -> void:
	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF
	for p in points:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.z)
		max_z = maxf(max_z, p.z)
	min_xz = Vector2(min_x, min_z)
	max_xz = Vector2(max_x, max_z)


func wrap_distance(dist: float) -> float:
	var d: float = fmod(dist, total_length)
	if d < 0.0:
		d += total_length
	return d


func get_sample_at_distance(dist: float) -> Dictionary:
	var d: float = wrap_distance(dist)
	var step: float = total_length / float(NUM_SAMPLES)
	var f_idx: float = d / step
	var i0: int = int(floor(f_idx)) % NUM_SAMPLES
	var i1: int = (i0 + 1) % NUM_SAMPLES
	var frac: float = f_idx - floor(f_idx)
	var pos: Vector3 = points[i0].lerp(points[i1], frac)
	var tang: Vector3 = tangents[i0].lerp(tangents[i1], frac).normalized()
	var right: Vector3 = rights[i0].lerp(rights[i1], frac).normalized()
	var curv: float = lerpf(curvatures[i0], curvatures[i1], frac)
	return {
		"index": i0,
		"pos": pos,
		"tangent": tang,
		"right": right,
		"curvature": curv,
		"dist": d,
	}


## Fast spatial query around hint_index (pass -1 for full scan).
func query_closest(world_pos: Vector3, hint_index: int = -1) -> Dictionary:
	var best_idx: int = 0
	var best_d2: float = INF
	if hint_index >= 0 and hint_index < NUM_SAMPLES:
		var window: int = 16
		for off in range(-window, window + 1):
			var idx: int = (hint_index + off + NUM_SAMPLES) % NUM_SAMPLES
			var p: Vector3 = points[idx]
			var dx: float = world_pos.x - p.x
			var dz: float = world_pos.z - p.z
			var d2: float = dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best_idx = idx
		# Fallback if jumped far off track.
		if best_d2 > 1800.0:
			return query_closest(world_pos, -1)
	else:
		for i in NUM_SAMPLES:
			var p: Vector3 = points[i]
			var dx: float = world_pos.x - p.x
			var dz: float = world_pos.z - p.z
			var d2: float = dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i

	# Interpolate smoothly along the winning segment for jitter-free height & lateral offset.
	var prev_idx: int = (best_idx - 1 + NUM_SAMPLES) % NUM_SAMPLES
	var next_idx: int = (best_idx + 1) % NUM_SAMPLES
	var seg_a: Vector3 = points[prev_idx]
	var seg_b: Vector3 = points[best_idx]
	var seg_c: Vector3 = points[next_idx]

	var t_ab: float = _project_xz_t(world_pos, seg_a, seg_b)
	var t_bc: float = _project_xz_t(world_pos, seg_b, seg_c)
	var p_ab: Vector3 = seg_a.lerp(seg_b, t_ab)
	var p_bc: Vector3 = seg_b.lerp(seg_c, t_bc)
	var d_ab: float = Vector2(world_pos.x - p_ab.x, world_pos.z - p_ab.z).length_squared()
	var d_bc: float = Vector2(world_pos.x - p_bc.x, world_pos.z - p_bc.z).length_squared()

	var closest: Vector3
	var tang: Vector3
	var right: Vector3
	var dist_along: float
	var step: float = total_length / float(NUM_SAMPLES)
	if d_ab < d_bc:
		closest = p_ab
		tang = tangents[prev_idx].lerp(tangents[best_idx], t_ab).normalized()
		right = rights[prev_idx].lerp(rights[best_idx], t_ab).normalized()
		dist_along = wrap_distance(cum_lengths[prev_idx] + step * t_ab)
	else:
		closest = p_bc
		tang = tangents[best_idx].lerp(tangents[next_idx], t_bc).normalized()
		right = rights[best_idx].lerp(rights[next_idx], t_bc).normalized()
		dist_along = wrap_distance(cum_lengths[best_idx] + step * t_bc)

	var delta: Vector3 = world_pos - closest
	var lateral: float = delta.x * right.x + delta.z * right.z
	return {
		"index": best_idx,
		"closest": closest,
		"tangent": tang,
		"right": right,
		"lateral": lateral,
		"height": closest.y,
		"dist": dist_along,
		"progress": dist_along / total_length,
	}


func is_on_boost_pad(dist_along: float, lateral: float) -> bool:
	for pad in boost_pads:
		var pd: float = pad["dist"]
		var diff: float = absf(dist_along - pd)
		diff = minf(diff, total_length - diff)
		if diff <= float(pad["half_l"]):
			if absf(lateral - float(pad["lateral"])) <= float(pad["half_w"]):
				return true
	return false


func min_distance_to_track_xz(pos: Vector3) -> float:
	var best_d2: float = INF
	for i in range(0, NUM_SAMPLES, 2):
		var p: Vector3 = points[i]
		var dx: float = pos.x - p.x
		var dz: float = pos.z - p.z
		var d2: float = dx * dx + dz * dz
		if d2 < best_d2:
			best_d2 = d2
	return sqrt(best_d2)


func _project_xz_t(p: Vector3, a: Vector3, b: Vector3) -> float:
	var abx: float = b.x - a.x
	var abz: float = b.z - a.z
	var len2: float = abx * abx + abz * abz
	if len2 < 0.0001:
		return 0.0
	var apx: float = p.x - a.x
	var apz: float = p.z - a.z
	return clampf((apx * abx + apz * abz) / len2, 0.0, 1.0)
