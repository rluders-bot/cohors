extends GdUnitTestSuite
## M3-02: UnitEntity and UnitEntity2D move through the MovementSystem (navigation path, C# steering
## stages, one integration step) without a NavigationAgent. The world is a 20 x 12 grid (cell 1.0)
## served by the grid backend, stepped by hand at 60 Hz.

const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/GridNavigationBackend.cs"
const GRID := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const WIDTH := 20
const HEIGHT := 12
const DELTA := 1.0 / 60.0

var _world: Node
var _system: MovementSystem
var _blocked: Array[Vector2i] = []
var _profile: MovementProfile


func before_test() -> void:
	_blocked.clear()
	_profile = MovementProfile.new()
	_profile.max_speed = 4.0
	_profile.max_acceleration = 20.0
	_profile.arrival_radius = 1.0
	_profile.arrival_tolerance = 0.05
	_profile.waypoint_tolerance = 0.3
	_profile.agent_radius = 0.3
	_profile.separation_radius = 1.0


func after_test() -> void:
	if _world != null and is_instance_valid(_world):
		_world.free()
	_world = null


## A world with a grid backend in `dimension` and a manually stepped MovementSystem.
func _make_world(dimension: int, blocked: Array[Vector2i] = []) -> void:
	_blocked = blocked
	_world = Node.new()
	add_child(_world)
	var cost := PackedInt32Array()
	cost.resize(WIDTH * HEIGHT)
	cost.fill(100)
	var cells := PackedByteArray()
	cells.resize(WIDTH * HEIGHT)
	for cell in blocked:
		cells[cell.y * WIDTH + cell.x] = 1
	var elevation := PackedFloat32Array()
	elevation.resize(WIDTH * HEIGHT)
	var grid: Resource = load(GRID).new()
	grid.set_cells(WIDTH, HEIGHT, 1.0, 8, Vector2.ZERO, cost, elevation, cells)
	var runtime: Node = load(RUNTIME).new()
	runtime.set("Grid", grid)
	_world.add_child(runtime)
	var backend: Node = load(GRID_RESOURCE).new()
	backend.set("Runtime", runtime)
	_world.add_child(backend)
	var nav_profile := NavigationProfile.new()
	nav_profile.dimension = dimension
	assert_bool(backend.prepare(nav_profile, RID())).is_true()
	_system = MovementSystem.new()
	_system.auto_step = false
	_system.navigation_backend = backend
	_world.add_child(_system)


func _unit(dimension: int, at: Vector2) -> Node:
	var unit: Node
	if dimension == SpatialDimension.DIM_2D:
		unit = UnitEntity2D.new()
		unit.position = at
	else:
		unit = UnitEntity.new()
		unit.position = Vector3(at.x, 0.25, at.y)
	unit.movement_profile = _profile
	_world.add_child(unit)
	return unit


func _goal(dimension: int, point: Vector2) -> Variant:
	return point if dimension == SpatialDimension.DIM_2D else Vector3(point.x, 0.0, point.y)


func _sim(unit: Node) -> Vector2:
	return unit.spatial.get_sim_position()


## Steps until `done` is true or `ticks` run out; returns the ticks used (-1 when it never happened).
func _step_until(done: Callable, ticks: int) -> int:
	for tick in ticks:
		_system.step(DELTA)
		if done.call():
			return tick + 1
	return -1


func _counter(unit: Node) -> Dictionary:
	var counts := {"finished": 0, "failed": [], "passive_started": 0, "passive_finished": 0}
	unit.movement_finished.connect(func() -> void: counts.finished += 1)
	unit.movement_failed.connect(func(reason: StringName) -> void: counts.failed.append(reason))
	unit.passive_movement_started.connect(func() -> void: counts.passive_started += 1)
	unit.passive_movement_finished.connect(func() -> void: counts.passive_finished += 1)
	return counts


func test_unit_reaches_a_target_and_stops_within_tolerance() -> void:
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension)
		var unit := _unit(dimension, Vector2(2.5, 2.5))
		var counts := _counter(unit)
		var goal := Vector2(15.5, 8.5)
		unit.move(_goal(dimension, goal))
		assert_bool(unit.is_moving()).is_true()
		var ticks := _step_until(func() -> bool: return counts.finished > 0, 600)
		assert_int(ticks).override_failure_message("%dD unit never arrived" % dimension).is_greater(0)
		assert_float(_sim(unit).distance_to(goal)).is_less_equal(_profile.arrival_tolerance)
		assert_bool(unit.is_moving()).is_false()
		# It stays put afterwards.
		var at := _sim(unit)
		_step_until(func() -> bool: return false, 60)
		assert_vector(_sim(unit)).is_equal_approx(at, Vector2(0.0001, 0.0001))
		assert_int(counts.finished).is_equal(1)
		assert_array(counts.failed).is_empty()
		if dimension == SpatialDimension.DIM_3D:
			assert_float(unit.global_position.y).is_equal_approx(0.25, 0.0001)
		after_test()


func test_movement_finished_fires_exactly_once_per_completed_order() -> void:
	_make_world(SpatialDimension.DIM_2D)
	var unit := _unit(SpatialDimension.DIM_2D, Vector2(2.5, 2.5))
	var counts := _counter(unit)
	unit.move(Vector2(6.5, 2.5))
	assert_int(_step_until(func() -> bool: return counts.finished > 0, 600)).is_greater(0)
	_step_until(func() -> bool: return false, 30)
	assert_int(counts.finished).is_equal(1)
	# A replaced order does not finish; only the one that completes does.
	unit.move(Vector2(10.5, 6.5))
	_step_until(func() -> bool: return false, 10)
	unit.move(Vector2(2.5, 6.5))
	assert_int(_step_until(func() -> bool: return counts.finished > 1, 600)).is_greater(0)
	_step_until(func() -> bool: return false, 30)
	assert_int(counts.finished).is_equal(2)
	assert_float(_sim(unit).distance_to(Vector2(2.5, 6.5))).is_less_equal(_profile.arrival_tolerance)
	# stop() ends an order silently and stands the unit still.
	unit.move(Vector2(15.5, 6.5))
	_step_until(func() -> bool: return false, 20)
	unit.stop()
	var at := _sim(unit)
	_step_until(func() -> bool: return false, 30)
	assert_vector(_sim(unit)).is_equal_approx(at, Vector2(0.0001, 0.0001))
	assert_int(counts.finished).is_equal(2)


func test_unreachable_target_fails_the_order_without_moving() -> void:
	# A closed box of walls around (15, 5).
	var walls: Array[Vector2i] = []
	for x in range(13, 18):
		for y in range(3, 8):
			if x == 13 or x == 17 or y == 3 or y == 7:
				walls.append(Vector2i(x, y))
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension, walls)
		var unit := _unit(dimension, Vector2(2.5, 2.5))
		var counts := _counter(unit)
		var start := _sim(unit)
		unit.move(_goal(dimension, Vector2(15.5, 5.5)))
		_step_until(func() -> bool: return false, 120)
		assert_array(counts.failed).contains_exactly([UnitMover.REASON_UNREACHABLE])
		assert_int(counts.finished).is_equal(0)
		assert_bool(unit.is_moving()).is_false()
		assert_vector(_sim(unit)).is_equal_approx(start, Vector2(0.0001, 0.0001))
		after_test()


func test_wrong_target_type_and_missing_system_fail_clearly() -> void:
	_make_world(SpatialDimension.DIM_3D)
	var unit := _unit(SpatialDimension.DIM_3D, Vector2(2.5, 2.5))
	var counts := _counter(unit)
	unit.mover.request(Vector2(4, 4))
	_system.step(DELTA)
	assert_array(counts.failed).contains_exactly([UnitMover.REASON_INVALID_TARGET])
	after_test()
	# No MovementSystem in the world: a deferred failure, never a silent no-op.
	_world = Node.new()
	add_child(_world)
	var lonely := UnitEntity2D.new()
	_world.add_child(lonely)
	var lonely_counts := _counter(lonely)
	lonely.move(Vector2(5, 5))
	await get_tree().process_frame
	assert_array(lonely_counts.failed).contains_exactly([UnitMover.REASON_NO_MOVEMENT_SYSTEM])


func test_unit_does_not_cross_a_blocked_wall() -> void:
	# A wall at x = 10 from y = 0 to y = 8; the only way round is below it.
	var walls: Array[Vector2i] = []
	for y in range(0, 9):
		walls.append(Vector2i(10, y))
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension, walls)
		var unit := _unit(dimension, Vector2(7.5, 3.5))
		var counts := _counter(unit)
		var goal := Vector2(13.5, 3.5)
		unit.move(_goal(dimension, goal))
		var crossed := []
		var below_wall := false
		for tick in 900:
			_system.step(DELTA)
			var position := _sim(unit)
			if Vector2i(position.floor()) in walls:
				crossed.append(position)
			if position.y > 9.0:
				below_wall = true
			if counts.finished > 0:
				break
		assert_array(crossed).override_failure_message("%dD unit entered the wall at %s" % [dimension, crossed]).is_empty()
		assert_bool(below_wall).is_true()
		assert_int(counts.finished).is_equal(1)
		assert_float(_sim(unit).distance_to(goal)).is_less_equal(_profile.arrival_tolerance)
		after_test()


func test_stuck_prevention_frees_a_pinned_unit() -> void:
	# The obstacle overlaps the unit and lies straight on its path: the push-out cancels the seek, so
	# the unit stops dead. Stuck prevention side-steps it, and avoidance then takes it round.
	for enabled: bool in [true, false]:
		_make_world(SpatialDimension.DIM_2D)
		_profile.stuck_window_ticks = 10 if enabled else 0
		_system.obstacles = PackedFloat32Array([6.5, 5.5, 0.8])
		var unit := _unit(SpatialDimension.DIM_2D, Vector2(5.5, 5.5))
		var counts := _counter(unit)
		unit.move(Vector2(12.5, 5.5))
		var ticks := _step_until(func() -> bool: return counts.finished > 0, 900)
		if enabled:
			assert_int(ticks).override_failure_message("stuck prevention did not free the unit").is_greater(0)
			assert_float(_sim(unit).distance_to(Vector2(12.5, 5.5))).is_less_equal(_profile.arrival_tolerance)
		else:
			# Without it the unit never gets past: the timer is what frees it.
			assert_int(ticks).is_equal(-1)
			assert_float(_sim(unit).x).is_less(6.5)
		after_test()


func test_a_crowd_around_one_goal_finishes_instead_of_jostling_forever() -> void:
	_make_world(SpatialDimension.DIM_2D)
	var units: Array[Node] = []
	var finished := [0]
	for i in 4:
		var unit := _unit(SpatialDimension.DIM_2D, Vector2(2.5 + i % 2, 2.5 + i / 2))
		unit.movement_finished.connect(func() -> void: finished[0] += 1)
		units.append(unit)
	for unit in units:
		unit.move(Vector2(12.5, 6.5))
	assert_int(_step_until(func() -> bool: return finished[0] == 4, 1200)).is_greater(0)
	for unit in units:
		assert_float(_sim(unit).distance_to(Vector2(12.5, 6.5))).is_less_equal(_profile.arrival_radius)


func test_2d_and_3d_units_follow_the_same_trajectory() -> void:
	var walls: Array[Vector2i] = []
	for y in range(0, 9):
		walls.append(Vector2i(10, y))
	var trajectories := {}
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension, walls)
		var unit := _unit(dimension, Vector2(7.5, 3.5))
		unit.move(_goal(dimension, Vector2(13.5, 3.5)))
		var points := PackedVector2Array()
		for tick in 400:
			_system.step(DELTA)
			points.append(_sim(unit))
		trajectories[dimension] = points
		after_test()
	var flat: PackedVector2Array = trajectories[SpatialDimension.DIM_2D]
	var spatial: PackedVector2Array = trajectories[SpatialDimension.DIM_3D]
	for tick in flat.size():
		assert_vector(spatial[tick]).is_equal_approx(flat[tick], Vector2(0.0005, 0.0005))


func test_facing_follows_the_movement_and_is_smoothed() -> void:
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension)
		var unit := _unit(dimension, Vector2(2.5, 5.5))
		unit.move(_goal(dimension, Vector2(12.5, 5.5)))
		_step_until(func() -> bool: return false, 30)
		assert_vector(unit.spatial.get_forward()).is_equal_approx(Vector2.RIGHT, Vector2(0.01, 0.01))
		# A sudden turn: the smoothed facing lags behind the velocity for a few ticks.
		unit.move(_goal(dimension, Vector2(unit.spatial.get_sim_position().x, 10.5)))
		_step_until(func() -> bool: return false, 3)
		var forward: Vector2 = unit.spatial.get_forward()
		var heading: Vector2 = unit.mover.velocity.normalized()
		assert_float(absf(forward.angle_to(heading))).is_greater(0.05)
		_step_until(func() -> bool: return false, 40)
		assert_vector(unit.spatial.get_forward()).is_equal_approx(Vector2.DOWN, Vector2(0.05, 0.05))
		after_test()


func test_passive_movement_signals_when_pushed_apart() -> void:
	_make_world(SpatialDimension.DIM_3D)
	var a := _unit(SpatialDimension.DIM_3D, Vector2(5.5, 5.5))
	var b := _unit(SpatialDimension.DIM_3D, Vector2(5.6, 5.5))
	var counts_a := _counter(a)
	_step_until(func() -> bool: return counts_a.passive_started > 0, 10)
	assert_int(counts_a.passive_started).is_equal(1)
	assert_int(_step_until(func() -> bool: return counts_a.passive_finished > 0, 600)).is_greater(0)
	assert_float(_sim(a).distance_to(_sim(b))).is_greater_equal(_profile.separation_radius - 0.01)
	assert_int(counts_a.passive_started).is_equal(1)
	assert_int(counts_a.finished).is_equal(0)


func test_a_duplicated_unit_moves() -> void:
	# Regression for #48: a duplicated unit did not move.
	_make_world(SpatialDimension.DIM_3D)
	var original := _unit(SpatialDimension.DIM_3D, Vector2(2.5, 2.5))
	var copy: UnitEntity = original.duplicate()
	copy.position = Vector3(2.5, 0.25, 8.5)
	_world.add_child(copy)
	assert_int(_system.get_mover_count()).is_equal(2)
	var counts := _counter(copy)
	copy.move(Vector3(12.5, 0.0, 8.5))
	assert_int(_step_until(func() -> bool: return counts.finished > 0, 600)).is_greater(0)
	assert_float(_sim(copy).distance_to(Vector2(12.5, 8.5))).is_less_equal(_profile.arrival_tolerance)
	assert_vector(_sim(original)).is_equal_approx(Vector2(2.5, 2.5), Vector2(0.0001, 0.0001))


func test_unit_scene_has_no_agent_dependency_and_leaving_the_tree_unregisters() -> void:
	_make_world(SpatialDimension.DIM_2D)
	var unit := _unit(SpatialDimension.DIM_2D, Vector2(2.5, 2.5))
	assert_int(unit.find_children("*", "NavigationAgent2D", true, false).size()).is_equal(0)
	assert_int(_system.get_mover_count()).is_equal(1)
	_world.remove_child(unit)
	assert_int(_system.get_mover_count()).is_equal(0)
	_world.add_child(unit)
	assert_int(_system.get_mover_count()).is_equal(1)
	unit.queue_free()
	await get_tree().process_frame
	_system.step(DELTA)
	assert_int(_system.get_mover_count()).is_equal(0)


func test_profile_timer_settings_are_validated() -> void:
	var profile := MovementProfile.new()
	assert_bool(profile.is_valid()).is_true()
	profile.stuck_window_ticks = -1
	profile.stuck_speed_fraction = NAN
	profile.rest_speed = -1.0
	assert_int(profile.get_warnings().size()).is_equal(3)


func test_3d_sandbox_soldier_walks_to_an_order_through_the_navmesh_backend() -> void:
	var scene: Node = (load("res://demo/sandbox/sandbox_3d.tscn") as PackedScene).instantiate()
	add_child(scene)
	var soldier: UnitEntity = scene.find_children("*", "UnitEntity", true, false)[0]
	var counts := _counter(soldier)
	var goal := soldier.global_position + Vector3(3, 0, 2)
	# The navmesh map serves the region's polygons a synchronization or two after the scene enters.
	var map := soldier.get_world_3d().navigation_map
	for i in 60:
		if NavigationServer3D.map_get_closest_point_owner(map, goal).is_valid():
			break
		await get_tree().physics_frame
	soldier._on_command_issued("move", goal, {})
	assert_str(soldier.state_machine.current_state.name).is_equal("Move")
	for i in 600:
		if counts.finished > 0 or not counts.failed.is_empty():
			break
		await get_tree().physics_frame
	assert_array(counts.failed).is_empty()
	assert_int(counts.finished).is_equal(1)
	assert_float(Vector2(soldier.global_position.x, soldier.global_position.z).distance_to(Vector2(goal.x, goal.z))).is_less(0.2)
	assert_str(soldier.state_machine.current_state.name).is_equal("Idle")
	remove_child(scene)
	scene.free()


func test_movement_demo_moves_its_units_in_2d_and_3d() -> void:
	for path: String in ["res://demo/movement/movement_2d.tscn", "res://demo/movement/movement_3d.tscn"]:
		var demo: Node = (load(path) as PackedScene).instantiate()
		add_child(demo)
		demo.movement.auto_step = false
		var finished := [0]
		for unit: Node in demo.units:
			assert_int(unit.find_children("*", "NavigationAgent*", true, false).size()).is_equal(0)
			unit.movement_finished.connect(func() -> void: finished[0] += 1)
		demo.move_all(Vector2(34.5, 4.5))
		for tick in 3000:
			demo.movement.step(DELTA)
			if finished[0] == demo.units.size():
				break
		assert_int(finished[0]).override_failure_message("%s: %d units arrived" % [path, finished[0]]).is_equal(demo.units.size())
		remove_child(demo)
		demo.free()


## A solid wall on x = 10 for the full grid height.
func _full_wall() -> Array[Vector2i]:
	var walls: Array[Vector2i] = []
	for y in HEIGHT:
		walls.append(Vector2i(10, y))
	return walls


## Units (by index) whose position is in a blocked cell or off the grid.
func _units_in_walls(units: Array[Node], walls: Array[Vector2i]) -> Array:
	var inside := []
	for index in units.size():
		var position := _sim(units[index])
		var cell := Vector2i(position.floor())
		if cell in walls or cell.x < 0 or cell.y < 0 or cell.x >= WIDTH or cell.y >= HEIGHT:
			inside.append([index, position])
	return inside


func test_a_crowd_pushed_against_a_wall_stays_out_of_it_and_finishes() -> void:
	# Review case: separation pushes a crowd ordered next to a wall into it; nothing may cross.
	var walls := _full_wall()
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension, walls)
		var units: Array[Node] = []
		var finished := [0]
		var failed := []
		for i in 9:
			var unit := _unit(dimension, Vector2(2.5 + i % 3, 4.5 + i / 3))
			unit.movement_finished.connect(func() -> void: finished[0] += 1)
			unit.movement_failed.connect(func(reason: StringName) -> void: failed.append(reason))
			units.append(unit)
		for unit in units:
			unit.move(_goal(dimension, Vector2(9.5, 5.5)))
		var ticks := -1
		for tick in 1800:
			_system.step(DELTA)
			var inside := _units_in_walls(units, walls)
			assert_array(inside).override_failure_message("%dD tick %d: units in the wall %s" % [dimension, tick, inside]).is_empty()
			if not inside.is_empty():
				break
			if finished[0] == units.size():
				ticks = tick
				break
		assert_array(failed).is_empty()
		assert_int(ticks).override_failure_message("%dD: only %d of 9 units finished" % [dimension, finished[0]]).is_greater(0)
		# Settled units stay out of the wall too.
		for tick in 300:
			_system.step(DELTA)
		assert_array(_units_in_walls(units, walls)).is_empty()
		after_test()


func test_idle_units_spreading_out_next_to_a_wall_stay_out_of_it() -> void:
	# Review case: passive separation pushes, with no order, toward a wall.
	var walls := _full_wall()
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension, walls)
		var units: Array[Node] = []
		for x: float in [9.8, 9.4, 9.0]:
			units.append(_unit(dimension, Vector2(x, 5.5)))
		for tick in 900:
			_system.step(DELTA)
			var inside := _units_in_walls(units, walls)
			assert_array(inside).override_failure_message("%dD tick %d: units in the wall %s" % [dimension, tick, inside]).is_empty()
			if not inside.is_empty():
				break
		# They did spread out (along the wall and away from it).
		assert_float(_sim(units[0]).distance_to(_sim(units[1]))).is_greater(0.5)
		after_test()
