extends GdUnitTestSuite
## #211: feature components work on a plain Node2D host that meets the minimal entity contract.

class Host2D extends Node2D:
	var entity_id: int = EntityId.INVALID
	var team: int = 0


var channel: EventChannel
var events: Array[GameEvent] = []


func before_test() -> void:
	events.clear()
	channel = EventChannel.new()
	channel.warn_without_listeners = false
	channel.subscribe(func(event: GameEvent) -> void: events.append(event))


func _host(id: int, team: int, pos: Vector2) -> Host2D:
	var host := Host2D.new()
	host.entity_id = id
	host.team = team
	host.position = pos
	var components := Node.new()
	components.name = "Components"
	host.add_child(components)
	auto_free(host)
	return host


func _attach(host: Node, component: Node) -> Node:
	host.get_node("Components").add_child(component)
	component.owner = host
	return component


## Enters the tree last so components are ready with their owner set.
func _enter(hosts: Array) -> void:
	for host: Node in hosts:
		add_child(host)


func test_is_entity_checks_the_contract() -> void:
	assert_bool(BaseComponent.is_entity(auto_free(Host2D.new()))).is_true()
	assert_bool(BaseComponent.is_entity(auto_free(Node2D.new()))).is_false()
	assert_bool(BaseComponent.is_entity(null)).is_false()


func test_damageable_and_attack_work_on_node2d() -> void:
	var attacker := _host(EntityId.pack(1, 1), 0, Vector2.ZERO)
	var victim := _host(EntityId.pack(2, 1), 1, Vector2(3, 0))
	var damageable := DamageableComponent.new()
	damageable.max_health = 20
	damageable.event_channel = channel
	_attach(victim, damageable)
	var attack := AttackComponent.new()
	attack.attack_range = 5.0
	attack.damage = 8
	_attach(attacker, attack)
	_enter([attacker, victim])
	assert_str(attack.check_target(victim)).is_empty()
	assert_int(attack.try_attack(victim)).is_equal(8)
	assert_int(damageable.current_health).is_equal(12)
	assert_int(events.size()).is_equal(1)
	assert_int(events[0].subject).is_equal(victim.entity_id)
	assert_int(events[0].other).is_equal(attacker.entity_id)


func test_attack_out_of_range_on_node2d() -> void:
	var attacker := _host(EntityId.pack(1, 1), 0, Vector2.ZERO)
	var victim := _host(EntityId.pack(2, 1), 1, Vector2(30, 0))
	_attach(victim, DamageableComponent.new())
	var attack := AttackComponent.new()
	attack.attack_range = 5.0
	_attach(attacker, attack)
	_enter([attacker, victim])
	assert_str(attack.check_target(victim)).is_equal("out_of_range")


var sources: Array[int] = []


func _sink(target: int, amount: int, source: int, _damage_type: StringName) -> int:
	sources.append(source)
	return amount


func test_projectile_attack_publishes_node2d_source() -> void:
	var host := _host(EntityId.pack(1, 1), 0, Vector2.ZERO)
	var attack := ProjectileAttackComponent.new()
	var data := ProjectileData.new()
	data.motion = ProjectileData.Motion.INSTANT
	data.damage = 4
	attack.projectile = data
	_attach(host, attack)
	_enter([host])
	var simulation := ProjectileSimulationBridge.new()
	var target := EntityId.pack(2, 1)
	simulation.set_targets(PackedInt64Array([target]), PackedVector3Array([Vector3(1, 0, 0)]), PackedInt32Array())
	simulation.set_damage_sink(_sink)
	assert_bool(attack.launch(simulation, target)).is_true()
	simulation.step(0.1)
	assert_array(sources).contains_exactly([host.entity_id])


func test_collectable_uses_node2d_host_id() -> void:
	var host := _host(EntityId.pack(7, 1), 0, Vector2.ZERO)
	var collectable := CollectableComponent.new()
	collectable.resource_amount = 10
	_attach(host, collectable)
	_enter([host])
	assert_int(collectable.get_node_id()).is_equal(host.entity_id)
	assert_int(collectable.collect(4)).is_equal(4)


func test_production_uses_node2d_host_id() -> void:
	var host := _host(EntityId.pack(5, 1), 0, Vector2.ZERO)
	var production := ProductionComponent.new()
	production.channel = channel
	_attach(host, production)
	_enter([host])
	var scene := PackedScene.new()
	var root := Node.new()
	scene.pack(root)
	root.free()
	assert_bool(production.request(scene, 1.0)).is_true()
	assert_int(events.size()).is_greater(0)
	assert_int(events[0].subject).is_equal(host.entity_id)
