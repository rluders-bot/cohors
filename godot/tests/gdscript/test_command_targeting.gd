extends GdUnitTestSuite
## #408: the CommandManager's targeting mode. A button starts an order that needs a target; the next click
## on the world issues it through the usual queue, validation and batch, Shift appends it, and a right
## click, Esc or the API cancel it. Real mouse and key events go through `Input.parse_input_event` into the
## root window and reach the world through a SubViewportContainer, so the GUI and the unhandled-input pass
## see them as in a game (as in test_selection_input, #383). A Button covers the right part of the view.

const VIEW_SIZE := Vector2i(800, 600)
## The HUD button: the right quarter of the view.
const BUTTON_RECT := Rect2(600, 0, 200, 600)

## An entity of another team with a collider, for entity-targeted abilities.
class Enemy extends StaticBody3D:
	var entity_id := EntityId.INVALID
	var team := 1

## Records the custom cursors the manager sets, which Godot cannot read back.
class CursorSpy extends CommandManager:
	var custom_cursors: Array = []

	func _apply_custom_cursor(texture: Texture2D, hotspot: Vector2) -> void:
		custom_cursors.append([texture, hotspot])
		super._apply_custom_cursor(texture, hotspot)


var container: SubViewportContainer
var viewport: SubViewport
var camera: Camera3D
var sim: SimulationFacade
var selection: SelectionManager
var manager: CommandManager
var selection_channel: EventChannel
var orders: EventChannel
var order_log: Array[GameEvent] = []
var targeting_log: Array[StringName] = []
## Mouse-button presses the button received: proof that the interface took the click.
var pressed_count := 0
var casts: Array = []


func before_test() -> void:
	pressed_count = 0
	order_log.clear()
	targeting_log.clear()
	casts.clear()
	container = SubViewportContainer.new()
	container.size = Vector2(VIEW_SIZE)
	add_child(container)
	viewport = SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.own_world_3d = true
	container.add_child(viewport)
	camera = Camera3D.new()
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 30.0, 30.0), Vector3.ZERO)
	viewport.add_child(EntityRegistry.new())
	viewport.add_child(_ground())
	sim = _simulation()
	viewport.add_child(sim)
	selection_channel = EventChannel.new()
	orders = EventChannel.new()
	orders.subscribe(func(event: GameEvent) -> void: order_log.append(event))
	selection = SelectionManager.new()
	selection.selection_events = selection_channel
	selection.simulation = sim
	viewport.add_child(selection)
	# After the SelectionManager: it gets the unhandled click first.
	manager = _manager(selection_channel, sim)
	manager.order_events = orders
	manager.targeting_changed.connect(func(order_type: StringName) -> void: targeting_log.append(order_type))
	viewport.add_child(manager)
	# The test dispatches by hand (a node with `_process` turns processing on when it is ready).
	manager.set_process(false)
	var hud := CanvasLayer.new()
	viewport.add_child(hud)
	var button := Button.new()
	button.position = BUTTON_RECT.position
	button.size = BUTTON_RECT.size
	button.focus_mode = Control.FOCUS_NONE
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			pressed_count += 1)
	hud.add_child(button)
	await get_tree().physics_frame
	await get_tree().physics_frame


func after_test() -> void:
	_key(KEY_SHIFT, false)
	_key(KEY_A, false)
	_mouse_button(MOUSE_BUTTON_LEFT, Vector2(10, 10), false)
	_mouse_button(MOUSE_BUTTON_RIGHT, Vector2(10, 10), false)
	await _settle()
	remove_child(container)
	container.free()


func _ground() -> StaticBody3D:
	var ground := StaticBody3D.new()
	ground.add_to_group("surface")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	ground.add_child(shape)
	return ground


func _simulation() -> SimulationFacade:
	var facade := SimulationFacade.new()
	facade.driver.set(&"Paused", true)
	return facade


func _manager(channel: EventChannel, facade: SimulationFacade) -> CommandManager:
	var commands := CursorSpy.new()
	commands.selection_events = channel
	commands.simulation = facade
	return commands


func _prepare(facade: SimulationFacade) -> void:
	var profile := MovementProfile.new()
	profile.separation_weight = 0.0
	assert_bool(facade.prepare(profile)).is_true()


func _select_unit(at: Vector2) -> int:
	_prepare(sim)
	var id: int = sim.create_units(PackedVector2Array([at]))[0]
	selection.select_ids([id] as Array[int])
	assert_array(manager.get_selection()).is_equal([id])
	return id


func _screen(point: Vector2) -> Vector2:
	return camera.unproject_position(Vector3(point.x, 0.0, point.y))


func _queued() -> Array[Command]:
	var queued: Array[Command] = []
	for command in manager.queue.drain_valid(manager.validator, manager._view()):
		queued.append(command)
	return queued


func _issued_count() -> int:
	return order_log.filter(func(e: GameEvent) -> bool: return e.name == GameEvents.ORDER_ISSUED).size()


func _plane(position: Variant) -> Vector2:
	return Vector2(position.x, position.z) if position is Vector3 else position


func test_begin_then_a_world_click_issues_exactly_one_order() -> void:
	var id := _select_unit(Vector2.ZERO)
	assert_bool(manager.is_targeting()).is_false()
	assert_bool(manager.begin_targeting(Command.ATTACK_MOVE)).is_true()
	assert_bool(manager.is_targeting()).is_true()
	assert_str(String(manager.get_targeting_type())).is_equal(String(Command.ATTACK_MOVE))
	await _click(_screen(Vector2(6, 2)))
	assert_bool(manager.is_targeting()).is_false()
	assert_array(targeting_log).is_equal([Command.ATTACK_MOVE, &""])
	assert_int(manager.queue.command_count()).is_equal(1)
	manager.dispatch()
	sim.step_once()
	assert_int(_issued_count()).is_equal(1)
	assert_int(manager.sim_batch_count).is_equal(1)
	var queued: Array = sim.get_orders(id)
	assert_int(queued.size()).is_equal(1)
	assert_int(queued[0]["kind"]).is_equal(SimulationFacade.ORDER_KIND_ATTACK_MOVE)
	assert_float((queued[0]["target"] as Vector2).distance_to(Vector2(6, 2))).is_less(0.05)
	# The click was the order's: the SelectionManager did not see it, so the selection is kept.
	assert_array(selection.get_selected_ids()).is_equal([id])


func test_shift_appends_the_targeted_order() -> void:
	var id := _select_unit(Vector2.ZERO)
	manager.begin_targeting(Command.ATTACK_MOVE)
	_key(KEY_SHIFT, true)
	await _click(_screen(Vector2(5, 5)))
	_key(KEY_SHIFT, false)
	var queued := _queued()
	assert_int(queued.size()).is_equal(1)
	assert_str(String(queued[0].type)).is_equal(String(Command.ATTACK_MOVE))
	assert_int(queued[0].policy).is_equal(Command.POLICY_APPEND)
	assert_array(queued[0].recipients).is_equal([id])
	assert_bool(manager.is_targeting()).is_false()


func test_a_right_click_cancels_and_issues_nothing() -> void:
	_select_unit(Vector2.ZERO)
	manager.begin_targeting(Command.ATTACK_MOVE)
	await _press(MOUSE_BUTTON_RIGHT, _screen(Vector2(4, 0)))
	await _release_and_settle(MOUSE_BUTTON_RIGHT, _screen(Vector2(4, 0)))
	assert_bool(manager.is_targeting()).is_false()
	assert_array(targeting_log).is_equal([Command.ATTACK_MOVE, &""])
	# The right click ended targeting; it did not also become a MOVE.
	assert_int(manager.pick_count).is_equal(0)
	assert_bool(manager.queue.is_empty()).is_true()


func test_esc_and_the_api_cancel() -> void:
	_select_unit(Vector2.ZERO)
	manager.begin_targeting(Command.ATTACK_MOVE)
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _settle()
	assert_bool(manager.is_targeting()).is_false()
	manager.begin_targeting(Command.MOVE)
	manager.cancel_targeting()
	assert_bool(manager.is_targeting()).is_false()
	# A cancel when not targeting reports nothing.
	manager.cancel_targeting()
	assert_array(targeting_log).is_equal([Command.ATTACK_MOVE, &"", Command.MOVE, &""])
	# A world click after the cancel is a plain selection click again: no order.
	await _click(_screen(Vector2(4, 0)))
	assert_int(manager.pick_count).is_equal(0)
	assert_bool(manager.queue.is_empty()).is_true()


func test_a_click_on_the_interface_neither_fires_nor_ends_targeting() -> void:
	_select_unit(Vector2.ZERO)
	manager.begin_targeting(Command.ATTACK_MOVE)
	await _click(BUTTON_RECT.get_center())
	assert_int(pressed_count).is_equal(1)
	assert_bool(manager.is_targeting()).is_true()
	assert_int(manager.pick_count).is_equal(0)
	# A right click on the interface does not cancel it either.
	await _press(MOUSE_BUTTON_RIGHT, BUTTON_RECT.get_center())
	await _release_and_settle(MOUSE_BUTTON_RIGHT, BUTTON_RECT.get_center())
	assert_bool(manager.is_targeting()).is_true()
	await _click(_screen(Vector2(3, 0)))
	assert_bool(manager.is_targeting()).is_false()
	assert_int(manager.queue.command_count()).is_equal(1)


## The targeted order reaches the world as the A + right click order does: same rows, same run.
func test_a_targeted_order_replays_like_the_held_action_order() -> void:
	_prepare(sim)
	var other := _simulation()
	viewport.add_child(other)
	_prepare(other)
	var spawn := PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(0, 2)])
	var ids_a := sim.create_units(spawn)
	var ids_b := other.create_units(spawn)
	var layout := FormationLayout.new()
	layout.kind = FormationLayout.Kind.LINE
	manager.formation = layout
	var selected_a: Array[int] = []
	selected_a.assign(ids_a)
	var selected_b: Array[int] = []
	selected_b.assign(ids_b)
	selection.select_ids(selected_a)
	var channel_b := EventChannel.new()
	var orders_b := EventChannel.new()
	var log_b: Array[GameEvent] = []
	orders_b.subscribe(func(event: GameEvent) -> void: log_b.append(event))
	var manager_b := _manager(channel_b, other)
	manager_b.formation = layout
	manager_b.order_events = orders_b
	manager_b.set_process_unhandled_input(false)
	viewport.add_child(manager_b)
	manager_b.set_process(false)
	channel_b.emit(GameEvent.create(GameEvents.SELECTION_CHANGED, EntityId.INVALID, EntityId.INVALID, null,
		{"selected": selected_b}))
	var point := _screen(Vector2(10, -6))
	# A: the button's targeting, then a click.
	manager.begin_targeting(Command.ATTACK_MOVE)
	await _click(point)
	# B: A held during a right click, the input path of #340.
	manager.set_process_unhandled_input(false)
	selection.set_process_unhandled_input(false)
	manager_b.set_process_unhandled_input(true)
	_key(KEY_A, true)
	await _press(MOUSE_BUTTON_RIGHT, point)
	await _release_and_settle(MOUSE_BUTTON_RIGHT, point)
	_key(KEY_A, false)
	# One group order of three formation slots on each side.
	assert_int(manager.queue.size()).is_equal(1)
	assert_int(manager.queue.command_count()).is_equal(3)
	assert_int(manager_b.queue.command_count()).is_equal(3)
	manager.dispatch()
	manager_b.dispatch()
	assert_int(manager.sim_batch_count).is_equal(1)
	assert_int(manager_b.sim_batch_count).is_equal(1)
	assert_int(order_log.size()).is_equal(3)
	assert_int(log_b.size()).is_equal(order_log.size())
	for i in order_log.size():
		assert_str(String(order_log[i].name)).is_equal(String(GameEvents.ORDER_ISSUED))
		assert_str(String(order_log[i].payload["command"])).is_equal(String(log_b[i].payload["command"]))
		assert_vector(order_log[i].target).is_equal(log_b[i].target)
	for tick in 120:
		sim.step_once()
		other.step_once()
	assert_array(Array(sim.get_positions(ids_a))).is_equal(Array(other.get_positions(ids_b)))
	for i in ids_a.size():
		assert_array(sim.get_orders(ids_a[i])).is_equal(other.get_orders(ids_b[i]))


func test_a_cursor_per_order_type_is_shown_while_targeting() -> void:
	_select_unit(Vector2.ZERO)
	var texture := PlaceholderTexture2D.new()
	texture.size = Vector2(16, 16)
	manager.targeting_cursors = {Command.ATTACK_MOVE: Input.CURSOR_CROSS, Command.ABILITY: texture}
	manager.begin_targeting(Command.ATTACK_MOVE)
	assert_that(manager.get_targeting_cursor()).is_equal(Input.CURSOR_CROSS)
	# A new targeting replaces the cursor; MOVE has none.
	manager.begin_targeting(Command.MOVE)
	assert_that(manager.get_targeting_cursor()).is_null()
	manager.begin_targeting(Command.ATTACK_MOVE)
	await _click(_screen(Vector2(2, 2)))
	assert_that(manager.get_targeting_cursor()).is_null()
	assert_int(Input.get_current_cursor_shape()).is_equal(Input.CURSOR_ARROW)



func test_a_texture_cursor_uses_its_hotspot_and_gives_way_to_the_default_cursor() -> void:
	_select_unit(Vector2.ZERO)
	var spy := manager as CursorSpy
	var crosshair := PlaceholderTexture2D.new()
	crosshair.size = Vector2(16, 16)
	var pointer := PlaceholderTexture2D.new()
	pointer.size = Vector2(32, 32)
	var arrow := PlaceholderTexture2D.new()
	arrow.size = Vector2(24, 24)
	manager.targeting_cursors = {Command.ATTACK_MOVE: crosshair, Command.MOVE: pointer}
	manager.targeting_cursor_hotspots = {Command.MOVE: Vector2(2, 3)}
	# Without a default cursor, the end of targeting restores the system arrow.
	manager.begin_targeting(Command.ATTACK_MOVE)
	manager.cancel_targeting()
	assert_array(spy.custom_cursors).is_equal([[crosshair, Vector2(8, 8)], [null, Vector2.ZERO]])
	# With one, the game's own arrow comes back, with its hotspot; a hotspot entry replaces the centre.
	spy.custom_cursors.clear()
	manager.default_cursor = arrow
	manager.default_cursor_hotspot = Vector2(1, 1)
	manager.begin_targeting(Command.MOVE)
	await _click(_screen(Vector2(2, 2)))
	assert_array(spy.custom_cursors).is_equal([[pointer, Vector2(2, 3)], [arrow, Vector2(1, 1)]])


func test_begin_refuses_what_it_cannot_target_and_an_empty_selection_cancels() -> void:
	assert_bool(manager.begin_targeting(Command.ATTACK_MOVE)).is_false()
	_select_unit(Vector2.ZERO)
	assert_bool(manager.begin_targeting(Command.HOLD)).is_false()
	assert_bool(manager.begin_targeting(Command.ABILITY, {"slot": 0})).is_false()
	assert_bool(manager.is_targeting()).is_false()
	assert_array(targeting_log).is_empty()
	manager.begin_targeting(Command.ATTACK_MOVE)
	selection.select_ids([] as Array[int])
	assert_bool(manager.is_targeting()).is_false()
	assert_array(targeting_log).is_equal([Command.ATTACK_MOVE, &""])


func _cast(caster: int, kind: int, target: int, x: float, y: float, tick: int, _payload) -> Dictionary:
	casts.append([caster, kind, target, Vector2(x, y), tick])
	return {"ok": true, "reason": "", "payload": null}


func test_ability_targeting_submits_the_clicked_point_and_entity_to_the_bridge() -> void:
	var id := _select_unit(Vector2.ZERO)
	var enemy := Enemy.new()
	enemy.position = Vector3(4, 0, 4)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.position = Vector3(0, 0.5, 0)
	enemy.add_child(shape)
	viewport.add_child(enemy)
	enemy.entity_id = EntityRegistry.find_for(manager).register(enemy)
	await get_tree().physics_frame
	var bridge := AbilityRuntimeBridge.new()
	bridge.set_target_states(PackedInt64Array([id, enemy.entity_id]),
		PackedFloat32Array([0, 0, 0, 0, 1, TargetLayers.GROUND, 4, 4, 0, 1, 1, TargetLayers.GROUND]))
	bridge.register_ability({"id": "blast", "target_kind": Command.ABILITY_TARGET_POINT, "range": 20.0}, _cast)
	bridge.register_ability({"id": "bolt", "target_kind": Command.ABILITY_TARGET_ENTITY, "target_rule": 0, "range": 20.0}, _cast)
	var blast: int = bridge.grant(id, "blast")
	var bolt: int = bridge.grant(id, "bolt")
	manager.abilities = bridge
	assert_bool(manager.begin_targeting(Command.ABILITY, {"slot": blast})).is_true()
	await _click(_screen(Vector2(-3, 5)))
	assert_bool(manager.begin_targeting(Command.ABILITY, {"slot": bolt, "target_kind": Command.ABILITY_TARGET_ENTITY})).is_true()
	await _click(camera.unproject_position(Vector3(4, 0.5, 4)))
	manager.dispatch()
	assert_int(_issued_count()).is_equal(2)
	# Abilities go to the bridge, not to the simulation's order batch.
	assert_int(manager.sim_batch_count).is_equal(0)
	bridge.tick(1)
	assert_int(casts.size()).is_equal(2)
	assert_int(casts[0][0]).is_equal(id)
	assert_int(casts[0][1]).is_equal(Command.ABILITY_TARGET_POINT)
	assert_float((casts[0][3] as Vector2).distance_to(Vector2(-3, 5))).is_less(0.05)
	assert_int(casts[1][1]).is_equal(Command.ABILITY_TARGET_ENTITY)
	assert_int(casts[1][2]).is_equal(enemy.entity_id)
	for result in bridge.drain_results():
		assert_str(result["outcome"]).is_equal("Succeeded")
	# An entity ability needs an entity: a click on the ground is refused by validation.
	manager.begin_targeting(Command.ABILITY, {"slot": bolt, "target_kind": Command.ABILITY_TARGET_ENTITY})
	await _click(_screen(Vector2(-6, -6)))
	manager.dispatch()
	var failed := order_log.filter(func(e: GameEvent) -> bool: return e.name == GameEvents.ORDER_FAILED)
	assert_int(failed.size()).is_equal(1)
	assert_str(failed[0].payload["reason"]).is_equal(CommandValidator.REASON_TARGET_MISSING)


func test_a_point_order_where_nothing_is_pickable_goes_to_the_ground_point() -> void:
	var id := _select_unit(Vector2.ZERO)
	for child in viewport.get_children():
		if child.is_in_group("surface"):
			viewport.remove_child(child)
			child.free()
	await get_tree().physics_frame
	manager.begin_targeting(Command.ATTACK_MOVE)
	var commands := manager.issue_targeted(_screen(Vector2(7, -3)))
	assert_int(commands.size()).is_equal(1)
	assert_float(_plane(commands[0].target_position).distance_to(Vector2(7, -3))).is_less(0.05)
	assert_array(commands[0].recipients).is_equal([id])
	# Without targeting there is nothing to issue.
	assert_array(manager.issue_targeted(_screen(Vector2(7, -3)))).is_empty()


# --- input helpers ------------------------------------------------------------------------------------

## Presses or releases a key as a real event, so the InputMap actions follow it.
func _key(keycode: Key, pressed: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.physical_keycode = keycode
	key.shift_pressed = pressed and keycode == KEY_SHIFT
	key.pressed = pressed
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func _click(at: Vector2) -> void:
	await _press(MOUSE_BUTTON_LEFT, at)
	await _release_and_settle(MOUSE_BUTTON_LEFT, at)


## Moves the pointer there first, as a mouse does.
func _press(button_index: MouseButton, at: Vector2) -> void:
	await _move(at)
	_mouse_button(button_index, at, true)
	await _settle()


func _release_and_settle(button_index: MouseButton, at: Vector2) -> void:
	_mouse_button(button_index, at, false)
	await _settle()


func _move(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	Input.parse_input_event(event)
	await _settle()


func _mouse_button(button_index: MouseButton, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = (1 << (button_index - 1)) if pressed else 0
	event.shift_pressed = Input.is_key_pressed(KEY_SHIFT)
	Input.parse_input_event(event)


## Delivers the queued events and lets one frame run, so polling code sees them too.
func _settle() -> void:
	Input.flush_buffered_events()
	await get_tree().process_frame
