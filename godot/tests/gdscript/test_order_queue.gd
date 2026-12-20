extends GdUnitTestSuite
## M8-02: queued and interruptible orders through the public GDScript path: facade policies, order
## inspection, lifecycle events on the E-03 channel, and CommandManager batches (append, interrupt, stop).

var registry: EntityRegistry
var sim: SimulationFacade
var commands: CommandManager
var order_channel: EventChannel
var order_log: Array[GameEvent] = []
var holder: Node


func before_test() -> void:
	holder = Node.new()
	add_child(holder)
	registry = EntityRegistry.new()
	holder.add_child(registry)
	sim = SimulationFacade.new()
	holder.add_child(sim)
	var profile := MovementProfile.new()
	profile.separation_weight = 0.0
	assert_bool(sim.prepare(profile)).is_true()
	order_channel = EventChannel.new()
	order_log.clear()
	order_channel.subscribe(func(event: GameEvent) -> void: order_log.append(event))
	commands = CommandManager.new()
	commands.order_events = order_channel
	commands.simulation = sim
	commands.set_process(false)
	holder.add_child(commands)


func after_test() -> void:
	remove_child(holder)
	holder.free()


func _step(count: int) -> void:
	for i in count:
		sim.step_once()


func _targets(orders: Array[Dictionary]) -> Array:
	return orders.map(func(o: Dictionary) -> Vector2: return o["target"])


func test_append_runs_orders_in_sequence_and_replace_cancels_the_queue() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO]))
	var offsets := PackedInt32Array([0, 1, 2])
	var rows_ids := PackedInt64Array([ids[0], ids[0]])
	var targets := PackedVector2Array([Vector2(6, 0), Vector2(6, 6)])
	var policies := PackedInt32Array([SimulationFacade.OrderPolicy.REPLACE, SimulationFacade.OrderPolicy.APPEND])
	assert_bool(sim.submit_move_orders(rows_ids, offsets, targets, policies)).is_true()
	_step(1)
	var orders := sim.get_orders(ids[0])
	assert_array(_targets(orders)).is_equal([Vector2(6, 0), Vector2(6, 6)])
	assert_int(orders[0]["state"]).is_equal(SimulationFacade.ORDER_STATE_ACTIVE)
	assert_int(orders[1]["state"]).is_equal(SimulationFacade.ORDER_STATE_QUEUED)
	_step(400)
	assert_array(sim.get_orders(ids[0])).is_empty()
	assert_bool(sim.get_position(ids[0]).distance_to(Vector2(6, 6)) < 1.0).is_true()
	var kinds: Array = Array(sim.drain_order_events()["kinds"])
	assert_array(kinds).is_equal([SimulationFacade.EVENT_STARTED, SimulationFacade.EVENT_QUEUED,
		SimulationFacade.EVENT_COMPLETED, SimulationFacade.EVENT_STARTED, SimulationFacade.EVENT_COMPLETED])
	# Replace is the default: a plain submit cancels what is queued.
	sim.submit_move_orders(PackedInt64Array([ids[0], ids[0]]), offsets, targets, policies)
	_step(1)
	sim.submit_move_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]), PackedVector2Array([Vector2(0, 0)]))
	_step(1)
	assert_array(_targets(sim.get_orders(ids[0]))).is_equal([Vector2(0, 0)])


func test_lifecycle_events_reach_the_e03_channel() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO]))
	sim.submit_move_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]), PackedVector2Array([Vector2(3, 0)]))
	_step(1)
	sim.submit_stop_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]))
	_step(1)
	sim.submit_move_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]), PackedVector2Array([Vector2(1, 0)]))
	_step(200)
	assert_int(sim.emit_order_events(order_channel)).is_equal(4)
	assert_array(order_log.map(func(e: GameEvent) -> StringName: return e.name)).is_equal([
		GameEvents.ORDER_STARTED, GameEvents.ORDER_CANCELLED, GameEvents.ORDER_STARTED, GameEvents.ORDER_COMPLETED])


func test_a_group_batch_with_append_interrupt_and_stop_keeps_dispatch_batched() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO, Vector2(0, 2), Vector2(0, 4)]))
	var group: Array[int] = []
	group.assign(ids)
	var first := Command.create(Command.MOVE, 0, group, EntityId.INVALID, Vector3(6, 0, 0))
	var second := Command.create(Command.MOVE, 0, group, EntityId.INVALID, Vector3(6, 0, 6))
	second.policy = Command.POLICY_APPEND
	assert_bool(commands.enqueue(first)).is_true()
	assert_bool(commands.enqueue(second)).is_true()
	commands.dispatch()
	assert_int(commands.sim_batch_count).is_equal(1)
	_step(1)
	for id in ids:
		assert_int(sim.get_orders(id).size()).is_equal(2)
	var interrupt := Command.create(Command.MOVE, 0, [ids[0]] as Array[int], EntityId.INVALID, Vector3(0, 0, 6))
	interrupt.policy = Command.POLICY_INTERRUPT
	var stop := Command.create(Command.STOP, 0, [ids[1], ids[2]] as Array[int])
	commands.enqueue(interrupt)
	commands.enqueue(stop)
	commands.dispatch()
	# One MOVE batch and one STOP batch, in queue order.
	assert_int(commands.sim_batch_count).is_equal(3)
	_step(1)
	assert_array(_targets(sim.get_orders(ids[0]))).is_equal([Vector2(0, 6), Vector2(6, 6)])
	assert_array(sim.get_orders(ids[1])).is_empty()
	assert_array(sim.get_orders(ids[2])).is_empty()


func test_an_invalid_policy_is_refused_and_a_stale_unit_gets_no_orders() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO]))
	var bad := Command.create(Command.MOVE, 0, [ids[0]] as Array[int], EntityId.INVALID, Vector3(1, 0, 0))
	bad.policy = 7
	assert_str(commands.validator.validate(bad, commands._view())).is_equal(CommandValidator.REASON_INVALID_POLICY)
	assert_array(sim.get_orders(EntityId.INVALID)).is_empty()


func test_an_undefined_policy_is_rejected_by_the_world_and_keeps_the_queue() -> void:
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO]))
	sim.submit_move_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]), PackedVector2Array([Vector2(6, 0)]))
	_step(1)
	sim.drain_order_events()
	for bad in [-1, 3]:
		sim.submit_move_orders(PackedInt64Array([ids[0]]), PackedInt32Array([0, 1]), PackedVector2Array([Vector2(0, 6)]),
			PackedInt32Array([bad]))
		_step(1)
		# Not turned into REPLACE: the active order is still the first one.
		assert_array(_targets(sim.get_orders(ids[0]))).is_equal([Vector2(6, 0)])
		var batch := sim.drain_order_events()
		assert_array(Array(batch["kinds"])).is_equal([SimulationFacade.EVENT_REJECTED])
		assert_array(Array(batch["reasons"])).is_equal(["invalid_order"])
