extends GdUnitTestSuite
## #345: GDScript registers teams, conditions and entities on MatchRulesBridge, reports deaths and reads the
## match events; C# owns the tick boundary and the rules.

const BLUE := 0
const RED := 1
const GREEN := 2
## The alliance of a draw and of an unknown team (MatchRules.NoAlliance).
const NO_ALLIANCE := -1


func _id(index: int) -> int:
	return EntityId.pack(index, 1)


func _make() -> MatchRulesBridge:
	var rules := MatchRulesBridge.new()
	assert_bool(rules.add_team(BLUE, 0, {"type": "elimination"})).is_true()
	assert_bool(rules.add_team(RED, 1, {"type": "key_entity", "tag": "hq"})).is_true()
	assert_bool(rules.add_entity(_id(1), BLUE, PackedStringArray())).is_true()
	assert_bool(rules.add_entity(_id(2), BLUE, PackedStringArray())).is_true()
	assert_bool(rules.add_entity(_id(11), RED, PackedStringArray(["hq"]))).is_true()
	assert_bool(rules.add_entity(_id(12), RED, PackedStringArray())).is_true()
	return rules


func test_key_entity_ends_the_match() -> void:
	var rules := _make()
	assert_bool(rules.report_destroyed(_id(12))).is_true()
	assert_bool(rules.commit(1)).is_false()
	assert_array(rules.drain_events()).is_empty()
	assert_int(rules.get_alive_tagged(RED, "hq")).is_equal(1)
	assert_bool(rules.report_destroyed(_id(11))).is_true()
	assert_bool(rules.commit(2)).is_true()
	var events := rules.drain_events()
	assert_int(events.size()).is_equal(2)
	assert_dict(events[0]).is_equal({"type": "team_defeated", "team": RED, "tick": 2})
	assert_str(events[1]["type"]).is_equal("match_ended")
	assert_array(Array(events[1]["winners"])).contains_exactly([BLUE])
	assert_int(events[1]["alliance"]).is_equal(0)
	assert_bool(events[1]["draw"]).is_false()
	assert_bool(rules.is_ended()).is_true()
	assert_array(Array(rules.get_winners())).contains_exactly([BLUE])
	assert_int(rules.get_winning_alliance()).is_equal(0)
	assert_array(rules.drain_events()).is_empty()


func test_same_tick_losses_are_a_draw() -> void:
	var rules := _make()
	for index in [1, 2, 11]:
		rules.report_destroyed(_id(index))
	assert_bool(rules.commit(3)).is_true()
	assert_bool(rules.is_draw()).is_true()
	assert_bool(rules.is_defeated(BLUE)).is_true()
	assert_bool(rules.is_defeated(RED)).is_true()
	assert_array(Array(rules.get_winners())).is_empty()
	assert_int(rules.get_winning_alliance()).is_equal(NO_ALLIANCE)


func test_allies_win_together() -> void:
	var rules := _make()
	assert_bool(rules.add_team(GREEN, 1, {"type": "elimination"})).is_true()
	assert_int(rules.get_alliance(GREEN)).is_equal(1)
	rules.add_entity(_id(21), GREEN, PackedStringArray())
	rules.report_destroyed(_id(1))
	rules.report_destroyed(_id(2))
	assert_bool(rules.commit(4)).is_true()
	assert_array(Array(rules.get_winners())).contains_exactly([RED, GREEN])


func test_refusals() -> void:
	var rules := MatchRulesBridge.new()
	assert_bool(rules.add_team(BLUE, 0, {})).is_false()
	assert_bool(rules.add_team(BLUE, 0, {"type": "score"})).is_false()
	assert_bool(rules.add_team(BLUE, 0, {"type": "key_entity"})).is_false()
	assert_bool(rules.add_team(BLUE, 0, {"type": "key_entity", "tag": ""})).is_false()
	assert_bool(rules.add_team(-1, 0, {"type": "elimination"})).is_false()
	assert_bool(rules.add_team(BLUE, 0, {"type": "elimination"})).is_true()
	assert_bool(rules.add_team(BLUE, 1, {"type": "elimination"})).is_false()
	assert_bool(rules.add_entity(_id(1), RED, PackedStringArray())).is_false()
	assert_bool(rules.add_entity(EntityId.INVALID, BLUE, PackedStringArray())).is_false()
	assert_bool(rules.report_destroyed(_id(1))).is_false()
	rules.reset()
	assert_int(rules.get_alliance(BLUE)).is_equal(NO_ALLIANCE)
