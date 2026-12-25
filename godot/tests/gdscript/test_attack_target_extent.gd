extends GdUnitTestSuite
## #380: attack range is measured to the nearest point of a target's extent (TargetExtents: `target_radius` for
## units, `target_size` for footprints), in 3D and 2D, by AttackComponent, TargetAcquisitionFeed and the line of
## fire; AttackTarget holds any BaseEntity, buildings included.

class Host2D extends Node2D:
	var entity_id: int = EntityId.INVALID
	var team: int = 0
	var target_radius := 0.0
	var target_size := Vector2.ZERO


var registry: EntityRegistry
var attacker: UnitEntity
var melee: MeleeAttackComponent
var building: BuildingEntity
var building_health: DamageableComponent


func _components(entity: Node) -> Node:
	var components := Node.new()
	components.name = "Components"
	entity.add_child(components)
	return components


func _attach(entity: Node, component: Node) -> Node:
	entity.get_node("Components").add_child(component)
	component.owner = entity
	return component


func before_test() -> void:
	registry = auto_free(EntityRegistry.new())
	add_child(registry)
	attacker = UnitEntity.new()
	attacker.team = 0
	_components(attacker)
	attacker.position = Vector3(7.5, 0, 0)
	melee = MeleeAttackComponent.new()
	melee.attack_range = 1.5
	melee.damage = 4
	melee.cooldown = 1.0
	_attach(attacker, melee)
	var attacker_health := DamageableComponent.new()
	attacker_health.max_health = 10
	_attach(attacker, attacker_health)
	# A building four cells wide: its wall is at x = 8, its centre 2.5 m behind the wall from the attacker.
	building = BuildingEntity.new()
	building.team = 1
	building.position = Vector3(10, 0, 0)
	building.target_size = Vector2(4, 4)
	_components(building)
	building_health = DamageableComponent.new()
	building_health.max_health = 20
	_attach(building, building_health)
	add_child(attacker)
	add_child(building)


func after_test() -> void:
	for node: Node in [attacker, building]:
		if is_instance_valid(node):
			node.free()


func test_extents_are_read_from_the_entity() -> void:
	assert_vector(TargetExtents.size_of(building)).is_equal(Vector2(4, 4))
	assert_float(TargetExtents.radius_of(building)).is_equal(0.0)
	attacker.target_radius = 0.5
	assert_float(TargetExtents.radius_of(attacker)).is_equal(0.5)
	assert_float(TargetExtents.radius_of(auto_free(Node3D.new()))).is_equal(0.0)
	assert_vector(TargetExtents.size_of(null)).is_equal(Vector2.ZERO)


func test_melee_beside_a_wall_reaches_the_building_in_3d() -> void:
	assert_str(melee.check_target(building)).is_empty()
	assert_bool(melee.target_in_range(building)).is_true()
	assert_int(melee.attack(building)).is_equal(4)
	assert_int(building_health.current_health).is_equal(16)


func test_without_an_extent_range_is_measured_to_the_origin() -> void:
	building.target_size = Vector2.ZERO
	assert_str(melee.check_target(building)).is_equal("out_of_range")
	assert_bool(melee.target_in_range(building)).is_false()
	attacker.position = Vector3(8.5, 0, 0)  # exactly 1.5 from the origin
	assert_str(melee.check_target(building)).is_empty()


func test_rectangle_faces_and_corners_in_3d() -> void:
	# Face: 1.5 from the wall at x = 8 is in range (edge inclusive), a little more is not.
	attacker.position = Vector3(6.5, 0, 0)
	assert_str(melee.check_target(building)).is_empty()
	attacker.position = Vector3(6.49, 0, 0)
	assert_str(melee.check_target(building)).is_equal("out_of_range")
	# The far side (z) uses the depth: the wall at z = 2.
	attacker.position = Vector3(10, 0, 3.5)
	assert_str(melee.check_target(building)).is_empty()
	# Corner (8, -2): sqrt(1 + 1) is in range, sqrt(1 + 1.44) is not.
	attacker.position = Vector3(7, 0, -3)
	assert_str(melee.check_target(building)).is_empty()
	attacker.position = Vector3(7, 0, -3.2)
	assert_str(melee.check_target(building)).is_equal("out_of_range")
	# Inside the footprint the distance is 0.
	attacker.position = Vector3(10, 0, 1)
	assert_str(melee.check_target(building)).is_empty()


func test_circle_extent_in_2d() -> void:
	var host_attacker: Host2D = auto_free(Host2D.new())
	host_attacker.entity_id = EntityId.pack(90, 1)
	_components(host_attacker)
	var attack := AttackComponent.new()
	attack.attack_range = 5.0
	_attach(host_attacker, attack)
	var victim: Host2D = auto_free(Host2D.new())
	victim.entity_id = EntityId.pack(91, 1)
	victim.team = 1
	victim.position = Vector2(8, 0)
	_components(victim)
	_attach(victim, DamageableComponent.new())
	add_child(host_attacker)
	add_child(victim)
	assert_str(attack.check_target(victim)).is_equal("out_of_range")
	victim.target_radius = 3.0
	assert_str(attack.check_target(victim)).is_empty()
	victim.position = Vector2(8, 0.5)  # the circle's edge is now a little more than 5 away
	assert_str(attack.check_target(victim)).is_equal("out_of_range")
	# A rectangle in 2D uses (x, y).
	victim.target_radius = 0.0
	victim.position = Vector2(0, 8)
	victim.target_size = Vector2(1, 6)
	assert_str(attack.check_target(victim)).is_empty()
	victim.target_size = Vector2(6, 1)
	assert_str(attack.check_target(victim)).is_equal("out_of_range")


func test_attack_target_holds_a_building() -> void:
	var shared := AttackTarget.new()
	shared.target = building
	assert_bool(shared.has_target()).is_true()
	assert_int(shared.target_type).is_equal(AttackTarget.TARGET_TYPE.ENTITY)
	assert_object(shared.get_target_entity()).is_same(building)
	assert_object(shared.get_target_unit()).is_null()
	assert_vector(shared.get_target_position()).is_equal(Vector3(10, 0, 0))
	assert_str(melee.check_attack_target(shared)).is_empty()
	shared.target = attacker
	assert_object(shared.get_target_unit()).is_same(attacker)
	assert_object(shared.get_target_entity()).is_same(attacker)
	shared.target = auto_free(Node3D.new())  # not an entity: no target
	assert_bool(shared.has_target()).is_false()
	shared.target = building
	building.free()
	assert_bool(shared.has_target()).is_false()
	assert_object(shared.get_target_entity()).is_null()
	assert_str(melee.check_attack_target(shared)).is_equal("no_target")


func test_projectile_launch_at_a_building_handle_uses_its_id() -> void:
	var ranged := ProjectileAttackComponent.new()
	ranged.attack_range = 1.5
	ranged.projectile = ProjectileData.new()
	_attach(attacker, ranged)
	var shared := AttackTarget.new()
	shared.target = building
	var launched: Array[int] = []
	ranged.projectile_launched.connect(func(id: int) -> void: launched.append(id))
	var simulation := ProjectileSimulationBridge.new()
	assert_bool(EntityId.is_valid(building.entity_id)).is_true()
	assert_bool(ranged.launch(simulation, EntityId.INVALID, shared)).is_true()
	assert_int(launched.size()).is_equal(1)


func test_a_building_does_not_block_shots_at_itself() -> void:
	attacker.position = Vector3(0.5, 0, 5.5)
	melee.attack_range = 20.0
	melee.requires_line_of_fire = true
	building.position = Vector3(10, 0, 5.5)
	var walls := LineOfFireBridge.new()
	walls.configure(16, 16, Vector2.ZERO, 1.0)
	for x in range(8, 12):  # the building's own cells, 3 m tall
		for z in range(4, 8):
			walls.set_occluder(x, z, 3.0)
	walls.commit()
	melee.line_of_fire_geometry = walls
	assert_str(melee.check_target(building)).is_empty()
	building.target_size = Vector2.ZERO  # aimed at the centre, the shot crosses the walls
	assert_str(melee.check_target(building)).is_equal("line_of_fire_blocked")


func test_a_holding_unit_acquires_a_building_by_its_edge() -> void:
	var feed := TargetAcquisitionFeed.new()
	feed.reveal_all()
	feed.bridge.scan_interval = 1
	melee.stance = UnitStances.Stance.HOLD
	melee.acquisition = feed
	var acquired: Array[Node] = []
	melee.target_acquired.connect(func(target: Node) -> void: acquired.append(target))
	feed.step([attacker, building], 0)
	assert_array(acquired).contains_exactly([building])
	assert_int(building_health.current_health).is_equal(16)
	# Without the footprint the building's centre is out of the hold stance's reach.
	building.target_size = Vector2.ZERO
	feed.step([attacker, building], 1)
	assert_object(melee.get_acquired_target()).is_null()
	melee.acquisition = null
