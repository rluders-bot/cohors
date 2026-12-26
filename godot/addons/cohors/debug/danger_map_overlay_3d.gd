@tool
@icon("res://addons/cohors/icons/vision_overlay.svg")
class_name DangerMapOverlay3D
extends Node3D
## 3D debug overlay of a team's danger map (#454): the same drawing as DangerMapOverlay2D on the (x, z) plane at
## `height`, in one ImmediateMesh that exists only while the overlay is active (nothing is saved into the scene).
## Off unless `enabled_at_runtime`; when off it frees its mesh and does not process.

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
## World height of the drawing, just above the vision overlay.
@export var height := 0.08:
	set(value):
		height = value
		refresh()

var stats := {"drawn_cells": 0, "truncated": false, "sightings": 0}
var model := DangerMapOverlayModel.new()

var _mesh_instance: MeshInstance3D
var _dirty := false
var _last_tick := -1
## The team drawn last: a change of the manager's observing team redraws without a new tick.
var _last_team := -1


## Cells and sightings drawn; empty while the overlay is off or has drawn nothing.
func get_debug_stats() -> Dictionary:
	return stats.duplicate() if is_active() and int(stats["drawn_cells"]) + int(stats["sightings"]) > 0 else {}


func is_active() -> bool:
	return enabled_at_runtime and not Engine.is_editor_hint()


func refresh() -> void:
	_dirty = true
	_last_tick = -1
	if is_inside_tree():
		set_process(true)


func _ready() -> void:
	add_to_group(VisionOverlayModel.GROUP) # the debug dock toggles every node in this group
	add_to_group(VisionOverlayModel.STATS_GROUP)
	refresh()


func _exit_tree() -> void:
	_release()


func _process(_delta: float) -> void:
	if not is_active():
		if _dirty:
			redraw()
		else:
			set_process(false)
		return
	var manager := model.manager
	if manager != null and is_instance_valid(manager) and (manager.get_tick() != _last_tick or model.shown_team() != _last_team):
		_dirty = true
	if _dirty:
		redraw()


## Rebuilds the drawing now (the overlay also does this on the next frame after a change or a vision update).
func redraw() -> void:
	_dirty = false
	stats = {"drawn_cells": 0, "truncated": false, "sightings": 0}
	model.manager = get_node_or_null(manager_path) as VisionManager if not manager_path.is_empty() else null
	model.team = team
	model.full_danger = full_danger
	if not is_active() or not model.has_memory() or not is_inside_tree():
		_release()
		return
	_last_tick = model.manager.get_tick()
	_last_team = model.shown_team()
	_ensure_mesh()
	var mesh := _mesh_instance.mesh as ImmediateMesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for entry in model.danger_cells():
		_quad(mesh, model.cell_rect(entry["cell"]), entry["color"])
		stats["drawn_cells"] += 1
	if stats["drawn_cells"] == 0:
		_quad(mesh, Rect2(), Color.TRANSPARENT) # a surface needs a vertex
	mesh.surface_end()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	if show_sightings:
		var size: float = model.manager.grid_cell_size
		for point in model.sightings():
			var cross := model.mark(point, size)
			_line(mesh, cross[0], cross[1], Color(1, 1, 1, 0.9))
			_line(mesh, cross[2], cross[3], Color(1, 1, 1, 0.9))
			stats["sightings"] += 1
	if stats["sightings"] == 0:
		_line(mesh, Vector2.ZERO, Vector2.ZERO, Color.TRANSPARENT)
	mesh.surface_end()


func _ensure_mesh() -> void:
	if _mesh_instance != null:
		return
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "DangerMapOverlayMesh"
	_mesh_instance.mesh = ImmediateMesh.new()
	_mesh_instance.top_level = true
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh_instance.material_override = material
	add_child(_mesh_instance, false, Node.INTERNAL_MODE_BACK)


func _release() -> void:
	if _mesh_instance:
		_mesh_instance.free()
		_mesh_instance = null


func _point(p: Vector2) -> Vector3:
	return Vector3(p.x, height, p.y)


func _quad(mesh: ImmediateMesh, r: Rect2, color: Color) -> void:
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for index in [0, 1, 2, 0, 2, 3]:
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(_point(corners[index]))


func _line(mesh: ImmediateMesh, a: Vector2, b: Vector2, color: Color) -> void:
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(_point(a))
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(_point(b))
