extends GdUnitTestSuite
## #346: the rows of the game demo's movement-domain acceptance matrix that Cohors can answer, run end to
## end on the `demo/domains/` scenes (real grid backends, one ground, one water and one air unit, a ridge,
## a lake and a structure). The rows Cohors cannot answer yet are listed in docs/navigation.md
## ("Movement domains: game test matrix") with the missing contract.

const SCENES := {2: "res://demo/domains/movement_domains_2d.tscn", 3: "res://demo/domains/movement_domains_3d.tscn"}
const DEMO := preload("res://demo/domains/movement_domains_demo.gd")
const GEOMETRY_RESOURCE := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryResource.cs"
const GEOMETRY_RUNTIME := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryRuntime.cs"
const DELTA := 1.0 / 60.0
const MAX_TICKS := 1800
const CLEAR := 0
const BLOCKED := 1
## The eye of a ground viewer above its cell (the VisionManager default).
const GROUND_EYE := 1.6


func _boot(dimension: int) -> Node:
	var demo: Node = (load(SCENES[dimension]) as PackedScene).instantiate()
	demo.dimension = dimension
	add_child(demo)
	demo.movement.auto_step = false
	return auto_free(demo)


func _unit(demo: Node, domain: StringName) -> Node:
	return demo.units[domain][0]


func _plane(unit: Node) -> Vector2:
	return unit.spatial.get_sim_position()


func _cell(at: Vector2) -> Vector2i:
	return Vector2i(at.floor())


## Orders `unit` to `goal` on the plane (at AIR_HEIGHT for the aircraft) and steps the demo's
## MovementSystem until it finishes or fails. Returns the outcome and the unit's track, one sample per tick.
func _drive(demo: Node, unit: Node, goal: Vector2) -> Dictionary:
	var result := {"finished": 0, "failed": [], "track": [], "heights": []}
	var on_finished := func() -> void: result.finished += 1
	var on_failed := func(reason: StringName) -> void: result.failed.append(reason)
	unit.movement_finished.connect(on_finished)
	unit.movement_failed.connect(on_failed)
	var air: bool = unit.navigation_profile.domain == DEMO.AIR
	unit.move(demo._point(goal, DEMO.AIR_HEIGHT if air else 0.0))
	for tick in MAX_TICKS:
		demo.movement.step(DELTA)
		result.track.append(_plane(unit))
		if unit is Node3D:
			result.heights.append(unit.global_position.y)
		if result.finished > 0 or not result.failed.is_empty():
			break
	unit.movement_finished.disconnect(on_finished)
	unit.movement_failed.disconnect(on_failed)
	return result


func _length(track: Array) -> float:
	var length := 0.0
	for i in range(1, track.size()):
		length += (track[i] as Vector2).distance_to(track[i - 1])
	return length


func _crosses(track: Array, area: Rect2i) -> bool:
	return track.any(func(at: Vector2) -> bool: return area.has_point(_cell(at)))


# --- Movement ---------------------------------------------------------------------------------------

## Matrix "Ground path": a ground unit ordered past the ridge follows a ground route around it.
func test_ground_unit_goes_around_the_ridge(dimension: int, _name: String, _test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var tank := _unit(demo, MovementDomain.GROUND)
	var start := _plane(tank)
	var goal := Vector2(13.5, 12.5)
	var run := _drive(demo, tank, goal)
	assert_int(run.finished).override_failure_message("%dD tank never arrived: %s" % [dimension, run.failed]).is_equal(1)
	assert_float(_plane(tank).distance_to(goal)).is_less_equal(tank.movement_profile.arrival_radius)
	for at: Vector2 in run.track:
		assert_bool(demo.is_ground_blocked(_cell(at))).override_failure_message("tank in a blocked cell at %s" % at).is_false()
	# Around the south end of the ridge, so much longer than the straight line through it.
	assert_bool(run.track.any(func(at: Vector2) -> bool: return at.y >= DEMO.RIDGE.end.y)).is_true()
	assert_float(_length(run.track)).is_greater(start.distance_to(goal) * 1.5)


## Matrix "Water navigation": the boat crosses the lake on water only.
func test_boat_stays_on_water(dimension: int, _name: String, _test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var boat := _unit(demo, DEMO.WATER)
	var run := _drive(demo, boat, Vector2(26.5, 22.5))
	assert_int(run.finished).override_failure_message("%dD boat never arrived: %s" % [dimension, run.failed]).is_equal(1)
	for at: Vector2 in run.track:
		assert_bool(DEMO.LAKE.has_point(_cell(at))).override_failure_message("boat left the lake at %s" % at).is_true()


## Matrix "Shore boundary": a boat ordered onto land is refused and stays on the lake.
func test_boat_ordered_onto_land_is_refused(dimension: int, _name: String, _test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var boat := _unit(demo, DEMO.WATER)
	var start := _plane(boat)
	for goal: Vector2 in [Vector2(35.5, 12.5), Vector2(4.5, 12.5)]:
		var run := _drive(demo, boat, goal)
		assert_int(run.finished).is_equal(0)
		assert_array(run.failed).contains_exactly([UnitMover.REASON_UNREACHABLE])
		assert_bool(DEMO.LAKE.has_point(_cell(_plane(boat)))).is_true()
	assert_float(_plane(boat).distance_to(start)).is_less(0.5)


## Matrix "Air movement": the aircraft crosses the ridge, the lake and the structure in a straight line,
## at its altitude, and stays inside the map bounds.
func test_aircraft_flies_straight_over_ridge_lake_and_structure(dimension: int, _name: String, _test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var aircraft := _unit(demo, DEMO.AIR)
	var start := _plane(aircraft)
	var goal := Vector2(36.5, 12.5)
	var run := _drive(demo, aircraft, goal)
	assert_int(run.finished).override_failure_message("%dD aircraft never arrived: %s" % [dimension, run.failed]).is_equal(1)
	for area: Rect2i in [DEMO.RIDGE, DEMO.LAKE, DEMO.STRUCTURE]:
		assert_bool(_crosses(run.track, area)).override_failure_message("aircraft did not cross %s" % area).is_true()
	assert_float(_length(run.track)).is_less(start.distance_to(goal) * 1.1)
	for height: float in run.heights:
		assert_float(height).is_equal_approx(DEMO.AIR_HEIGHT, 0.0001)
	# Map bounds: the air grid ends at the map edge.
	run = _drive(demo, aircraft, Vector2(DEMO.WIDTH + 5.0, 12.5))
	assert_array(run.failed).contains_exactly([UnitMover.REASON_UNREACHABLE])


## Checkpoint 3 (node path): the altitude is the unit's own state; movement never rewrites it, and the
## movement system's queries start from it.
func test_altitude_survives_movement_and_reaches_queries() -> void:
	var demo := _boot(3)
	var aircraft: Node3D = _unit(demo, DEMO.AIR)
	var tank: Node3D = _unit(demo, MovementDomain.GROUND)
	_drive(demo, aircraft, Vector2(30.5, 25.5))
	assert_float(aircraft.global_position.y).is_equal_approx(DEMO.AIR_HEIGHT, 0.0001)
	assert_float((aircraft.mover.get_query_origin() as Vector3).y).is_equal_approx(DEMO.AIR_HEIGHT, 0.0001)
	_drive(demo, tank, Vector2(4.5, 25.5))
	assert_float(tank.global_position.y).is_equal_approx(0.0, 0.0001)


# --- Combat -----------------------------------------------------------------------------------------

## Matrix "Direct LOS blocked" / "Naval LOS" with air targets: the ridge and the structure block direct
## fire between units near the ground, and an aircraft at altitude is shot at over them.
func test_line_of_fire_uses_the_aircraft_altitude() -> void:
	var demo := _boot(3)
	var tank: Node3D = _unit(demo, MovementDomain.GROUND)
	var boat: Node3D = _unit(demo, DEMO.WATER)
	var aircraft: Node3D = _unit(demo, DEMO.AIR)
	# The aircraft flies over the ridge; the tank stays west of it, the boat is on the lake east of it.
	assert_int(_drive(demo, aircraft, Vector2(13.5, 12.5)).finished).is_equal(1)
	assert_int(demo.line_of_fire_between(tank, boat)).is_equal(BLOCKED)
	assert_int(demo.line_of_fire_between(tank, aircraft)).is_equal(CLEAR)
	assert_int(demo.line_of_fire_between(aircraft, tank)).is_equal(CLEAR)
	assert_int(demo.line_of_fire_between(boat, aircraft)).is_equal(CLEAR)
	# East shore: the structure stands between the boat and a ground unit behind it, not an aircraft.
	assert_int(_drive(demo, boat, Vector2(26.5, 12.5)).finished).is_equal(1)
	tank.global_position = Vector3(36.5, 0, 12.5)
	assert_int(_drive(demo, aircraft, Vector2(36.5, 14.5)).finished).is_equal(1)
	assert_int(demo.line_of_fire_between(boat, tank)).is_equal(BLOCKED)
	assert_int(demo.line_of_fire_between(boat, aircraft)).is_equal(CLEAR)


## Sets a demo unit's team and the height rule of the direct-fire weapon the demo gave it.
func _arm(unit: Node, team: int, max_height_difference: float) -> AttackComponent:
	unit.team = team
	var attack: AttackComponent = unit.get_parent().weapon_of(unit)
	attack.max_height_difference = max_height_difference
	return attack


## #351: AttackComponent honours requires_line_of_fire through the same rule as AttackSystem. 3D: at the
## units' heights, so the ridge blocks the tank and the boat from each other, not from the aircraft.
func test_attack_line_of_fire_3d() -> void:
	var demo := _boot(3)
	var tank: Node3D = _unit(demo, MovementDomain.GROUND)
	var boat: Node3D = _unit(demo, DEMO.WATER)
	var aircraft: Node3D = _unit(demo, DEMO.AIR)
	assert_int(_drive(demo, aircraft, Vector2(13.5, 12.5)).finished).is_equal(1)
	var gun: AttackComponent = demo.weapon_of(tank)
	assert_bool(gun.requires_line_of_fire).is_true()
	var failures: Array[String] = []
	gun.attack_failed.connect(func(reason: String) -> void: failures.append(reason))
	assert_str(gun.check_target(boat)).is_equal("line_of_fire_blocked")
	assert_int(gun.try_attack(boat)).is_equal(0)
	assert_array(failures).is_equal(["line_of_fire_blocked"])
	assert_float(gun.get_cooldown_remaining()).is_equal(0.0)
	assert_str(demo.weapon_of(boat).check_target(tank)).is_equal("line_of_fire_blocked")
	# Over the ridge from altitude, both ways.
	assert_str(gun.check_target(aircraft)).is_empty()
	assert_str(demo.weapon_of(aircraft).check_target(tank)).is_empty()
	assert_int(demo.weapon_of(aircraft).try_attack(boat)).is_equal(10)
	assert_str(demo.attack_check(tank, boat)).is_equal("line_of_fire_blocked")
	# Landed east of the ridge, the aircraft is behind it for the tank.
	aircraft.global_position.y = 0.0
	assert_str(gun.check_target(aircraft)).is_equal("line_of_fire_blocked")
	# The shared environment geometry (EnvironmentGeometryRuntime, M8-10) answers the same way.
	gun.line_of_fire_geometry = _environment(demo)
	assert_str(gun.check_target(aircraft)).is_equal("line_of_fire_blocked")
	aircraft.global_position.y = DEMO.AIR_HEIGHT
	assert_str(gun.check_target(aircraft)).is_empty()
	# No geometry bound: fails closed, as AttackSystem does without a snapshot.
	gun.line_of_fire_geometry = null
	assert_str(gun.check_target(aircraft)).is_equal("line_of_fire_unavailable")
	gun.requires_line_of_fire = false
	assert_str(gun.check_target(boat)).is_empty()


## #351 in 2D, which has no height axis: both ends of a shot lie on the weapon's plane height. The tank's
## weapon (near the ground) is blocked by the ridge; the aircraft's (above the ridge top) fires over it.
func test_attack_line_of_fire_2d() -> void:
	var demo := _boot(2)
	var tank: Node2D = _unit(demo, MovementDomain.GROUND)
	var boat: Node2D = _unit(demo, DEMO.WATER)
	var aircraft: Node2D = _unit(demo, DEMO.AIR)
	assert_int(_drive(demo, aircraft, Vector2(13.5, 12.5)).finished).is_equal(1)
	var gun: AttackComponent = demo.weapon_of(tank)
	var air_gun: AttackComponent = demo.weapon_of(aircraft)
	assert_float(gun.line_of_fire_plane_height).is_less(DEMO.RIDGE_TOP)
	assert_float(air_gun.line_of_fire_plane_height).is_greater(DEMO.RIDGE_TOP)
	assert_str(gun.check_target(boat)).is_equal("line_of_fire_blocked")
	assert_int(gun.try_attack(boat)).is_equal(0)
	assert_float(gun.get_cooldown_remaining()).is_equal(0.0)
	assert_str(air_gun.check_target(tank)).is_empty()
	assert_str(air_gun.check_target(boat)).is_empty()
	assert_int(air_gun.try_attack(boat)).is_equal(10)
	# The same weapon, off cooldown and lowered below the ridge top, is blocked.
	air_gun.tick(1.0)
	air_gun.line_of_fire_plane_height = 1.0
	assert_str(demo.weapon_of(boat).check_target(tank)).is_equal("line_of_fire_blocked")
	assert_str(air_gun.check_target(tank)).is_equal("line_of_fire_blocked")
	assert_str(demo.attack_check(tank, boat)).is_equal("line_of_fire_blocked")
	# No geometry bound: fails closed.
	gun.line_of_fire_geometry = null
	assert_str(gun.check_target(boat)).is_equal("line_of_fire_unavailable")


## Matrix "Air target filter" / "Air-to-ground" as far as the height rule goes: the attack reads the
## altitude the movement kept, so a ground weapon limited to a 2 m vertical gap cannot reach the
## aircraft, while the aircraft's weapon (no limit) hits the tank once.
func test_attack_height_rule_reads_the_aircraft_altitude() -> void:
	var demo := _boot(3)
	var tank: Node3D = _unit(demo, MovementDomain.GROUND)
	var aircraft: Node3D = _unit(demo, DEMO.AIR)
	var gun := _arm(tank, 0, 2.0)
	var air_gun := _arm(aircraft, 1, -1.0)
	assert_int(_drive(demo, aircraft, Vector2(8.5, 12.5)).finished).is_equal(1)
	assert_str(gun.check_target(aircraft)).is_equal("height_out_of_range")
	assert_str(air_gun.check_target(tank)).is_empty()
	assert_int(air_gun.try_attack(tank)).is_equal(10)
	assert_int((BaseComponent.find_on(tank, DamageableComponent) as DamageableComponent).current_health).is_equal(90)
	# On the ground (the landing pad) the same aircraft is in reach of the tank's weapon.
	aircraft.global_position.y = 0.0
	assert_str(gun.check_target(aircraft)).is_empty()


# --- Vision -----------------------------------------------------------------------------------------

## The demo's ridge and structure as shared environment geometry (M8-10) over its ground grid: every cell
## is explicit, so the lake (blocked for ground) is open for sight and only the tops occlude.
func _environment(demo: Node) -> Node:
	var count: int = DEMO.WIDTH * DEMO.HEIGHT
	var occlusion := PackedInt32Array()
	occlusion.resize(count)
	occlusion.fill(1)
	var top := PackedFloat32Array()
	top.resize(count)
	top.fill(NAN)
	var tags := PackedInt32Array()
	tags.resize(count)
	for area: Rect2i in [DEMO.RIDGE, DEMO.STRUCTURE]:
		for cell: Vector2i in demo.cells_in(area):
			occlusion[cell.y * DEMO.WIDTH + cell.x] = 2
			top[cell.y * DEMO.WIDTH + cell.x] = DEMO.RIDGE_TOP if area == DEMO.RIDGE else DEMO.STRUCTURE_TOP
	var companion: Resource = load(GEOMETRY_RESOURCE).new()
	assert_str(companion.set_cells(DEMO.WIDTH, DEMO.HEIGHT, 8, occlusion, top, tags)).is_empty()
	var environment: Node = load(GEOMETRY_RUNTIME).new()
	environment.set("Navigation", demo.get_node("GroundGrid"))
	environment.set("Geometry", companion)
	demo.add_child(environment)
	assert_int(environment.commit()).is_greater(0)
	return environment


## Matrix "Vision height": with the height-aware policy, the aircraft's altitude as its eye height lets it
## see the boat over the ridge, which the tank at the same spot cannot; the ridge still shadows the ground
## right behind it, so the aircraft does not reveal everything.
func test_aircraft_altitude_sees_over_the_ridge() -> void:
	var demo := _boot(3)
	var tank: Node3D = _unit(demo, MovementDomain.GROUND)
	var boat: Node3D = _unit(demo, DEMO.WATER)
	var aircraft: Node3D = _unit(demo, DEMO.AIR)
	assert_int(_drive(demo, aircraft, Vector2(7.5, 12.5)).finished).is_equal(1)
	tank.global_position = Vector3(7.5, 0, 12.5)
	var grid := VisionGrid.new()
	assert_bool(grid.configure(DEMO.WIDTH, DEMO.HEIGHT, 1.0, Vector2.ZERO, 2)).is_true()
	assert_bool(grid.set_environment(_environment(demo))).is_true()
	assert_bool(grid.enable_height_aware(2.0, 0.0, 0.0)).is_true()
	# Team 0: the tank; team 1: the aircraft. Each viewer's height is its own y; the tank's eye is GROUND_EYE above it.
	var viewers := [tank, aircraft]
	var ids := PackedInt64Array(viewers.map(func(unit: Node) -> int: return unit.entity_id))
	var positions := PackedVector2Array(viewers.map(func(unit: Node) -> Vector2: return _plane(unit)))
	var heights := PackedFloat32Array([tank.global_position.y, aircraft.global_position.y])
	var eyes := PackedFloat32Array([GROUND_EYE, 0.0])
	assert_int(grid.update_viewers_3d(ids, PackedInt32Array([0, 1]), positions, PackedFloat32Array([16.0, 16.0]),
		PackedVector2Array([Vector2.ZERO, Vector2.ZERO]), PackedFloat32Array([0.0, 0.0]), heights, eyes)).is_equal(2)
	assert_int(grid.update_targets(PackedInt64Array([boat.entity_id]), PackedVector2Array([_plane(boat)]))).is_equal(1)
	grid.compute(1)
	assert_bool(grid.is_entity_visible(0, boat.entity_id)).override_failure_message("the tank saw through the ridge").is_false()
	assert_bool(grid.is_entity_visible(1, boat.entity_id)).override_failure_message("the aircraft did not see over the ridge").is_true()
	# No global reveal: the ground just behind the ridge stays in its shadow, and sight range still ends.
	assert_bool(grid.is_visible(1, Vector2i(11, 12))).is_false()
	assert_bool(grid.is_visible(1, Vector2i(35, 25))).is_false()
	assert_bool(grid.is_visible(0, Vector2i(5, 12))).is_true()
