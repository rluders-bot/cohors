extends GdUnitTestSuite
## M6-07: the base-builder demo runs its critical loop in 2D and 3D from the public modules, and no
## genre demo script (base builder, combat and squads, squads) touches a private framework member.
## The combat and squads scenario (M6-08) has its own smoke test: test_combat_demo.gd.

const BASE_BUILDER := {2: "res://demo/base_builder/base_builder_2d.tscn", 3: "res://demo/base_builder/base_builder_3d.tscn"}
const MAX_STEPS := 1500


func _boot(path: String) -> Node:
	var scene: Node = (load(path) as PackedScene).instantiate()
	scene.autoplay = false
	add_child(scene)
	return auto_free(scene)


func test_base_builder_loop_completes(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(BASE_BUILDER[dimension])
	assert_bool(demo.queue_unit()).override_failure_message("queueing needs a building").is_false()
	assert_bool(demo.place_building(Vector2(-4, 0))).is_true()
	assert_bool(demo.place_building(Vector2(0, 0))).is_false()
	# No gold yet: the harvest has to pay for the unit.
	assert_int(demo.gold()).is_equal(0)
	assert_bool(demo.queue_unit()).is_false()
	var steps := 0
	while not demo.queue_unit() and steps < MAX_STEPS:
		demo.step()
		steps += 1
	while demo.units.is_empty() and steps < MAX_STEPS:
		demo.step()
		steps += 1
	assert_int(demo.units.size()).is_equal(1)
	assert_bool(demo.production.is_empty()).is_true()
	# E-05 and E-06 reached the channels in order.
	assert_array(demo.log_economy).contains([GameEvents.RESOURCE_COLLECTED])
	assert_array(demo.log_production.slice(0, 2)).is_equal([GameEvents.PRODUCTION_QUEUED, GameEvents.PRODUCTION_STARTED])
	assert_array(demo.log_production).contains([GameEvents.PRODUCTION_PROGRESS, GameEvents.PRODUCTION_COMPLETED])


func test_base_builder_resource_depletes_and_cancel_refunds(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(BASE_BUILDER[dimension])
	demo.place_building(Vector2(-4, 0))
	for i in 600:
		demo.step()
	assert_bool(demo.mine.is_depleted).is_true()
	assert_int(demo.gold()).is_equal(demo.START_GOLD)
	assert_array(demo.log_economy).contains([GameEvents.RESOURCE_DEPLETED])
	var before: int = demo.gold()
	assert_bool(demo.queue_unit()).is_true()
	assert_int(demo.gold()).is_equal(before - demo.UNIT_COST)
	assert_int(demo.cancel_unit()).is_equal(demo.UNIT_COST)
	assert_int(demo.gold()).is_equal(before)
	assert_bool(demo.production.is_empty()).is_true()


func test_base_builder_population_blocks_the_third_unit_until_one_is_removed(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(BASE_BUILDER[dimension])
	demo.place_building(Vector2(-4, 0))
	assert_int(demo.population.capacity(demo.TEAM)).is_equal(demo.BUILDING_POPULATION)
	for i in 600:
		demo.step()
	# Gold for three units; the building provides two.
	for i in 3:
		assert_bool(demo.queue_unit()).is_true()
	var steps := 0
	while demo.units.size() < 2 and steps < MAX_STEPS:
		demo.step()
		steps += 1
	demo.step()
	assert_int(demo.units.size()).is_equal(2)
	assert_bool(demo.production.is_population_blocked()).is_true()
	assert_int(demo.production.get_count()).is_equal(1)
	assert_int(demo.population.used(demo.TEAM)).is_equal(2)
	assert_array(demo.log_production).contains([GameEvents.PRODUCTION_BLOCKED])
	assert_array(demo.log_economy).contains([GameEvents.POPULATION_CHANGED])
	# A unit dies: the held unit starts and is produced.
	assert_bool(demo.remove_unit()).is_true()
	while demo.units.size() < 2 and steps < MAX_STEPS:
		demo.step()
		steps += 1
	assert_int(demo.units.size()).is_equal(2)
	assert_bool(demo.production.is_empty()).is_true()
	assert_int(demo.population.used(demo.TEAM)).is_equal(2)


func test_demo_scripts_touch_no_private_member() -> void:
	var pattern := RegEx.create_from_string("[A-Za-z_\\)\\]]\\._[a-z]")
	for dir in ["res://demo/base_builder", "res://demo/combat", "res://demo/squads", "res://demo/common/genre"]:
		for file in DirAccess.get_files_at(dir):
			if not file.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string("%s/%s" % [dir, file])
			for line in text.split("\n"):
				if line.strip_edges().begins_with("#") or line.strip_edges().begins_with("##"):
					continue
				assert_object(pattern.search(line)).override_failure_message("%s/%s reaches a private member: %s" % [dir, file, line]).is_null()
