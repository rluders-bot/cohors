@tool
class_name ResourceWarningsPanel
extends RefCounted
## What the inspector shows above a supported Resource (M7-01). A plain class, so it is testable
## outside the editor, where EditorInspectorPlugin cannot be instantiated.


## The control for `resource`: one coloured label per problem, or a single "no problems" label.
static func build(resource: Resource) -> Control:
	var box := VBoxContainer.new()
	box.name = "CohorsWarnings"
	var results := CohorsValidation.validate_resource(resource)
	if resource is ModuleSpec:
		results.append_array(_spec_wiring(resource as ModuleSpec))
	if results.is_empty():
		var ok := Label.new()
		ok.text = "Cohors: no problems"
		ok.modulate = Color(0.6, 0.85, 0.6)
		box.add_child(ok)
	for result in results:
		var label := Label.new()
		label.text = CohorsValidation.format(result)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.modulate = Color(1.0, 0.45, 0.4) if result["severity"] == ModuleRegistry.Severity.ERROR else Color(1.0, 0.85, 0.4)
		box.add_child(label)
	return box


## Wiring problems of one spec against the built-in modules and the project's other specs.
static func _spec_wiring(spec: ModuleSpec) -> Array[Dictionary]:
	var specs: Array = BuiltinModules.specs()
	for path in CohorsValidation.find_resource_paths():
		var other := load(path) as ModuleSpec
		if other != null and other.id != spec.id:
			specs.append(other)
	specs.append(spec)
	return CohorsValidation.validate_module_specs(specs).filter(func(result: Dictionary) -> bool: return spec.id.is_empty() or String(spec.id) in result["message"])
