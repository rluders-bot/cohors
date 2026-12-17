@tool
class_name DebugGraph
extends Control
## Rolling frame and tick graph (M7-02). Draws two series with a budget line; it redraws only when
## set_series() is called, which the dock does at its bounded refresh rate, never every frame.

const FRAME_COLOR := Color(0.4, 0.8, 1.0)
const TICK_COLOR := Color(1.0, 0.7, 0.3)
const BUDGET_COLOR := Color(1.0, 0.3, 0.3, 0.8)

var frame := PackedFloat32Array()
var tick := PackedFloat32Array()
var budget_ms := 0.0
var redraw_count := 0


func _init() -> void:
	custom_minimum_size = Vector2(0, 90)


func set_series(frame_samples: PackedFloat32Array, tick_samples: PackedFloat32Array, budget: float) -> void:
	frame = frame_samples
	tick = tick_samples
	budget_ms = budget
	queue_redraw()


func _draw() -> void:
	redraw_count += 1
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.3))
	var top := maxf(maxf(budget_ms, 1.0) * 1.25, maxf(_max_of(frame), _max_of(tick)))
	if budget_ms > 0.0:
		var y := size.y - size.y * budget_ms / top
		draw_line(Vector2(0, y), Vector2(size.x, y), BUDGET_COLOR)
	_draw_series(frame, top, FRAME_COLOR)
	_draw_series(tick, top, TICK_COLOR)


func _draw_series(values: PackedFloat32Array, top: float, color: Color) -> void:
	if values.size() < 2:
		return
	var points := PackedVector2Array()
	for i in values.size():
		points.append(Vector2(size.x * i / (values.size() - 1), size.y - size.y * minf(values[i], top) / top))
	draw_polyline(points, color, 1.5)


static func _max_of(values: PackedFloat32Array) -> float:
	var result := 0.0
	for v in values:
		result = maxf(result, v)
	return result
