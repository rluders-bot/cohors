extends Node
## Movement demo (M3-02): units follow grid paths with the C# steering stages (seek, arrive,
## separation) through one MovementSystem; the 2D and 3D scenes differ only in `dimension`. The units
## are UnitEntity2D and UnitEntity; neither has a NavigationAgent. Left click: move every unit to the
## point. The overlay shows the walls and the path of the first unit.

const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const GRID_BACKEND := "res://addons/cohors/dotnet/Navigation/GridNavigationBackend.cs"
const RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const WIDTH := 40
const HEIGHT := 30
const STARTS: Array[Vector2] = [Vector2(4.5, 24.5), Vector2(5.5, 25.5), Vector2(3.5, 26.5), Vector2(5.5, 23.5)]

@export_enum("2D:2", "3D:3") var dimension := 2
## The profile every unit shares (one batch). Lengths are grid units in both scenes.
@export var movement_profile: MovementProfile

var movement: MovementSystem
var units: Array[Node] = []

var _overlay: Node


func _ready() -> void:
	if movement_profile == null:
		movement_profile = MovementProfile.new()
		movement_profile.max_speed = 4.0
		movement_profile.separation_radius = 1.2
		movement_profile.waypoint_tolerance = 0.5
	add_child(EntityRegistry.new())
	var runtime := _build_grid()
	var backend: Node = load(GRID_BACKEND).new()
	backend.set("Runtime", runtime)
	add_child(backend)
	var profile := NavigationProfile.new()
	profile.dimension = dimension
	backend.prepare(profile, RID())
	movement = MovementSystem.new()
	movement.navigation_backend = backend
	add_child(movement)

	if dimension == SpatialDimension.DIM_2D:
		var camera := Camera2D.new()
		camera.position = Vector2(WIDTH, HEIGHT) * 0.5
		camera.zoom = Vector2(24, 24)
		add_child(camera)
		_overlay = NavigationGridOverlay2D.new()
	else:
		var camera := Camera3D.new()
		add_child(camera)
		camera.look_at_from_position(Vector3(WIDTH * 0.5, 34, HEIGHT * 0.5 + 18), Vector3(WIDTH * 0.5, 0, HEIGHT * 0.5))
		var light := DirectionalLight3D.new()
		add_child(light)
		light.look_at_from_position(Vector3(0, 10, 0), Vector3(1, 0, 1))
		_overlay = NavigationGridOverlay3D.new()
	add_child(_overlay)
	_overlay.runtime_path = _overlay.get_path_to(runtime)
	_overlay.backend_path = _overlay.get_path_to(backend)
	_overlay.enabled_at_runtime = true
	_overlay.show_costs = false
	_overlay.show_path = true
	for start in STARTS:
		units.append(_spawn(start))
	_overlay.path_from = STARTS[0]
	_overlay.path_to = STARTS[0]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		move_all(_overlay.hover_point)


## Orders every unit to `point` on the grid plane.
func move_all(point: Vector2) -> void:
	_overlay.path_from = _sim_position(units[0])
	_overlay.path_to = point
	for unit in units:
		unit.move(point if dimension == SpatialDimension.DIM_2D else Vector3(point.x, 0.0, point.y))


func _sim_position(unit: Node) -> Vector2:
	return unit.spatial.get_sim_position()


func _build_grid() -> Node:
	var cost := PackedInt32Array()
	cost.resize(WIDTH * HEIGHT)
	cost.fill(100)
	var blocked := PackedByteArray()
	blocked.resize(WIDTH * HEIGHT)
	var elevation := PackedFloat32Array()
	elevation.resize(WIDTH * HEIGHT)
	for y in HEIGHT:
		for x in WIDTH:
			if (x == 14 and y < 22) or (x == 26 and y > 8):
				blocked[y * WIDTH + x] = 1
	var grid: Resource = load(GRID_RESOURCE).new()
	grid.set_cells(WIDTH, HEIGHT, 1.0, 8, Vector2.ZERO, cost, elevation, blocked)
	var runtime: Node = load(RUNTIME).new()
	runtime.set("Grid", grid)
	add_child(runtime)
	return runtime


func _spawn(start: Vector2) -> Node:
	var unit: Node
	if dimension == SpatialDimension.DIM_2D:
		var unit_2d := UnitEntity2D.new()
		unit_2d.movement_profile = movement_profile
		unit_2d.position = start
		var body := Polygon2D.new()
		body.polygon = PackedVector2Array([Vector2(0.45, 0), Vector2(-0.3, 0.3), Vector2(-0.3, -0.3)])
		body.color = Color(0.95, 0.55, 0.2)
		unit_2d.add_child(body)
		unit = unit_2d
	else:
		var unit_3d := UnitEntity.new()
		unit_3d.movement_profile = movement_profile
		unit_3d.position = Vector3(start.x, 0.0, start.y)
		var body := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.3
		capsule.height = 1.0
		body.mesh = capsule
		body.position.y = 0.5
		unit_3d.add_child(body)
		var nose := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.15, 0.15, 0.4)
		nose.mesh = box
		nose.position = Vector3(0, 0.75, -0.35)
		unit_3d.add_child(nose)
		unit = unit_3d
	add_child(unit)
	return unit
