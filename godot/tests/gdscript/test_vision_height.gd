extends GdUnitTestSuite
## M8-07: opt-in height-aware line of sight through the VisionManager, plus the ray debug overlay.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"

class Unit extends BaseEntity:
	pass

var registry: EntityRegistry
var manager: VisionManager


func before_test() -> void:
	registry = EntityRegistry.new()
	add_child(registry)
	manager = load(MANAGER_SCENE).instantiate()
	manager.fog_size = Vector2i(40, 40)
	add_child(manager)


func after_test() -> void:
	manager.free()
	registry.free()


func _unit(team: int, at: Vector3, sight: int = 20) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.sight_range = sight
	unit.position = at
	add_child(unit)
	return unit


func _ridge(height: float) -> void:
	var cells: Array[Vector2i] = []
	var heights := PackedFloat32Array()
	for y in 40:
		cells.append(Vector2i(10, y))
		heights.append(height)
	manager.set_cell_elevations(cells, heights)


func test_flat_policy_ignores_a_ridge() -> void:
	_ridge(8.0)
	var viewer := _unit(0, Vector3(5.5, 0, 12.5))
	var enemy := _unit(1, Vector3(15.5, 0, 12.5))
	manager.step_backend()
	assert_bool(manager.is_entity_visible(enemy.entity_id)).is_true()
	viewer.free()
	enemy.free()


func test_ridge_hides_an_enemy_from_a_low_viewer_and_a_hill_reveals_it() -> void:
	manager.height_aware = true
	_ridge(8.0)
	var viewer := _unit(0, Vector3(5.5, 0, 12.5))
	var enemy := _unit(1, Vector3(15.5, 0, 12.5))
	manager.step_backend()
	assert_bool(manager.is_entity_visible(enemy.entity_id)).is_false()
	assert_int(manager.get_visible_image().get_pixel(15, 12).a8).is_equal(0)
	assert_int(manager.get_visible_image().get_pixel(6, 12).a8).is_equal(255)
	# The viewer's cell moves onto a hill: the same ridge is now looked over.
	var hill: Array[Vector2i] = [Vector2i(5, 12)]
	manager.set_cell_elevations(hill, PackedFloat32Array([25.0]))
	manager.step_backend()
	assert_bool(manager.is_entity_visible(enemy.entity_id)).is_true()
	assert_int(manager.get_visible_image().get_pixel(15, 12).a8).is_equal(255)
	viewer.free()
	enemy.free()


func test_trace_ray_names_the_blocking_cell_and_overlay_draws_it() -> void:
	manager.height_aware = true
	_ridge(8.0)
	var trace := manager.trace_ray(Vector2i(5, 12), 1.6, Vector2i(15, 12))
	assert_bool(trace["visible"]).is_false()
	assert_vector(Vector2(trace["first_blocker"])).is_equal(Vector2(10, 12))
	var overlay: VisionRayDebug3D = auto_free(VisionRayDebug3D.new())
	add_child(overlay)
	assert_int(overlay.show_trace(trace, Vector2i(5, 12), Vector2i(15, 12))).is_equal(trace["samples"].size())
	assert_int(overlay.get_child_count()).is_equal(1)
	overlay.clear()
