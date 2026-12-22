extends GdUnitTestSuite
## M8-04: the construction demo's scripted scenario reaches the completion handoff in 2D and 3D: the host
## spawns both buildings and keeps their occupancy, the cancelled site's cells are released.

const SCENES := ["res://demo/construction/construction_2d.tscn", "res://demo/construction/construction_3d.tscn"]


func test_scenario_ends_with_two_host_spawned_buildings_in_both_dimensions() -> void:
	for path: String in SCENES:
		var demo: Node = load(path).instantiate()
		add_child(demo)
		# The scenario is placed in _ready: barracks (site 1), tower (site 2), second barracks (site 3).
		assert_int(demo.bridge.get_active_site_count()).override_failure_message(path).is_equal(3)
		assert_bool(demo.log_lines.any(func(l: String) -> bool: return l.begins_with("preview barracks on the river: rejected: Constraint (dry_ground)"))).is_true()
		assert_bool(demo.log_lines.any(func(l: String) -> bool: return l.begins_with("tower batch: rejected: Occupied"))).is_true()
		for i in 30:
			demo.step_tick()
		assert_int(demo.bridge.get_active_site_count()).override_failure_message(path).is_equal(0)
		assert_int(demo.buildings.size()).override_failure_message(path).is_equal(2)
		for token: int in demo.buildings:
			assert_bool(demo.world.is_reserved(token)).is_true()
		# Barracks (2x2) and tower (1x1) stay occupied; the cancelled barracks released its 4 cells.
		assert_int(demo.world.occupied_cells()).override_failure_message(path).is_equal(5)
		assert_bool(demo.log_lines.any(func(l: String) -> bool: return l.begins_with("site 3 cancelled (player cancelled), reservation released: true"))).is_true()
		demo.queue_free()
		await get_tree().process_frame


## #14: the demo's sidebar queues a tower, it becomes ready on the tick, and placing it hands it to the same
## site_completed handler that spawns the scripted buildings.
func test_sidebar_places_a_tower_through_the_host_handoff_in_both_dimensions() -> void:
	for path: String in SCENES:
		var demo: Node = load(path).instantiate()
		add_child(demo)
		var tower: BuildingDefinition = demo.TOWER
		assert_bool(demo.sidebar.press(tower)).is_true()
		for i in 30: # 30 work at 10 work/s = 3 s = 30 ticks; the scripted sites finish too
			demo.step_tick()
		assert_int(demo.sidebar.get_status(tower).ready).override_failure_message(path).is_equal(1)
		assert_bool(demo.sidebar.press(tower)).is_true()
		assert_bool(demo.sidebar.move_placement(Vector2(6.5, 4.5)).accepted).override_failure_message(path).is_false() # river
		assert_object(demo._ghost).override_failure_message(path).is_not_null()
		demo.sidebar.move_placement(Vector2(0.5, 7.5))
		assert_bool(demo.sidebar.confirm_placement().accepted).override_failure_message(path).is_true()
		assert_object(demo._ghost).is_null()
		assert_int(demo.buildings.size()).override_failure_message(path).is_equal(3)
		assert_int(demo.world.occupied_cells()).override_failure_message(path).is_equal(6)
		demo.queue_free()
		await get_tree().process_frame
