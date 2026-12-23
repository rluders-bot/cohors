extends GdUnitTestSuite
## #339: GDScript drives target acquisition through TargetAcquisitionBridge: one step per tick for every unit,
## visibility that fails closed (nothing until reveal_all or set_vision), fog from a VisionGrid, the weapon's
## target layers, stances (aggressive chase and return, hold, passive), return fire and the scan interval.

const BLUE := 0
const RED := 1


func _id(index: int) -> int:
	return EntityId.pack(index, 1)


# Blue 1 at the origin; red 2 at 3 m (ground), red 3 at 1 m (air), blue 4 at 0.5 m.
func _make(reveal := true) -> TargetAcquisitionBridge:
	var bridge := TargetAcquisitionBridge.new()
	bridge.scan_interval = 1
	if reveal:
		bridge.reveal_all()
	_place(bridge, Vector2(3, 0))
	return bridge


func _place(bridge: TargetAcquisitionBridge, red_ground: Vector2, blue: Vector2 = Vector2.ZERO) -> void:
	bridge.set_targets(PackedInt64Array([_id(1), _id(2), _id(3), _id(4)]),
		PackedVector2Array([blue, red_ground, Vector2(1, 0), Vector2(0.5, 0)]),
		PackedInt32Array([BLUE, RED, RED, BLUE]),
		PackedInt32Array([TargetLayers.GROUND, TargetLayers.GROUND, TargetLayers.AIR, TargetLayers.GROUND]))


func _decision(bridge: TargetAcquisitionBridge, tick: int, unit := _id(1)) -> Dictionary:
	var step := bridge.step(tick)
	var ids: PackedInt64Array = step["ids"]
	var i := ids.find(unit)
	assert_int(i).override_failure_message("unit %d not stepped" % unit).is_not_equal(-1)
	return {"target": step["targets"][i], "action": step["actions"][i], "move_to": step["move_to"][i]}


func test_nothing_is_acquired_until_something_is_visible() -> void:
	var bridge := _make(false)
	assert_bool(bridge.set_unit(_id(1), {"range": 5.0})).is_true()
	assert_int(_decision(bridge, 0)["target"]).is_equal(EntityId.INVALID)
	bridge.reveal_all()
	var decision := _decision(bridge, 1)
	assert_int(decision["target"]).is_equal(_id(3))
	assert_int(decision["action"]).is_equal(UnitStances.Action.ATTACK)


func test_fog_from_a_vision_grid_hides_targets() -> void:
	var bridge := _make(false)
	var vision := VisionGrid.new()
	assert_bool(vision.configure(32, 32, 1.0, Vector2(-16, -16), 2)).is_true()
	bridge.set_vision(vision)
	bridge.set_unit(_id(1), {"range": 5.0, "target_layers": TargetLayers.MASK_GROUND})
	# Blue sees 1.5 m: red 2 at 3 m is in weapon range but in the fog.
	vision.update_viewers(PackedInt64Array([_id(1)]), PackedInt32Array([BLUE]), PackedVector2Array([Vector2.ZERO]),
		PackedFloat32Array([1.5]))
	vision.update_targets(PackedInt64Array([_id(2)]), PackedVector2Array([Vector2(3, 0)]))
	vision.compute(1)
	assert_int(_decision(bridge, 1)["target"]).is_equal(EntityId.INVALID)
	vision.update_viewers(PackedInt64Array([_id(1)]), PackedInt32Array([BLUE]), PackedVector2Array([Vector2.ZERO]),
		PackedFloat32Array([6.0]))
	vision.compute(2)
	assert_int(_decision(bridge, 2)["target"]).is_equal(_id(2))


func test_the_weapon_layers_filter_targets() -> void:
	var bridge := _make()
	bridge.set_unit(_id(1), {"range": 5.0, "target_layers": TargetLayers.MASK_GROUND})
	assert_int(_decision(bridge, 0)["target"]).is_equal(_id(2))
	var flak := _make()
	flak.set_unit(_id(1), {"range": 5.0, "target_layers": TargetLayers.MASK_AIR})
	assert_int(_decision(flak, 0)["target"]).is_equal(_id(3))


func test_aggressive_chases_within_the_leash_and_returns() -> void:
	var bridge := _make()
	bridge.set_unit(_id(1), {"stance": UnitStances.Stance.AGGRESSIVE, "range": 1.0,
		"target_layers": TargetLayers.MASK_GROUND, "acquisition_radius": 5.0, "leash": 4.0})
	var decision := _decision(bridge, 0)
	assert_int(decision["target"]).is_equal(_id(2))
	assert_int(decision["action"]).is_equal(UnitStances.Action.CHASE)
	assert_vector(decision["move_to"]).is_equal(Vector2(3, 0))
	assert_vector(bridge.get_anchor(_id(1))).is_equal(Vector2.ZERO)
	# The target runs past leash + range (5 m) from the anchor while the unit chased to 2 m: it walks home.
	_place(bridge, Vector2(6, 0), Vector2(2, 0))
	decision = _decision(bridge, 1)
	assert_int(decision["target"]).is_equal(EntityId.INVALID)
	assert_int(decision["action"]).is_equal(UnitStances.Action.RETURN)
	assert_vector(decision["move_to"]).is_equal(Vector2.ZERO)
	_place(bridge, Vector2(6, 0))
	assert_int(_decision(bridge, 2)["action"]).is_equal(UnitStances.Action.IDLE)


func test_hold_and_passive_never_move() -> void:
	var bridge := _make()
	bridge.set_unit(_id(1), {"stance": UnitStances.Stance.HOLD, "range": 2.0, "target_layers": TargetLayers.MASK_GROUND,
		"acquisition_radius": 10.0, "leash": 10.0})
	assert_int(_decision(bridge, 0)["action"]).is_equal(UnitStances.Action.IDLE)
	assert_bool(bridge.set_stance(_id(1), UnitStances.Stance.PASSIVE)).is_true()
	assert_int(bridge.get_stance(_id(1))).is_equal(UnitStances.Stance.PASSIVE)
	assert_str(UnitStances.name_of(bridge.get_stance(_id(1)))).is_equal("passive")
	bridge.notify_attacked(_id(1), _id(3))
	assert_int(_decision(bridge, 1)["target"]).is_equal(EntityId.INVALID)


func test_defensive_returns_fire() -> void:
	var bridge := _make()
	bridge.set_unit(_id(1), {"stance": UnitStances.Stance.DEFENSIVE, "range": 2.0,
		"target_layers": TargetLayers.MASK_GROUND, "defensive_leash": 2.0})
	assert_int(_decision(bridge, 0)["target"]).is_equal(EntityId.INVALID)
	assert_bool(bridge.notify_attacked(_id(1), _id(2))).is_true()
	var decision := _decision(bridge, 1)
	assert_int(decision["target"]).is_equal(_id(2))
	assert_int(decision["action"]).is_equal(UnitStances.Action.CHASE)
	assert_int(bridge.get_target(_id(1))).is_equal(_id(2))
	assert_bool(bridge.clear_target(_id(1))).is_true()
	assert_int(bridge.get_target(_id(1))).is_equal(EntityId.INVALID)


func test_units_scan_on_their_scan_ticks_only() -> void:
	var bridge := _make()
	bridge.scan_interval = 10
	bridge.set_unit(_id(1), {"range": 0.2})
	bridge.set_unit(_id(4), {"range": 0.2})
	for tick in 20:
		bridge.step(tick)
	# Two units without a target in reach, each scanning once per 10 ticks.
	assert_int(bridge.get_scan_count()).is_equal(4)
	assert_int(bridge.unit_count).is_equal(2)
	assert_bool(bridge.remove_unit(_id(4))).is_true()
	assert_bool(bridge.has_unit(_id(4))).is_false()


func test_invalid_settings_are_refused() -> void:
	var bridge := _make()
	assert_bool(bridge.set_unit(_id(1), {})).is_false()
	assert_bool(bridge.set_unit(_id(1), {"range": 2.0, "stance": 9})).is_false()
	assert_bool(bridge.set_unit(EntityId.INVALID, {"range": 2.0})).is_false()
	assert_int(bridge.unit_count).is_equal(0)
	assert_bool(bridge.set_stance(_id(1), UnitStances.Stance.HOLD)).is_false()
	assert_int(bridge.get_stance(_id(1))).is_equal(-1)
