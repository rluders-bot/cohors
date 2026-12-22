extends GdUnitTestSuite
## M8-09: GDScript consumers use the same cover/terrain contract through CoverBridge.

const FOREST := 3

var bridge: CoverBridge


func before_test() -> void:
	bridge = CoverBridge.new()
	bridge.configure(20, 20, 1.0, Vector2.ZERO)


func test_open_ground_is_no_cover() -> void:
	bridge.commit()
	var r: Dictionary = bridge.query(Vector2(2.5, 5.5), 1.0, Vector2(8.5, 5.5), 1.0, 0.4)
	assert_str(r["status"]).is_equal("ok")
	assert_str(r["cover_class"]).is_equal("none")
	assert_float(r["exposure"]).is_equal(1.0)


func test_wall_is_full_cover_only_for_the_blocked_direction() -> void:
	bridge.set_occluder(Vector2i(5, 5), 3.0)
	var before: Dictionary = bridge.query(Vector2(2.5, 5.5), 1.0, Vector2(8.5, 5.5), 1.0, 0.0)
	assert_str(before["cover_class"]).is_equal("none") # staged, not committed yet
	bridge.commit()
	var r: Dictionary = bridge.query(Vector2(2.5, 5.5), 1.0, Vector2(8.5, 5.5), 1.0, 0.0)
	assert_str(r["cover_class"]).is_equal("full")
	assert_that(r["first_blocking_cell"]).is_equal(Vector2i(5, 5))
	var side: Dictionary = bridge.query(Vector2(8.5, 2.5), 1.0, Vector2(8.5, 8.5), 1.0, 0.0)
	assert_str(side["cover_class"]).is_equal("none")


func test_terrain_facts_and_game_owned_policy() -> void:
	bridge.set_terrain_tag(Vector2i(4, 4), FOREST)
	bridge.commit()
	var facts: Dictionary = bridge.get_terrain_facts(Vector2(4.5, 4.5))
	assert_int(facts["tag"]).is_equal(FOREST)
	assert_int(bridge.get_terrain_facts(Vector2(9.5, 9.5))["tag"]).is_equal(0)
	# The game, not Cohors, decides what the facts mean.
	var policy := {"none": 1.0, "light": 0.8, "heavy": 0.5, "full": 0.2}
	bridge.set_occluder(Vector2i(5, 5), 3.0)
	bridge.commit()
	var r: Dictionary = bridge.query(Vector2(2.5, 5.5), 1.0, Vector2(8.5, 5.5), 1.0, 0.0)
	assert_float(policy[r["cover_class"]]).is_equal(0.2)


func test_invalid_input_is_a_status() -> void:
	var r: Dictionary = bridge.query(Vector2(-5, -5), 0.0, Vector2(3, 3), 0.0, 0.0)
	assert_str(r["status"]).is_equal("out_of_bounds")
