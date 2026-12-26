@tool
extends VBoxContainer
## The Overview page (#410): one row per module (ModuleGraphModel) and every problem
## validate_project.gd reports (CohorsValidation and the CohorsProjectSetup checks, as warnings), for
## the built-in modules and every supported Resource under res://. Read-only. It scans the project the first time it is shown and on Refresh,
## not when the editor starts.

var _summary := Label.new()
var _modules := Tree.new()
var _problems := Tree.new()
var _loaded := false


func _init() -> void:
	name = "CohorsOverview"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	var refresh := Button.new()
	refresh.text = "Refresh"
	refresh.pressed.connect(refresh_view)
	bar.add_child(refresh)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_summary)
	add_child(bar)
	_setup_tree(_modules, ["Module", "Inputs", "Outputs", "Depends on", "Backends", "State"])
	_setup_tree(_problems, ["Severity", "Source", "Message"])


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not _loaded and is_visible_in_tree():
		refresh_view()


## What the page shows: {paths, specs, results}, the same inputs and results as validate_project.gd.
static func collect() -> Dictionary:
	var paths := CohorsValidation.find_resource_paths()
	var specs: Array = BuiltinModules.specs()
	var results := CohorsValidation.validate_paths(paths, specs)
	results.append_array(CohorsProjectSetup.new().problems(false))
	for path in paths:
		var spec := load(path) as ModuleSpec
		if spec != null:
			specs.append(spec)
	return {"paths": paths, "specs": specs, "results": results}


func refresh_view() -> void:
	_loaded = true
	show_data(collect())


## Fills the page from collect()'s result.
func show_data(data: Dictionary) -> void:
	_modules.clear()
	var root := _modules.create_item()
	for row in ModuleGraphModel.rows(data["specs"]):
		var item := _modules.create_item(root)
		item.set_text(0, String(row["id"]))
		item.set_text(1, ", ".join(row["inputs"]))
		item.set_text(2, ", ".join(row["outputs"]))
		item.set_text(3, ", ".join(row["dependencies"].map(func(d: StringName) -> String: return "%s (missing)" % d if d in row["missing"] else String(d))))
		item.set_text(4, ", ".join(row["backends"].map(func(b: StringName) -> String: return ("[%s]" if b == row["backend"] else "%s") % b)))
		item.set_text(5, "enabled" if row["enabled"] else "disabled")
	_problems.clear()
	var problems_root := _problems.create_item()
	var results: Array[Dictionary] = data["results"]
	for result in results:
		var item := _problems.create_item(problems_root)
		var error: bool = result["severity"] == ModuleRegistry.Severity.ERROR
		item.set_text(0, "error" if error else "warning")
		item.set_custom_color(0, Color(1.0, 0.45, 0.4) if error else Color(1.0, 0.85, 0.4))
		item.set_text(1, String(result["source"]))
		item.set_text(2, String(result["message"]))
	_summary.text = "%d modules, %d resources, %d problems%s" % [
		_modules.get_root().get_child_count(), data["paths"].size(), results.size(),
		" (errors)" if CohorsValidation.has_errors(results) else ""]


## Module ids shown, in order (for tests).
func module_ids() -> PackedStringArray:
	return _column(_modules, 0)


## Problem messages shown, in order (for tests).
func problem_messages() -> PackedStringArray:
	return _column(_problems, 2)


func summary() -> String:
	return _summary.text


func _setup_tree(tree: Tree, titles: Array) -> void:
	tree.columns = titles.size()
	tree.column_titles_visible = true
	for column in titles.size():
		tree.set_column_title(column, titles[column])
	tree.hide_root = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tree)


static func _column(tree: Tree, column: int) -> PackedStringArray:
	var values := PackedStringArray()
	if tree.get_root() == null:
		return values
	for item in tree.get_root().get_children():
		values.append(item.get_text(column))
	return values
