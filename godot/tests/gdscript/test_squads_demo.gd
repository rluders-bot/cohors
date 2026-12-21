extends GdUnitTestSuite
## #269 (M9-01 slice 5): squads and individual units coexist in the 2D and 3D squad demo, on one
## shared SquadRegistryBridge, and members stay independent units.

const SCENES := {2: "res://demo/squads/squads_2d.tscn", 3: "res://demo/squads/squads_3d.tscn"}
const MAX_STEPS := 300


func _boot(dimension: int) -> Node:
	var scene: Node = (load(SCENES[dimension]) as PackedScene).instantiate()
	scene.autoplay = false
	add_child(scene)
	return auto_free(scene)


func _settle(demo: Node) -> void:
	for i in MAX_STEPS:
		demo.step()


func test_squads_and_individual_units_share_the_world(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var alpha: SquadBridge = demo.alpha
	var bravo: SquadBridge = demo.bravo
	assert_int(alpha.get_size()).is_equal(4)
	assert_int(bravo.get_size()).is_equal(3)
	assert_int(demo.solo.size()).is_equal(2)
	assert_int(demo.units.size()).is_equal(9)
	for id in demo.solo:
		assert_int(demo.registry.squad_of(id)).is_equal(0)
	# A squad order reaches every member, each to its own slot: the members are not collapsed into one unit.
	assert_int(demo.order_squad(alpha, Vector2(0, -6))).is_equal(4)
	var solo_before: Vector2 = demo.position_of(demo.solo[0])
	_settle(demo)
	var seen := {}
	for id in alpha.get_members():
		var p: Vector2 = demo.position_of(id)
		assert_float(p.distance_to(Vector2(0, -6))).is_less(4.0)
		seen[p] = true
	assert_int(seen.size()).is_equal(4)
	assert_vector(demo.position_of(demo.solo[0])).is_equal(solo_before)
	# An individual order moves one unit and no squad member.
	var alpha_before: Vector2 = demo.position_of(alpha.get_members()[0])
	demo.order_unit(demo.solo[0], Vector2(6, 6))
	_settle(demo)
	assert_vector(demo.position_of(demo.solo[0])).is_equal(Vector2(6, 6))
	assert_vector(demo.position_of(alpha.get_members()[0])).is_equal(alpha_before)


func test_transfer_despawn_and_dissolve_keep_one_squad_per_unit(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(dimension)
	var alpha: SquadBridge = demo.alpha
	var bravo: SquadBridge = demo.bravo
	var leader := alpha.get_leader()
	assert_bool(demo.transfer_leader(alpha, bravo)).is_true()
	assert_int(demo.registry.squad_of(leader)).is_equal(bravo.get_squad())
	assert_bool(alpha.contains(leader)).is_false()
	assert_int(alpha.get_leader()).is_equal(alpha.get_members()[0])
	assert_bool(alpha.add(leader)).override_failure_message("a unit is in at most one squad").is_false()
	# The despawn reaches the registry through the entity event, not a direct call.
	var gone := bravo.get_leader()
	demo.despawn(gone)
	assert_bool(bravo.contains(gone)).is_false()
	assert_int(bravo.get_size()).is_equal(3)
	assert_bool(demo.units.has(gone)).is_false()
	# Dissolving Bravo turns its members back into individual units.
	var members := bravo.get_members()
	assert_bool(demo.registry.dissolve(bravo.get_squad())).is_true()
	for id in members:
		assert_int(demo.registry.squad_of(id)).is_equal(0)
		assert_bool(demo.solo.has(id)).is_true()
	assert_int(demo.solo.size()).is_equal(5)
	assert_int(bravo.issue_attack(EntityId.pack(1, 1))).is_equal(0)
