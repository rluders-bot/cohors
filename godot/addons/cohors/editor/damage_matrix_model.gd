@tool
class_name DamageMatrixModel
extends RefCounted
## The damage matrix grid without the UI (#409): damage types (rows) by armor classes (columns) and
## the row-major multipliers of a DamageTypeMatrixResource. Adding, removing, renaming and moving a
## row or column reshapes the multipliers so every other cell keeps its value; a new cell is 1.
## It reads and writes the resource only through `get`, `set` and `call` (the clean-install rule,
## #370/#371: plugin-loaded scripts do not name C# types), so the inspector can load it in a fresh
## project before the C# classes are registered.

enum Axis { DAMAGE_TYPE, ARMOR_CLASS }

## The script that identifies a DamageTypeMatrixResource.
const RESOURCE_SCRIPT := "res://addons/cohors/dotnet/Combat/DamageTypeMatrixResource.cs"
## The resource properties the grid replaces, written together by every edit.
const PROPERTIES: Array[StringName] = [&"DamageTypes", &"ArmorClasses", &"Multipliers"]
const DEFAULT_MULTIPLIER := 1.0

var damage_types := PackedStringArray()
var armor_classes := PackedStringArray()
## Row-major, always damage_types.size() × armor_classes.size().
var multipliers := PackedFloat32Array()
## Why the last add or rename was refused; empty after a success.
var last_error := ""


## True when `object` is a DamageTypeMatrixResource (detected by its script path).
static func handles(object: Object) -> bool:
	if not object is Resource:
		return false
	var script := object.get_script() as Script
	return script != null and script.resource_path == RESOURCE_SCRIPT


## A model of `resource`'s three arrays. A missing cell reads as 1; cells past the last row are dropped.
static func from_resource(resource: Object) -> DamageMatrixModel:
	return from_arrays(resource.get(&"DamageTypes"), resource.get(&"ArmorClasses"), resource.get(&"Multipliers"))


static func from_arrays(types: PackedStringArray, classes: PackedStringArray, values: PackedFloat32Array) -> DamageMatrixModel:
	var model := DamageMatrixModel.new()
	model.damage_types = types.duplicate()
	model.armor_classes = classes.duplicate()
	var count := types.size() * classes.size()
	model.multipliers.resize(count)
	for i in count:
		model.multipliers[i] = values[i] if i < values.size() else DEFAULT_MULTIPLIER
	return model


## The three resource properties this model describes, keyed by property name.
func to_properties() -> Dictionary:
	return {&"DamageTypes": damage_types.duplicate(), &"ArmorClasses": armor_classes.duplicate(), &"Multipliers": multipliers.duplicate()}


## Writes the three arrays to `resource` (no undo; the inspector writes through EditorUndoRedoManager).
func apply_to(resource: Object) -> void:
	var properties := to_properties()
	for property in PROPERTIES:
		resource.set(property, properties[property])


func duplicate_model() -> DamageMatrixModel:
	return from_arrays(damage_types, armor_classes, multipliers)


func row_count() -> int:
	return damage_types.size()


func column_count() -> int:
	return armor_classes.size()


func names(axis: Axis) -> PackedStringArray:
	return damage_types if axis == Axis.DAMAGE_TYPE else armor_classes


func get_multiplier(row: int, column: int) -> float:
	if not _in_cell(row, column):
		return DEFAULT_MULTIPLIER
	return multipliers[row * column_count() + column]


func set_multiplier(row: int, column: int, value: float) -> bool:
	# The cells are float32: a finite value above about 3.4e38 would be stored as infinity, which the
	# resource rejects at run time, so check the value as it will be stored.
	var stored: float = PackedFloat32Array([value])[0]
	if not _in_cell(row, column) or not is_finite(stored) or stored < 0.0:
		return false
	multipliers[row * column_count() + column] = stored
	return true


## Why `name` cannot be a name on `axis` (at `index` when renaming, -1 when adding); empty if it can.
## Names must be non-empty and unique: an id is a name's position, so a second copy is unreachable.
func name_error(axis: Axis, name: String, index := -1) -> String:
	var label := _label(axis)
	if name.strip_edges().is_empty():
		return "a %s needs a name" % label
	var existing := names(axis).find(name)
	if existing != -1 and existing != index:
		return "%s '%s' already exists" % [label, name]
	return ""


## Adds `name` to `axis` at `at` (the end when -1): a row of 1s or a column of 1s.
func add(axis: Axis, name: String, at := -1) -> bool:
	last_error = name_error(axis, name)
	if not last_error.is_empty():
		return false
	var count := names(axis).size()
	if at < 0 or at > count:
		at = count
	var old := duplicate_model()
	var list := names(axis).duplicate()
	list.insert(at, name)
	_set_names(axis, list)
	_reshape(old, func(row: int, column: int) -> Vector2i:
		var source := Vector2i(row, column)
		var i := row if axis == Axis.DAMAGE_TYPE else column
		if i == at:
			return Vector2i(-1, -1)
		if i > at:
			source[axis] -= 1
		return source)
	return true


func rename(axis: Axis, index: int, name: String) -> bool:
	if index < 0 or index >= names(axis).size():
		last_error = "no %s at %d" % [_label(axis), index]
		return false
	last_error = name_error(axis, name, index)
	if not last_error.is_empty():
		return false
	var list := names(axis).duplicate()
	list[index] = name
	_set_names(axis, list)
	return true


## Removes the row or column at `index` with its cells.
func remove(axis: Axis, index: int) -> bool:
	if index < 0 or index >= names(axis).size():
		return false
	var old := duplicate_model()
	var list := names(axis).duplicate()
	list.remove_at(index)
	_set_names(axis, list)
	_reshape(old, func(row: int, column: int) -> Vector2i:
		var source := Vector2i(row, column)
		if source[axis] >= index:
			source[axis] += 1
		return source)
	return true


## Moves the row or column at `from` to `to`, carrying its cells.
func move(axis: Axis, from: int, to: int) -> bool:
	var count := names(axis).size()
	if from < 0 or from >= count or to < 0 or to >= count or from == to:
		return false
	var old := duplicate_model()
	var list := names(axis).duplicate()
	var moved := list[from]
	list.remove_at(from)
	list.insert(to, moved)
	_set_names(axis, list)
	_reshape(old, func(row: int, column: int) -> Vector2i:
		var source := Vector2i(row, column)
		source[axis] = _moved_source(source[axis], from, to)
		return source)
	return true


## What the resource does to `amount` of `damage_type` against `armor_class`: its own `resolve`, so
## rounding and the minimum are the runtime's. "100 damage of type kinetic against class heavy: 25".
## Without the .NET build the resource has no methods, and the preview says so.
static func preview(resource: Object, amount: int, damage_type: String, armor_class: String) -> String:
	if not resource.has_method(&"resolve"):
		return "preview needs the .NET build of DamageTypeMatrixResource"
	var resolved: int = resource.call(&"resolve", amount, damage_type, armor_class)
	return "%d damage of type %s against class %s: %d" % [amount, damage_type, armor_class, resolved]


## The cell colour of `multiplier`: red below 1 (weak), grey at 1 (neutral), green above 1 (strong),
## strongest at 0 and at 2 or more.
static func color_for(multiplier: float) -> Color:
	const NEUTRAL := Color(0.5, 0.5, 0.5, 0.35)
	const WEAK := Color(0.85, 0.25, 0.2, 0.7)
	const STRONG := Color(0.25, 0.75, 0.3, 0.7)
	if is_equal_approx(multiplier, 1.0):
		return NEUTRAL
	if multiplier < 1.0:
		return NEUTRAL.lerp(WEAK, clampf(1.0 - multiplier, 0.0, 1.0))
	return NEUTRAL.lerp(STRONG, clampf(multiplier - 1.0, 0.0, 1.0))


# Where the cell now at `index` came from when `from` moved to `to`.
static func _moved_source(index: int, from: int, to: int) -> int:
	if index == to:
		return from
	if from < to and index >= from and index < to:
		return index + 1
	if from > to and index > to and index <= from:
		return index - 1
	return index


# Rebuilds the multipliers for the current names; `source_of(row, column)` gives the cell of `old`
# a new cell copies, or (-1, -1) for a new cell.
func _reshape(old: DamageMatrixModel, source_of: Callable) -> void:
	var rows := row_count()
	var columns := column_count()
	var values := PackedFloat32Array()
	values.resize(rows * columns)
	for row in rows:
		for column in columns:
			var source: Vector2i = source_of.call(row, column)
			values[row * columns + column] = old.get_multiplier(source.x, source.y) if source.x >= 0 else DEFAULT_MULTIPLIER
	multipliers = values


func _set_names(axis: Axis, list: PackedStringArray) -> void:
	if axis == Axis.DAMAGE_TYPE:
		damage_types = list
	else:
		armor_classes = list


func _in_cell(row: int, column: int) -> bool:
	return row >= 0 and row < row_count() and column >= 0 and column < column_count()


static func _label(axis: Axis) -> String:
	return "damage type" if axis == Axis.DAMAGE_TYPE else "armor class"
