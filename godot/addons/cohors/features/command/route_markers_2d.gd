class_name RouteMarkers2D
extends Node2D
## Draws the routes of the selected simulated units in 2D (#311, RouteMarkers): a line from each unit
## through its order targets and a numbered marker (1, 2, 3, ...) on each target. It redraws only when
## the RouteMarkers model refreshes (selection or order events), never every frame. Lengths are in
## world units; the node draws in its own space, so keep it untransformed under the world root.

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
@export var line_color := Color(0.4, 0.9, 0.4, 0.8)
@export var marker_color := Color(0.95, 0.95, 0.3, 0.95)
@export var text_color := Color.BLACK
@export_range(0.01, 10.0, 0.01, "or_greater") var line_width := 0.15
@export_range(0.01, 10.0, 0.01, "or_greater") var marker_radius := 0.6
## Font size of the waypoint numbers, in world units.
@export_range(1, 64, 1, "or_greater") var font_size := 1

## The model: routes, selection, and event subscriptions.
var markers := RouteMarkers.new()


func _init() -> void:
	markers.changed.connect(queue_redraw)


func _enter_tree() -> void:
	_rebind()


func _exit_tree() -> void:
	markers.unbind()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for route in markers.routes:
		var waypoints: PackedVector2Array = route["waypoints"]
		var points := PackedVector2Array([route["start"]])
		points.append_array(waypoints)
		draw_polyline(points, line_color, line_width)
		for i in waypoints.size():
			draw_circle(waypoints[i], marker_radius, marker_color)
			var text := str(i + 1)
			var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var baseline := waypoints[i] + Vector2(-size.x * 0.5, font.get_ascent(font_size) - size.y * 0.5)
			draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)


func _rebind() -> void:
	if is_inside_tree() and not Engine.is_editor_hint():
		markers.bind(selection_events, order_events)
