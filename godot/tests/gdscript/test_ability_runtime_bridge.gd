extends GdUnitTestSuite
## M10-02: GDScript authors an ability definition and handler; C# owns the tick-owned runtime.

const OWNER := 1 | (1 << 32)
const ENEMY := 9 | (1 << 32)

var runs: Array = []


func _handler(owner: int, kind: int, target: int, x: float, y: float, tick: int, payload) -> Dictionary:
	runs.append([owner, target, tick, payload])
	return {"ok": true, "reason": "", "payload": "done"}


func _make() -> AbilityRuntimeBridge:
	runs.clear()
	var bridge := AbilityRuntimeBridge.new()
	bridge.SetTargetStates(
		PackedInt64Array([OWNER, ENEMY]),
		PackedFloat32Array([0, 0, 0, 0, 1, 3, 4, 0, 1, 1]))
	bridge.RegisterAbility(
		{"id": "bolt", "target_kind": 2, "target_rule": 0, "range": 5.0, "cooldown_ticks": 3, "payload": "cfg"},
		_handler)
	return bridge


func test_activation_runs_handler_once_at_the_tick_and_reports_one_batch() -> void:
	var bridge := _make()
	var slot: int = bridge.Grant(OWNER, "bolt")
	bridge.Submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	assert_int(runs.size()).is_equal(0)
	bridge.Tick(1)
	assert_int(runs.size()).is_equal(1)
	assert_that(runs[0][3]).is_equal("cfg")
	var results: Array = bridge.DrainResults()
	assert_int(results.size()).is_equal(1)
	assert_str(results[0]["outcome"]).is_equal("Succeeded")
	assert_that(results[0]["payload"]).is_equal("done")


func test_cooldown_counts_ticks_and_invalid_target_does_not_start_it() -> void:
	var bridge := _make()
	var slot: int = bridge.Grant(OWNER, "bolt")
	bridge.Submit(OWNER, slot, 2, 77 | (1 << 32), 0.0, 0.0)
	bridge.Tick(1)
	assert_int(bridge.GetCooldownRemaining(OWNER, slot)).is_equal(0)
	assert_str(bridge.DrainResults()[0]["outcome"]).is_equal("TargetMissing")
	bridge.Submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	bridge.Submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	bridge.Tick(2)
	var results: Array = bridge.DrainResults()
	assert_str(results[0]["outcome"]).is_equal("Succeeded")
	assert_str(results[1]["outcome"]).is_equal("OnCooldown")
	assert_int(runs.size()).is_equal(1)
