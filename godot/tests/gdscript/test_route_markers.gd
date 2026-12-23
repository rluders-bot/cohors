extends GdUnitTestSuite
## #311: Shift + right click appends waypoints (OrderPolicy.APPEND) through the CommandManager, the
## world's per-unit queue capacity refuses an append past it, and RouteMarkers2D / RouteMarkers3D draw
## the selected units' routes from SimulationFacade.get_orders, refreshed by order and selection events.
## #323: between those events the route starts follow the moving units, one get_positions call a frame,
## and nothing runs per frame while no route is shown.

## Counts get_positions calls, to prove the per-frame start update reads once a frame or not at all.
class CountingFacade extends SimulationFacade:
	var position_calls := 0

	func get_positions(ids: PackedInt64Array) -> PackedVector2Array:
		position_calls += 1
		return super.get_positions(ids)


var viewport: SubViewport
var camera: Camera3D
var sim: CountingFacade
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
	camera.look_at_from_position(Vector3(0.0, 30.0, 30.0), Vector3.ZERO)
	viewport.add_child(EntityRegistry.new())
	var ground := StaticBody3D.new()
	ground.add_to_group("surface")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	ground.add_child(shape)
	viewport.add_child(ground)
	sim = CountingFacade.new()
	sim.driver.set(&"Paused", true)
	viewport.add_child(sim)
	var profile := MovementProfile.new()
	profile.separation_weight = 0.0
	assert_bool(sim.prepare(profile)).is_true()
	selection = EventChannel.new()
	orders = EventChannel.new()
	order_log.clear()
	orders.subscribe(func(event: GameEvent) -> void: order_log.append(event))
	manager = CommandManager.new()
	manager.selection_events = selection
	manager.order_events = orders
	manager.simulation = sim
	manager.set_process(false)
	viewport.add_child(manager)
	await get_tree().physics_frame
	await get_tree().physics_frame


func after_test() -> void:
	_shift(false)
	if viewport != null:
		remove_child(viewport)
		viewport.free()


## Presses or releases Shift as a real key event, so the `queue_order` InputMap action follows it.
func _shift(pressed: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SHIFT
	key.physical_keycode = KEY_SHIFT
	key.shift_pressed = pressed
	key.pressed = pressed
	Input.parse_input_event(key)
	Input.flush_buffered_events()


## A right click on the ground point (x, 0, z), as the event the CommandManager receives.
func _right_click(point: Vector2, shift: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.button_mask = MOUSE_BUTTON_MASK_RIGHT
	click.pressed = true
	click.shift_pressed = shift
	click.position = camera.unproject_position(Vector3(point.x, 0.0, point.y))
	assert_bool(click.is_action_pressed("command")).is_true()
	_shift(shift)
	manager._unhandled_input(click)
	_shift(false)


func _select(ids: Array[int]) -> void:
	selection.emit(GameEvent.create(GameEvents.SELECTION_CHANGED, EntityId.INVALID, EntityId.INVALID, null, {"selected": ids}))


## Dispatches the queued commands, runs one tick, and publishes the order events.
func _tick() -> void:
	manager.dispatch()
	sim.step_once()
	sim.emit_order_events(orders)


## Lets the deferred route refresh run.
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _targets(id: int) -> PackedVector2Array:
	var targets := PackedVector2Array()
	for order in sim.get_orders(id):
		targets.append(order["target"])
	return targets


func _assert_near(actual: PackedVector2Array, expected: Array[Vector2]) -> void:
	assert_int(actual.size()).is_equal(expected.size())
	for i in mini(actual.size(), expected.size()):
		assert_float(actual[i].distance_to(expected[i])).is_less(0.05)


func _unit(at: Vector2) -> int:
	return sim.create_units(PackedVector2Array([at]))[0]


func test_shift_right_click_appends_and_a_plain_right_click_replaces() -> void:
	var id := _unit(Vector2.ZERO)
	_select([id] as Array[int])
	_right_click(Vector2(5, 0), false)
	_right_click(Vector2(5, 5), true)
	assert_int(manager.queue.command_count()).is_equal(2)
	var issued: Array[Command] = []
	for command in manager.queue.drain_valid(manager.validator, manager._view()):
		issued.append(command)
	assert_array(issued.map(func(c: Command) -> int: return c.policy)).is_equal([Command.POLICY_REPLACE, Command.POLICY_APPEND])
	# The action, not the event flag, decides: without the binding every MOVE replaces.
	manager.queue_action = &"missing_queue_action"
	_shift(true)
	assert_int(manager.input_policy()).is_equal(Command.POLICY_REPLACE)
	manager.queue_action = &"queue_order"
	assert_int(manager.input_policy()).is_equal(Command.POLICY_APPEND)
	_shift(false)
	assert_int(manager.input_policy()).is_equal(Command.POLICY_REPLACE)


func test_markers_follow_get_orders_after_three_waypoints_and_a_replace() -> void:
	for presenter: Node in [RouteMarkers2D.new(), RouteMarkers3D.new()]:
		var id := _unit(Vector2(-10, 0))
		presenter.simulation = sim
		presenter.selection_events = selection
		presenter.order_events = orders
		viewport.add_child(presenter)
		var markers: RouteMarkers = presenter.markers
		_select([id] as Array[int])
		for point: Vector2 in [Vector2(-4, 0), Vector2(-4, 6), Vector2(4, 6)]:
			_right_click(point, true)
		_tick()
		await _settle()
		_assert_near(_targets(id), [Vector2(-4, 0), Vector2(-4, 6), Vector2(4, 6)])
		assert_int(markers.routes.size()).is_equal(1)
		assert_int(markers.routes[0]["id"]).is_equal(id)
		assert_array(Array(markers.routes[0]["waypoints"])).is_equal(Array(_targets(id)))
		assert_float((markers.routes[0]["start"] as Vector2).distance_to(sim.get_position(id))).is_less(0.001)
		if presenter is RouteMarkers3D:
			assert_array(presenter.label_texts()).is_equal(["1", "2", "3"] as Array[String])
		# A plain right click replaces the whole route: one marker for the new order, the waypoints are gone.
		_right_click(Vector2(0, -6), false)
		_tick()
		await _settle()
		_assert_near(_targets(id), [Vector2(0, -6)])
		assert_int(markers.marker_count()).is_equal(1)
		assert_array(Array(markers.routes[0]["waypoints"])).is_equal(Array(_targets(id)))
		if presenter is RouteMarkers3D:
			assert_array(presenter.label_texts()).is_equal(["1"] as Array[String])
		# Only selected units are drawn.
		_select([] as Array[int])
		await _settle()
		assert_int(markers.marker_count()).is_equal(0)
		if presenter is RouteMarkers3D:
			assert_int(presenter.visible_label_count()).is_equal(0)
		presenter.free()


func _presenter(presenter: Node) -> Node:
	presenter.simulation = sim
	presenter.selection_events = selection
	presenter.order_events = orders
	viewport.add_child(presenter)
	return presenter


func test_the_first_segment_leaves_from_the_moving_unit_without_order_events() -> void:
	for presenter_type: GDScript in [RouteMarkers2D, RouteMarkers3D]:
		var presenter := _presenter(presenter_type.new())
		var id := _unit(Vector2(-10, 0))
		var markers: RouteMarkers = presenter.markers
		_select([id] as Array[int])
		_right_click(Vector2(10, 0), false)
		_right_click(Vector2(10, 10), true)
		_tick()
		await _settle()
		assert_int(markers.routes.size()).is_equal(1)
		assert_bool(presenter.is_processing()).is_true()
		var ordered_at: Vector2 = markers.routes[0]["start"]
		var waypoints := Array(markers.routes[0]["waypoints"])
		# 30 ticks walking to the first waypoint, with no order event published.
		var events_before := order_log.size()
		for i in 30:
			sim.step_once()
		var now := sim.get_position(id)
		assert_float(now.distance_to(ordered_at)).is_greater(1.0)
		sim.position_calls = 0
		await get_tree().process_frame
		await get_tree().process_frame
		assert_int(order_log.size()).is_equal(events_before)
		var frames_calls := sim.position_calls
		assert_float((markers.routes[0]["start"] as Vector2).distance_to(now)).is_less(0.001)
		# Only the start moves: the waypoints stay, and each frame reads the positions once.
		assert_array(Array(markers.routes[0]["waypoints"])).is_equal(waypoints)
		assert_int(frames_calls).is_between(1, 2)
		if presenter is RouteMarkers3D:
			var starts: PackedVector2Array = presenter.first_segment_starts()
			assert_int(starts.size()).is_equal(1)
			assert_float(starts[0].distance_to(now)).is_less(0.001)
			assert_array(presenter.label_texts()).is_equal(["1", "2"] as Array[String])
		_select([] as Array[int])
		await _settle()
		presenter.free()


func test_no_route_shown_means_no_per_frame_work() -> void:
	for presenter_type: GDScript in [RouteMarkers2D, RouteMarkers3D]:
		var presenter := _presenter(presenter_type.new())
		var id := _unit(Vector2(-10, 0))
		# Nothing selected.
		await _settle()
		assert_bool(presenter.is_processing()).is_false()
		sim.position_calls = 0
		for i in 3:
			await get_tree().process_frame
		assert_int(sim.position_calls).is_equal(0)
		# Selected, but without orders: no route either.
		_select([id] as Array[int])
		await _settle()
		assert_int(presenter.markers.routes.size()).is_equal(0)
		assert_bool(presenter.is_processing()).is_false()
		# A route turns the start updates on; clearing the selection turns them off again.
		_right_click(Vector2(10, 0), false)
		_tick()
		await _settle()
		assert_bool(presenter.is_processing()).is_true()
		_select([] as Array[int])
		await _settle()
		assert_bool(presenter.is_processing()).is_false()
		sim.position_calls = 0
		for i in 3:
			sim.step_once()
			await get_tree().process_frame
		assert_int(sim.position_calls).is_equal(0)
		presenter.free()


func test_the_queue_capacity_refuses_an_append_past_it() -> void:
	var id := _unit(Vector2.ZERO)
	var markers := RouteMarkers3D.new()
	markers.simulation = sim
	markers.selection_events = selection
	markers.order_events = orders
	viewport.add_child(markers)
	_select([id] as Array[int])
	# The world keeps one active order and SimulationConfig.MaxQueuedOrders (8) pending ones.
	for i in 10:
		_right_click(Vector2(-9 + 2 * i, -8), true)
	_tick()
	await _settle()
	assert_int(sim.get_orders(id).size()).is_equal(9)
	var refused := order_log.filter(func(e: GameEvent) -> bool: return e.name == GameEvents.ORDER_FAILED)
	assert_int(refused.size()).is_equal(1)
	assert_str(refused[0].payload["reason"]).is_equal("queue_full")
	assert_int(refused[0].subject).is_equal(id)
	assert_int(markers.markers.marker_count()).is_equal(9)
	assert_int(markers.visible_label_count()).is_equal(9)


func test_an_appended_group_waypoint_keeps_formation_slots_facing_from_the_route_ends() -> void:
	var ids: Array[int] = []
	for x in [0.0, 2.0, 4.0]:
		ids.append(_unit(Vector2(x, 0)))
	var layout := FormationLayout.new()
	layout.kind = FormationLayout.Kind.LINE
	manager.formation = layout
	_select(ids)
	_right_click(Vector2(2, -10), false)
	_tick()
	var anchor := Vector3(12, 0, -10)
	_shift(true)
	var appended := manager.issue_at(camera.unproject_position(anchor), manager.input_policy())
	_shift(false)
	assert_int(appended.size()).is_equal(3)
	for command in appended:
		assert_int(command.policy).is_equal(Command.POLICY_APPEND)
		assert_bool(command.payload.has("formation_slot")).is_true()
	# Faced from where the routes end (around (2, -10)), not from where the units stand (around (2, 0)).
	var picked := anchor
	var from_ends := manager.build_formation_commands(ids, layout, picked, manager.route_end_facing(ids, picked))
	var from_units := manager.build_formation_commands(ids, layout, picked)
	var by_id := func(list: Array[Command]) -> Dictionary:
		var result := {}
		for command in list:
			result[command.recipients[0]] = Vector2(command.target_position.x, command.target_position.z)
		return result
	var actual: Dictionary = by_id.call(appended)
	var expected: Dictionary = by_id.call(from_ends)
	var naive: Dictionary = by_id.call(from_units)
	var differs := false
	for id in ids:
		assert_float((actual[id] as Vector2).distance_to(expected[id])).is_less(0.1)
		differs = differs or (actual[id] as Vector2).distance_to(naive[id]) > 0.1
	assert_bool(differs).is_true()
	manager.dispatch()
	sim.step_once()
	for id in ids:
		var targets := _targets(id)
		assert_int(targets.size()).is_equal(2)
		assert_float(targets[1].distance_to(actual[id])).is_less(0.001)


func test_the_simulation_demo_draws_the_routes_of_its_selection() -> void:
	# The demo world brings its own EntityRegistry; one per tree.
	remove_child(viewport)
	viewport.free()
	viewport = null
	for dimension in [SpatialDimension.DIM_2D, SpatialDimension.DIM_3D]:
		var world := SimulationDemoWorld.new()
		world.dimension = dimension
		world.unit_count = 20
		world.auto_step = false
		world.scenery = false
		world.interactive = true
		add_child(world)
		assert_str(world.build()).is_empty()
		assert_object(world.route_markers).is_not_null()
		var id: int = world.ids[0]
		world.selection.select_ids([id] as Array[int])
		for point: Vector2 in [Vector2(20, 20), Vector2(30, 20)]:
			var target: Variant = point
			if dimension == SpatialDimension.DIM_3D:
				target = Vector3(point.x, 0.0, point.y)
			var command := Command.create(Command.MOVE, world.commands.team, [id] as Array[int], EntityId.INVALID, target)
			command.policy = Command.POLICY_APPEND
			world.commands.enqueue(command)
		world.commands.dispatch()
		assert_str(world.step()).is_empty()
		await _settle()
		var markers: RouteMarkers = world.route_markers.markers
		# The scripted leg is the active order; the two waypoints wait behind it.
		assert_int(markers.marker_count()).is_equal(3)
		assert_array(Array(markers.routes[0]["waypoints"])).is_equal(Array(_world_targets(world, id)))
		remove_child(world)
		world.free()


func _world_targets(world: SimulationDemoWorld, id: int) -> PackedVector2Array:
	var targets := PackedVector2Array()
	for order in world.sim.get_orders(id):
		targets.append(order["target"])
	return targets
