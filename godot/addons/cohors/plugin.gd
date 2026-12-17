@tool
extends EditorPlugin
## Cohors editor plugin. Registers the node types listed in plugin_types.gd (M0-07), enters the editor
## modules listed in editor/editor_modules.gd (C-21, M7-01), and adds the read-only debug dock (M7-02).
## Disabling or reloading the plugin undoes all of them. Editor-only: exports exclude the editor folder.

const PluginTypes := preload("res://addons/cohors/plugin_types.gd")
const PluginTypeRegistrar := preload("res://addons/cohors/plugin_type_registrar.gd")
const EditorModules := preload("res://addons/cohors/editor/editor_modules.gd")
const DebugDockScript := preload("res://addons/cohors/editor/debug_dock.gd")

var _registrar := PluginTypeRegistrar.new()
var _modules := EditorModuleRegistry.new()
var _dock: Control


func _enter_tree() -> void:
	for error in _registrar.register_all(PluginTypes.TYPES, add_custom_type):
		push_error("Cohors: " + error)
	for error in _modules.enter_all(EditorModules.MODULES, self):
		push_error("Cohors: " + error)
	_dock = DebugDockScript.new()
	_dock.root_provider = func() -> Node: return EditorInterface.get_edited_scene_root()
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, _dock)


func _exit_tree() -> void:
	_modules.exit_all(self)
	_registrar.unregister_all(remove_custom_type)
	if _dock:
		remove_control_from_docks(_dock)
		_dock.free()
		_dock = null
