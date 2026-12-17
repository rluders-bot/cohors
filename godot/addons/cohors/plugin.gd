@tool
extends EditorPlugin
## Cohors editor plugin. Registers the node types listed in plugin_types.gd (M0-07, C-21) and the
## read-only debug dock (M7-02). Editor-only: exports exclude this plugin's editor folder.

const PluginTypes := preload("res://addons/cohors/plugin_types.gd")
const PluginTypeRegistrar := preload("res://addons/cohors/plugin_type_registrar.gd")
const DebugDockScript := preload("res://addons/cohors/editor/debug_dock.gd")

var _registrar := PluginTypeRegistrar.new()
var _dock: Control


func _enter_tree() -> void:
	for error in _registrar.register_all(PluginTypes.TYPES, add_custom_type):
		push_error("Cohors: " + error)
	_dock = DebugDockScript.new()
	_dock.root_provider = func() -> Node: return EditorInterface.get_edited_scene_root()
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _dock)


func _exit_tree() -> void:
	_registrar.unregister_all(remove_custom_type)
	if _dock:
		remove_control_from_docks(_dock)
		_dock.free()
		_dock = null
