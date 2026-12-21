extends GdUnitTestSuite
## M6-07: the base-builder and squad-skirmish demos run their critical loop in 2D and 3D from the
## public modules, and no demo script touches a private framework member.

const BASE_BUILDER := {2: "res://demo/base_builder/base_builder_2d.tscn", 3: "res://demo/base_builder/base_builder_3d.tscn"}
const SKIRMISH := {2: "res://demo/skirmish/skirmish_2d.tscn", 3: "res://demo/skirmish/skirmish_3d.tscn"}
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


func test_skirmish_loop_completes(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo := _boot(SKIRMISH[dimension])
	var destroyed := [false]
	demo.target_destroyed.connect(func(_id: int) -> void: destroyed[0] = true)
	assert_int(demo.order_formation(Vector2(-1, 0))).is_equal(demo.SQUAD_SIZE)
	var steps := 0
	while not demo.formed and steps < MAX_STEPS:
		demo.step()
		steps += 1
	assert_bool(demo.formed).is_true()
	assert_int(demo.order_attack(EntityId.pack(999, 1))).is_equal(0)
	assert_int(demo.order_attack(demo.target_id)).is_equal(demo.SQUAD_SIZE)
	while demo.is_alive(demo.target_id) and steps < MAX_STEPS:
		demo.step()
		steps += 1
	assert_bool(demo.is_alive(demo.target_id)).is_false()
	assert_bool(destroyed[0]).is_true()
	assert_int(demo.health_of(demo.target_id)).is_equal(0)
	# Damage was taken on both sides, and E-04 says so.
	var took_damage := false
	for id: int in demo.squad:
		took_damage = took_damage or demo.health_of(id) < 50
	assert_bool(took_damage).override_failure_message("guards never hurt the squad").is_true()
	assert_array(demo.log_combat).contains([GameEvents.DAMAGE_APPLIED, GameEvents.ENTITY_DESTROYED])
	assert_array(demo.log_orders).contains([GameEvents.ORDER_ISSUED])


func test_demo_scripts_touch_no_private_member() -> void:
	var pattern := RegEx.create_from_string("[A-Za-z_\\)\\]]\\._[a-z]")
	for dir in ["res://demo/base_builder", "res://demo/skirmish", "res://demo/squads", "res://demo/common/genre"]:
		for file in DirAccess.get_files_at(dir):
			if not file.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string("%s/%s" % [dir, file])
			for line in text.split("\n"):
				if line.strip_edges().begins_with("#") or line.strip_edges().begins_with("##"):
					continue
				assert_object(pattern.search(line)).override_failure_message("%s/%s reaches a private member: %s" % [dir, file, line]).is_null()
