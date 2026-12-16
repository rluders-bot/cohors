extends GdUnitTestSuite
## M3-07: FormationAssignment and formation MOVE orders through the CommandManager queue (C-11, C-06,
## E-03), in 2D and 3D.


class Recipient3D extends BaseEntity:
	var received: Array = []

	func _on_command_issued(command: String, target: Variant, context: Dictionary) -> void:
		received.append([command, target, context])


class Recipient2D extends Node2D:
	var team := 0
	var entity_id: int = EntityId.INVALID
	var received: Array = []

	func _on_command_issued(command: String, target: Variant, context: Dictionary) -> void:
		received.append([command, target, context])


const UNIT_PLANE_POSITIONS: Array[Vector2] = [Vector2(-4, 6), Vector2(-2, 6), Vector2(0, 6), Vector2(2, 6), Vector2(4, 6)]

var viewport: SubViewport
var camera: Camera3D
var registry: EntityRegistry
var manager: CommandManager
var selection: EventChannel
var orders: EventChannel
var order_log: Array[GameEvent] = []


func before_test() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	add_child(viewport)
	camera = Camera3D.new()
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 30.0, 20.0), Vector3.ZERO)
	registry = EntityRegistry.new()
	viewport.add_child(registry)
	selection = EventChannel.new()
	orders = EventChannel.new()
	order_log.clear()
	orders.subscribe(func(event: GameEvent) -> void: order_log.append(event))
	manager = CommandManager.new()
	manager.selection_events = selection
	manager.order_events = orders
	manager.set_process(false)
	viewport.add_child(manager)


func after_test() -> void:
	remove_child(viewport)
	viewport.free()


func _wedge(max_slots: int = 64) -> FormationLayout:
	var layout := FormationLayout.new()
	layout.kind = FormationLayout.Kind.WEDGE
	layout.spacing = 2.0
	layout.anchor = FormationLayout.Anchor.FRONT
	layout.max_slots = max_slots
	return layout


func _unit_3d(plane: Vector2, unit_team: int = 0) -> Recipient3D:
	var unit := Recipient3D.new()
	unit.team = unit_team
	unit.position = Vector3(plane.x, 0, plane.y)
	viewport.add_child(unit)
	return unit


func _unit_2d(plane: Vector2) -> Recipient2D:
	var unit := Recipient2D.new()
	unit.position = plane
	viewport.add_child(unit)
	unit.entity_id = registry.register(unit)
	return unit


func _group_3d() -> Array[int]:
	var ids: Array[int] = []
	for p in UNIT_PLANE_POSITIONS:
		ids.append(_unit_3d(p).entity_id)
	return ids


func _ground() -> void:
	var ground := StaticBody3D.new()
	ground.add_to_group("surface")
	ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	ground.add_child(shape)
	viewport.add_child(ground)


func _select(ids: Array[int]) -> void:
	selection.emit(GameEvent.create(GameEvents.SELECTION_CHANGED, EntityId.INVALID, EntityId.INVALID, null, {"selected": ids}))


func _reasons() -> Array:
	return order_log.filter(func(e: GameEvent) -> bool: return e.name == GameEvents.ORDER_FAILED).map(
		func(e: GameEvent) -> String: return e.payload["reason"])


## Slot targets relative to the anchor on the plane, in slot order.
func _relative(commands: Array[Command], anchor: Vector2) -> PackedVector2Array:
	var result := PackedVector2Array()
	for command in commands:
		var target: Variant = command.target_position
		var plane: Vector2 = Vector2(target.x, target.z) if target is Vector3 else target
		result.append(plane - anchor)
	return result


func test_a_wedge_order_gives_five_units_five_distinct_targets() -> void:
	_ground()
	var ids := _group_3d()
	await get_tree().physics_frame
	await get_tree().physics_frame
	manager.formation = _wedge()
	_select(ids)
	var anchor := Vector3(0, 0, -4)
	var commands := manager.issue_at(camera.unproject_position(anchor))
	# Five commands, one recipient each, together covering the selection once.
	assert_int(commands.size()).is_equal(5)
	var recipients: Array[int] = []
	var targets := {}
	for i in commands.size():
		var command := commands[i]
		assert_str(command.type).is_equal(Command.MOVE)
		assert_int(command.recipients.size()).is_equal(1)
		assert_int(command.payload["formation_slot"]).is_equal(i)
		assert_str(command.issuer["source"]).is_equal("player")
		recipients.append(command.recipients[0])
		targets[command.target_position] = true
	assert_array(recipients).contains_exactly_in_any_order(ids)
	assert_int(targets.size()).is_equal(5)
	# The targets form the wedge around the clicked point, facing away from the group (towards -Z).
	var picked: Vector3 = commands[0].target_position
	assert_float(Vector2(picked.x, picked.z).distance_to(Vector2(anchor.x, anchor.z))).is_less(0.1)
	var expected := _wedge().get_slots_2d(5)
	var relative := _relative(commands, Vector2(picked.x, picked.z))
	for i in 5:
		assert_vector(relative[i]).is_equal_approx(expected[i], Vector2(0.01, 0.01))
	# Each slot target reaches only its own unit.
	manager.dispatch()
	assert_int(order_log.size()).is_equal(5)
	for command in commands:
		var unit: Recipient3D = registry.resolve(command.recipients[0])
		assert_int(unit.received.size()).is_equal(1)
		assert_str(unit.received[0][0]).is_equal("move")
		assert_vector(unit.received[0][1]).is_equal(command.target_position)
		assert_int(unit.received[0][2]["formation_slot"]).is_equal(command.payload["formation_slot"])
	for event in order_log:
		assert_str(event.name).is_equal(GameEvents.ORDER_ISSUED)
		assert_int(event.payload["recipients"].size()).is_equal(1)


func test_a_group_larger_than_the_queue_capacity_moves_every_unit() -> void:
	_ground()
	var ids: Array[int] = []
	for i in 100:
		ids.append(_unit_3d(Vector2(-18 + (i % 10) * 4, 10 + (i / 10) * 2)).entity_id)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_int(manager.queue_capacity).is_less(ids.size())
	# The queue is one place short of full: the whole group order still fits in that place.
	for i in manager.queue_capacity - 1:
		manager.enqueue(Command.create(Command.MOVE, 0, [ids[0]] as Array[int], EntityId.INVALID, Vector3.ZERO))
	manager.formation = _wedge(128)
	_select(ids)
	var commands := manager.issue_at(camera.unproject_position(Vector3(0, 0, -20)))
	assert_int(commands.size()).is_equal(100)
	assert_int(manager.queue.size()).is_equal(manager.queue_capacity)
	assert_int(manager.queue.command_count()).is_equal(manager.queue_capacity - 1 + 100)
	assert_array(_reasons()).is_empty()
	# Sequences stay unique and in order across the batch.
	for i in commands.size():
		assert_int(commands[i].sequence).is_equal(manager.queue_capacity - 1 + i)
	# The queue is full now: the next group order is refused as a whole, each order with queue_full.
	assert_array(manager.issue_at(camera.unproject_position(Vector3(0, 0, -20)))).is_empty()
	assert_int(_reasons().size()).is_equal(100)
	for reason: String in _reasons():
		assert_str(reason).is_equal(CommandManager.REASON_QUEUE_FULL)
	for id in ids:
		(registry.resolve(id) as Recipient3D).received.clear()
	order_log.clear()
	manager.dispatch()
	assert_bool(manager.queue.is_empty()).is_true()
	assert_array(_reasons()).is_empty()
	# Every unit got exactly one slot order, its own (ids[0] also got the filler orders first).
	for command in commands:
		assert_int(command.recipients.size()).is_equal(1)
		var unit: Recipient3D = registry.resolve(command.recipients[0])
		var slot_orders := unit.received.filter(func(r: Array) -> bool: return r[2].has("formation_slot"))
		assert_int(slot_orders.size()).is_equal(1)
		assert_vector(slot_orders[0][1]).is_equal(command.target_position)
	var recipients := commands.map(func(c: Command) -> int: return c.recipients[0])
	assert_array(recipients).contains_exactly_in_any_order(ids)


func test_without_a_formation_a_group_move_stays_one_order() -> void:
	_ground()
	var ids := _group_3d()
	await get_tree().physics_frame
	await get_tree().physics_frame
	_select(ids)
	var commands := manager.issue_at(camera.unproject_position(Vector3(0, 0, -4)))
	assert_int(commands.size()).is_equal(1)
	assert_array(commands[0].recipients).contains_exactly(ids)


func test_a_formation_without_slots_is_refused_not_broadcast() -> void:
	_ground()
	var ids := _group_3d()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var broken := _wedge()
	broken.spacing = 0.0
	manager.formation = broken
	_select(ids)
	var commands := manager.issue_at(camera.unproject_position(Vector3(0, 0, -4)))
	assert_array(commands).is_empty()
	assert_bool(manager.queue.is_empty()).is_true()
	assert_array(_reasons()).contains_exactly([CommandManager.REASON_NO_FORMATION_SLOTS])
	var failed: GameEvent = order_log[0]
	assert_array(failed.payload["recipients"]).contains_exactly(ids)
	manager.dispatch()
	for id in ids:
		assert_int((registry.resolve(id) as Recipient3D).received.size()).is_equal(0)
	# With no live unit at all, the validator's own reason is reported instead.
	order_log.clear()
	for id in ids:
		(registry.resolve(id) as Node).free()
	manager.formation = _wedge()
	assert_array(manager.issue_at(camera.unproject_position(Vector3(0, 0, -4)))).is_empty()
	assert_array(_reasons()).contains_exactly([CommandValidator.REASON_RECIPIENT_MISSING])


func test_a_foreign_unit_takes_no_slot_and_does_not_turn_the_formation() -> void:
	var ids := _group_3d()
	# The enemy stands on the anchor, closer to the slots than any own unit; with it in the planning
	# it would take a slot and pull the centroid (and so the facing).
	var enemy := _unit_3d(Vector2(0, -4), 1)
	var requested: Array[int] = [enemy.entity_id]
	requested.append_array(ids)
	var layout := _wedge(5)
	var commands := manager.build_formation_commands(requested, layout, Vector3(0, 0, -4))
	assert_int(commands.size()).is_equal(6)
	var expected := FormationAssignment.plan(layout, ids, registry.view(), Vector3(0, 0, -4))
	for i in 5:
		assert_int(commands[i].recipients[0]).is_not_equal(enemy.entity_id)
		assert_vector(commands[i].target_position).is_equal(expected.targets[commands[i].recipients[0]])
	assert_array(commands[5].recipients).contains_exactly([enemy.entity_id])
	assert_bool(commands[5].payload.has("formation_slot")).is_false()
	assert_bool(manager.enqueue_batch(commands)).is_true()
	manager.dispatch()
	assert_array(_reasons()).contains_exactly([CommandValidator.REASON_RECIPIENT_NOT_OWNED])
	assert_int(enemy.received.size()).is_equal(0)


func test_assignment_facing_is_the_same_for_any_selection_order() -> void:
	# Large and small coordinates whose float sum depends on the order they are added in.
	var a := _unit_3d(Vector2(10000, 0)).entity_id
	var b := _unit_3d(Vector2(0.0003, 0)).entity_id
	var c := _unit_3d(Vector2(-10000, 0)).entity_id
	var facings := []
	for order: Array in [[a, b, c], [a, c, b], [c, b, a], [b, a, c]]:
		var typed: Array[int] = []
		typed.assign(order)
		facings.append(FormationAssignment.plan(_wedge(), typed, registry.view(), Vector3.ZERO).facing)
	for facing in facings:
		assert_vector(facing).is_equal(facings[0])


func test_2d_and_3d_produce_the_same_relative_layout() -> void:
	var ids_3d := _group_3d()
	var ids_2d: Array[int] = []
	for p in UNIT_PLANE_POSITIONS:
		ids_2d.append(_unit_2d(p).entity_id)
	var layout := _wedge()
	for facing: Vector2 in [Vector2(0, -1), Vector2(1, 0), Vector2(1, 1), Vector2(-0.3, 0.8)]:
		var in_3d := manager.build_formation_commands(ids_3d, layout, Vector3(3, 1.5, -2), Vector3(facing.x, 0.0, facing.y))
		var in_2d := manager.build_formation_commands(ids_2d, layout, Vector2(3, -2), facing)
		assert_int(in_3d.size()).is_equal(5)
		assert_int(in_2d.size()).is_equal(5)
		var relative_3d := _relative(in_3d, Vector2(3, -2))
		var relative_2d := _relative(in_2d, Vector2(3, -2))
		for i in 5:
			assert_vector(relative_3d[i]).is_equal_approx(relative_2d[i], Vector2(0.001, 0.001))
			# The same unit (same plane position) takes the same slot in both.
			var unit_3d := registry.resolve(in_3d[i].recipients[0]) as Node3D
			var unit_2d := registry.resolve(in_2d[i].recipients[0]) as Node2D
			assert_vector(Vector2(unit_3d.position.x, unit_3d.position.z)).is_equal(unit_2d.position)
		# 3D targets keep the anchor's height.
		for command in in_3d:
			assert_float(command.target_position.y).is_equal(1.5)


func test_the_formation_rotates_with_the_facing() -> void:
	var ids := _group_3d()
	var layout := _wedge()
	var step := 2.0 * sqrt(0.5)
	# Facing +X: the tip stands on the anchor and the ranks trail behind it towards -X.
	var east := FormationAssignment.plan(layout, ids, registry.view(), Vector3.ZERO, Vector3(5, 0, 0))
	assert_vector(east.facing).is_equal(Vector2(1, 0))
	var slots: Array = east.targets.values()
	assert_vector(slots[0]).is_equal_approx(Vector3.ZERO, Vector3.ONE * 0.001)
	assert_vector(slots[1]).is_equal_approx(Vector3(-step, 0, -step), Vector3.ONE * 0.001)
	assert_vector(slots[2]).is_equal_approx(Vector3(-step, 0, step), Vector3.ONE * 0.001)
	# The local layout, turned: every slot is the authored offset rotated by the facing's angle.
	var authored := layout.get_slots_2d(5)
	var facing := Vector2(1, 2).normalized()
	var turned := FormationAssignment.plan(layout, ids, registry.view(), Vector3.ZERO, Vector3(facing.x, 0, facing.y))
	var angle := Vector2(0, -1).angle_to(facing)
	var values: Array = turned.targets.values()
	for i in 5:
		var expected := authored[i].rotated(angle)
		assert_vector(Vector2(values[i].x, values[i].z)).is_equal_approx(expected, Vector2(0.001, 0.001))


func test_no_facing_faces_from_the_group_towards_the_anchor() -> void:
	var ids := _group_3d()
	# The group stands at z = 6; an anchor at z = -4 means facing -Z.
	var result := FormationAssignment.plan(_wedge(), ids, registry.view(), Vector3(0, 0, -4))
	assert_vector(result.facing).is_equal_approx(Vector2(0, -1), Vector2(0.001, 0.001))
	# On the centroid, the layout's own forward.
	var centred := FormationAssignment.plan(_wedge(), ids, registry.view(), Vector3(0, 0, 6))
	assert_vector(centred.facing).is_equal(Vector2(0, -1))


func test_dead_stale_and_duplicate_ids_are_skipped() -> void:
	var ids := _group_3d()
	var dead := registry.resolve(ids[1]) as Node
	var dead_id := ids[1]
	dead.free()
	var stale := EntityId.pack(90, 1)
	var requested: Array[int] = [ids[0], dead_id, stale, ids[2], ids[0], ids[3], ids[4], ids[2]]
	var result := FormationAssignment.plan(_wedge(), requested, registry.view(), Vector3(0, 0, -4))
	assert_array(result.skipped).contains_exactly([dead_id, stale])
	assert_array(result.unassigned).is_empty()
	assert_array(result.slots.values()).contains_exactly_in_any_order([0, 1, 2, 3])
	# One slot per live unit.
	assert_array(result.targets.keys()).contains_exactly_in_any_order([ids[0], ids[2], ids[3], ids[4]])
	var commands := manager.build_formation_commands(requested, _wedge(), Vector3(0, 0, -4))
	assert_int(commands.size()).is_equal(4)
	# A 2D entity is not a target for a 3D order.
	var flat := _unit_2d(Vector2.ZERO)
	var mixed := FormationAssignment.plan(_wedge(), [flat.entity_id] as Array[int], registry.view(), Vector3.ZERO)
	assert_array(mixed.skipped).contains_exactly([flat.entity_id])
	assert_bool(mixed.targets.is_empty()).is_true()


func test_a_count_mismatch_leaves_the_extra_units_without_an_order() -> void:
	var ids := _group_3d()
	var result := FormationAssignment.plan(_wedge(3), ids, registry.view(), Vector3(0, 0, -4))
	assert_int(result.targets.size()).is_equal(3)
	assert_int(result.unassigned.size()).is_equal(2)
	for id in result.unassigned:
		assert_bool(result.targets.has(id)).is_false()
	assert_int(manager.build_formation_commands(ids, _wedge(3), Vector3(0, 0, -4)).size()).is_equal(3)


func test_assignment_is_the_same_for_any_selection_order() -> void:
	var ids := _group_3d()
	var expected := FormationAssignment.assign(_wedge(), ids, registry.view(), Vector3(1, 0, -4))
	var reversed := ids.duplicate()
	reversed.reverse()
	var shuffled: Array[int] = [ids[2], ids[4], ids[0], ids[3], ids[1]]
	for order: Array[int] in [reversed, shuffled]:
		var again := FormationAssignment.assign(_wedge(), order, registry.view(), Vector3(1, 0, -4))
		assert_array(again.keys()).is_equal(expected.keys())
		assert_array(again.values()).is_equal(expected.values())


func test_the_queue_validates_each_slot_order_on_its_own() -> void:
	var ids := _group_3d()
	var enemy := _unit_3d(Vector2(6, 6), 1)
	var dying := registry.resolve(ids[4]) as Recipient3D
	var requested := ids.duplicate()
	requested.append(enemy.entity_id)
	var commands := manager.build_formation_commands(requested, _wedge(), Vector3(0, 0, -4))
	assert_int(commands.size()).is_equal(6)
	assert_bool(manager.enqueue_batch(commands)).is_true()
	# A unit dies between the order and dispatch; the enemy unit is not ours.
	dying.free()
	manager.dispatch()
	assert_array(_reasons()).contains_exactly_in_any_order([CommandValidator.REASON_RECIPIENT_NOT_OWNED, CommandValidator.REASON_RECIPIENT_MISSING])
	assert_int(enemy.received.size()).is_equal(0)
	for i in 4:
		var unit := registry.resolve(ids[i]) as Recipient3D
		assert_int(unit.received.size()).is_equal(1)
		var own: Command = commands.filter(func(c: Command) -> bool: return c.recipients[0] == ids[i])[0]
		assert_vector(unit.received[0][1]).is_equal(own.target_position)


func test_the_greedy_limit_matches_the_csharp_side() -> void:
	assert_int(FormationAssignment.GREEDY_LIMIT).is_equal(FormationLayout._get_generator().greedy_limit())


func test_3d_sandbox_sends_a_selected_group_into_a_wedge() -> void:
	var scene: Node = (load("res://demo/sandbox/sandbox_3d.tscn") as PackedScene).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().physics_frame
	var selection_manager: SelectionManager = scene.find_children("*", "SelectionManager", true, false)[0]
	var command_manager: CommandManager = scene.find_children("*", "CommandManager", true, false)[0]
	assert_int(command_manager.formation.kind).is_equal(FormationLayout.Kind.WEDGE)
	var own: Array = scene.find_children("*", "UnitEntity", true, false).filter(
		func(unit: UnitEntity) -> bool: return unit.team == selection_manager.team)
	assert_int(own.size()).is_greater_equal(2)
	var ids: Array[int] = []
	for unit: UnitEntity in own:
		ids.append(unit.entity_id)
	selection_manager.select_ids(ids)
	var sandbox_camera := scene.get_viewport().get_camera_3d()
	var goal: Vector3 = own[0].global_position + Vector3(6, 0, 6)
	var commands := command_manager.issue_at(sandbox_camera.unproject_position(goal))
	assert_int(commands.size()).is_equal(own.size())
	command_manager.dispatch()
	# Every soldier's move state received its own slot target.
	var targets := {}
	for command in commands:
		var soldier: UnitEntity = scene.find_children("*", "UnitEntity", true, false).filter(
			func(unit: UnitEntity) -> bool: return unit.entity_id == command.recipients[0])[0]
		var target: Vector3 = soldier.state_machine.states["move"].target_position
		assert_vector(target).is_equal_approx(command.target_position, Vector3.ONE * 0.001)
		targets[Vector2(snappedf(target.x, 0.01), snappedf(target.z, 0.01))] = true
	assert_int(targets.size()).is_equal(own.size())
	remove_child(scene)
	scene.free()
