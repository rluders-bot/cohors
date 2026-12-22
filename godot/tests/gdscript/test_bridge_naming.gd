extends GdUnitTestSuite
## #299: every C# [GlobalClass] in the addon exposes snake_case methods and signals to GDScript (AGENTS.md naming).
##
## Godot's C# script registers every method with Variant-compatible parameters, private helpers included, so the
## method check only applies to instance methods the source declares `public`: private, internal, and static C#
## helpers, and engine virtuals such as `_Process`, keep C# naming.
## Exported inspector properties are not checked: they keep their C# names so saved scenes and .tres files load.

const ADDON_ROOT := "res://addons/cohors/"
const SNAKE_CASE := "^[a-z][a-z0-9_]*$"
## Fewer than this many C# global classes means the class list did not load, not that the check passed.
const MIN_CLASSES := 20

var _snake := RegEx.create_from_string(SNAKE_CASE)


func test_addon_csharp_global_classes_expose_snake_case_methods() -> void:
	var offenders: PackedStringArray = []
	var classes := _addon_csharp_classes()
	assert_int(classes.size()).is_greater_equal(MIN_CLASSES)
	for entry: Dictionary in classes:
		var script: Script = load(entry["path"])
		var source := FileAccess.get_file_as_string(entry["path"])
		var seen := {}
		for method: Dictionary in script.get_script_method_list():
			var method_name: String = method["name"]
			# Engine virtuals (_Ready, _Process) keep Godot's C# names; statics are C# helpers, not instance API.
			if method_name.begins_with("_") or method["flags"] & METHOD_FLAG_STATIC:
				continue
			if seen.has(method_name) or _snake.search(method_name) != null:
				continue
			seen[method_name] = true
			if _declares_public_method(source, method_name):
				offenders.append("%s.%s()" % [entry["class"], method_name])
	assert_array(offenders).override_failure_message(
		"public PascalCase methods reachable from GDScript: %s" % ", ".join(offenders)).is_empty()


func test_addon_csharp_global_classes_expose_snake_case_signals() -> void:
	var offenders: PackedStringArray = []
	for entry: Dictionary in _addon_csharp_classes():
		var script: Script = load(entry["path"])
		for sig: Dictionary in script.get_script_signal_list():
			if _snake.search(sig["name"]) == null:
				offenders.append("%s.%s" % [entry["class"], sig["name"]])
	assert_array(offenders).override_failure_message(
		"PascalCase signals reachable from GDScript: %s" % ", ".join(offenders)).is_empty()


func test_public_detection_ignores_private_helpers() -> void:
	var source := "\tpublic void configure(int a) {}\n\tpublic int GetValue() => 1;\n" \
		+ "\tprivate static int Helper(int a) => a;\n\tinternal bool Flush(bool r) => r;\n" \
		+ "\tpublic override string ToString() => \"\";\n\tprotected override bool IsWalkablePoint(Vector2 p) => true;\n"
	assert_bool(_declares_public_method(source, "GetValue")).is_true()
	assert_bool(_declares_public_method(source, "ToString")).is_true()
	assert_bool(_declares_public_method(source, "Helper")).is_false()
	assert_bool(_declares_public_method(source, "Flush")).is_false()
	assert_bool(_declares_public_method(source, "IsWalkablePoint")).is_false()


func _addon_csharp_classes() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		var path: String = entry["path"]
		if entry["language"] == &"C#" and path.begins_with(ADDON_ROOT):
			found.append(entry)
	return found


## True when `source` declares `method_name` as a public method (any modifiers and return type).
func _declares_public_method(source: String, method_name: String) -> bool:
	var pattern := "(?m)^\\s*public\\s+(?:(?:static|override|virtual|new|sealed|async|unsafe|partial)\\s+)*" \
		+ "[\\w<>\\[\\],.?]+(?:\\s*<[^>]*>)?\\s+" + method_name + "\\s*\\("
	return RegEx.create_from_string(pattern).search(source) != null
