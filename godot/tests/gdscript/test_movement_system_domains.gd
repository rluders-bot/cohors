extends GdUnitTestSuite
## M11-01 follow-up (#276): the MovementSystem routes path queries and the walkability clamp through
## DomainNavigation. The map is the one of test_movement_domains.gd, on the GDScript fake backend
## (straight lines, blocked rectangles): ground is blocked over a lake, water is blocked over land, air
## is open; a shore joins ground and water, a landing pad ground and air. Every case runs in 2D and 3D.

const FAKE_GD := "res://tests/fixtures/navigation/fake_navigation_backend.gd"
const WATER := &"water"
const AIR := &"air"
## The lake on the simulation plane: x 10..20, y (z in 3D) -5..5.
const LAKE := Rect2(10, -5, 10, 10)
const AIR_HEIGHT := 8.0
const DELTA := 1.0 / 60.0
const DIMENSIONS: Array[int] = [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]

var _world: Node
var _system: MovementSystem
var _profile: MovementProfile
## Domain id -> its backend in the current world.
var _backends: Dictionary = {}


func before_test() -> void:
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
	_backends.clear()


func _nav_profile(domain: StringName, dimension: int) -> NavigationProfile:
	var profile := NavigationProfile.new()
	profile.domain = domain
	profile.dimension = dimension
	profile.agent_radius = 0.4
	return profile


func _backend(domain: StringName, dimension: int, blocked: Array[Rect2], script: Script = null) -> Node:
	var backend: Node = (script if script != null else load(FAKE_GD) as Script).new()
	_world.add_child(backend)
	assert_bool(backend.prepare(_nav_profile(domain, dimension), RID())).is_true()
	for area in blocked:
		backend.block(area)
	_backends[domain] = backend
	return backend


## A world in `dimension` with ground, water and air bound in a DomainNavigation, and a manually stepped
## MovementSystem routed through it.
func _make_world(dimension: int, script: Script = null) -> DomainNavigation:
	_world = Node.new()
	add_child(_world)
	var registry := MovementDomainRegistry.new()
	assert_bool(registry.register(MovementDomain.make(WATER, dimension))).is_true()
	assert_bool(registry.register(MovementDomain.make(AIR, dimension))).is_true()
	var nav := DomainNavigation.new(registry)
	assert_int(nav.bind_backend(MovementDomain.GROUND, _backend(MovementDomain.GROUND, dimension, [LAKE], script))).is_equal(DomainNavigation.Reason.OK)
	assert_int(nav.bind_backend(WATER, _backend(WATER, dimension, [Rect2(-100, -100, 110, 200), Rect2(20, -100, 100, 200)], script))).is_equal(DomainNavigation.Reason.OK)
	assert_int(nav.bind_backend(AIR, _backend(AIR, dimension, [], script))).is_equal(DomainNavigation.Reason.OK)
	assert_int(nav.add_connector(DomainConnector.make(&"shore", &"shore", MovementDomain.GROUND, _point(dimension, Vector2(9, 0)), WATER, _point(dimension, Vector2(11, 0))))).is_equal(DomainNavigation.Reason.OK)
	assert_int(nav.add_connector(DomainConnector.make(&"pad", &"landing", MovementDomain.GROUND, _point(dimension, Vector2(0, 5)), AIR, _point(dimension, Vector2(0, 5), AIR_HEIGHT)))).is_equal(DomainNavigation.Reason.OK)
	_system = MovementSystem.new()
	_system.auto_step = false
	_system.domain_navigation = nav
	_world.add_child(_system)
	return nav


func _point(dimension: int, at: Vector2, height := 0.0) -> Variant:
	return at if dimension == SpatialDimension.DIM_2D else Vector3(at.x, height, at.y)


## A unit of `domain` (null navigation profile for ground unless `explicit`) at `at` on the plane;
## air units fly at AIR_HEIGHT in 3D.
func _unit(dimension: int, domain: StringName, at: Vector2, explicit := false) -> Node:
	var unit: Node = UnitEntity2D.new() if dimension == SpatialDimension.DIM_2D else UnitEntity.new()
	unit.position = _point(dimension, at, AIR_HEIGHT if domain == AIR else 0.0)
	unit.movement_profile = _profile
	if domain != MovementDomain.GROUND or explicit:
		unit.navigation_profile = _nav_profile(domain, dimension)
	_world.add_child(unit)
	return unit


func _sim(unit: Node) -> Vector2:
	return unit.spatial.get_sim_position()


func _step(ticks: int) -> void:
	for tick in ticks:
		_system.step(DELTA)


func _counter(unit: Node) -> Dictionary:
	var counts := {"finished": 0, "failed": []}
	unit.movement_finished.connect(func() -> void: counts.finished += 1)
	unit.movement_failed.connect(func(reason: StringName) -> void: counts.failed.append(reason))
	return counts


## Orders `unit` to `goal` and steps until it finishes or fails (at most `ticks`).
func _run(dimension: int, unit: Node, goal: Vector2, ticks := 600) -> Dictionary:
	var counts := _counter(unit)
	unit.move(_point(dimension, goal))
	for tick in ticks:
		_system.step(DELTA)
		if counts.finished > 0 or not counts.failed.is_empty():
			break
	return counts


func test_ground_unit_stays_on_ground_and_cannot_enter_the_lake() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension)
		var tank := _unit(dimension, MovementDomain.GROUND, Vector2(2, 0))
		var counts := _run(dimension, tank, Vector2(8, 0))
		assert_int(counts.finished).override_failure_message("%dD ground unit never arrived" % dimension).is_equal(1)
		assert_float(_sim(tank).distance_to(Vector2(8, 0))).is_less_equal(_profile.arrival_tolerance)
		# Water-only space is not on the ground map, and neither is the far shore across it.
		for goal: Vector2 in [Vector2(15, 0), Vector2(30, 0)]:
			counts = _run(dimension, tank, goal)
			assert_array(counts.failed).contains_exactly([UnitMover.REASON_UNREACHABLE])
		assert_float(_sim(tank).x).is_less(LAKE.position.x)
		after_test()


func test_water_unit_sails_the_lake_and_cannot_go_ashore() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension)
		var boat := _unit(dimension, WATER, Vector2(12, 0))
		# The ground backend blocks the whole lake: a ground path or a ground clamp would hold the boat.
		var counts := _run(dimension, boat, Vector2(18, 3))
		assert_int(counts.finished).override_failure_message("%dD boat never arrived" % dimension).is_equal(1)
		assert_array(counts.failed).is_empty()
		assert_float(_sim(boat).distance_to(Vector2(18, 3))).is_less_equal(_profile.arrival_tolerance)
		counts = _run(dimension, boat, Vector2(5, 0))
		assert_array(counts.failed).contains_exactly([UnitMover.REASON_UNREACHABLE])
		assert_bool(LAKE.has_point(_sim(boat))).is_true()
		after_test()


func test_air_unit_flies_over_the_lake_at_its_height() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension)
		var plane := _unit(dimension, AIR, Vector2(2, 0))
		var counts := _run(dimension, plane, Vector2(30, 0), 1200)
		assert_int(counts.finished).override_failure_message("%dD aircraft never arrived" % dimension).is_equal(1)
		assert_float(_sim(plane).distance_to(Vector2(30, 0))).is_less_equal(_profile.arrival_tolerance)
		if dimension == SpatialDimension.DIM_3D:
			assert_float(plane.global_position.y).is_equal_approx(AIR_HEIGHT, 0.0001)
		after_test()


func test_a_ground_step_into_the_lake_is_clamped_by_the_ground_backend_only() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension)
		# Both pushed east at full speed with no order, from just before the lake: the ground unit stops
		# at the shore, the aircraft (same spot, air domain) is not held by the ground map.
		var tank := _unit(dimension, MovementDomain.GROUND, Vector2(9.97, -3))
		var plane := _unit(dimension, AIR, Vector2(9.97, 3))
		for unit: Node in [tank, plane]:
			unit.mover.velocity = Vector2(4, 0)
		_step(1)
		assert_float(_sim(tank).x).is_equal_approx(9.97, 0.0001)
		assert_float(_sim(plane).x).is_greater(LAKE.position.x)
		after_test()


func test_one_path_batch_and_one_clamp_per_domain() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension, CountingBackend)
		var tanks := [_unit(dimension, MovementDomain.GROUND, Vector2(2, -3)), _unit(dimension, MovementDomain.GROUND, Vector2(2, 3), true)]
		var boats := [_unit(dimension, WATER, Vector2(12, -3)), _unit(dimension, WATER, Vector2(12, 3))]
		var plane := _unit(dimension, AIR, Vector2(0, 0))
		for unit: Node in tanks:
			unit.move(_point(dimension, Vector2(6, _sim(unit).y)))
		for unit: Node in boats:
			unit.move(_point(dimension, Vector2(18, _sim(unit).y)))
		plane.move(_point(dimension, Vector2(30, 0)))
		_step(1)
		for domain: StringName in [MovementDomain.GROUND, WATER, AIR]:
			var backend: Node = _backends[domain]
			assert_array(backend.batch_sizes).override_failure_message("%dD %s batches" % [dimension, domain]).is_equal([1 if domain == AIR else 2])
			assert_array(backend.clamp_sizes).override_failure_message("%dD %s clamps" % [dimension, domain]).is_equal([1 if domain == AIR else 2])
		for unit: Node in tanks + boats + [plane]:
			assert_bool(unit.is_moving()).is_true()
		after_test()


func test_unbound_unknown_or_mismatched_domains_fail_with_no_navigation() -> void:
	for dimension in DIMENSIONS:
		var nav := _make_world(dimension)
		assert_bool(nav.registry.register(MovementDomain.make(&"lava", dimension))).is_true()
		var unbound := _unit(dimension, &"lava", Vector2(2, 0))
		var unknown := _unit(dimension, &"magma", Vector2(2, 2))
		var mismatched := _unit(dimension, MovementDomain.GROUND, Vector2(2, -2), true)
		var other := SpatialDimension.DIM_3D if dimension == SpatialDimension.DIM_2D else SpatialDimension.DIM_2D
		mismatched.navigation_profile.dimension = other
		mismatched.mover.navigation_profile = mismatched.navigation_profile
		for unit: Node in [unbound, unknown, mismatched]:
			var counts := _run(dimension, unit, Vector2(6, 0), 2)
			assert_array(counts.failed).override_failure_message("%dD %s" % [dimension, unit.mover.get_domain()]).contains_exactly([UnitMover.REASON_NO_NAVIGATION])
		after_test()


func test_units_of_different_domains_do_not_push_each_other() -> void:
	for dimension in DIMENSIONS:
		_make_world(dimension)
		# An aircraft right above a tank, same MovementProfile with separation: they are not neighbours.
		var tank := _unit(dimension, MovementDomain.GROUND, Vector2(4, 0))
		var plane := _unit(dimension, AIR, Vector2(4.1, 0))
		_step(30)
		assert_vector(_sim(tank)).is_equal(Vector2(4, 0))
		assert_vector(_sim(plane)).is_equal(Vector2(4.1, 0))
		# Two tanks at the same spot do separate.
		var other := _unit(dimension, MovementDomain.GROUND, Vector2(4.1, 0))
		_step(30)
		assert_float(_sim(tank).distance_to(_sim(other))).is_greater(0.2)
		after_test()


func test_ground_only_domain_navigation_matches_the_navigation_backend() -> void:
	for dimension in DIMENSIONS:
		var trails: Array = []
		for routed in [false, true]:
			_world = Node.new()
			add_child(_world)
			var ground := _backend(MovementDomain.GROUND, dimension, [Rect2(6, -2, 2, 4)])
			_system = MovementSystem.new()
			_system.auto_step = false
			if routed:
				var nav := DomainNavigation.new()
				assert_int(nav.bind_backend(MovementDomain.GROUND, ground)).is_equal(DomainNavigation.Reason.OK)
				_system.domain_navigation = nav
			else:
				_system.navigation_backend = ground
			_world.add_child(_system)
			var units := [_unit(dimension, MovementDomain.GROUND, Vector2(2, 0)), _unit(dimension, MovementDomain.GROUND, Vector2(2, 1), true)]
			for unit: Node in units:
				unit.move(_point(dimension, Vector2(12, 4)))
			var trail := PackedVector2Array()
			for tick in 240:
				_system.step(DELTA)
				for unit: Node in units:
					trail.append(_sim(unit))
			trails.append(trail)
			after_test()
		assert_array(trails[1]).is_equal(trails[0])


func test_domains_demo_routes_each_domain_and_crosses_only_at_the_shore() -> void:
	for path: String in ["res://demo/domains/movement_domains_2d.tscn", "res://demo/domains/movement_domains_3d.tscn"]:
		var demo: Node = (load(path) as PackedScene).instantiate()
		add_child(demo)
		demo.movement.auto_step = false
		var outcomes: Dictionary = {}
		for domain: StringName in demo.units:
			for unit: Node in demo.units[domain]:
				unit.movement_finished.connect(func() -> void: outcomes[unit] = &"arrived")
				unit.movement_failed.connect(func(reason: StringName) -> void: outcomes[unit] = reason)
		# A point on the lake: boats and the aircraft get there, tanks cannot.
		var lake_point := Vector2(21.5, 14.5)
		demo.move_all(lake_point)
		for tick in 900:
			demo.movement.step(DELTA)
			if outcomes.size() == 6:
				break
		for unit: Node in demo.units[MovementDomain.GROUND]:
			assert_str(outcomes.get(unit, &"")).override_failure_message("%s %s" % [path, unit.name]).is_equal(UnitMover.REASON_UNREACHABLE)
		for domain: StringName in [WATER, AIR]:
			for unit: Node in demo.units[domain]:
				assert_str(outcomes.get(unit, &"")).override_failure_message("%s %s" % [path, unit.name]).is_equal(&"arrived")
		# The tank's route reaches the lake through the shore connector only.
		assert_array(demo.route.map(func(leg: Dictionary) -> StringName: return leg.domain)).contains_exactly([MovementDomain.GROUND, WATER])
		assert_str(demo.route[0].connector).is_equal(&"shore")
		demo.free()


class CountingBackend extends "res://tests/fixtures/navigation/fake_navigation_backend.gd":
	var batch_sizes: Array[int] = []
	var clamp_sizes: Array[int] = []

	func find_paths(queries: Array) -> Array:
		batch_sizes.append(queries.size())
		return super(queries)

	func clamp_moves(froms: Variant, tos: Variant) -> Variant:
		clamp_sizes.append(froms.size())
		return super(froms, tos)
