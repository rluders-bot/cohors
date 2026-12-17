extends GdUnitTestSuite
## M6-02: AttackComponent / MeleeAttackComponent delegate to the C# attack rules (C-16).

var attacker: UnitEntity
var melee: MeleeAttackComponent
var victim: UnitEntity
var victim_health: DamageableComponent
var channel: EventChannel
var events: Array[GameEvent] = []
var failures: Array[String] = []
var landed: Array[int] = []


func _make_unit(team: int, pos: Vector3) -> UnitEntity:
	var unit := UnitEntity.new()
	unit.team = team
	var components := Node.new()
	components.name = "Components"
	unit.add_child(components)
	unit.position = pos
	return unit


func _add(unit: UnitEntity, component: Node) -> Node:
	unit.get_node("Components").add_child(component)
	component.owner = unit
	return component


func before_test() -> void:
	events.clear()
	failures.clear()
	landed.clear()
	attacker = _make_unit(0, Vector3.ZERO)
	melee = MeleeAttackComponent.new()
	melee.attack_range = 5.0
	melee.damage = 4
	melee.cooldown = 1.0
	channel = EventChannel.new()
	channel.warn_without_listeners = false
	channel.subscribe(func(event: GameEvent) -> void: events.append(event))
	melee.event_channel = channel
	melee.attack_failed.connect(func(reason: String) -> void: failures.append(reason))
	melee.applied_damage.connect(func(amount: int) -> void: landed.append(amount))
	_add(attacker, melee)
	add_child(attacker)
	victim = _make_unit(1, Vector3(3, 0, 4))  # exactly 5 away on the (x, z) plane
	victim_health = DamageableComponent.new()
	victim_health.max_health = 10
	_add(victim, victim_health)
	add_child(victim)


func after_test() -> void:
	attacker.free()
	if is_instance_valid(victim):
		victim.free()


func test_in_range_attack_damages_once_per_cooldown() -> void:
	assert_int(melee.attack(victim)).is_equal(4)
	assert_int(melee.attack(victim)).is_equal(0)
	assert_array(failures).is_equal(["on_cooldown"])
	melee.tick(1.0)
	assert_int(melee.attack(victim)).is_equal(4)
	assert_int(victim_health.current_health).is_equal(2)
	assert_array(landed).is_equal([4, 4])


func test_range_boundary_is_inclusive() -> void:
	assert_bool(melee.target_in_range(victim)).is_true()  # the old owner.distance_squared_to call failed here
	victim.position = Vector3(3, 0, 4.01)
	assert_bool(melee.target_in_range(victim)).is_false()


func test_out_of_range_reports_reason_and_order_failed() -> void:
	victim.position = Vector3(30, 0, 0)
	assert_int(melee.attack(victim)).is_equal(0)
	assert_array(failures).is_equal(["out_of_range"])
	assert_int(victim_health.current_health).is_equal(10)
	assert_int(events.size()).is_equal(1)
	assert_str(events[0].name).is_equal(GameEvents.ORDER_FAILED)
	assert_str(events[0].payload["reason"]).is_equal("out_of_range")


func test_friendly_and_dead_targets_are_rejected() -> void:
	victim.team = 0
	assert_str(melee.check_target(victim)).is_equal("target_friendly")
	victim.team = 1
	victim_health.apply_damage(100)
	assert_str(melee.check_target(victim)).is_equal("target_dead")
	assert_str(melee.check_target(null)).is_equal("no_target")


func test_shared_attack_target_sees_target_move_and_die() -> void:
	var shared := AttackTarget.new()
	shared.target = victim
	var projectile_a := shared  # a second holder is the same reference, not a copy
	victim.position = Vector3(1, 0, 1)
	assert_vector(projectile_a.get_target_position()).is_equal(Vector3(1, 0, 1))
	assert_str(melee.check_attack_target(shared)).is_equal("")
	if is_instance_valid(victim):
		victim.free()
	victim = null
	assert_bool(projectile_a.has_target()).is_false()
	assert_str(melee.check_attack_target(shared)).is_equal("no_target")
