extends GdUnitTestSuite
## #211: Squad, Ability and AbilityLibrary from GDScript (C-19).

const A := 0x0000000100000001
const B := 0x0000000100000002
const C := 0x0000000100000003
const ENEMY := 0x0000000100000009

var log: Array[String] = []


func _squad() -> SquadBridge:
	var squad := SquadBridge.new()
	squad.configure(4)
	squad.member_added.connect(func(s: int, m: int) -> void: log.append("added %d" % m))
	squad.member_removed.connect(func(s: int, m: int) -> void: log.append("removed %d" % m))
	squad.leader_changed.connect(func(s: int, l: int) -> void: log.append("leader %d" % l))
	squad.order_issued.connect(func(s: int, k: String, n: int) -> void: log.append("%s %d" % [k, n]))
	for id in [A, B, C]:
		squad.add(id)
	return squad


func before_test() -> void:
	log.clear()


func test_membership_and_leader_signals() -> void:
	var squad := _squad()
	assert_bool(squad.add(A)).is_false()
	assert_int(squad.get_size()).is_equal(3)
	assert_int(squad.get_leader()).is_equal(A)
	assert_array(squad.get_members()).contains_exactly([A, B, C])
	squad.notify_destroyed(A)
	assert_int(squad.get_leader()).is_equal(B)
	assert_array(log).contains(["added %d" % A, "removed %d" % A, "leader %d" % B])
	assert_bool(squad.contains(A)).is_false()


func test_leader_succession_skips_members_that_are_down() -> void:
	var squad := _squad()
	squad.set_alive(B, false)
	squad.remove(A)
	assert_int(squad.get_leader()).is_equal(C)
	assert_bool(squad.add(B)).is_false()


func test_despawn_event_removes_the_member() -> void:
	var squad := _squad()
	var channel := EventChannel.new()
	assert_bool(squad.bind_entity_events(channel)).is_true()
	channel.emit(GameEvent.create(GameEvents.ENTITY_DESPAWNED, A))
	assert_bool(squad.contains(A)).is_false()
	assert_int(squad.get_leader()).is_equal(B)
	assert_array(squad.get_members()).contains_exactly([B, C])
	squad.unbind_entity_events()
	channel.emit(GameEvent.create(GameEvents.ENTITY_DESPAWNED, B))
	assert_bool(squad.contains(B)).is_true()


func test_attack_order_reaches_live_members_only() -> void:
	var squad := _squad()
	squad.set_alive(C, false)
	var received: Array[int] = []
	squad.attack_requested.connect(func(m: int, t: int) -> void:
		assert_int(t).is_equal(ENEMY)
		received.append(m))
	assert_int(squad.issue_attack(ENEMY)).is_equal(2)
	assert_array(received).contains_exactly([A, B])
	assert_array(log).contains(["attack 2"])


func test_set_alive_works_without_configure() -> void:
	var squad := SquadBridge.new()
	for id in [A, B]:
		squad.add(id)
	squad.set_alive(B, false)
	var received: Array[int] = []
	squad.attack_requested.connect(func(m: int, t: int) -> void: received.append(m))
	assert_int(squad.issue_attack(ENEMY)).is_equal(1)
	assert_array(received).contains_exactly([A])


func test_move_order_uses_slots_and_anchor_fallback() -> void:
	var squad := _squad()
	var moves := {}
	squad.move_requested.connect(func(m: int, d: Vector2) -> void: moves[m] = d)
	var positions := {A: Vector2(0, 1), B: Vector2(10, 1), C: Vector2(50, 50)}
	var slots := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	assert_int(squad.issue_move(Vector2(5, 5), slots, positions)).is_equal(3)
	assert_vector(moves[A]).is_equal(Vector2(0, 0))
	assert_vector(moves[B]).is_equal(Vector2(10, 0))
	assert_vector(moves[C]).is_equal(Vector2(5, 5))


func _ability(cooldown := 2.0, rule := 0) -> AbilityBridge:
	var definition := AbilityDefinition.new()
	definition.Id = "bolt"
	definition.CooldownSeconds = cooldown
	definition.Range = 10.0
	definition.TargetRule = rule
	definition.EffectId = "hit"
	definition.Amount = 3
	var library := AbilityLibraryBridge.new()
	library.register_effect("hit")
	library.effect_requested.connect(func(effect: String, ab: String, caster: int, target: int, amount: int,
			_damage_type: int) -> void:
		log.append("hit %s %d %d" % [effect, target, amount]))
	var ability := AbilityBridge.new()
	assert_bool(ability.configure(definition, library)).is_true()
	return ability


func _state(id: int) -> Dictionary:
	if id == ENEMY:
		return {"ground": Vector2(3, 4), "team": 1, "alive": true}
	return {}


func test_ability_runs_effect_then_cools_down() -> void:
	var ability := _ability()
	var used := []
	ability.ability_used.connect(func(c: int, t: int, a: String) -> void: used.append(a))
	assert_str(ability.try_use(A, Vector2.ZERO, 0, ENEMY, _state(ENEMY))).is_empty()
	assert_array(log).contains(["hit hit %d 3" % ENEMY])
	assert_array(used).contains_exactly(["bolt"])
	assert_str(ability.try_use(A, Vector2.ZERO, 0, ENEMY, _state(ENEMY))).is_equal("on_cooldown")
	ability.tick(2.0)
	assert_str(ability.try_use(A, Vector2.ZERO, 0, ENEMY, _state(ENEMY))).is_empty()


func test_ability_refusals_do_not_start_cooldown() -> void:
	var ability := _ability()
	var failed: Array[String] = []
	ability.ability_failed.connect(func(c: int, t: int, a: String, reason: String) -> void: failed.append(reason))
	assert_str(ability.try_use(A, Vector2.ZERO, 0, B, _state(B))).is_equal("target_missing")
	assert_str(ability.try_use(A, Vector2.ZERO, 1, ENEMY, _state(ENEMY))).is_equal("invalid_target")
	assert_str(ability.try_use(A, Vector2(100, 0), 0, ENEMY, _state(ENEMY))).is_equal("out_of_range")
	assert_float(ability.get_cooldown_remaining()).is_equal(0.0)
	assert_array(failed).contains_exactly(["target_missing", "invalid_target", "out_of_range"])


func test_unknown_effect_is_not_configured() -> void:
	var definition := AbilityDefinition.new()
	definition.EffectId = "nope"
	var ability := AbilityBridge.new()
	assert_bool(ability.configure(definition, AbilityLibraryBridge.new())).is_false()
	assert_str(ability.try_use(A, Vector2.ZERO, 0, ENEMY, _state(ENEMY))).is_equal("not_configured")
