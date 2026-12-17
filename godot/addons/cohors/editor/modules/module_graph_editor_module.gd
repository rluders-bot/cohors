@tool
extends EditorModule
## A read-only "Cohors Modules" dock: every module's inputs, outputs, dependencies, and backends, and
## the same problems the headless validation prints (M7-01).

const ModuleGraphDock := preload("res://addons/cohors/editor/modules/module_graph_dock.gd")

var _dock: Control


func id() -> StringName:
	return &"module_graph"


func enter(plugin: Object) -> void:
	_dock = ModuleGraphDock.new()
	plugin.add_control_to_bottom_panel(_dock, "Cohors Modules")


func exit(plugin: Object) -> void:
	if _dock != null:
		plugin.remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null
