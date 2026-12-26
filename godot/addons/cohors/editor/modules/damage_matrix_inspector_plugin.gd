@tool
extends EditorInspectorPlugin
## Replaces DamageTypes, ArmorClasses and Multipliers of a DamageTypeMatrixResource with one grid
## (#409). The resource is found by its script path, never by its C# type (#370/#371). Rounding and
## MinimumDamage keep their usual editors.

const DamageMatrixProperty := preload("res://addons/cohors/editor/modules/damage_matrix_property.gd")


func _can_handle(object: Object) -> bool:
	return DamageMatrixModel.handles(object)


func _parse_property(object: Object, _type: Variant.Type, name: String, _hint_type: PropertyHint, _hint_string: String, _usage_flags: int, _wide: bool) -> bool:
	if not StringName(name) in DamageMatrixModel.PROPERTIES:
		return false
	if name == String(DamageMatrixModel.PROPERTIES[0]):
		add_property_editor_for_multiple_properties("Damage matrix", PackedStringArray(DamageMatrixModel.PROPERTIES), DamageMatrixProperty.new(object as Resource))
	return true
