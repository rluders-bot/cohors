extends Node
## Movement domains demo (M11-01): ground, water and air units move through one MovementSystem routed
## through a DomainNavigation. Each domain has its own grid backend: ground is blocked over the lake,
## water is blocked over land, air is open. A shore joins ground and water, a landing pad joins ground
## and air. The 2D and 3D scenes differ only in `dimension`; aircraft fly at AIR_HEIGHT in 3D.
## Left click: every unit moves to the point inside its own domain (a tank cannot enter the lake, a
## boat cannot go ashore). The overlay draws the cheapest cross-domain route of the first tank to the
## point (find_route), which crosses the shore when the point is on the lake.

const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const GRID_BACKEND := "res://addons/cohors/dotnet/Navigation/GridNavigationBackend.cs"
const RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const WIDTH := 40
const HEIGHT := 30
## The lake, in cells.
const LAKE := Rect2i(16, 6, 12, 18)
const WATER := &"water"
const AIR := &"air"
const AIR_HEIGHT := 6.0
const SHORE_GROUND := Vector2(14.5, 15.5)
const SHORE_WATER := Vector2(17.5, 15.5)
const PAD := Vector2(6.5, 6.5)
const COLORS := {&"ground": Color(0.95, 0.55, 0.2), &"water": Color(0.2, 0.55, 0.95), &"air": Color(0.9, 0.9, 0.95)}
const STARTS := {
	&"ground": [Vector2(4.5, 22.5), Vector2(5.5, 23.5), Vector2(4.5, 24.5)],
	&"water": [Vector2(20.5, 10.5), Vector2(22.5, 12.5)],
	&"air": [PAD],
}

@export_enum("2D:2", "3D:3") var dimension := 2

var movement: MovementSystem
var navigation: DomainNavigation
## Domain id -> its units.
var units: Dictionary = {}
## The last route drawn (DomainNavigation legs).
var route: Array = []

var _profile: MovementProfile
var _status: Dictionary = {}
var _label: Label
var _canvas: Node2D
var _camera: Camera3D
var _route_mesh: ImmediateMesh


func _ready() -> void:
	_profile = MovementProfile.new()
	_profile.max_speed = 4.0
	_profile.separation_radius = 1.2
	_profile.waypoint_tolerance = 0.5
	add_child(EntityRegistry.new())
	var registry := MovementDomainRegistry.new()
	registry.register(MovementDomain.make(WATER, dimension))
	registry.register(MovementDomain.make(AIR, dimension))
	navigation = DomainNavigation.new(registry)
	for domain: StringName in [MovementDomain.GROUND, WATER, AIR]:
		var reason := navigation.bind_backend(domain, _backend(domain))
		if reason != DomainNavigation.Reason.OK:
			push_error("movement domains demo: cannot bind %s (%s)" % [domain, DomainNavigation.describe(reason)])
	for connector: DomainConnector in [
			DomainConnector.make(&"shore", &"shore", MovementDomain.GROUND, _point(SHORE_GROUND), WATER, _point(SHORE_WATER), 1.0),
			DomainConnector.make(&"pad", &"landing", MovementDomain.GROUND, _point(PAD), AIR, _point(PAD, AIR_HEIGHT), 2.0)]:
		var reason := navigation.add_connector(connector)
		if reason != DomainNavigation.Reason.OK:
			push_error("movement domains demo: cannot add %s (%s)" % [connector.id, DomainNavigation.describe(reason)])
	movement = MovementSystem.new()
	movement.domain_navigation = navigation
	add_child(movement)
	_build_view()
	for domain: StringName in STARTS:
		units[domain] = []
		for start: Vector2 in STARTS[domain]:
			units[domain].append(_spawn(domain, start))
	_update_label()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Variant = _mouse_point()
		if point != null:
			move_all(point)


## Orders every unit to `point` on the plane, each in its own domain, and draws the route of the first
## tank to it (on the lake: through the shore).
func move_all(point: Vector2) -> void:
	for domain: StringName in units:
		for unit: Node in units[domain]:
			_status[unit] = "moving"
			unit.move(_point(point, AIR_HEIGHT if domain == AIR else 0.0))
	var tank: Node = units[MovementDomain.GROUND][0]
	route = navigation.find_route(MovementDomain.GROUND, _point(tank.spatial.get_sim_position()), domain_at(point), _point(point))
	_draw_route()
	_update_label()


## The domain a point of the plane lies in for the route overlay: water on the lake, else ground.
func domain_at(point: Vector2) -> StringName:
	return WATER if LAKE.has_point(Vector2i(point.floor())) else MovementDomain.GROUND


func _point(at: Vector2, height := 0.0) -> Variant:
	return at if dimension == SpatialDimension.DIM_2D else Vector3(at.x, height, at.y)


func _backend(domain: StringName) -> Node:
	var cost := PackedInt32Array()
	cost.resize(WIDTH * HEIGHT)
	cost.fill(100)
	var blocked := PackedByteArray()
	blocked.resize(WIDTH * HEIGHT)
	var elevation := PackedFloat32Array()
	elevation.resize(WIDTH * HEIGHT)
	for y in HEIGHT:
		for x in WIDTH:
			var wet := LAKE.has_point(Vector2i(x, y))
			if (domain == MovementDomain.GROUND and wet) or (domain == WATER and not wet):
				blocked[y * WIDTH + x] = 1
	var grid: Resource = load(GRID_RESOURCE).new()
	grid.set_cells(WIDTH, HEIGHT, 1.0, 8, Vector2.ZERO, cost, elevation, blocked)
	var runtime: Node = load(RUNTIME).new()
	runtime.name = "%sGrid" % String(domain).capitalize()
	runtime.set("Grid", grid)
	add_child(runtime)
	var backend: Node = load(GRID_BACKEND).new()
	backend.name = "%sNavigation" % String(domain).capitalize()
	backend.set("Runtime", runtime)
	add_child(backend)
	var profile := NavigationProfile.new()
	profile.domain = domain
	profile.dimension = dimension
	backend.prepare(profile, RID())
	return backend


func _spawn(domain: StringName, start: Vector2) -> Node:
	var profile := NavigationProfile.new()
	profile.domain = domain
	profile.dimension = dimension
	var unit: Node
	if dimension == SpatialDimension.DIM_2D:
		var unit_2d := UnitEntity2D.new()
		unit_2d.position = start
		var body := Polygon2D.new()
		var size := 0.6 if domain == AIR else 0.45
		body.polygon = PackedVector2Array([Vector2(size, 0), Vector2(-size * 0.7, size * 0.7), Vector2(-size * 0.7, -size * 0.7)])
		body.color = COLORS[domain]
		unit_2d.z_index = 2 if domain == AIR else 1
		unit_2d.add_child(body)
		unit = unit_2d
	else:
		var unit_3d := UnitEntity.new()
		unit_3d.position = Vector3(start.x, AIR_HEIGHT if domain == AIR else 0.0, start.y)
		var body := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.2, 0.2, 0.8) if domain == AIR else Vector3(0.6, 0.6, 0.9)
		box.material = _material(COLORS[domain])
		body.mesh = box
		body.position.y = 0.3
		unit_3d.add_child(body)
		unit = unit_3d
	unit.name = "%s%d" % [String(domain).capitalize(), units[domain].size()]
	unit.movement_profile = _profile
	unit.navigation_profile = profile
	add_child(unit)
	unit.movement_finished.connect(_on_unit_done.bind("arrived", unit))
	unit.movement_failed.connect(func(reason: StringName) -> void: _on_unit_done("failed: %s" % reason, unit))
	_status[unit] = "idle"
	return unit


func _on_unit_done(text: String, unit: Node) -> void:
	_status[unit] = text
	_update_label()


func _update_label() -> void:
	if _label == null:
		return
	var lines := PackedStringArray(["Left click: move every unit there, inside its own domain.",
		"Line: the first tank's route (find_route); on the lake it crosses the shore."])
	for domain: StringName in units:
		for unit: Node in units[domain]:
			lines.append("%s [%s]: %s" % [unit.name, domain, _status.get(unit, "")])
	_label.text = "\n".join(lines)


# --- View ------------------------------------------------------------------------------------

func _build_view() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	_label = Label.new()
	_label.position = Vector2(12, 12)
	hud.add_child(_label)
	if dimension == SpatialDimension.DIM_2D:
		var camera := Camera2D.new()
		camera.position = Vector2(WIDTH, HEIGHT) * 0.5
		camera.zoom = Vector2(24, 24)
		add_child(camera)
		_canvas = Node2D.new()
		_canvas.z_index = -1
		_canvas.draw.connect(_draw_2d)
		add_child(_canvas)
		return
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.look_at_from_position(Vector3(WIDTH * 0.5, 34, HEIGHT * 0.5 + 18), Vector3(WIDTH * 0.5, 0, HEIGHT * 0.5))
	var light := DirectionalLight3D.new()
	add_child(light)
	light.look_at_from_position(Vector3(0, 10, 0), Vector3(1, -1, 1))
	_add_box(Vector3(WIDTH * 0.5, -0.1, HEIGHT * 0.5), Vector3(WIDTH, 0.2, HEIGHT), Color(0.3, 0.5, 0.25))
	_add_box(Vector3(LAKE.get_center().x, -0.05, LAKE.get_center().y), Vector3(LAKE.size.x, 0.2, LAKE.size.y), Color(0.15, 0.3, 0.6))
	_add_box(Vector3((SHORE_GROUND.x + SHORE_WATER.x) * 0.5, 0.05, SHORE_GROUND.y), Vector3(SHORE_WATER.x - SHORE_GROUND.x + 1, 0.1, 1), Color(0.85, 0.8, 0.55))
	_add_box(Vector3(PAD.x, 0.05, PAD.y), Vector3(2, 0.1, 2), Color(0.6, 0.6, 0.6))
	var mesh := MeshInstance3D.new()
	_route_mesh = ImmediateMesh.new()
	mesh.mesh = _route_mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	mesh.material_override = material
	add_child(mesh)


func _add_box(center: Vector3, size: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = _material(color)
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.position = center
	add_child(mesh)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material


func _draw_2d() -> void:
	_canvas.draw_rect(Rect2(0, 0, WIDTH, HEIGHT), Color(0.3, 0.5, 0.25))
	_canvas.draw_rect(Rect2(LAKE), Color(0.15, 0.3, 0.6))
	_canvas.draw_line(SHORE_GROUND, SHORE_WATER, Color(0.85, 0.8, 0.55), 0.6)
	_canvas.draw_rect(Rect2(PAD - Vector2.ONE, Vector2(2, 2)), Color(0.6, 0.6, 0.6))
	for leg: Dictionary in route:
		var points: PackedVector2Array = leg.path
		if points.size() > 1:
			_canvas.draw_polyline(points, COLORS.get(leg.domain, Color.WHITE), 0.15)


func _draw_route() -> void:
	if _canvas != null:
		_canvas.queue_redraw()
		return
	_route_mesh.clear_surfaces()
	if not route.any(func(leg: Dictionary) -> bool: return leg.path.size() > 1):
		return
	_route_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for leg: Dictionary in route:
		var points: PackedVector3Array = leg.path
		_route_mesh.surface_set_color(COLORS.get(leg.domain, Color.WHITE))
		for i in range(1, points.size()):
			_route_mesh.surface_add_vertex(Vector3(points[i - 1].x, 0.3, points[i - 1].z))
			_route_mesh.surface_add_vertex(Vector3(points[i].x, 0.3, points[i].z))
	_route_mesh.surface_end()


## The point under the mouse on the map plane, or null.
func _mouse_point() -> Variant:
	if dimension == SpatialDimension.DIM_2D:
		return _canvas.get_global_mouse_position()
	var mouse := get_viewport().get_mouse_position()
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(_camera.project_ray_origin(mouse), _camera.project_ray_normal(mouse))
	return Vector2(hit.x, hit.z) if hit != null else null
