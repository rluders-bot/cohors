extends GdUnitTestSuite
## #339: an AttackComponent with a stance acquires on its own through a TargetAcquisitionFeed. Two 3D node units:
## an idle aggressive unit engages an enemy that walks into range, chases it within its leash (host-driven, through
## acquisition_move_requested), returns fire when hit, and a passive unit (the default) never acquires.

var registry: EntityRegistry
var feed: TargetAcquisitionFeed
var guard: UnitEntity
var guard_attack: MeleeAttackComponent
var enemy: UnitEntity
var enemy_attack: MeleeAttackComponent
var entities: Array = []
var tick := 0


func _make_unit(team: int, pos: Vector3) -> UnitEntity:
	var unit := UnitEntity.new()
	unit.team = team
	var components := Node.new()
	components.name = "Components"
	unit.add_child(components)
	unit.position = pos
	var health := DamageableComponent.new()
	health.max_health = 100
	components.add_child(health)
	health.owner = unit
	return unit


func _add_attack(unit: UnitEntity, stance: int) -> MeleeAttackComponent:
	var attack := MeleeAttackComponent.new()
	attack.attack_range = 2.0
	attack.damage = 5
	attack.cooldown = 1.0
	attack.stance = stance
	attack.acquisition_radius = 6.0
	attack.leash = 3.0
	attack.defensive_leash = 2.0
	unit.get_node("Components").add_child(attack)
	attack.owner = unit
	return attack


func before_test() -> void:
	tick = 0
	registry = auto_free(EntityRegistry.new())
	add_child(registry)
	feed = TargetAcquisitionFeed.new()
	feed.reveal_all()
	feed.bridge.scan_interval = 1
	guard = _make_unit(0, Vector3.ZERO)
	guard_attack = _add_attack(guard, UnitStances.Stance.AGGRESSIVE)
	enemy = _make_unit(1, Vector3(20, 0, 0))
	enemy_attack = _add_attack(enemy, UnitStances.Stance.PASSIVE)
	add_child(guard)
	add_child(enemy)
	guard_attack.acquisition = feed
	enemy_attack.acquisition = feed
	entities = [guard, enemy]


func after_test() -> void:
	for node: Node in [guard, enemy]:
		if is_instance_valid(node):
			node.free()


func _step(times := 1) -> void:
	for i in times:
		feed.step(entities, tick)
		guard_attack.tick(1.0 / 30.0)
		enemy_attack.tick(1.0 / 30.0)
		tick += 1


func _health(unit: UnitEntity) -> int:
	return (BaseComponent.find_on(unit, DamageableComponent) as DamageableComponent).current_health


func test_an_idle_aggressive_unit_engages_an_enemy_that_walks_into_range() -> void:
	var acquired: Array = []
	var moves: Array = []
	var stops := [0]
	guard_attack.target_acquired.connect(func(target: Node) -> void: acquired.append(target))
	guard_attack.acquisition_move_requested.connect(func(ground: Vector2, target: Node) -> void: moves.append([ground, target]))
	guard_attack.acquisition_stopped.connect(func() -> void: stops[0] += 1)
	# Far away: nothing to do.
	_step(5)
	assert_array(acquired).is_empty()
	assert_int(_health(enemy)).is_equal(100)
	# The enemy walks into the acquisition radius (5 m): the guard acquires it and asks to chase.
	enemy.position = Vector3(5, 0, 0)
	_step()
	assert_array(acquired).contains_exactly([enemy])
	assert_object(guard_attack.get_acquired_target()).is_same(enemy)
	assert_int(moves.size()).is_equal(1)
	assert_vector(moves[0][0]).is_equal(Vector2(5, 0))
	assert_object(moves[0][1]).is_same(enemy)
	assert_int(_health(enemy)).is_equal(100)
	# Still chasing the same target: no new move request each tick.
	_step(3)
	assert_int(moves.size()).is_equal(1)
	# It walks into weapon range: the guard stops and strikes, once per cooldown.
	enemy.position = Vector3(1.5, 0, 0)
	_step()
	assert_int(stops[0]).is_equal(1)
	assert_int(_health(enemy)).is_equal(95)
	_step(28)
	assert_int(_health(enemy)).is_equal(95)
	_step(3)
	assert_int(_health(enemy)).is_equal(90)


func test_a_dropped_chase_returns_to_the_anchor() -> void:
	var moves: Array = []
	guard_attack.acquisition_move_requested.connect(func(ground: Vector2, target: Node) -> void: moves.append([ground, target]))
	enemy.position = Vector3(4, 0, 0)
	_step()
	assert_object(guard_attack.get_acquired_target()).is_same(enemy)
	# The host moved the guard toward the enemy; the enemy runs past leash + range (5 m) from the anchor.
	guard.position = Vector3(2, 0, 0)
	enemy.position = Vector3(9, 0, 0)
	_step()
	assert_object(guard_attack.get_acquired_target()).is_null()
	assert_vector(moves[-1][0]).is_equal(Vector2.ZERO)
	assert_object(moves[-1][1]).is_null()


func test_passive_is_the_default_and_never_acquires() -> void:
	assert_int((auto_free(MeleeAttackComponent.new()) as MeleeAttackComponent).stance).is_equal(UnitStances.Stance.PASSIVE)
	enemy.position = Vector3(1, 0, 0)
	guard_attack.stance = UnitStances.Stance.PASSIVE
	_step(10)
	assert_object(guard_attack.get_acquired_target()).is_null()
	assert_int(_health(enemy)).is_equal(100)
	assert_int(feed.bridge.unit_count).is_equal(0)


func test_a_hit_unit_with_a_stance_returns_fire() -> void:
	# The guard is passive with a long reach and attacks by hand (an order); the defensive enemy scans only its
	# 2 m weapon range, so only the hit makes it engage (3.5 m is within defensive leash 2 + range 2).
	guard_attack.stance = UnitStances.Stance.PASSIVE
	guard_attack.attack_range = 3.5
	enemy_attack.stance = UnitStances.Stance.DEFENSIVE
	enemy.position = Vector3(3.5, 0, 0)
	var moves: Array = []
	enemy_attack.acquisition_move_requested.connect(func(ground: Vector2, target: Node) -> void: moves.append([ground, target]))
	_step(3)
	assert_object(enemy_attack.get_acquired_target()).is_null()
	assert_int(guard_attack.try_attack(enemy)).is_equal(5)
	_step()
	assert_object(enemy_attack.get_acquired_target()).is_same(guard)
	assert_array(moves).contains_exactly([[Vector2.ZERO, guard]])
