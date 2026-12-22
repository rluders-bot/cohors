extends GdUnitTestSuite
## M10-04: GDScript stages team grants, reads team and entity values, and activates a strategic capability
## through the M10-02 AbilityRuntimeBridge; C# owns the tick boundary, the pipeline and the runtime.

const RED := 1
const BLUE := 2
const UNIT_A := 1 | (1 << 32)
const UNIT_B := 2 | (1 << 32)
const BUILD_SPEED := 0
const STRIKE := "strategic.strike"

var runs: Array = []
var attributes: AttributeBridge
var abilities: AbilityRuntimeBridge


func _strike(caster: int, kind: int, target: int, x: float, y: float, tick: int, payload) -> Dictionary:
	runs.append({"owner": caster, "kind": kind, "x": x, "y": y, "tick": tick})
	return {"ok": true, "reason": "", "payload": null}


func _make() -> TeamContextBridge:
	runs.clear()
	attributes = AttributeBridge.new()
	assert_str(attributes.configure([
		{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0},
	])).is_empty()
	assert_str(attributes.set_base_batch(PackedInt64Array([UNIT_A, UNIT_B]), BUILD_SPEED, PackedFloat32Array([2.0, 2.0]))).is_empty()
	abilities = AbilityRuntimeBridge.new()
	assert_bool(abilities.register_ability(
		{"id": STRIKE, "target_kind": 3, "target_rule": 2, "range": 0.0, "cooldown_ticks": 5}, _strike)).is_true()
	var teams := TeamContextBridge.new()
	assert_str(teams.configure(attributes, abilities)).is_empty()
	return teams


func _modifier(op: int, value: float) -> Array[Dictionary]:
	var list: Array[Dictionary] = [{"attribute": BUILD_SPEED, "op": op, "value": value}]
	return list


func _errors(results: Array) -> Array:
	return results.map(func(r: Dictionary) -> String: return r["error"])


func test_two_teams_hold_isolated_modifiers_read_through_the_entity_adapter() -> void:
	var teams := _make()
	teams.stage_grant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	teams.stage_grant(BLUE, 10, _modifier(0, 0.25), PackedStringArray())
	# Staged changes are invisible until the tick boundary.
	assert_float(teams.evaluate_teams(PackedInt32Array([RED]), BUILD_SPEED)[0]).is_equal(1.0)
	assert_array(_errors(teams.commit(1))).contains_exactly(["", ""])
	assert_array(Array(teams.evaluate_teams(PackedInt32Array([RED, BLUE, 3]), BUILD_SPEED))).contains_exactly([1.5, 1.25, 1.0])
	# Same entity base value, different team: each team's modifiers only.
	var values := teams.evaluate_entities(PackedInt64Array([UNIT_A, UNIT_B, UNIT_A]), PackedInt32Array([RED, BLUE, -1]), BUILD_SPEED)
	assert_array(Array(values)).contains_exactly([3.0, 2.25, 2.0])
	assert_bool(teams.has_capability(RED, STRIKE)).is_true()
	assert_bool(teams.has_capability(BLUE, STRIKE)).is_false()
	assert_array(Array(teams.get_capabilities(RED))).contains_exactly([STRIKE])
	assert_int(teams.get_modifier_count()).is_equal(2)
	assert_int(teams.get_teams_with_grants()).is_equal(2)


func test_activation_runs_once_in_the_ability_runtime_and_only_for_the_holder() -> void:
	var teams := _make()
	teams.stage_grant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	# Same commit: the grant applies before the activation staged after it.
	teams.stage_activate(RED, STRIKE, 3, 0, 4.0, 6.0)
	teams.stage_activate(BLUE, STRIKE, 3, 0, 1.0, 1.0)
	var results: Array = teams.commit(1)
	assert_array(_errors(results)).contains_exactly(["", "", "CapabilityNotHeld"])
	assert_str(results[1]["kind"]).is_equal("Activate")
	assert_int(runs.size()).is_equal(0)
	abilities.tick(1)
	assert_int(runs.size()).is_equal(1)
	assert_int(runs[0]["owner"]).is_equal(teams.get_team_owner(RED))
	assert_float(runs[0]["x"]).is_equal(4.0)
	assert_float(runs[0]["y"]).is_equal(6.0)
	var outcomes: Array = abilities.drain_results()
	assert_int(outcomes.size()).is_equal(1)
	assert_str(outcomes[0]["outcome"]).is_equal("Succeeded")
	assert_int(teams.get_cooldown_remaining(RED, STRIKE)).is_equal(5)
	assert_int(teams.get_cooldown_remaining(BLUE, STRIKE)).is_equal(-1)
	# The cooldown is the runtime's: a second activation is accepted by the team, refused by the runtime.
	teams.stage_activate(RED, STRIKE, 3, 0, 4.0, 6.0)
	assert_array(_errors(teams.commit(2))).contains_exactly([""])
	abilities.tick(2)
	assert_str(abilities.drain_results()[0]["outcome"]).is_equal("OnCooldown")
	assert_int(runs.size()).is_equal(1)


func test_revoke_remap_and_elimination_leave_no_orphan_state() -> void:
	var teams := _make()
	teams.stage_grant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	teams.commit(1)
	var revision: int = teams.get_team_revision(RED)
	assert_int(revision).is_greater(0)
	# Remap: a team switch moves the grant; RED keeps nothing.
	teams.stage_remap(RED, BLUE)
	assert_array(_errors(teams.commit(2))).contains_exactly([""])
	assert_bool(teams.has_capability(RED, STRIKE)).is_false()
	assert_bool(teams.has_capability(BLUE, STRIKE)).is_true()
	assert_array(Array(teams.evaluate_entities(PackedInt64Array([UNIT_A, UNIT_A]), PackedInt32Array([RED, BLUE]), BUILD_SPEED))).contains_exactly([2.0, 3.0])
	assert_int(teams.get_team_revision(RED)).is_greater(revision)
	# Revoke: losing the specialization removes its modifiers and capability together.
	teams.stage_revoke(BLUE, 10)
	teams.commit(3)
	assert_int(teams.get_modifier_count()).is_equal(0)
	assert_int(teams.get_teams_with_grants()).is_equal(0)
	assert_array(Array(teams.get_capabilities(BLUE))).is_empty()
	# Elimination is permanent: later grants and activations are refused, queries report nothing.
	teams.stage_grant(BLUE, 11, _modifier(0, 1.0), PackedStringArray([STRIKE]))
	teams.stage_eliminate(BLUE)
	teams.stage_grant(BLUE, 12, _modifier(0, 1.0), PackedStringArray([STRIKE]))
	teams.stage_activate(BLUE, STRIKE, 0, 0, 0.0, 0.0)
	assert_array(_errors(teams.commit(4))).contains_exactly(["", "", "TeamEliminated", "TeamEliminated"])
	assert_bool(teams.is_eliminated(BLUE)).is_true()
	assert_int(teams.get_modifier_count()).is_equal(0)
	assert_bool(is_nan(teams.evaluate_teams(PackedInt32Array([BLUE]), BUILD_SPEED)[0])).is_true()
	# An eliminated team contributes nothing to its entities' values.
	assert_float(teams.evaluate_entities(PackedInt64Array([UNIT_A]), PackedInt32Array([BLUE]), BUILD_SPEED)[0]).is_equal(2.0)


func test_refusals_are_reported_per_change_and_invalid_input_stages_nothing() -> void:
	var teams := _make()
	assert_bool(teams.stage_grant(RED, -1, _modifier(0, 1.0), PackedStringArray())).is_false()
	teams.stage_grant(-1, 1, _modifier(0, 1.0), PackedStringArray())
	teams.stage_grant(RED, 1, [{"attribute": 99, "op": 0, "value": 1.0}] as Array[Dictionary], PackedStringArray())
	teams.stage_grant(RED, 2, [] as Array[Dictionary], PackedStringArray(["unknown.power"]))
	teams.stage_activate(RED, "unknown.power", 0, 0, 0.0, 0.0)
	var results: Array = teams.commit(1)
	assert_array(_errors(results)).contains_exactly(["InvalidTeam", "InvalidGrant", "", "ExecutorRefused"])
	assert_str(results[3]["detail"]).contains("unknown_ability")
	# Mismatched batch lengths and a reconfigured attribute bridge give NaN, not a stale value.
	assert_bool(is_nan(teams.evaluate_entities(PackedInt64Array([UNIT_A]), PackedInt32Array(), BUILD_SPEED)[0])).is_true()
	attributes.configure([{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0}])
	assert_bool(is_nan(teams.evaluate_entities(PackedInt64Array([UNIT_A]), PackedInt32Array([RED]), BUILD_SPEED)[0])).is_true()


func test_without_an_ability_runtime_activation_reports_no_executor() -> void:
	var standalone := AttributeBridge.new()
	standalone.configure([{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0}])
	var teams := TeamContextBridge.new()
	assert_str(TeamContextBridge.new().configure(AttributeBridge.new(), null)).is_equal("NotConfigured")
	assert_str(teams.configure(standalone, null)).is_empty()
	teams.stage_grant(RED, 1, [] as Array[Dictionary], PackedStringArray([STRIKE]))
	teams.stage_activate(RED, STRIKE, 0, 0, 0.0, 0.0)
	assert_array(_errors(teams.commit(1))).contains_exactly(["", "NoExecutor"])
	assert_int(teams.get_cooldown_remaining(RED, STRIKE)).is_equal(-1)


func test_reconfiguring_releases_the_previous_runtime_slots_and_staged_requests() -> void:
	var teams := _make()
	teams.stage_grant(RED, 10, [] as Array[Dictionary], PackedStringArray([STRIKE]))
	teams.stage_activate(RED, STRIKE, 3, 0, 1.0, 1.0)
	teams.commit(1)
	abilities.tick(1)
	abilities.drain_results()
	# A request staged in the runtime, then a reconfigure before the runtime's tick.
	teams.stage_activate(RED, STRIKE, 3, 0, 2.0, 2.0)
	assert_array(_errors(teams.commit(2))).contains_exactly([""])
	assert_str(teams.configure(attributes, abilities)).is_empty()
	abilities.tick(2)
	assert_int(runs.size()).is_equal(1)
	# The fresh context starts clean: the old slot (and its cooldown) is gone, so a new grant activates.
	teams.stage_grant(RED, 10, [] as Array[Dictionary], PackedStringArray([STRIKE]))
	teams.stage_activate(RED, STRIKE, 3, 0, 3.0, 3.0)
	assert_array(_errors(teams.commit(3))).contains_exactly(["", ""])
	abilities.tick(3)
	assert_int(runs.size()).is_equal(2)
	assert_float(runs[1]["x"]).is_equal(3.0)
	# A failed reconfigure changes nothing: the slot and its cooldown stay.
	assert_str(teams.configure(AttributeBridge.new(), abilities)).is_equal("NotConfigured")
	assert_int(teams.get_cooldown_remaining(RED, STRIKE)).is_equal(5)
