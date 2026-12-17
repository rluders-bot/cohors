extends Node
## Vision overlay demo (M5-05): a 40x30 grid with walls, three viewers (one with a 90 degree cone) and
## enemies that appear and hide as the grid decides, shown with the vision overlay in 2D or 3D. The same
## logical scene runs in both; elevation and camera do not change what is seen.
##
## Keys: O overlay on/off, 1 hidden, 2 explored, 3 visible, 4 blocked, 5 radii, 6 cones.
## Left click moves the first viewer.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const WIDTH := 40
const HEIGHT := 30
const WALLS := [Vector2i(14, 8), Vector2i(14, 9), Vector2i(14, 10), Vector2i(14, 11), Vector2i(14, 12),
	Vector2i(26, 18), Vector2i(27, 18), Vector2i(28, 18), Vector2i(29, 18)]
## [team, plane position, sight range, facing, cone angle]
const VIEWERS := [
	[0, Vector2(8.5, 10.5), 7, Vector2.ZERO, 0.0],
	[0, Vector2(22.5, 22.5), 6, Vector2(1, 0), PI / 2.0],
	[0, Vector2(6.5, 24.5), 4, Vector2.ZERO, 0.0],
]
const ENEMIES := [Vector2(12.5, 10.5), Vector2(17.5, 10.5), Vector2(26.5, 22.5), Vector2(18.5, 22.5), Vector2(6.5, 20.5)]

@export_enum("2D:2", "3D:3") var dimension := 2

var _manager: VisionManager
var _overlay: Node
var _viewer_one: Node


class Unit2D extends UnitEntity2D:
	var vision_facing := Vector2.ZERO
	var vision_cone_angle := 0.0

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 0.35, Color(0.3, 0.8, 1.0) if team == 0 else Color(1.0, 0.3, 0.3))


class Unit3D extends BaseEntity:
	var vision_facing := Vector2.ZERO
	var vision_cone_angle := 0.0


func _ready() -> void:
	add_child(EntityRegistry.new())
	_manager = load(MANAGER_SCENE).instantiate()
	_manager.fog_size = Vector2i(WIDTH, HEIGHT)
	add_child(_manager)
	var walls: Array[Vector2i] = []
	walls.assign(WALLS)
	_manager.set_blocked_cells(walls)
	for i in VIEWERS.size():
		var entry: Array = VIEWERS[i]
		var unit := _unit(entry[0], entry[1], entry[2])
		unit.vision_facing = entry[3]
		unit.vision_cone_angle = entry[4]
		if i == 0:
			_viewer_one = unit
	for position in ENEMIES:
		_unit(1, position, 0)
	if dimension == 2:
		var camera := Camera2D.new()
		camera.position = Vector2(WIDTH, HEIGHT) * 0.5
		camera.zoom = Vector2(24, 24)
		add_child(camera)
		_overlay = VisionOverlay2D.new()
	else:
		var camera := Camera3D.new()
		add_child(camera)
		camera.look_at_from_position(Vector3(WIDTH * 0.5, 34, HEIGHT * 0.5 + 18), Vector3(WIDTH * 0.5, 0, HEIGHT * 0.5))
		var light := DirectionalLight3D.new()
		add_child(light)
		light.rotation_degrees = Vector3(-60, 20, 0)
		_overlay = VisionOverlay3D.new()
	add_child(_overlay)
	_overlay.manager_path = _overlay.get_path_to(_manager)
	_overlay.enabled_at_runtime = true


func _unit(team: int, plane: Vector2, sight: int) -> Node:
	var unit: Node
	if dimension == 2:
		var u2 := Unit2D.new()
		u2.position = plane
		unit = u2
	else:
		var u3 := Unit3D.new()
		u3.position = Vector3(plane.x, 0.4, plane.y)
		var mesh := MeshInstance3D.new()
		mesh.mesh = SphereMesh.new()
		mesh.scale = Vector3.ONE * 0.7
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.3, 0.8, 1.0) if team == 0 else Color(1.0, 0.3, 0.3)
		mesh.material_override = material
		u3.add_child(mesh)
		unit = u3
	unit.team = team
	unit.sight_range = sight
	add_child(unit)
	return unit


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_O: _overlay.enabled_at_runtime = not _overlay.enabled_at_runtime
			KEY_1: _overlay.show_hidden = not _overlay.show_hidden
			KEY_2: _overlay.show_explored = not _overlay.show_explored
			KEY_3: _overlay.show_visible = not _overlay.show_visible
			KEY_4: _overlay.show_blocked = not _overlay.show_blocked
			KEY_5: _overlay.show_radii = not _overlay.show_radii
			KEY_6: _overlay.show_cones = not _overlay.show_cones
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point := _ground_point(event.position)
		if point.is_finite():
			if dimension == 2:
				_viewer_one.position = point
			else:
				_viewer_one.position = Vector3(point.x, 0.4, point.y)


func _ground_point(screen: Vector2) -> Vector2:
	if dimension == 2:
		return get_viewport().get_canvas_transform().affine_inverse() * screen
	var camera := get_viewport().get_camera_3d()
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)
	return Vector2(hit.x, hit.z) if hit != null else Vector2.INF
