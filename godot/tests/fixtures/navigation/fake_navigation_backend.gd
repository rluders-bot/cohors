extends Node
## GDScript fake navigation backend for the C-07 conformance suite (M2-01). Straight lines on the
## ground plane, start first, one point per cell_size; a goal inside a blocked rectangle, or a line
## crossing one, is unreachable. Mirrors tests/fixtures/navigation/FakeNavigationBackendCs.cs.

const SAME_POINT_EPSILON := 0.001

var profile: NavigationProfile
var map := RID()
var blocked: Array[Rect2] = []
var revision := 0


func block(area: Rect2) -> void:
	blocked.append(area)
	revision += 1


func get_dimension() -> int:
	return profile.dimension if profile != null else SpatialDimension.DIM_3D


func prepare(navigation_profile: NavigationProfile, navigation_map: RID) -> bool:
	if navigation_profile == null or not navigation_profile.is_valid():
		profile = null
		return false
	profile = navigation_profile
	map = navigation_map
	return true


func find_path(from: Variant, to: Variant) -> Variant:
	var is_2d := get_dimension() == SpatialDimension.DIM_2D
	var empty: Variant = PackedVector2Array() if is_2d else PackedVector3Array()
	if profile == null or not (from is Vector2 if is_2d else from is Vector3) or typeof(to) != typeof(from):
		return empty
	var start := _plane(from)
	var goal := _plane(to)
	var steps := maxi(1, ceili(start.distance_to(goal) / profile.cell_size))
	var path: Variant = empty.duplicate()
	path.append(from)
	for i in range(1, steps + 1):
		var point := start.lerp(goal, float(i) / steps)
		for area in blocked:
			if area.has_point(point):
				return empty
		path.append(point if is_2d else Vector3(point.x, to.y, point.y))
	return path.slice(0, profile.max_path_points)


func find_paths(queries: Array) -> Array:
	var results: Array = []
	for query: Variant in queries:
		results.append(find_path(query[0], query[1]) if query is Array and query.size() == 2 else find_path(null, null))
	return results


func next_path_position(from: Variant, to: Variant) -> Variant:
	for point: Variant in find_path(from, to):
		if point.distance_to(from) > SAME_POINT_EPSILON:
			return point
	return from


func is_reachable(from: Variant, to: Variant) -> bool:
	return not find_path(from, to).is_empty()


func get_revision() -> Variant:
	return revision


## Same rules as NavigationBackend.clamp_moves in C#, with the blocked rectangles as the only
## unwalkable ground.
func clamp_moves(froms: Variant, tos: Variant) -> Variant:
	var is_2d := get_dimension() == SpatialDimension.DIM_2D
	var empty: Variant = PackedVector2Array() if is_2d else PackedVector3Array()
	var packed := TYPE_PACKED_VECTOR2_ARRAY if is_2d else TYPE_PACKED_VECTOR3_ARRAY
	if profile == null or typeof(froms) != packed or typeof(tos) != packed or froms.size() != tos.size():
		return empty
	var result: Variant = empty.duplicate()
	for i in tos.size():
		var from := _plane(froms[i])
		var to := _plane(tos[i])
		var clamped := from
		if not _walkable(from) or _step_walkable(from, to):
			clamped = to
		elif _step_walkable(from, Vector2(to.x, from.y)):
			clamped = Vector2(to.x, from.y)
		elif _step_walkable(from, Vector2(from.x, to.y)):
			clamped = Vector2(from.x, to.y)
		result.append(clamped if is_2d else Vector3(clamped.x, tos[i].y, clamped.y))
	return result


func _walkable(point: Vector2) -> bool:
	for area in blocked:
		if area.has_point(point):
			return false
	return true


func _step_walkable(from: Vector2, to: Vector2) -> bool:
	var spacing := maxf(0.001, profile.cell_size * 0.5)
	var samples := maxi(1, ceili(from.distance_to(to) / spacing))
	for k in range(1, samples + 1):
		if not _walkable(from.lerp(to, float(k) / samples)):
			return false
	return true


func _plane(position: Variant) -> Vector2:
	return Vector2(position.x, position.z) if position is Vector3 else position
