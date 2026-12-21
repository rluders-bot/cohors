extends GdUnitTestSuite
## M8-07: opt-in height-aware line of sight through the VisionManager, plus the ray debug overlay.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const NAV_RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const GEOMETRY_RESOURCE := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryResource.cs"
const GEOMETRY_RUNTIME := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryRuntime.cs"

class Unit extends BaseEntity:
	pass

var registry: EntityRegistry
var manager: VisionManager
var nav: Node
var environment: Node


func before_test() -> void:
	registry = EntityRegistry.new()
	add_child(registry)
	manager = load(MANAGER_SCENE).instantiate()
	manager.fog_size = Vector2i(40, 40)
	add_child(manager)


func after_test() -> void:
	manager.free()
	if environment != null:
		environment.free()
	if nav != null:
		nav.free()
	registry.free()


func _unit(team: int, at: Vector3, sight: int = 20) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.sight_range = sight
	unit.position = at
	add_child(unit)
	return unit


## Publishes a 40x40 geometry (cells of 1 unit from the origin) with a wall of occluders at x = 10 whose
## top is `height`, through the shared EnvironmentGeometryRuntime, and hands it to the manager.
func _ridge(height: float) -> void:
	var grid: Resource = load(GRID_RESOURCE).new()
	var cost := PackedInt32Array()
	cost.resize(40 * 40)
	cost.fill(100)
	var elevation := PackedFloat32Array()
	elevation.resize(40 * 40)
	var blocked := PackedByteArray()
	blocked.resize(40 * 40)
	assert_str(grid.set_cells(40, 40, 1.0, 8, Vector2.ZERO, cost, elevation, blocked)).is_empty()
	nav = load(NAV_RUNTIME).new()
	nav.set("Grid", grid)
	add_child(nav)
	var occlusion := PackedInt32Array()
	occlusion.resize(40 * 40)
	var top := PackedFloat32Array()
	top.resize(40 * 40)
	top.fill(NAN)
	var tags := PackedInt32Array()
	tags.resize(40 * 40)
	for y in 40:
		occlusion[y * 40 + 10] = 2
		top[y * 40 + 10] = height
	var companion: Resource = load(GEOMETRY_RESOURCE).new()
	assert_str(companion.set_cells(40, 40, 8, occlusion, top, tags)).is_empty()
	environment = load(GEOMETRY_RUNTIME).new()
	environment.set("Navigation", nav)
	environment.set("Geometry", companion)
	add_child(environment)
	assert_int(environment.commit()).is_greater(0)
	manager.environment = environment


func test_flat_policy_ignores_a_ridge() -> void:
	_ridge(8.0)
	var viewer := _unit(0, Vector3(5.5, 0, 12.5))
	var enemy := _unit(1, Vector3(15.5, 0, 12.5))
	manager.step_backend()
	assert_bool(manager.is_entity_visible(enemy.entity_id)).is_true()
	viewer.free()
	enemy.free()


func test_height_aware_without_an_environment_stays_flat() -> void:
	manager.height_aware = true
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
	# A viewer whose eye is above the ridge top looks over it.
	manager.viewer_eye_height = 20.0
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
