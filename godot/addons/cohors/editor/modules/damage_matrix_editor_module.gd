@tool
extends EditorModule
## The damage matrix grid in the inspector of every DamageTypeMatrixResource (#409).

const InspectorPlugin := preload("res://addons/cohors/editor/modules/damage_matrix_inspector_plugin.gd")

var _inspector: EditorInspectorPlugin


func id() -> StringName:
	return &"damage_matrix"


func enter(plugin: Object) -> void:
	_inspector = InspectorPlugin.new()
	plugin.add_inspector_plugin(_inspector)


func exit(plugin: Object) -> void:
	if _inspector != null:
		plugin.remove_inspector_plugin(_inspector)
		_inspector = null
