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
	bridge.set_target_states(
		PackedInt64Array([OWNER, ENEMY]),
		PackedFloat32Array([0, 0, 0, 0, 1, TargetLayers.GROUND, 3, 4, 0, 1, 1, TargetLayers.AIR]))
	bridge.register_ability(
		{"id": "bolt", "target_kind": 2, "target_rule": 0, "range": 5.0, "cooldown_ticks": 3, "payload": "cfg"},
		_handler)
	return bridge


func test_activation_runs_handler_once_at_the_tick_and_reports_one_batch() -> void:
	var bridge := _make()
	var slot: int = bridge.grant(OWNER, "bolt")
	bridge.submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	assert_int(runs.size()).is_equal(0)
	bridge.tick(1)
	assert_int(runs.size()).is_equal(1)
	assert_that(runs[0][3]).is_equal("cfg")
	var results: Array = bridge.drain_results()
	assert_int(results.size()).is_equal(1)
	assert_str(results[0]["outcome"]).is_equal("Succeeded")
	assert_that(results[0]["payload"]).is_equal("done")


func test_cooldown_counts_ticks_and_invalid_target_does_not_start_it() -> void:
	var bridge := _make()
	var slot: int = bridge.grant(OWNER, "bolt")
	bridge.submit(OWNER, slot, 2, 77 | (1 << 32), 0.0, 0.0)
	bridge.tick(1)
	assert_int(bridge.get_cooldown_remaining(OWNER, slot)).is_equal(0)
	assert_str(bridge.drain_results()[0]["outcome"]).is_equal("TargetMissing")
	bridge.submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	bridge.submit(OWNER, slot, 2, ENEMY, 0.0, 0.0)
	bridge.tick(2)
	var results: Array = bridge.drain_results()
	assert_str(results[0]["outcome"]).is_equal("Succeeded")
	assert_str(results[1]["outcome"]).is_equal("OnCooldown")
	assert_int(runs.size()).is_equal(1)


func test_target_layers_filter_entity_targets() -> void:
	var bridge := _make()  # ENEMY is on the air layer
	bridge.register_ability({"id": "net", "target_kind": 2, "range": 5.0, "target_layers": TargetLayers.MASK_GROUND}, _handler)
	bridge.register_ability({"id": "flak", "target_kind": 2, "range": 5.0, "target_layers": TargetLayers.MASK_AIR}, _handler)
	bridge.submit(OWNER, bridge.grant(OWNER, "net"), 2, ENEMY, 0.0, 0.0)
	bridge.submit(OWNER, bridge.grant(OWNER, "flak"), 2, ENEMY, 0.0, 0.0)
	bridge.tick(1)
	var results: Array = bridge.drain_results()
	assert_str(results[0]["outcome"]).is_equal("TargetLayer")
	assert_str(results[0]["reason"]).is_equal("target_layer")
	assert_str(results[1]["outcome"]).is_equal("Succeeded")
	assert_int(runs.size()).is_equal(1)


func test_target_states_need_six_floats_per_id() -> void:
	var bridge := AbilityRuntimeBridge.new()
	assert_bool(bridge.set_target_states(PackedInt64Array([OWNER]), PackedFloat32Array([0, 0, 0, 0, 1]))).is_false()
	assert_bool(bridge.set_target_states(PackedInt64Array([OWNER]), PackedFloat32Array([0, 0, 0, 0, 1, 0]))).is_true()
