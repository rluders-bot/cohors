@tool
extends VBoxContainer
## The Cohors Modules panel: a Tree of ModuleGraphModel rows and a list of problems. Read-only.

var _tree := Tree.new()
var _problems := RichTextLabel.new()


func _init() -> void:
	name = "CohorsModules"
	custom_minimum_size.y = 220
	var refresh := Button.new()
	refresh.text = "Refresh"
	refresh.pressed.connect(refresh_view)
	add_child(refresh)
	_tree.columns = 6
	_tree.column_titles_visible = true
	for column in 6:
		_tree.set_column_title(column, ["Module", "Inputs", "Outputs", "Depends on", "Backends", "State"][column])
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tree)
	_problems.fit_content = true
	_problems.bbcode_enabled = false
	add_child(_problems)


func _ready() -> void:
	refresh_view()


## The specs shown: the built-in modules plus every ModuleSpec resource in the project.
static func collect_specs() -> Array:
	var specs: Array = BuiltinModules.specs()
	for path in CohorsValidation.find_resource_paths():
		var spec := load(path) as ModuleSpec
		if spec != null:
			specs.append(spec)
	return specs


func refresh_view() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var specs := collect_specs()
	for row in ModuleGraphModel.rows(specs):
		var item := _tree.create_item(root)
		item.set_text(0, String(row["id"]))
		item.set_text(1, ", ".join(row["inputs"]))
		item.set_text(2, ", ".join(row["outputs"]))
		item.set_text(3, ", ".join(row["dependencies"].map(func(d: StringName) -> String: return "%s (missing)" % d if d in row["missing"] else String(d))))
		item.set_text(4, ", ".join(row["backends"].map(func(b: StringName) -> String: return ("[%s]" if b == row["backend"] else "%s") % b)))
		item.set_text(5, "enabled" if row["enabled"] else "disabled")
	var lines := PackedStringArray()
	for result in CohorsValidation.validate_module_specs(specs):
		lines.append(CohorsValidation.format(result))
	_problems.text = "\n".join(lines) if not lines.is_empty() else "No problems."
