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
	assert_str(attributes.Configure([
		{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0},
	])).is_empty()
	assert_str(attributes.SetBaseBatch(PackedInt64Array([UNIT_A, UNIT_B]), BUILD_SPEED, PackedFloat32Array([2.0, 2.0]))).is_empty()
	abilities = AbilityRuntimeBridge.new()
	assert_bool(abilities.RegisterAbility(
		{"id": STRIKE, "target_kind": 3, "target_rule": 2, "range": 0.0, "cooldown_ticks": 5}, _strike)).is_true()
	var teams := TeamContextBridge.new()
	assert_str(teams.Configure(attributes, abilities)).is_empty()
	return teams


func _modifier(op: int, value: float) -> Array[Dictionary]:
	var list: Array[Dictionary] = [{"attribute": BUILD_SPEED, "op": op, "value": value}]
	return list


func _errors(results: Array) -> Array:
	return results.map(func(r: Dictionary) -> String: return r["error"])


func test_two_teams_hold_isolated_modifiers_read_through_the_entity_adapter() -> void:
	var teams := _make()
	teams.StageGrant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	teams.StageGrant(BLUE, 10, _modifier(0, 0.25), PackedStringArray())
	# Staged changes are invisible until the tick boundary.
	assert_float(teams.EvaluateTeams(PackedInt32Array([RED]), BUILD_SPEED)[0]).is_equal(1.0)
	assert_array(_errors(teams.Commit(1))).contains_exactly(["", ""])
	assert_array(Array(teams.EvaluateTeams(PackedInt32Array([RED, BLUE, 3]), BUILD_SPEED))).contains_exactly([1.5, 1.25, 1.0])
	# Same entity base value, different team: each team's modifiers only.
	var values := teams.EvaluateEntities(PackedInt64Array([UNIT_A, UNIT_B, UNIT_A]), PackedInt32Array([RED, BLUE, -1]), BUILD_SPEED)
	assert_array(Array(values)).contains_exactly([3.0, 2.25, 2.0])
	assert_bool(teams.HasCapability(RED, STRIKE)).is_true()
	assert_bool(teams.HasCapability(BLUE, STRIKE)).is_false()
	assert_array(Array(teams.GetCapabilities(RED))).contains_exactly([STRIKE])
	assert_int(teams.GetModifierCount()).is_equal(2)
	assert_int(teams.GetTeamsWithGrants()).is_equal(2)


func test_activation_runs_once_in_the_ability_runtime_and_only_for_the_holder() -> void:
	var teams := _make()
	teams.StageGrant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	# Same commit: the grant applies before the activation staged after it.
	teams.StageActivate(RED, STRIKE, 3, 0, 4.0, 6.0)
	teams.StageActivate(BLUE, STRIKE, 3, 0, 1.0, 1.0)
	var results: Array = teams.Commit(1)
	assert_array(_errors(results)).contains_exactly(["", "", "CapabilityNotHeld"])
	assert_str(results[1]["kind"]).is_equal("Activate")
	assert_int(runs.size()).is_equal(0)
	abilities.Tick(1)
	assert_int(runs.size()).is_equal(1)
	assert_int(runs[0]["owner"]).is_equal(teams.GetTeamOwner(RED))
	assert_float(runs[0]["x"]).is_equal(4.0)
	assert_float(runs[0]["y"]).is_equal(6.0)
	var outcomes: Array = abilities.DrainResults()
	assert_int(outcomes.size()).is_equal(1)
	assert_str(outcomes[0]["outcome"]).is_equal("Succeeded")
	assert_int(teams.GetCooldownRemaining(RED, STRIKE)).is_equal(5)
	assert_int(teams.GetCooldownRemaining(BLUE, STRIKE)).is_equal(-1)
	# The cooldown is the runtime's: a second activation is accepted by the team, refused by the runtime.
	teams.StageActivate(RED, STRIKE, 3, 0, 4.0, 6.0)
	assert_array(_errors(teams.Commit(2))).contains_exactly([""])
	abilities.Tick(2)
	assert_str(abilities.DrainResults()[0]["outcome"]).is_equal("OnCooldown")
	assert_int(runs.size()).is_equal(1)


func test_revoke_remap_and_elimination_leave_no_orphan_state() -> void:
	var teams := _make()
	teams.StageGrant(RED, 10, _modifier(1, 1.5), PackedStringArray([STRIKE]))
	teams.Commit(1)
	var revision: int = teams.GetTeamRevision(RED)
	assert_int(revision).is_greater(0)
	# Remap: a team switch moves the grant; RED keeps nothing.
	teams.StageRemap(RED, BLUE)
	assert_array(_errors(teams.Commit(2))).contains_exactly([""])
	assert_bool(teams.HasCapability(RED, STRIKE)).is_false()
	assert_bool(teams.HasCapability(BLUE, STRIKE)).is_true()
	assert_array(Array(teams.EvaluateEntities(PackedInt64Array([UNIT_A, UNIT_A]), PackedInt32Array([RED, BLUE]), BUILD_SPEED))).contains_exactly([2.0, 3.0])
	assert_int(teams.GetTeamRevision(RED)).is_greater(revision)
	# Revoke: losing the specialization removes its modifiers and capability together.
	teams.StageRevoke(BLUE, 10)
	teams.Commit(3)
	assert_int(teams.GetModifierCount()).is_equal(0)
	assert_int(teams.GetTeamsWithGrants()).is_equal(0)
	assert_array(Array(teams.GetCapabilities(BLUE))).is_empty()
	# Elimination is permanent: later grants and activations are refused, queries report nothing.
	teams.StageGrant(BLUE, 11, _modifier(0, 1.0), PackedStringArray([STRIKE]))
	teams.StageEliminate(BLUE)
	teams.StageGrant(BLUE, 12, _modifier(0, 1.0), PackedStringArray([STRIKE]))
	teams.StageActivate(BLUE, STRIKE, 0, 0, 0.0, 0.0)
	assert_array(_errors(teams.Commit(4))).contains_exactly(["", "", "TeamEliminated", "TeamEliminated"])
	assert_bool(teams.IsEliminated(BLUE)).is_true()
	assert_int(teams.GetModifierCount()).is_equal(0)
	assert_bool(is_nan(teams.EvaluateTeams(PackedInt32Array([BLUE]), BUILD_SPEED)[0])).is_true()
	# An eliminated team contributes nothing to its entities' values.
	assert_float(teams.EvaluateEntities(PackedInt64Array([UNIT_A]), PackedInt32Array([BLUE]), BUILD_SPEED)[0]).is_equal(2.0)


func test_refusals_are_reported_per_change_and_invalid_input_stages_nothing() -> void:
	var teams := _make()
	assert_bool(teams.StageGrant(RED, -1, _modifier(0, 1.0), PackedStringArray())).is_false()
	teams.StageGrant(-1, 1, _modifier(0, 1.0), PackedStringArray())
	teams.StageGrant(RED, 1, [{"attribute": 99, "op": 0, "value": 1.0}] as Array[Dictionary], PackedStringArray())
	teams.StageGrant(RED, 2, [] as Array[Dictionary], PackedStringArray(["unknown.power"]))
	teams.StageActivate(RED, "unknown.power", 0, 0, 0.0, 0.0)
	var results: Array = teams.Commit(1)
	assert_array(_errors(results)).contains_exactly(["InvalidTeam", "InvalidGrant", "", "ExecutorRefused"])
	assert_str(results[3]["detail"]).contains("unknown_ability")
	# Mismatched batch lengths and a reconfigured attribute bridge give NaN, not a stale value.
	assert_bool(is_nan(teams.EvaluateEntities(PackedInt64Array([UNIT_A]), PackedInt32Array(), BUILD_SPEED)[0])).is_true()
	attributes.Configure([{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0}])
	assert_bool(is_nan(teams.EvaluateEntities(PackedInt64Array([UNIT_A]), PackedInt32Array([RED]), BUILD_SPEED)[0])).is_true()


func test_without_an_ability_runtime_activation_reports_no_executor() -> void:
	var standalone := AttributeBridge.new()
	standalone.Configure([{"id": BUILD_SPEED, "key": "build_speed", "unit": "x", "default": 1.0, "min": 0.0, "max": 10.0}])
	var teams := TeamContextBridge.new()
	assert_str(TeamContextBridge.new().Configure(AttributeBridge.new(), null)).is_equal("NotConfigured")
	assert_str(teams.Configure(standalone, null)).is_empty()
	teams.StageGrant(RED, 1, [] as Array[Dictionary], PackedStringArray([STRIKE]))
	teams.StageActivate(RED, STRIKE, 0, 0, 0.0, 0.0)
	assert_array(_errors(teams.Commit(1))).contains_exactly(["", "NoExecutor"])
	assert_int(teams.GetCooldownRemaining(RED, STRIKE)).is_equal(-1)
