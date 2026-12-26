@tool
extends EditorProperty
## The damage matrix grid (#409): one row per damage type, one column per armor class, a coloured
## multiplier in each cell, controls to add, rename, move and remove a row or column, and a preview
## through the resource's own `resolve`. Every edit writes DamageTypes, ArmorClasses and Multipliers
## together as one EditorUndoRedoManager action. The reshaping is DamageMatrixModel's.

const Axis := DamageMatrixModel.Axis
const PREVIEW_AMOUNT := 100

var _resource: Resource
var _root := VBoxContainer.new()
var _grid := GridContainer.new()
var _message := Label.new()
var _new_type := LineEdit.new()
var _new_class := LineEdit.new()
var _preview_amount := SpinBox.new()
var _preview_type := OptionButton.new()
var _preview_class := OptionButton.new()
var _preview_result := Label.new()
var _cells: Array[SpinBox] = []
var _shape := PackedStringArray()


func _init(resource: Resource) -> void:
	_resource = resource
	_root.add_theme_constant_override(&"separation", 6)
	_grid.add_theme_constant_override(&"h_separation", 4)
	_grid.add_theme_constant_override(&"v_separation", 4)
	_root.add_child(_grid)
	_root.add_child(_adder(_new_type, "New damage type", "Add damage type", Axis.DAMAGE_TYPE))
	_root.add_child(_adder(_new_class, "New armor class", "Add armor class", Axis.ARMOR_CLASS))
	var legend := Label.new()
	legend.text = "Red: below 1 (weak)   Grey: 1 (neutral)   Green: above 1 (strong)"
	legend.modulate = Color(1, 1, 1, 0.7)
	_root.add_child(legend)
	_root.add_child(_preview_row())
	_message.modulate = Color(1.0, 0.45, 0.4)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.visible = false
	_root.add_child(_message)
	add_child(_root)
	set_bottom_editor(_root)
	_rebuild()


func _update_property() -> void:
	_refresh()


## Re-reads the resource: rebuilds the grid when the names changed, else updates the cells in place
## (so the focused cell keeps its focus while a value is typed or dragged).
func _refresh() -> void:
	if not is_instance_valid(_resource):
		return
	var model := DamageMatrixModel.from_resource(_resource)
	if _shape_of(model) != _shape:
		_rebuild()
		return
	for i in _cells.size():
		var value := model.multipliers[i]
		_cells[i].set_value_no_signal(value)
		_paint(_cells[i], value)
	_update_preview()


func _rebuild() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_cells.clear()
	var model := DamageMatrixModel.from_resource(_resource)
	_shape = _shape_of(model)
	_grid.columns = model.column_count() + 1
	var corner := Label.new()
	corner.text = "type \\ class"
	_grid.add_child(corner)
	for column in model.column_count():
		_grid.add_child(_header(Axis.ARMOR_CLASS, column, model))
	for row in model.row_count():
		_grid.add_child(_header(Axis.DAMAGE_TYPE, row, model))
		for column in model.column_count():
			_grid.add_child(_cell(row, column, model.get_multiplier(row, column)))
	_fill_options(_preview_type, model.damage_types)
	_fill_options(_preview_class, model.armor_classes)
	_update_preview()


# A name field with move and remove buttons: arrows go up/down for a damage type, left/right for a class.
func _header(axis: Axis, index: int, model: DamageMatrixModel) -> Control:
	var box: BoxContainer = HBoxContainer.new() if axis == Axis.DAMAGE_TYPE else VBoxContainer.new()
	var name_edit := LineEdit.new()
	name_edit.text = model.names(axis)[index]
	name_edit.custom_minimum_size.x = 80 * _editor_scale()
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.tooltip_text = "Rename (Enter)"
	name_edit.text_submitted.connect(func(text: String) -> void: _rename(axis, index, text, name_edit))
	name_edit.focus_exited.connect(func() -> void: _rename(axis, index, name_edit.text, name_edit))
	box.add_child(name_edit)
	var buttons := HBoxContainer.new()
	var count := model.names(axis).size()
	buttons.add_child(_button("↑" if axis == Axis.DAMAGE_TYPE else "←", "Move", index > 0, func() -> void: _move(axis, index, index - 1)))
	buttons.add_child(_button("↓" if axis == Axis.DAMAGE_TYPE else "→", "Move", index < count - 1, func() -> void: _move(axis, index, index + 1)))
	buttons.add_child(_button("✕", "Remove with its cells", true, func() -> void: _remove(axis, index)))
	box.add_child(buttons)
	return box


# The editor's display scale (2 on a high-resolution screen), so the fixed widths keep names readable; 1 outside
# the editor.
static func _editor_scale() -> float:
	return EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0


func _cell(row: int, column: int, value: float) -> Control:
	var spin := SpinBox.new()
	spin.min_value = 0.0
	spin.max_value = 10.0
	spin.allow_greater = true
	spin.step = 0.01
	spin.custom_minimum_size.x = 70 * _editor_scale()
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.set_value_no_signal(value)
	spin.value_changed.connect(func(next: float) -> void: _set_cell(row, column, next))
	_paint(spin, value)
	_cells.append(spin)
	return spin


func _adder(field: LineEdit, placeholder: String, label: String, axis: Axis) -> Control:
	var row := HBoxContainer.new()
	field.placeholder_text = placeholder
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.text_submitted.connect(func(_text: String) -> void: _add(axis, field))
	row.add_child(field)
	row.add_child(_button(label, "New cells are 1", true, func() -> void: _add(axis, field)))
	return row


func _preview_row() -> Control:
	var row := HFlowContainer.new()
	var title := Label.new()
	title.text = "Preview:"
	row.add_child(title)
	_preview_amount.min_value = 0
	_preview_amount.max_value = 100000
	_preview_amount.allow_greater = true
	_preview_amount.value = PREVIEW_AMOUNT
	_preview_amount.value_changed.connect(func(_v: float) -> void: _update_preview())
	_preview_type.item_selected.connect(func(_i: int) -> void: _update_preview())
	_preview_class.item_selected.connect(func(_i: int) -> void: _update_preview())
	row.add_child(_preview_amount)
	row.add_child(_preview_type)
	row.add_child(_preview_class)
	row.add_child(_preview_result)
	return row


func _update_preview() -> void:
	if _preview_type.selected < 0 or _preview_class.selected < 0:
		_preview_result.text = "add a damage type and an armor class to preview"
		return
	_preview_result.text = DamageMatrixModel.preview(_resource, int(_preview_amount.value),
			_preview_type.get_item_text(_preview_type.selected), _preview_class.get_item_text(_preview_class.selected))


# --- edits: each builds the next model and commits it as one undoable action ---


func _set_cell(row: int, column: int, value: float) -> void:
	var next := DamageMatrixModel.from_resource(_resource)
	if not next.set_multiplier(row, column, value):
		return
	_paint(_cells[row * next.column_count() + column], value)
	# The resource is in the name: edits of two resources share the global history and must not merge.
	_commit("Set damage multiplier %s vs %s (%s)" % [next.damage_types[row], next.armor_classes[column], _resource_label()],
			next, UndoRedo.MERGE_ENDS)


func _add(axis: Axis, field: LineEdit) -> void:
	var next := DamageMatrixModel.from_resource(_resource)
	if not next.add(axis, field.text.strip_edges()):
		_show_error(next.last_error)
		return
	field.text = ""
	_commit("Add %s" % _axis_label(axis), next)


func _rename(axis: Axis, index: int, text: String, field: LineEdit) -> void:
	var next := DamageMatrixModel.from_resource(_resource)
	if index >= next.names(axis).size() or next.names(axis)[index] == text:
		return
	if not next.rename(axis, index, text.strip_edges()):
		_show_error(next.last_error)
		field.text = next.names(axis)[index]
		return
	_commit("Rename %s" % _axis_label(axis), next)


func _move(axis: Axis, from: int, to: int) -> void:
	var next := DamageMatrixModel.from_resource(_resource)
	if next.move(axis, from, to):
		_commit("Move %s" % _axis_label(axis), next)


func _remove(axis: Axis, index: int) -> void:
	var next := DamageMatrixModel.from_resource(_resource)
	if next.remove(axis, index):
		_commit("Remove %s" % _axis_label(axis), next)


# One action over the three arrays together; the grid refreshes on do and on undo.
func _commit(action: String, next: DamageMatrixModel, merge := UndoRedo.MERGE_DISABLE) -> void:
	_show_error("")
	var undo_redo := EditorInterface.get_editor_undo_redo()
	var after := next.to_properties()
	undo_redo.create_action(action, merge, _resource)
	for property in DamageMatrixModel.PROPERTIES:
		undo_redo.add_do_property(_resource, property, after[property])
		undo_redo.add_undo_property(_resource, property, _resource.get(property))
	undo_redo.add_do_method(self, &"_refresh")
	undo_redo.add_undo_method(self, &"_refresh")
	undo_redo.commit_action()


func _resource_label() -> String:
	return _resource.resource_path if not _resource.resource_path.is_empty() else "#%d" % _resource.get_instance_id()


func _show_error(message: String) -> void:
	_message.text = message
	_message.visible = not message.is_empty()


func _paint(spin: SpinBox, value: float) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = DamageMatrixModel.color_for(value)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(2)
	spin.get_line_edit().add_theme_stylebox_override(&"normal", style)
	spin.tooltip_text = "×%s" % value


func _fill_options(options: OptionButton, names: PackedStringArray) -> void:
	var previous_index := options.selected
	var previous := options.get_item_text(previous_index) if previous_index >= 0 else ""
	options.clear()
	for item in names:
		options.add_item(item)
	if names.is_empty():
		return
	# Follow the name through a move; when it is gone (renamed or removed), keep the position.
	var index := names.find(previous)
	options.select(index if index >= 0 else clampi(previous_index, 0, names.size() - 1))


static func _button(text: String, tooltip: String, enabled: bool, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.flat = true
	button.disabled = not enabled
	button.pressed.connect(pressed)
	return button


static func _shape_of(model: DamageMatrixModel) -> PackedStringArray:
	var shape := model.damage_types.duplicate()
	shape.append("|")
	shape.append_array(model.armor_classes)
	return shape


static func _axis_label(axis: Axis) -> String:
	return "damage type" if axis == Axis.DAMAGE_TYPE else "armor class"
