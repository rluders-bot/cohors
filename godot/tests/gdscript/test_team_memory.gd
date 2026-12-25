extends GdUnitTestSuite
## #454: TeamMemoryBridge fed by a VisionManager: per-team sightings of seen enemies only, the danger map, a path
## that avoids danger, the debug overlays and the minimap's "last seen here" marks.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const MINIMAP_SCENE := "res://addons/cohors/features/vision/minimap.tscn"
const MEMORY := "res://addons/cohors/dotnet/Vision/TeamMemoryBridge.cs"
const GRID_BACKEND := "res://addons/cohors/dotnet/Navigation/GridNavigationBackend.cs"
const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"

class Unit extends BaseEntity:
	var memory_kind := 0

class Building extends BuildingEntity:
	pass

var registry: EntityRegistry
var manager: VisionManager
var memory: RefCounted


func before_test() -> void:
	registry = EntityRegistry.new()
	add_child(registry)
	manager = load(MANAGER_SCENE).instantiate()
	manager.fog_size = Vector2i(40, 40)
	manager.auto_step = false
	add_child(manager)
	memory = load(MEMORY).new()
	assert_bool(memory.configure(2, Vector2i(10, 10), 4.0, Vector2.ZERO, 1, 0, 0.0)).is_true()
	manager.team_memory = memory


func after_test() -> void:
	manager.free()
	registry.free()


func _unit(team: int, at: Vector3, sight: int = 4, kind: int = 0) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.sight_range = sight
	unit.memory_kind = kind
	unit.position = at
	add_child(unit)
	return unit


func _ids(rows: Array) -> Array:
	return rows.map(func(row: Dictionary) -> int: return row["id"])


func test_only_seen_enemies_are_remembered_with_their_kind() -> void:
	_unit(0, Vector3(5.5, 0, 5.5))
	var seen := _unit(1, Vector3(8.5, 0, 5.5), 0, 3)
	var hidden := _unit(1, Vector3(30.5, 0, 30.5), 0, 4)
	manager.step_backend()
	assert_array(_ids(memory.get_sightings(0))).contains_exactly([seen.entity_id])
	assert_bool(memory.has_sighting(0, hidden.entity_id)).is_false()
	var row: Dictionary = memory.get_sighting(0, seen.entity_id)
	assert_int(row["kind"]).is_equal(3)
	assert_int(row["team"]).is_equal(1)
	assert_that(row["position"]).is_equal(Vector2(8.5, 5.5))
	assert_int(row["tick"]).is_equal(manager.get_tick())
	assert_bool(row["permanent"]).is_false()
	assert_int(memory.get_last_update_tick()).is_equal(manager.get_tick())
	# Team 1 has no viewer near team 0's unit, so it knows nothing.
	assert_int(memory.get_sighting_count(1)).is_equal(0)


func test_remembered_place_stays_while_hidden_and_clears_when_seen_empty() -> void:
	var scout := _unit(0, Vector3(5.5, 0, 5.5))
	var enemy := _unit(1, Vector3(8.5, 0, 5.5), 0)
	manager.step_backend()
	scout.position = Vector3(1.5, 0, 35.5)
	enemy.position = Vector3(20.5, 0, 20.5)
	manager.step_backend()
	assert_that(memory.get_sighting(0, enemy.entity_id)["position"]).is_equal(Vector2(8.5, 5.5))
	scout.position = Vector3(6.5, 0, 6.5)
	manager.step_backend()
	assert_bool(memory.has_sighting(0, enemy.entity_id)).is_false()


func test_seen_death_is_forgotten_and_buildings_are_permanent() -> void:
	_unit(0, Vector3(5.5, 0, 5.5))
	var enemy := _unit(1, Vector3(8.5, 0, 5.5), 0)
	var base := Building.new()
	base.team = 1
	base.sight_range = 0
	base.position = Vector3(5.5, 0, 8.5)
	add_child(base)
	manager.step_backend()
	assert_bool(memory.get_sighting(0, base.entity_id)["permanent"]).is_true()
	assert_int(memory.report_death(enemy.entity_id, Vector2(8.5, 5.5), manager.get_vision_grid())).is_equal(1)
	assert_bool(memory.has_sighting(0, enemy.entity_id)).is_false()


func test_interval_skips_updates() -> void:
	assert_bool(memory.configure(2, Vector2i(10, 10), 4.0, Vector2.ZERO, 3, 0, 0.0)).is_true()
	_unit(0, Vector3(5.5, 0, 5.5))
	manager.step_backend() # tick 1: runs
	var late := _unit(1, Vector3(8.5, 0, 5.5), 0)
	manager.step_backend() # tick 2: not due
	assert_bool(memory.has_sighting(0, late.entity_id)).is_false()
	manager.step_backend()
	manager.step_backend() # tick 4: due again
	assert_bool(memory.has_sighting(0, late.entity_id)).is_true()


func test_danger_reads_and_extremes() -> void:
	assert_int(memory.add_danger(0, Vector2(6, 6), 5.0, 0.0)).is_equal(1)
	memory.add_danger(0, Vector2(14, 6), 9.0, 0.0)
	assert_float(memory.get_danger(0, Vector2(6, 6))).is_equal(5.0)
	assert_float(memory.get_danger(1, Vector2(6, 6))).is_equal(0.0)
	assert_float(memory.get_max_danger(0)).is_equal(9.0)
	assert_that(memory.find_most_dangerous_point(0, Rect2(0, 0, 16, 8))).is_equal(Vector2(14, 6))
	assert_that(memory.find_safest_point(0, Rect2(4, 4, 4, 4))).is_equal(Vector2(6, 6)) # the only cell inside
	assert_that(memory.find_safest_point(0, Rect2(500, 500, 1, 1))).is_equal(Vector2.INF)
	assert_int(memory.get_danger_cells(0).size()).is_equal(100)
	memory.clear_danger(0)
	assert_float(memory.get_max_danger(0)).is_equal(0.0)


func test_danger_fades_with_the_ticks() -> void:
	assert_bool(memory.configure(2, Vector2i(10, 10), 4.0, Vector2.ZERO, 1, 0, 1.0)).is_true()
	manager.step_backend()
	memory.add_danger(0, Vector2(6, 6), 3.0, 0.0)
	manager.step_backend()
	assert_float(memory.get_danger(0, Vector2(6, 6))).is_equal(2.0)
	manager.step_backend()
	manager.step_backend()
	manager.step_backend()
	assert_float(memory.get_danger(0, Vector2(6, 6))).is_equal(0.0)


func test_bad_arguments_are_refused() -> void:
	assert_bool(memory.configure(0, Vector2i(10, 10), 4.0, Vector2.ZERO, 1, 0, 0.0)).is_false()
	assert_bool(memory.configure(2, Vector2i(10, 10), 4.0, Vector2.ZERO, 1, -1, 0.0)).is_false()
	assert_bool(memory.configure(2, Vector2i(10, 10), 4.0, Vector2.ZERO, 1, 0, 0.0)).is_true()
	var grid := manager.get_vision_grid()
	assert_bool(memory.update(1, grid, PackedInt64Array([1]), PackedInt32Array(), PackedInt32Array([0]),
		PackedVector2Array([Vector2.ZERO]), PackedByteArray([0]))).is_false()
	assert_bool(memory.update(1, RefCounted.new(), PackedInt64Array(), PackedInt32Array(), PackedInt32Array(),
		PackedVector2Array(), PackedByteArray())).is_false()
	assert_int(memory.add_danger(5, Vector2.ZERO, 1.0, 0.0)).is_equal(0)
	assert_array(memory.get_sightings(-1)).is_empty()


func test_path_goes_around_danger() -> void:
	var size := 20
	var cost := PackedInt32Array()
	var elevation := PackedFloat32Array()
	var blocked := PackedByteArray()
	cost.resize(size * size)
	cost.fill(100)
	elevation.resize(size * size)
	blocked.resize(size * size)
	var grid: Resource = load(GRID_RESOURCE).new()
	assert_str(grid.set_cells(size, size, 1.0, 8, Vector2.ZERO, cost, elevation, blocked)).is_empty()
	var backend: Node = load(GRID_BACKEND).new()
	backend.set("Grid", grid)
	add_child(backend)
	var profile := NavigationProfile.new()
	profile.dimension = SpatialDimension.DIM_3D
	profile.cell_size = 1.0
	assert_bool(backend.prepare(profile, RID())).is_true()
	var danger: RefCounted = load(MEMORY).new()
	assert_bool(danger.configure(1, Vector2i(20, 20), 1.0, Vector2.ZERO, 1, 0, 0.0)).is_true()
	var from := Vector3(0.5, 0, 10.5)
	var to := Vector3(19.5, 0, 10.5)
	var plain: PackedVector3Array = backend.find_path(from, to)
	assert_bool(_passes(plain, Vector2(10.5, 10.5), 1.0)).is_true()
	danger.add_danger(0, Vector2(10.5, 10.5), 10.0, 4.0)
	var safe: PackedVector3Array = danger.find_path(backend, 0, from, to, 10000.0)
	assert_bool(safe.is_empty()).is_false()
	for point in safe:
		assert_float(danger.get_danger(0, Vector2(point.x, point.z))).is_equal(0.0)
	# The backend's own queries are unchanged afterwards.
	assert_that(backend.find_path(from, to)).is_equal(plain)
	backend.free()


func _passes(path: PackedVector3Array, centre: Vector2, radius: float) -> bool:
	for point in path:
		if Vector2(point.x, point.z).distance_to(centre) <= radius:
			return true
	return false


func test_overlays_draw_the_danger_and_the_sightings() -> void:
	_unit(0, Vector3(5.5, 0, 5.5))
	_unit(1, Vector3(8.5, 0, 5.5), 0)
	memory.add_danger(0, Vector2(20, 20), 4.0, 6.0)
	manager.step_backend()
	var overlay := DangerMapOverlay2D.new()
	add_child(overlay)
	overlay.manager_path = overlay.get_path_to(manager)
	overlay.enabled_at_runtime = true
	await get_tree().process_frame
	await get_tree().process_frame
	var stats: Dictionary = overlay.get_debug_stats()
	assert_int(stats["drawn_cells"]).is_greater(1)
	assert_int(stats["sightings"]).is_equal(1)
	assert_bool(overlay.is_in_group(VisionOverlayModel.GROUP)).is_true()
	overlay.enabled_at_runtime = false
	await get_tree().process_frame
	assert_dict(overlay.get_debug_stats()).is_empty()
	overlay.free()
	var overlay_3d := DangerMapOverlay3D.new()
	add_child(overlay_3d)
	overlay_3d.manager_path = overlay_3d.get_path_to(manager)
	overlay_3d.enabled_at_runtime = true
	overlay_3d.redraw()
	assert_int(overlay_3d.get_debug_stats()["drawn_cells"]).is_greater(1)
	assert_int(overlay_3d.get_child_count(true)).is_equal(1)
	overlay_3d.enabled_at_runtime = false
	overlay_3d.redraw()
	assert_int(overlay_3d.get_child_count(true)).is_equal(0)
	overlay_3d.free()


func test_minimap_marks_last_seen_enemies_out_of_sight() -> void:
	var minimap: Minimap = load(MINIMAP_SCENE).instantiate()
	minimap.vision_manager = manager
	add_child(minimap)
	var scout := _unit(0, Vector3(5.5, 0, 5.5))
	var enemy := _unit(1, Vector3(8.5, 0, 5.5), 0)
	manager.step_backend()
	minimap.refresh()
	assert_array(Array(minimap.get_last_seen_ids())).is_empty() # in sight: a live marker, not a memory
	scout.position = Vector3(1.5, 0, 35.5)
	manager.step_backend()
	minimap.refresh()
	assert_array(Array(minimap.get_last_seen_ids())).contains_exactly([enemy.entity_id])
	assert_array(Array(minimap.get_marker_ids())).not_contains([enemy.entity_id])
	minimap.show_last_seen = false
	minimap.refresh()
	assert_array(Array(minimap.get_last_seen_ids())).is_empty()
	minimap.free()
