class_name RouteMarkers3D
extends Node3D
## Draws the routes of the selected simulated units in 3D (#311, RouteMarkers) on the (x, z) plane at
## `height`: one ImmediateMesh holds a line from each unit through its order targets and a diamond on
## each target, and a billboard Label3D numbers each target (1, 2, 3, ...). Labels are pooled and the
## mesh is rebuilt only when the RouteMarkers model refreshes (selection or order events), never every
## frame. The node draws in its own space, so keep it untransformed under the world root.

## Where the orders come from.
@export var simulation: SimulationFacade:
	set(value):
		simulation = value
		markers.simulation = value
## SELECTION_CHANGED source (E-02).
@export var selection_events: EventChannel:
	set(value):
		selection_events = value
		_rebind()
## ORDER_* source (E-03), e.g. the channel SimulationFacade.emit_order_events fills.
@export var order_events: EventChannel:
	set(value):
		order_events = value
		_rebind()
## Most selected units drawn.
@export_range(1, 1024, 1, "or_greater") var max_routes := 64:
	set(value):
		max_routes = value
		markers.max_routes = value
## Height of the lines and markers above the ground plane.
@export var height := 0.1
@export var line_color := Color(0.4, 0.9, 0.4, 0.9)
@export var marker_color := Color(0.95, 0.95, 0.3, 1.0)
@export_range(0.01, 10.0, 0.01, "or_greater") var marker_radius := 0.6
## Label height above the marker.
@export var label_offset := 1.0
@export_range(1, 256, 1, "or_greater") var label_font_size := 48
@export_range(0.001, 1.0, 0.001) var label_pixel_size := 0.02

## The model: routes, selection, and event subscriptions.
var markers := RouteMarkers.new()

var _mesh_instance: MeshInstance3D
var _labels: Array[Label3D] = []


func _init() -> void:
	markers.changed.connect(_rebuild)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "Routes"
	_mesh_instance.mesh = ImmediateMesh.new()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	_mesh_instance.material_override = material
	add_child(_mesh_instance, false, INTERNAL_MODE_FRONT)


func _enter_tree() -> void:
	_rebind()


func _exit_tree() -> void:
	markers.unbind()


## Number labels currently shown, one per waypoint.
func visible_label_count() -> int:
	return _labels.filter(func(label: Label3D) -> bool: return label.visible).size()


## The texts of the shown labels, in route order.
func label_texts() -> Array[String]:
	var texts: Array[String] = []
	for label in _labels:
		if label.visible:
			texts.append(label.text)
	return texts


func _rebuild() -> void:
	var mesh := _mesh_instance.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var shown := 0
	if markers.marker_count() > 0:
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for route in markers.routes:
			var waypoints: PackedVector2Array = route["waypoints"]
			var previous: Vector2 = route["start"]
			for i in waypoints.size():
				_line(mesh, previous, waypoints[i], line_color)
				_diamond(mesh, waypoints[i])
				previous = waypoints[i]
				_label(shown, waypoints[i], str(i + 1))
				shown += 1
		mesh.surface_end()
	for i in range(shown, _labels.size()):
		_labels[i].visible = false


func _label(index: int, point: Vector2, text: String) -> void:
	if index >= _labels.size():
		var created := Label3D.new()
		created.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		created.no_depth_test = true
		created.fixed_size = false
		add_child(created, false, INTERNAL_MODE_FRONT)
		_labels.append(created)
	var label := _labels[index]
	label.font_size = label_font_size
	label.pixel_size = label_pixel_size
	label.modulate = marker_color
	label.text = text
	label.position = Vector3(point.x, height + label_offset, point.y)
	label.visible = true


func _line(mesh: ImmediateMesh, a: Vector2, b: Vector2, color: Color) -> void:
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(Vector3(a.x, height, a.y))
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(Vector3(b.x, height, b.y))


func _diamond(mesh: ImmediateMesh, center: Vector2) -> void:
	var r := marker_radius
	var corners: Array[Vector2] = [center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0), center + Vector2(0, -r)]
	for i in corners.size():
		_line(mesh, corners[i], corners[(i + 1) % corners.size()], marker_color)


func _rebind() -> void:
	if is_inside_tree() and not Engine.is_editor_hint():
		markers.bind(selection_events, order_events)
