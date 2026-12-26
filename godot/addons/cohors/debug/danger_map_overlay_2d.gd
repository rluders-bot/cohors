@tool
@icon("res://addons/cohors/icons/vision_overlay.svg")
class_name DangerMapOverlay2D
extends Node2D
## 2D debug overlay of a team's danger map (#454): cells shaded yellow to red by danger, and a cross on every
## "last seen here" sighting, drawn immediate-mode in this one node. It reads the TeamMemoryBridge set as the
## VisionManager's `team_memory`. Off unless `enabled_at_runtime` (the debug dock toggles it with the vision
## overlays); while off it draws nothing and does not process.

@export var manager_path: NodePath:
	set(value):
		manager_path = value
		refresh()
@export var enabled_at_runtime := false:
	set(value):
		enabled_at_runtime = value
		refresh()
## The team whose memory is drawn; -1 follows the manager's observing team.
@export var team := -1:
	set(value):
		team = value
		refresh()
## The danger drawn fully opaque; 0 scales to the highest danger on the grid.
@export_range(0.0, 1000.0, 0.1, "or_greater") var full_danger := 0.0:
	set(value):
		full_danger = value
		refresh()
@export var show_sightings := true:
	set(value):
		show_sightings = value
		refresh()

var stats := {"drawn_cells": 0, "truncated": false, "sightings": 0}
var model := DangerMapOverlayModel.new()

var _last_tick := -1
## The team drawn last: a change of the manager's observing team redraws without a new tick.
var _last_team := -1


## Cells and sightings drawn; empty while the overlay is off or has drawn nothing.
func get_debug_stats() -> Dictionary:
	return stats.duplicate() if is_active() and int(stats["drawn_cells"]) + int(stats["sightings"]) > 0 else {}


func is_active() -> bool:
	return enabled_at_runtime and not Engine.is_editor_hint()


func refresh() -> void:
	_last_tick = -1
	set_process(is_active())
	queue_redraw()


func _ready() -> void:
	add_to_group(VisionOverlayModel.GROUP) # the debug dock toggles every node in this group
	add_to_group(VisionOverlayModel.STATS_GROUP)
	refresh()


func _process(_delta: float) -> void:
	var manager := model.manager
	if manager != null and is_instance_valid(manager) and (manager.get_tick() != _last_tick or model.shown_team() != _last_team):
		queue_redraw()


func _draw() -> void:
	stats = {"drawn_cells": 0, "truncated": false, "sightings": 0}
	model.manager = get_node_or_null(manager_path) as VisionManager if not manager_path.is_empty() else null
	model.team = team
	model.full_danger = full_danger
	if not is_active() or not model.has_memory():
		return
	_last_tick = model.manager.get_tick()
	_last_team = model.shown_team()
	for entry in model.danger_cells():
		draw_rect(model.cell_rect(entry["cell"]), entry["color"])
		stats["drawn_cells"] += 1
	if show_sightings:
		var size: float = model.manager.grid_cell_size
		for point in model.sightings():
			var cross := model.mark(point, size)
			draw_line(cross[0], cross[1], Color(1, 1, 1, 0.9), 1.0)
			draw_line(cross[2], cross[3], Color(1, 1, 1, 0.9), 1.0)
			stats["sightings"] += 1
