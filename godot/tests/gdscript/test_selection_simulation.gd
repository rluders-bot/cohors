extends GdUnitTestSuite
## M4-06: selection picks IDs from the simulation's spatial index, commands carry recipient IDs and reach
## the world as one batch, and special Node entities stay selectable and commandable beside the crowd.
## An orthographic top-down camera keeps the screen-to-ground mapping exact.

class Recipient extends BaseEntity:
	var received: Array = []

	func _on_command_issued(command: String, target: Variant, context: Dictionary) -> void:
		received.append([command, target, context])


var viewport: SubViewport
var camera: Camera3D
var registry: EntityRegistry
var selection: SelectionManager
var commands: CommandManager
var sim: SimulationFacade
var selection_channel: EventChannel
var order_channel: EventChannel
var selection_log: Array[GameEvent] = []
var order_log: Array[GameEvent] = []


func before_test() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	add_child(viewport)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 120.0
	viewport.add_child(camera)
	camera.position = Vector3(50, 100, 50)
	camera.rotation_degrees = Vector3(-90, 0, 0)
	registry = EntityRegistry.new()
	viewport.add_child(registry)
	sim = SimulationFacade.new()
	add_child(sim)
	# Separation off: neighbour search in the world is brute force until M4-08, and these tests are about
	# selection and commands, not crowd steering.
	var profile := MovementProfile.new()
	profile.separation_weight = 0.0
	assert_bool(sim.prepare(profile)).is_true()
	selection_channel = EventChannel.new()
	order_channel = EventChannel.new()
	selection_log.clear()
	order_log.clear()
	selection_channel.subscribe(func(event: GameEvent) -> void: selection_log.append(event))
	order_channel.subscribe(func(event: GameEvent) -> void: order_log.append(event))
	selection = SelectionManager.new()
	selection.selection_events = selection_channel
	selection.simulation = sim
	selection.set_process(false)
	viewport.add_child(selection)
	commands = CommandManager.new()
	commands.selection_events = selection_channel
	commands.order_events = order_channel
	commands.simulation = sim
	commands.set_process(false)
	viewport.add_child(commands)


func after_test() -> void:
	remove_child(viewport)
	viewport.free()
	sim.free()


## `count` units scattered over (0..100)², deterministic.
func _spawn(count: int) -> PackedInt64Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var points := PackedVector2Array()
	for i in count:
		points.append(Vector2(rng.randf_range(0.0, 100.0), rng.randf_range(0.0, 100.0)))
	return sim.create_units(points)


func _screen_of(id: int) -> Vector2:
	var p := sim.get_position(id)
	return camera.unproject_position(Vector3(p.x, 0.0, p.y))


func _expected_in(rect: Rect2, ids: PackedInt64Array) -> Array[int]:
	var expected: Array[int] = []
	for id in ids:
		if rect.has_point(_screen_of(id)):
			expected.append(id)
	expected.sort()
	return expected


func _sorted(ids: Array[int]) -> Array[int]:
	var copy := ids.duplicate()
	copy.sort()
	return copy


func _count(log: Array[GameEvent], event_name: StringName) -> int:
	return log.filter(func(event: GameEvent) -> bool: return event.name == event_name).size()


func _recipient(position: Vector3) -> Recipient:
	var body := Node3D.new()
	body.set_script(Recipient)
	var unit := body as Node as Recipient
	unit.team = 0
	body.position = position
	var components := Node.new()
	components.name = "Components"
	body.add_child(components)
	var selectable := SelectableComponent.new()
	selectable.root_entity = unit
	components.add_child(selectable)
	viewport.add_child(body)
	return unit


func test_box_select_returns_the_right_ids_at_5000_units() -> void:
	var ids := _spawn(5000)
	var rect := Rect2(120, 90, 340, 260)
	var expected := _expected_in(rect, ids)
	assert_int(expected.size()).is_greater(200)
	selection.select_in_rect(rect)
	assert_array(_sorted(selection.get_selected_ids())).is_equal(expected)
	assert_bool(sim.was_last_query_truncated()).is_false()
	assert_int(_count(selection_log, GameEvents.ENTITY_SELECTED)).is_equal(expected.size())
	assert_int(_count(selection_log, GameEvents.SELECTION_CHANGED)).is_equal(1)


func test_box_select_at_2000_units_and_a_second_box_replaces_the_first() -> void:
	var ids := _spawn(2000)
	var first := Rect2(50, 50, 250, 200)
	var second := Rect2(400, 300, 300, 250)
	selection.select_in_rect(first)
	assert_array(_sorted(selection.get_selected_ids())).is_equal(_expected_in(first, ids))
	selection.select_in_rect(second)
	assert_array(_sorted(selection.get_selected_ids())).is_equal(_expected_in(second, ids))


func test_a_click_selects_the_nearest_simulated_unit() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(20, 20), Vector2(21, 20), Vector2(70, 70)]))
	selection.select_at(_screen_of(ids[1]) + Vector2(1, 1))
	assert_array(selection.get_selected_ids()).contains_exactly([ids[1]])
	selection.select_at(Vector2(790, 10))
	assert_array(selection.get_selected_ids()).is_empty()


func test_selecting_and_ordering_does_not_walk_nodes() -> void:
	# The selection and command sources never ask the tree for groups; the crowd has no Nodes at all.
	for path in ["res://addons/cohors/features/selection/selection_manager.gd", "res://addons/cohors/features/command/command_manager.gd"]:
		assert_bool(FileAccess.get_file_as_string(path).contains("get_nodes_in_group")).is_false()
	var node_count := viewport.get_child_count()
	_spawn(5000)
	assert_int(viewport.get_child_count()).is_equal(node_count)


func test_a_group_order_is_one_batched_submission_with_every_recipient() -> void:
	var ids := _spawn(2000)
	var rect := Rect2(100, 100, 300, 250)
	selection.select_in_rect(rect)
	var selected := selection.get_selected_ids()
	assert_int(selected.size()).is_greater(50)
	assert_array(commands.get_selection()).is_equal(selected)
	var start_positions := {}
	for id in ids:
		start_positions[id] = sim.get_position(id)
	var target := Vector3(250, 0, 250)
	var command := Command.create(Command.MOVE, 0, selected, EntityId.INVALID, target)
	assert_bool(commands.enqueue(command)).is_true()
	commands.dispatch()
	assert_int(commands.sim_batch_count).is_equal(1)
	assert_int(_count(order_log, GameEvents.ORDER_ISSUED)).is_equal(1)
	assert_array(order_log[0].payload["recipients"]).is_equal(selected)
	for i in 60:
		sim.step_once()
	var selected_set := {}
	for id in selected:
		selected_set[id] = true
	for id in ids:
		var moved: bool = sim.get_position(id).distance_to(start_positions[id]) > 1.0
		assert_bool(moved).override_failure_message("unit %s" % EntityId.format(id)).is_equal(selected_set.has(id))
	assert_int(sim.get_rejected_commands()).is_equal(0)


func test_a_stale_recipient_does_not_affect_the_rest_of_the_batch() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(10, 10), Vector2(10, 20), Vector2(10, 30)]))
	var stale := EntityId.pack(EntityId.index_of(ids[1]), EntityId.generation_of(ids[1]) + 1)
	var order: Array[int] = [ids[0], stale, ids[2]]
	# A stale recipient is dropped on its own: the order is issued and the world counts the stale ID.
	var command := Command.create(Command.MOVE, 0, order, EntityId.INVALID, Vector3(90, 0, 10))
	assert_str(commands.validator.validate(command, commands._view())).is_empty()
	commands.enqueue(command)
	commands.dispatch()
	assert_int(_count(order_log, GameEvents.ORDER_FAILED)).is_equal(0)
	assert_int(_count(order_log, GameEvents.ORDER_ISSUED)).is_equal(1)
	assert_int(commands.sim_batch_count).is_equal(1)
	for i in 30:
		sim.step_once()
	assert_int(sim.get_rejected_commands()).is_equal(1)
	assert_bool(sim.get_position(ids[0]).x > 11.0).is_true()
	assert_bool(sim.get_position(ids[2]).x > 11.0).is_true()
	assert_float(sim.get_position(ids[1]).x).is_equal(10.0)
	# An order whose recipients are all stale is still refused.
	var all_stale := Command.create(Command.MOVE, 0, [stale] as Array[int], EntityId.INVALID, Vector3(90, 0, 10))
	assert_str(commands.validator.validate(all_stale, commands._view())).is_equal(CommandValidator.REASON_RECIPIENT_MISSING)


func test_simulated_units_refuse_attack_and_follow() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(10, 10)]))
	var friend := _recipient(Vector3(20, 0, 20))
	var enemy := _recipient(Vector3(30, 0, 30))
	enemy.team = 1
	var follow := Command.create(Command.FOLLOW, 0, [ids[0]] as Array[int], friend.entity_id)
	var attack := Command.create(Command.ATTACK, 0, [ids[0]] as Array[int], enemy.entity_id)
	assert_str(commands.validator.validate(follow, commands._view())).is_equal(CommandValidator.REASON_UNSUPPORTED_FOR_SIMULATED)
	assert_str(commands.validator.validate(attack, commands._view())).is_equal(CommandValidator.REASON_UNSUPPORTED_FOR_SIMULATED)


func test_malformed_batches_submit_nothing() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(1, 1), Vector2(2, 2)]))
	assert_bool(sim.submit_move_orders(ids, PackedInt32Array([0, 1]), PackedVector2Array([Vector2(9, 9)]))).is_false()
	assert_bool(sim.submit_move_orders(ids, PackedInt32Array([0, 2, 1]), PackedVector2Array([Vector2(9, 9), Vector2(9, 9)]))).is_false()
	assert_bool(sim.submit_move_orders(ids, PackedInt32Array([1, 2]), PackedVector2Array([Vector2(9, 9)]))).is_false()


func test_special_node_entities_stay_selectable_and_commandable_beside_the_crowd() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(30, 30), Vector2(32, 30)]))
	var hero := _recipient(Vector3(31, 0, 34))
	assert_bool(registry.contains(hero.entity_id)).is_true()
	# Simulated IDs and registry IDs never name the same entity.
	assert_bool(sim.contains(hero.entity_id)).is_false()
	for id in ids:
		assert_bool(registry.contains(id)).is_false()
	selection.select_in_rect(Rect2(0, 0, 800, 600))
	var selected := selection.get_selected_ids()
	assert_int(selected.size()).is_equal(3)
	assert_bool(selected.has(hero.entity_id)).is_true()
	commands.enqueue(Command.create(Command.MOVE, 0, selected, EntityId.INVALID, Vector3(80, 0, 80)))
	commands.dispatch()
	# One order for all three; the Node entity got its call, the crowd went to the world in one batch.
	assert_int(hero.received.size()).is_equal(1)
	assert_str(hero.received[0][0]).is_equal("move")
	assert_int(commands.sim_batch_count).is_equal(1)
	assert_int(_count(order_log, GameEvents.ORDER_ISSUED)).is_equal(1)
	for i in 30:
		sim.step_once()
	for id in ids:
		assert_bool(sim.get_position(id).x > 33.0).is_true()


func test_formation_orders_carry_one_recipient_each() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2(10, 10), Vector2(12, 10), Vector2(14, 10), Vector2(16, 10)]))
	commands.formation = FormationLayout.new()
	var selected: Array[int] = []
	selected.assign(ids)
	var slot_orders := commands.build_formation_commands(selected, commands.formation, Vector3(60, 0, 60))
	assert_int(slot_orders.size()).is_equal(4)
	for order in slot_orders:
		assert_int(order.recipients.size()).is_equal(1)
	assert_bool(commands.enqueue_batch(slot_orders)).is_true()
	commands.dispatch()
	# The four slot orders are one batch to the world.
	assert_int(commands.sim_batch_count).is_equal(1)
	assert_int(_count(order_log, GameEvents.ORDER_ISSUED)).is_equal(4)


func test_event_counts_follow_changes_not_entity_count() -> void:
	_spawn(5000)
	var selected_before := _count(selection_log, GameEvents.ENTITY_SELECTED)
	for i in 30:
		sim.step_once()
	assert_int(selection_log.size()).is_equal(0)
	assert_int(order_log.size()).is_equal(0)
	assert_int(selected_before).is_equal(0)
	# A box over a few units emits one event per selected unit plus one SELECTION_CHANGED, whatever the crowd size.
	selection.select_in_rect(Rect2(400, 300, 30, 30))
	var picked := selection.get_selected_ids().size()
	assert_int(selection_log.size()).is_equal(picked + 1)
	# Re-selecting the same box changes nothing, so it emits nothing.
	var emitted := selection_log.size()
	selection.select_in_rect(Rect2(400, 300, 30, 30))
	assert_int(selection_log.size()).is_equal(emitted)
