extends GdUnitTestSuite
## #387: VisionManager, AttackComponent and ProductionComponent step themselves only while `auto_step` is on
## (the MovementSystem rule). Off, nothing advances by itself and a game's own fixed tick calls the public step
## (step_backend, tick, advance); N manual steps equal N automatic ones.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const DRIVER_SCRIPT := "res://addons/cohors/dotnet/Simulation/Hosting/SimulationDriver.cs"
const FRAMES := 5

class Unit extends BaseEntity:
	pass

class Host extends Node3D:
	var entity_id: int = EntityId.pack(7, 1)

var _roots: Array[Node] = []


func after_test() -> void:
	for root in _roots:
		if is_instance_valid(root):
			root.free()
	_roots.clear()


func _physics_step() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# --- VisionManager -------------------------------------------------------------------------------------------

## One vision world: a registry, the manager and two units, the enemy in the viewer's sight.
func _vision_world(auto: bool) -> VisionManager:
	var root := Node.new()
	_roots.append(root)
	add_child(root)
	root.add_child(EntityRegistry.new())
	var manager: VisionManager = load(MANAGER_SCENE).instantiate()
	manager.fog_size = Vector2i(20, 20)
	manager.auto_step = auto
	root.add_child(manager)
	for entry: Array in [[0, Vector3(5.5, 0, 5.5), 4], [1, Vector3(7.5, 0, 5.5), 0]]:
		var unit := Unit.new()
		unit.team = entry[0]
		unit.sight_range = entry[2]
		unit.position = entry[1]
		root.add_child(unit)
	return manager


func _enemy_of(manager: VisionManager) -> int:
	for child in manager.get_parent().get_children():
		if child is Unit and (child as Unit).team == 1:
			return (child as Unit).entity_id
	return EntityId.INVALID


func test_vision_steps_itself_by_default() -> void:
	var manager := _vision_world(true)
	assert_bool((auto_free(VisionManager.new()) as VisionManager).auto_step).is_true()
	var before := manager.get_tick()
	await _frames(FRAMES)
	assert_int(manager.get_tick()).is_greater(before)


func test_vision_with_auto_step_off_does_not_advance_by_itself() -> void:
	var manager := _vision_world(false)
	await _frames(FRAMES)
	assert_int(manager.get_tick()).is_equal(0)
	assert_bool(manager.is_entity_visible(_enemy_of(manager))).is_false()
	manager.step_backend()
	assert_int(manager.get_tick()).is_equal(1)
	assert_bool(manager.is_entity_visible(_enemy_of(manager))).is_true()


func test_vision_manual_steps_match_automatic_steps() -> void:
	var automatic := _vision_world(true)
	var start := automatic.get_tick()
	await _frames(FRAMES)
	automatic.auto_step = false
	var steps := automatic.get_tick() - start
	var visible := automatic.is_entity_visible(_enemy_of(automatic))
	var fog := automatic.get_fog_image().get_data()
	# One world at a time: the EntityRegistry lookup is per tree.
	var root := automatic.get_parent()
	remove_child(root)
	root.free()
	var manual := _vision_world(false)
	for i in steps:
		manual.step_backend()
	assert_int(steps).is_greater(0)
	assert_bool(visible).is_true()
	assert_bool(manual.is_entity_visible(_enemy_of(manual))).is_equal(visible)
	assert_array(manual.get_fog_image().get_data()).is_equal(fog)


# --- AttackComponent -----------------------------------------------------------------------------------------

func _unit(team: int, at: Vector3, component: Node) -> UnitEntity:
	var unit: UnitEntity = auto_free(UnitEntity.new())
	unit.team = team
	unit.position = at
	var components := Node.new()
	components.name = "Components"
	unit.add_child(components)
	components.add_child(component)
	component.owner = unit
	add_child(unit)
	return unit


func _attacker(auto: bool) -> AttackComponent:
	var attack := AttackComponent.new()
	attack.attack_range = 5.0
	attack.damage = 1
	attack.cooldown = 10.0
	attack.auto_step = auto
	_unit(0, Vector3.ZERO, attack)
	return attack


## Starts the cooldown with one real attack on an enemy in range.
func _start_cooldown(attack: AttackComponent) -> void:
	var health := DamageableComponent.new()
	health.max_health = 100
	var victim := _unit(1, Vector3(1, 0, 0), health)
	assert_int(attack.try_attack(victim)).is_equal(1)
	assert_float(attack.get_cooldown_remaining()).is_equal(10.0)


func test_attack_cooldown_advances_by_itself_by_default() -> void:
	var attack := _attacker(true)
	assert_bool((auto_free(AttackComponent.new()) as AttackComponent).auto_step).is_true()
	_start_cooldown(attack)
	await _frames(FRAMES)
	assert_float(attack.get_cooldown_remaining()).is_less(10.0)


func test_attack_with_auto_step_off_does_not_advance_by_itself() -> void:
	var attack := _attacker(false)
	_start_cooldown(attack)
	await _frames(FRAMES)
	await get_tree().process_frame
	assert_float(attack.get_cooldown_remaining()).is_equal(10.0)
	attack.tick(1.0)
	assert_float(attack.get_cooldown_remaining()).is_equal_approx(9.0, 0.0001)


func test_attack_cooldown_follows_the_physics_step_not_the_frame() -> void:
	var automatic := _attacker(true)
	var manual := _attacker(false)
	_start_cooldown(automatic)
	_start_cooldown(manual)
	await _frames(FRAMES)
	automatic.auto_step = false
	# Every automatic step is one physics step, so the cooldown is a whole number of them.
	var steps := roundi((10.0 - automatic.get_cooldown_remaining()) / _physics_step())
	assert_int(steps).is_greater(0)
	for i in steps:
		manual.tick(_physics_step())
	assert_float(manual.get_cooldown_remaining()).is_equal_approx(automatic.get_cooldown_remaining(), 0.0001)


# --- ProductionComponent -------------------------------------------------------------------------------------

func _producer(auto: bool) -> ProductionComponent:
	var host: Host = auto_free(Host.new())
	var production := ProductionComponent.new()
	production.auto_step = auto
	host.add_child(production)
	production.owner = host
	add_child(host)
	assert_bool(production.request(PackedScene.new(), 100.0)).is_true()
	return production


func test_production_advances_by_itself_by_default() -> void:
	var production := _producer(true)
	assert_bool((auto_free(ProductionComponent.new()) as ProductionComponent).auto_step).is_true()
	await _frames(FRAMES)
	assert_float(production.get_progress()).is_greater(0.0)


func test_production_with_auto_step_off_does_not_advance_by_itself() -> void:
	var production := _producer(false)
	await _frames(FRAMES)
	assert_float(production.get_progress()).is_equal(0.0)
	production.advance(10.0)
	assert_float(production.get_progress()).is_equal_approx(0.1, 0.0001)


func test_production_manual_steps_match_automatic_steps() -> void:
	var automatic := _producer(true)
	var manual := _producer(false)
	await _frames(FRAMES)
	automatic.auto_step = false
	var steps := roundi(automatic.get_progress() * 100.0 / _physics_step())
	assert_int(steps).is_greater(0)
	for i in steps:
		manual.advance(_physics_step())
	assert_float(manual.get_progress()).is_equal_approx(automatic.get_progress(), 0.0001)


func test_production_following_a_driver_never_advances_twice() -> void:
	var production := _producer(true)
	var driver: Node = auto_free(load(DRIVER_SCRIPT).new())
	add_child(driver)
	driver.set("Paused", true)  # only the emitted ticks below step it
	production.follow_simulation(driver)
	production.set_physics_process(true)  # the node's own processing on does not add a second advance
	await _frames(FRAMES)
	assert_float(production.get_progress()).is_equal(0.0)
	driver.emit_signal(&"stepped", 1, 3, 0)
	assert_float(production.get_progress()).is_equal_approx(3.0 * float(driver.get_step_seconds()) / 100.0, 0.0001)
	production.unfollow_simulation()
	var followed := production.get_progress()
	await _frames(FRAMES)
	assert_float(production.get_progress()).is_greater(followed)


func test_production_with_auto_step_off_ignores_the_driver() -> void:
	var production := _producer(false)
	var driver: Node = auto_free(load(DRIVER_SCRIPT).new())
	add_child(driver)
	driver.set("Paused", true)
	production.follow_simulation(driver)
	driver.emit_signal(&"stepped", 1, 3, 0)
	assert_float(production.get_progress()).is_equal(0.0)
