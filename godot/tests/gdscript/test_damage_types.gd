extends GdUnitTestSuite
## #337: damage types and armor classes on the Node path. DamageableComponent resolves every hit once
## through its DamageTypeMatrixResource; AttackComponent and ProjectileData carry the damage type; without a
## table damage is unchanged.

var _units: Array[Node] = []
var _sink_calls: Array = []


func after_test() -> void:
	for unit in _units:
		if is_instance_valid(unit):
			unit.free()
	_units.clear()
	_sink_calls.clear()


func _table() -> DamageTypeMatrixResource:
	var table := DamageTypeMatrixResource.new()
	table.DamageTypes = PackedStringArray(["kinetic", "siege"])
	table.ArmorClasses = PackedStringArray(["light", "heavy"])
	table.Multipliers = PackedFloat32Array([1.0, 0.25, 0.5, 1.5])
	return table


func _unit(team: int, pos: Vector3, table: DamageTypeMatrixResource = null, armor := &"") -> UnitEntity:
	var unit := UnitEntity.new()
	unit.team = team
	unit.position = pos
	var components := Node.new()
	components.name = "Components"
	unit.add_child(components)
	var health := DamageableComponent.new()
	health.max_health = 100
	health.damage_types = table
	health.armor_class = armor
	components.add_child(health)
	health.owner = unit
	add_child(unit)
	_units.append(unit)
	return unit


func _health(unit: Node) -> DamageableComponent:
	return BaseComponent.find_on(unit, DamageableComponent) as DamageableComponent


func test_typed_hits_are_scaled_by_the_armor_class() -> void:
	var heavy := _health(_unit(1, Vector3.ZERO, _table(), &"heavy"))
	assert_int(heavy.apply_damage(9, EntityId.INVALID, &"siege")).is_equal(14)  # 13.5 rounds half-up
	assert_int(heavy.apply_damage(1, EntityId.INVALID, &"kinetic")).is_equal(1)  # 0.25 lifted to the minimum
	assert_int(heavy.apply_damage(9)).is_equal(9)  # untyped passes through
	assert_int(heavy.current_health).is_equal(100 - 14 - 1 - 9)


func test_no_table_or_no_armor_means_unchanged_damage() -> void:
	var plain := _health(_unit(1, Vector3.ZERO))
	assert_int(plain.apply_damage(9, EntityId.INVALID, &"siege")).is_equal(9)
	var unarmored := _health(_unit(1, Vector3.ZERO, _table()))
	assert_int(unarmored.apply_damage(9, EntityId.INVALID, &"siege")).is_equal(9)


func test_armor_class_can_change_at_runtime() -> void:
	var health := _health(_unit(1, Vector3.ZERO, _table(), &"heavy"))
	health.armor_class = &"light"
	assert_int(health.apply_damage(10, EntityId.INVALID, &"siege")).is_equal(5)


func test_attack_component_hits_with_its_damage_type() -> void:
	var attacker := _unit(0, Vector3.ZERO)
	var melee := MeleeAttackComponent.new()
	melee.attack_range = 5.0
	melee.damage = 9
	melee.damage_type = &"siege"
	attacker.get_node("Components").add_child(melee)
	melee.owner = attacker
	var victim := _unit(1, Vector3(3, 0, 0), _table(), &"heavy")
	assert_int(melee.attack(victim)).is_equal(14)
	assert_int(_health(victim).current_health).is_equal(86)


func _sink(target: int, amount: int, source: int, damage_type: StringName) -> int:
	_sink_calls.append([target, amount, source, damage_type])
	return amount


func test_projectiles_hand_their_damage_type_to_the_sink() -> void:
	var sim := ProjectileSimulationBridge.new()
	sim.set_damage_sink(_sink)
	var target := EntityId.pack(2, 1)
	var source := EntityId.pack(1, 1)
	sim.set_targets(PackedInt64Array([target]), PackedVector3Array([Vector3.ZERO]), PackedInt32Array())
	var shell := ProjectileData.new()
	shell.motion = ProjectileData.Motion.INSTANT
	shell.damage = 9
	shell.damage_type = &"siege"
	var plain := ProjectileData.new()
	plain.motion = ProjectileData.Motion.INSTANT
	plain.damage = 3
	shell.spawn(sim, source, target, Vector3.ZERO)
	plain.spawn(sim, source, target, Vector3.ZERO)
	sim.step(0.1)
	assert_array(_sink_calls).contains_exactly([[target, 9, source, &"siege"], [target, 3, source, &""]])


func test_bridges_keep_their_untyped_call_forms() -> void:
	# The untyped bridge methods are unchanged: calls written before #337 still work.
	var model := DamageModelBridge.new()
	model.configure(10, true)
	assert_int(model.apply_damage(4)["applied"]).is_equal(4)
	var sim := ProjectileSimulationBridge.new()
	sim.set_damage_sink(_sink)
	var target := EntityId.pack(2, 1)
	sim.set_targets(PackedInt64Array([target]), PackedVector3Array([Vector3.ZERO]), PackedInt32Array())
	sim.spawn(EntityId.INVALID, target, Vector3.ZERO, ProjectileData.Motion.INSTANT, 0.0, 0.5, 0.0, 6, 0.0)  # untyped form
	sim.step(0.1)
	assert_array(_sink_calls).contains_exactly([[target, 6, EntityId.INVALID, &""]])
