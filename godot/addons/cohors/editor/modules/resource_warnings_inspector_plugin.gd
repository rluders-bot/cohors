@tool
extends EditorInspectorPlugin
## A warnings box above the properties of a supported Resource. Re-reads on every inspection, so
## it shows what CohorsValidation (and so the headless command) would say about the saved values.


func _can_handle(object: Object) -> bool:
	return object is Resource and CohorsValidation.is_supported(object)


func _parse_begin(object: Object) -> void:
	add_custom_control(ResourceWarningsPanel.build(object as Resource))
