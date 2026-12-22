extends GdUnitTestSuite
## #310: control groups. ControlGroups keeps per-digit EntityId lists; SelectionManager saves them with
## Ctrl+digit, recalls them with the digit, and centres the camera on a double recall, in 2D and 3D.

const SANDBOX_2D := "res://demo/sandbox/sandbox_2d.tscn"
const CAMERA_RIG := "res://addons/cohors/features/camera/camera_controller.tscn"


## Records center_on calls instead of moving.
class FakeCamera extends Node:
	var centred: Array = []

	func center_on(point: Variant) -> void:
		centred.append(point)


var viewport: SubViewport
var registry: EntityRegistry
var manager: SelectionManager
var fake_camera: FakeCamera


func before_test() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 20.0, 20.0), Vector3.ZERO)
	registry = EntityRegistry.new()
	viewport.add_child(registry)
	manager = SelectionManager.new()
	manager.set_process(false)
	viewport.add_child(manager)
	fake_camera = FakeCamera.new()
	viewport.add_child(fake_camera)
	manager.camera = fake_camera


func after_test() -> void:
	if viewport != null:
		remove_child(viewport)
		viewport.free()


func _soldier(position: Vector3, unit_team: int = 0) -> BaseEntity:
	var body := StaticBody3D.new()
	body.set_script(BaseEntity)
	var entity := body as Node as BaseEntity
	entity.team = unit_team
	body.position = position
	var components := Node.new()
	components.name = "Components"
	body.add_child(components)
	var selectable := SelectableComponent.new()
	selectable.root_entity = entity
	components.add_child(selectable)
	viewport.add_child(body)
	return entity


func _key(digit: int, ctrl: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = (KEY_0 + digit) as Key
	event.ctrl_pressed = ctrl
	event.pressed = true
	return event


# --- ControlGroups on its own ---

func test_save_recall_and_clear_by_empty() -> void:
	var groups := ControlGroups.new()
	var changed: Array[int] = []
	groups.group_changed.connect(func(digit: int) -> void: changed.append(digit))
	assert_bool(groups.save(1, [5, 3, 5, 7] as Array[int])).is_true()
	assert_array(groups.recall(1)).contains_exactly([5, 3, 7])
	assert_array(groups.members(1)).contains_exactly([5, 3, 7])
	assert_array(groups.digits()).contains_exactly([1])
	assert_array(groups.recall(2)).is_empty()
	# Saving the same list again is not a change.
	groups.save(1, [5, 3, 7] as Array[int])
	assert_array(changed).contains_exactly([1])
	# Saving an empty selection clears the group.
	assert_bool(groups.save(1, [] as Array[int])).is_true()
	assert_array(groups.recall(1)).is_empty()
	assert_array(groups.digits()).is_empty()
	assert_array(changed).contains_exactly([1, 1])
	assert_bool(groups.save(10, [1] as Array[int])).is_false()
	assert_bool(groups.save(-1, [1] as Array[int])).is_false()


func test_clear_and_members_return_copies() -> void:
	var groups := ControlGroups.new()
	groups.save(4, [1, 2] as Array[int])
	groups.members(4).append(9)
	assert_array(groups.members(4)).contains_exactly([1, 2])
	groups.clear(4)
	assert_array(groups.members(4)).is_empty()


func test_filter_keeps_members_and_prunes_on_use() -> void:
	var alive := {1: true, 2: true, 3: true}
	var groups := ControlGroups.new(func(ids: Array[int]) -> Array[int]:
		var kept: Array[int] = []
		kept.assign(ids.filter(func(id: int) -> bool: return alive.has(id)))
		return kept)
	var changed: Array[int] = []
	groups.group_changed.connect(func(digit: int) -> void: changed.append(digit))
	groups.save(0, [1, 2, 99] as Array[int])
	assert_array(groups.members(0)).contains_exactly([1, 2])
	# A selection holding no member leaves the group as it was.
	assert_bool(groups.save(0, [99] as Array[int])).is_false()
	assert_array(groups.members(0)).contains_exactly([1, 2])
	changed.clear()
	alive.erase(1)
	assert_array(groups.recall(0)).contains_exactly([2])
	assert_array(changed).contains_exactly([0])
	alive.erase(2)
	assert_array(groups.recall(0)).is_empty()
	assert_array(groups.digits()).is_empty()


# --- SelectionManager, 3D ---

func test_ctrl_digit_saves_and_digit_recalls() -> void:
	var a := _soldier(Vector3(-4, 0, 0))
	var b := _soldier(Vector3(4, 0, 0))
	manager.select_ids([a.entity_id, b.entity_id])
	manager._unhandled_input(_key(3, true))
	assert_array(manager.control_groups.members(3)).contains_exactly([a.entity_id, b.entity_id])
	manager.clear_selection()
	manager._unhandled_input(_key(3, false))
	assert_array(manager.get_selected_ids()).contains_exactly([a.entity_id, b.entity_id])
	# Shift+digit is neither action; an unsaved digit leaves the selection alone.
	manager.clear_selection()
	var shifted := _key(3, false)
	shifted.shift_pressed = true
	manager._unhandled_input(shifted)
	manager._unhandled_input(_key(5, false))
	assert_array(manager.get_selected_ids()).is_empty()


func test_saving_an_empty_selection_clears_the_group() -> void:
	var a := _soldier(Vector3(-4, 0, 0))
	manager.select_ids([a.entity_id])
	assert_bool(manager.save_control_group(2)).is_true()
	manager.clear_selection()
	assert_bool(manager.save_control_group(2)).is_true()
	assert_array(manager.control_groups.members(2)).is_empty()
	assert_bool(manager.recall_control_group(2)).is_false()


func test_foreign_team_entities_are_not_saved() -> void:
	var own := _soldier(Vector3(-4, 0, 0))
	var enemy := _soldier(Vector3(4, 0, 0), 1)
	manager.control_groups.save(1, [own.entity_id, enemy.entity_id, EntityId.pack(77, 1)] as Array[int])
	assert_array(manager.control_groups.members(1)).contains_exactly([own.entity_id])
	assert_bool(manager.control_groups.save(2, [enemy.entity_id] as Array[int])).is_false()
	assert_array(manager.control_groups.members(2)).is_empty()
	# A member that changes team leaves the group on its next use.
	own.team = 1
	assert_array(manager.control_groups.recall(1)).is_empty()


func test_a_despawned_member_is_pruned() -> void:
	var a := _soldier(Vector3(-4, 0, 0))
	var b := _soldier(Vector3(4, 0, 0))
	var a_id := a.entity_id
	manager.select_ids([a_id, b.entity_id])
	manager.save_control_group(1)
	a.free()
	assert_array(manager.control_groups.members(1)).contains_exactly([b.entity_id])
	manager.clear_selection()
	assert_bool(manager.recall_control_group(1)).is_true()
	assert_array(manager.get_selected_ids()).contains_exactly([b.entity_id])
	b.free()
	assert_bool(manager.recall_control_group(1)).is_false()
	assert_array(manager.control_groups.digits()).is_empty()


func test_double_recall_centres_the_camera_on_the_centroid() -> void:
	var a := _soldier(Vector3(-4, 0, 2))
	var b := _soldier(Vector3(8, 0, 6))
	manager.select_ids([a.entity_id, b.entity_id])
	manager.save_control_group(7)
	manager._unhandled_input(_key(7, false))
	assert_array(fake_camera.centred).is_empty()
	manager._unhandled_input(_key(7, false))
	assert_array(fake_camera.centred).contains_exactly([Vector3(2, 0, 4)])
	# A third press starts a new double press instead of centring again.
	manager._unhandled_input(_key(7, false))
	assert_int(fake_camera.centred.size()).is_equal(1)


func test_recalls_outside_the_window_or_of_another_digit_do_not_centre() -> void:
	var a := _soldier(Vector3(-4, 0, 0))
	manager.select_ids([a.entity_id])
	manager.save_control_group(1)
	manager.save_control_group(2)
	manager.recall_control_group(1)
	manager.recall_control_group(2)
	assert_array(fake_camera.centred).is_empty()
	# The second press of 2 comes after the window closed.
	manager.double_press_window = 0.01
	OS.delay_msec(40)  # the window is measured in real time (Time.get_ticks_msec)
	manager.recall_control_group(2)
	assert_array(fake_camera.centred).is_empty()
	# A zero window turns centring off.
	manager.double_press_window = 0.0
	manager.recall_control_group(2)
	assert_array(fake_camera.centred).is_empty()


func test_3d_camera_centring_puts_the_point_in_the_view_centre() -> void:
	var rig := (load(CAMERA_RIG) as PackedScene).instantiate() as CameraController
	viewport.add_child(rig)
	var point := Vector3(12, 0, -5)
	rig.position = rig.centering_position(point)
	var camera := rig.camera
	var forward := -camera.global_basis.z
	var hit := camera.global_position + forward * (-camera.global_position.y / forward.y)
	assert_vector(hit).is_equal_approx(point, Vector3(0.001, 0.001, 0.001))
	assert_float(rig.position.y).is_equal(0.0)


# --- 2D sandbox ---

func test_2d_double_recall_centres_the_2d_camera() -> void:
	# The sandbox brings its own registry; one world at a time.
	remove_child(viewport)
	viewport.free()
	viewport = null
	var view := SubViewport.new()
	view.size = Vector2i(800, 600)
	add_child(view)
	var sandbox := (load(SANDBOX_2D) as PackedScene).instantiate() as Node2D
	view.add_child(sandbox)
	var selection := sandbox.get_node("SelectionManager") as SelectionManager
	selection.set_process(false)
	var camera := sandbox.get_node("Camera") as CameraController2D
	camera.set_process(false)
	var unit := sandbox.get_node("Unit") as Node2D
	unit.position = Vector2(150, 90)
	camera.position = Vector2.ZERO
	selection.select_ids([unit.entity_id])
	selection._unhandled_input(_key(1, true))
	selection.clear_selection()
	selection._unhandled_input(_key(1, false))
	selection._unhandled_input(_key(1, false))
	assert_array(selection.get_selected_ids()).contains_exactly([unit.entity_id])
	assert_vector(selection.control_group_centroid(1)).is_equal(Vector2(150, 90))
	assert_vector(camera.position).is_equal(camera.clamp_to_bounds(Vector2(150, 90)))
	remove_child(view)
	view.free()
