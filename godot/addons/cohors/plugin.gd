@tool
extends EditorPlugin
## Cohors editor plugin. Registers the node types listed in plugin_types.gd (M0-07) and enters the
## editor modules listed in editor/editor_modules.gd (C-21, M7-01). Disabling or reloading the plugin
## undoes both, so nothing is registered twice.

const PluginTypes := preload("res://addons/cohors/plugin_types.gd")
const PluginTypeRegistrar := preload("res://addons/cohors/plugin_type_registrar.gd")
const EditorModules := preload("res://addons/cohors/editor/editor_modules.gd")

var _registrar := PluginTypeRegistrar.new()
var _modules := EditorModuleRegistry.new()


func _enter_tree() -> void:
	for error in _registrar.register_all(PluginTypes.TYPES, add_custom_type):
		push_error("Cohors: " + error)
	for error in _modules.enter_all(EditorModules.MODULES, self):
		push_error("Cohors: " + error)


func _exit_tree() -> void:
	_modules.exit_all(self)
	_registrar.unregister_all(remove_custom_type)
