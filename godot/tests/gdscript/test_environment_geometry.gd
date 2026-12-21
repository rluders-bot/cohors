extends GdUnitTestSuite
## M8-10: EnvironmentGeometryResource and EnvironmentGeometryRuntime, the GDScript-facing wiring.

const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const NAV_RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const GEOMETRY_RESOURCE := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryResource.cs"
const GEOMETRY_RUNTIME := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryRuntime.cs"

var _nav: Node
var _geometry_node: Node
var _companion: Resource


func before_test() -> void:
	# 16x16 cells of 2 units, chunks of 8, origin (-16, -16).
	var grid: Resource = load(GRID_RESOURCE).new()
	var cost := PackedInt32Array()
	cost.resize(16 * 16)
	cost.fill(100)
	cost[0] = 300
	var elevation := PackedFloat32Array()
	elevation.resize(16 * 16)
	var blocked := PackedByteArray()
	blocked.resize(16 * 16)
	assert_str(grid.set_cells(16, 16, 2.0, 8, Vector2(-16, -16), cost, elevation, blocked)).is_empty()
	_nav = load(NAV_RUNTIME).new()
	_nav.set("Grid", grid)
	add_child(_nav)

	var occlusion := PackedInt32Array()
	occlusion.resize(16 * 16)
	var top := PackedFloat32Array()
	top.resize(16 * 16)
	top.fill(NAN)
	var tags := PackedInt32Array()
	tags.resize(16 * 16)
	occlusion[1 * 16 + 1] = 2  # occluder, unknown height
	occlusion[2 * 16 + 2] = 2  # zero-height occluder
	top[2 * 16 + 2] = 0.0
	occlusion[3 * 16 + 3] = 2
	top[3 * 16 + 3] = 2.5
	tags[0] = 4  # same cell as the cost-300 cell: tag and cost are independent
	_companion = load(GEOMETRY_RESOURCE).new()
	assert_str(_companion.set_cells(16, 16, 8, occlusion, top, tags)).is_empty()

	_geometry_node = load(GEOMETRY_RUNTIME).new()
	_geometry_node.set("Navigation", _nav)
	_geometry_node.set("Geometry", _companion)
	add_child(_geometry_node)


func after_test() -> void:
	_geometry_node.free()
	_nav.free()


func test_nothing_is_published_before_the_first_commit() -> void:
	assert_bool(_geometry_node.has_snapshot()).is_false()
	assert_int(_geometry_node.get_generation()).is_equal(0)
	assert_int(_geometry_node.occlusion_at(Vector2i(1, 1))).is_equal(0)


func test_commit_publishes_authored_data_with_distinct_missing_and_zero_heights() -> void:
	assert_int(_geometry_node.commit()).is_equal(1)
	assert_int(_geometry_node.occlusion_at(Vector2i(1, 1))).is_equal(2)
	assert_bool(is_nan(_geometry_node.top_height_at(Vector2i(1, 1)))).is_true()
	assert_int(_geometry_node.occlusion_at(Vector2i(2, 2))).is_equal(2)
	assert_float(_geometry_node.top_height_at(Vector2i(2, 2))).is_equal(0.0)
	assert_float(_geometry_node.top_height_at(Vector2i(3, 3))).is_equal(2.5)
	assert_int(_geometry_node.terrain_tag_at(Vector2i(0, 0))).is_equal(4)
	assert_int(_nav.cost_at(Vector2i(0, 0))).is_equal(300)


func test_navigation_changes_appear_only_at_the_next_commit_and_only_change_affected_chunks() -> void:
	_geometry_node.commit()
	var generation: int = _geometry_node.get_generation()
	_nav.set_cells_blocked(Rect2i(9, 9, 1, 1), true)
	assert_bool(_geometry_node.occlusion_at(Vector2i(9, 9)) == 2).is_false()
	assert_int(_geometry_node.commit()).is_not_equal(generation)
	assert_int(_geometry_node.occlusion_at(Vector2i(9, 9))).is_equal(2)
	assert_int(_geometry_node.get_chunk_source_revision(Vector2i(1, 1))).is_equal(1)
	assert_int(_geometry_node.get_chunk_source_revision(Vector2i(0, 0))).is_equal(0)
	assert_int(_geometry_node.get_source_revision()).is_equal(_nav.get_revision())


func test_repeated_commits_without_changes_keep_the_generation() -> void:
	var generation: int = _geometry_node.commit()
	assert_int(_geometry_node.commit()).is_equal(generation)
	assert_bool(_geometry_node.stage_occlusion(Vector2i(1, 1), 2, NAN)).is_true()
	assert_int(_geometry_node.commit()).is_equal(generation)


func test_staged_edits_are_validated_and_published_at_commit() -> void:
	_geometry_node.commit()
	assert_bool(_geometry_node.stage_occlusion(Vector2i(5, 5), 3, 1.0)).is_false()
	assert_bool(_geometry_node.stage_occlusion(Vector2i(5, 5), 2, -1.0)).is_false()
	assert_bool(_geometry_node.stage_terrain_tag(Vector2i(5, 5), 70000)).is_false()
	assert_bool(_geometry_node.stage_occlusion(Vector2i(5, 5), 2, 1.5)).is_true()
	assert_bool(_geometry_node.stage_terrain_tag(Vector2i(5, 5), 9)).is_true()
	assert_int(_geometry_node.terrain_tag_at(Vector2i(5, 5))).is_equal(0)
	_geometry_node.commit()
	assert_float(_geometry_node.top_height_at(Vector2i(5, 5))).is_equal(1.5)
	assert_int(_geometry_node.terrain_tag_at(Vector2i(5, 5))).is_equal(9)


func test_companion_for_another_layout_is_rejected_at_commit() -> void:
	var other: Resource = load(GEOMETRY_RESOURCE).new()
	var occlusion := PackedInt32Array()
	occlusion.resize(4 * 4)
	var top := PackedFloat32Array()
	top.resize(4 * 4)
	top.fill(NAN)
	var tags := PackedInt32Array()
	tags.resize(4 * 4)
	assert_str(other.set_cells(4, 4, 4, occlusion, top, tags)).is_empty()
	_geometry_node.set("Geometry", other)
	assert_error(func() -> void: _geometry_node.commit()).is_push_error("EnvironmentGeometryRuntime: environment geometry was authored for 4x4 cells with chunk size 4; the grid is 16x16 with chunk size 8")
	assert_bool(_geometry_node.has_snapshot()).is_false()


func test_resource_rejects_malformed_arrays_and_round_trips_through_data() -> void:
	var bad: Resource = load(GEOMETRY_RESOURCE).new()
	assert_str(bad.set_cells(2, 2, 2, PackedInt32Array([0, 0, 0]), PackedFloat32Array([NAN, NAN, NAN, NAN]), PackedInt32Array([0, 0, 0, 0]))).is_not_empty()
	assert_str(bad.set_cells(2, 2, 2, PackedInt32Array([0, 0, 0, 9]), PackedFloat32Array([NAN, NAN, NAN, NAN]), PackedInt32Array([0, 0, 0, 0]))).is_not_empty()
	assert_bool(bad.has_data()).is_false()
	var copy: Resource = load(GEOMETRY_RESOURCE).new()
	copy.set("Data", _companion.get("Data"))
	assert_int(copy.occlusion_at(3, 3)).is_equal(2)
	assert_float(copy.top_height_at(3, 3)).is_equal(2.5)
	assert_int(copy.terrain_tag_at(0, 0)).is_equal(4)


func test_set_cells_rejects_out_of_range_occlusion_codes() -> void:
	var fresh = load(GEOMETRY_RESOURCE).new()
	var top := PackedFloat32Array([NAN])
	var tags := PackedInt32Array([0])
	assert_str(fresh.set_cells(1, 1, 1, PackedInt32Array([-1]), top, tags)).is_not_empty()
	assert_str(fresh.set_cells(1, 1, 1, PackedInt32Array([3]), top, tags)).is_not_empty()
	assert_bool(fresh.has_data()).is_false()
	assert_str(fresh.set_cells(1, 1, 1, PackedInt32Array([2]), PackedFloat32Array([0.0]), tags)).is_empty()


func test_a_failed_rebind_withdraws_the_old_geometry() -> void:
	assert_int(_geometry_node.commit()).is_greater(0)
	var first: int = _geometry_node.get_generation()
	_nav.set("Grid", null)
	assert_int(_geometry_node.commit()).is_equal(0)
	assert_bool(_geometry_node.has_snapshot()).is_false()
	assert_bool(_geometry_node.stage_occlusion(Vector2i(1, 1), 1, NAN)).is_false()
	assert_int(_geometry_node.get_generation()).is_equal(0)
	assert_int(first).is_greater(0)
