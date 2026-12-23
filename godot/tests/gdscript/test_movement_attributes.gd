extends GdUnitTestSuite
## #342: the MovementSystem reads the MovementSpeed attribute (and an acceleration one) through an
## AttributeBridge bound with bind_attributes(): slows, roots and buffs change how fast a unit moves, a root
## keeps the order, removing the modifier restores the speed, and units without attributes are unchanged.
## A 20 x 12 grid (cell 1.0) with no walls, stepped by hand at 60 Hz, in 2D and 3D.

const GRID_BACKEND := "res://addons/cohors/dotnet/Navigation/GridNavigationBackend.cs"
const GRID := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const WIDTH := 20
const HEIGHT := 12
const DELTA := 1.0 / 60.0
const SPEED := 0
const ACCELERATION := 1
const MULTIPLY := 1
const OVERRIDE := 2
const OWNER_KEY := 0
const START := Vector2(2.5, 6.5)
const GOAL := Vector2(17.5, 6.5)

var _world: Node
var _system: MovementSystem
var _profile: MovementProfile
var _attributes: AttributeBridge


func before_test() -> void:
	_profile = MovementProfile.new()
	_profile.max_speed = 4.0
	_profile.max_acceleration = 20.0
	_profile.arrival_radius = 1.0
	_profile.arrival_tolerance = 0.05
	_profile.waypoint_tolerance = 0.3
	_profile.agent_radius = 0.3
	_profile.separation_radius = 1.0
	_attributes = AttributeBridge.new()
	assert_str(_attributes.configure([
		{"id": SPEED, "key": "movement_speed", "unit": "m/s", "default": 1.0, "min": 0.0, "max": 100.0},
		{"id": ACCELERATION, "key": "movement_acceleration", "unit": "m/s2", "default": 1.0, "min": 0.0, "max": 1000.0},
	])).is_empty()


func after_test() -> void:
	if _world != null and is_instance_valid(_world):
		_world.free()
	_world = null


func _make_world(dimension: int) -> void:
	_world = Node.new()
	add_child(_world)
	_world.add_child(EntityRegistry.new())
	var cost := PackedInt32Array()
	cost.resize(WIDTH * HEIGHT)
	cost.fill(100)
	var cells := PackedByteArray()
	cells.resize(WIDTH * HEIGHT)
	var elevation := PackedFloat32Array()
	elevation.resize(WIDTH * HEIGHT)
	var grid: Resource = load(GRID).new()
	grid.set_cells(WIDTH, HEIGHT, 1.0, 8, Vector2.ZERO, cost, elevation, cells)
	var runtime: Node = load(RUNTIME).new()
	runtime.set("Grid", grid)
	_world.add_child(runtime)
	var backend: Node = load(GRID_BACKEND).new()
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
	assert_bool(unit.has_entity_id()).is_true()
	return unit


func _goal(dimension: int, point: Vector2) -> Variant:
	return point if dimension == SpatialDimension.DIM_2D else Vector3(point.x, 0.0, point.y)


func _sim(unit: Node) -> Vector2:
	return unit.spatial.get_sim_position()


## Applies one modifier to `unit` and returns its ID.
func _modify(unit: Node, attribute: int, op: int, value: float) -> int:
	var ids: PackedInt64Array = _attributes.add_modifier_batch(
		PackedInt64Array([unit.entity_id]), attribute, op, value, 77, OWNER_KEY, 10, -1)
	assert_int(ids.size()).is_equal(1)
	return ids[0]


func _remove(modifier: int) -> void:
	assert_int(_attributes.remove_modifier_batch(PackedInt64Array([modifier]))).is_equal(1)


## Steps `ticks` ticks and returns the fastest speed the unit reached.
func _top_speed(unit: Node, ticks: int) -> float:
	var top := 0.0
	for tick in ticks:
		_system.step(DELTA)
		top = maxf(top, unit.mover.velocity.length())
	return top


## Steps until the unit finishes its order; returns the ticks used (-1 when it never did).
func _ticks_to_finish(unit: Node, ticks: int) -> int:
	var done := [false]
	unit.movement_finished.connect(func() -> void: done[0] = true, CONNECT_ONE_SHOT)
	for tick in ticks:
		_system.step(DELTA)
		if done[0]:
			return tick + 1
	return -1


func test_binding_rejects_an_unconfigured_bridge_and_unknown_keys() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(AttributeBridge.new(), "movement_speed")).is_equal("NotConfigured")
	assert_str(_system.bind_attributes(_attributes, "speed")).is_equal("UnknownAttribute")
	assert_str(_system.bind_attributes(_attributes, "movement_speed", "nope")).is_equal("UnknownAttribute")
	assert_object(_system.get_attributes()).is_null()
	assert_str(_system.bind_attributes(_attributes, "movement_speed", "movement_acceleration")).is_empty()
	assert_object(_system.get_attributes()).is_same(_attributes)
	assert_str(_system.bind_attributes(null, "")).is_empty()
	assert_object(_system.get_attributes()).is_null()


func test_units_without_attributes_move_exactly_as_without_a_binding() -> void:
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		var trails: Array = []
		for bound: bool in [false, true]:
			_make_world(dimension)
			if bound:
				assert_str(_system.bind_attributes(_attributes, "movement_speed", "movement_acceleration")).is_empty()
			var units: Array[Node] = [_unit(dimension, START), _unit(dimension, START + Vector2(0.4, 0.6))]
			var trail := PackedVector2Array()
			for unit in units:
				unit.move(_goal(dimension, GOAL))
			for tick in 240:
				_system.step(DELTA)
				for unit in units:
					trail.append(_sim(unit))
			trails.append(trail)
			after_test()
		assert_bool(trails[0] == trails[1]).override_failure_message(
			"%dD: a bound attribute set changed units that have no attributes" % dimension).is_true()


func test_a_slow_caps_the_speed_and_its_removal_restores_it() -> void:
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension)
		assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
		var unit := _unit(dimension, START)
		var slow := _modify(unit, SPEED, MULTIPLY, 0.5)
		unit.move(_goal(dimension, GOAL))
		var slowed := _top_speed(unit, 90)
		assert_float(slowed).is_less_equal(2.0 * 1.0001)
		assert_float(slowed).is_greater(1.9)
		assert_float(unit.mover.max_speed).is_equal_approx(2.0, 0.0001)
		# Slowed below stuck_speed_fraction of the profile speed, it is not mistaken for stuck.
		assert_bool(unit.is_moving()).is_true()
		_remove(slow)
		assert_float(_top_speed(unit, 30)).is_greater(3.9)
		assert_float(unit.mover.max_speed).is_equal(_profile.max_speed)
		after_test()


func test_a_slowed_unit_arrives_later_but_arrives() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
	var fast := _unit(SpatialDimension.DIM_2D, START)
	fast.move(GOAL)
	var normal_ticks := _ticks_to_finish(fast, 900)
	after_test()
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
	var slowed := _unit(SpatialDimension.DIM_2D, START)
	_modify(slowed, SPEED, MULTIPLY, 0.75)
	slowed.move(GOAL)
	var slowed_ticks := _ticks_to_finish(slowed, 900)
	assert_int(normal_ticks).is_greater(0)
	assert_int(slowed_ticks).is_greater(normal_ticks)
	assert_float(_sim(slowed).distance_to(GOAL)).is_less_equal(_profile.arrival_tolerance)


func test_a_root_stops_the_unit_and_keeps_its_order() -> void:
	for dimension: int in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		_make_world(dimension)
		assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
		var unit := _unit(dimension, START)
		var failures: Array = []
		unit.movement_failed.connect(func(reason: StringName) -> void: failures.append(reason))
		unit.move(_goal(dimension, GOAL))
		_top_speed(unit, 20)
		var root := _modify(unit, SPEED, MULTIPLY, 0.0)
		_system.step(DELTA)
		var held := _sim(unit)
		# Long past the stuck window: no side-step, no failure, the order stays.
		for tick in 120:
			_system.step(DELTA)
			assert_vector(_sim(unit)).is_equal(held)
		assert_vector(unit.mover.velocity).is_equal(Vector2.ZERO)
		assert_bool(unit.is_moving()).is_true()
		assert_array(failures).is_empty()
		_remove(root)
		assert_int(_ticks_to_finish(unit, 900)).is_greater(0)
		assert_float(_sim(unit).distance_to(GOAL)).is_less_equal(_profile.arrival_tolerance)
		after_test()


func test_a_rooted_unit_is_not_pushed_by_separation() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
	var rooted := _unit(SpatialDimension.DIM_2D, Vector2(8.5, 6.5))
	var pusher := _unit(SpatialDimension.DIM_2D, Vector2(8.7, 6.5))
	_modify(rooted, SPEED, OVERRIDE, 0.0)
	for tick in 60:
		_system.step(DELTA)
	assert_vector(_sim(rooted)).is_equal(Vector2(8.5, 6.5))
	assert_float(_sim(pusher).distance_to(Vector2(8.5, 6.5))).is_greater(0.3)


func test_a_buff_raises_the_speed_above_the_profile() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
	var unit := _unit(SpatialDimension.DIM_2D, START)
	_modify(unit, SPEED, MULTIPLY, 1.25)
	unit.move(GOAL)
	var top := _top_speed(unit, 90)
	assert_float(top).is_greater(_profile.max_speed * 1.2)
	assert_float(top).is_less_equal(5.0 * 1.0001)


func test_an_acceleration_attribute_changes_the_integration_limit() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed", "movement_acceleration")).is_empty()
	var unit := _unit(SpatialDimension.DIM_2D, START)
	_modify(unit, ACCELERATION, MULTIPLY, 0.25)
	unit.move(GOAL)
	# The first step answers the path query and integrates once; 20 * 0.25 = 5 units/s² per tick.
	_system.step(DELTA)
	_system.step(DELTA)
	assert_float(unit.mover.velocity.length()).is_equal_approx(2.0 * 5.0 * DELTA, 0.0001)


func test_a_backend_created_after_binding_reads_the_attributes() -> void:
	_make_world(SpatialDimension.DIM_2D)
	assert_str(_system.bind_attributes(_attributes, "movement_speed")).is_empty()
	_profile = MovementProfile.new() # a profile the system has no backend for yet
	var unit := _unit(SpatialDimension.DIM_2D, START)
	_modify(unit, SPEED, MULTIPLY, 0.5)
	unit.move(GOAL)
	assert_float(_top_speed(unit, 120)).is_less_equal(_profile.max_speed * 0.5 * 1.0001)


func test_movement_demo_slows_and_roots_its_units() -> void:
	for path: String in ["res://demo/movement/movement_2d.tscn", "res://demo/movement/movement_3d.tscn"]:
		var demo: Node = (load(path) as PackedScene).instantiate()
		add_child(demo)
		demo.movement.auto_step = false
		var finished := [0]
		for unit: Node in demo.units:
			unit.movement_finished.connect(func() -> void: finished[0] += 1)
		demo.set_slowed(true)
		demo.set_rooted(true)
		var rooted: Node = demo.units[0]
		var start: Vector2 = rooted.spatial.get_sim_position()
		demo.move_all(Vector2(34.5, 4.5))
		var top := 0.0
		for tick in 120:
			demo.movement.step(DELTA)
			for unit: Node in demo.units.slice(1):
				top = maxf(top, unit.mover.velocity.length())
		var profile_speed: float = demo.movement_profile.max_speed
		assert_float(top).is_less_equal(profile_speed * 0.5 * 1.0001)
		assert_float(top).is_greater(0.0)
		assert_vector(rooted.spatial.get_sim_position()).is_equal(start)
		assert_bool(rooted.is_moving()).is_true()
		demo.set_rooted(false)
		demo.set_slowed(false)
		for tick in 3000:
			demo.movement.step(DELTA)
			if finished[0] == demo.units.size():
				break
		assert_int(finished[0]).override_failure_message("%s: %d units arrived" % [path, finished[0]]).is_equal(demo.units.size())
		remove_child(demo)
		demo.free()
