@tool
class_name EditorModule
extends RefCounted
## IEditorModule (C-21, M7-01): one optional editor feature. Subclass it, override the three methods,
## and add the script to editor_modules.gd. The plugin enters every enabled module on load and exits
## it on unload; a project turns a module off with the project setting `cohors/editor/<id>` (bool,
## default true). A module must undo in exit() everything enter() added.


## Stable id, e.g. &"inspectors". Unique among editor modules.
func id() -> StringName:
	return &""


## Adds the module's inspector plugins, docks, and menu entries to `plugin` (the EditorPlugin; typed Object so tests can pass a fake).
func enter(_plugin: Object) -> void:
	pass


## Removes what enter() added.
func exit(_plugin: Object) -> void:
	pass
