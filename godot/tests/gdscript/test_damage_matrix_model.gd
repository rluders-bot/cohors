extends GdUnitTestSuite
## #409: the damage matrix grid's model. Adding, removing and moving a row or column reshapes the
## row-major multipliers so every other cell keeps its value; renaming keeps the cells; the model
## round-trips through a DamageTypeMatrixResource and the preview uses the resource's own resolve.

const Axis := DamageMatrixModel.Axis


# kinetic: light 1.0, heavy 0.25, building 0.5
# siege:   light 0.5, heavy 1.5,  building 2.0
func _model() -> DamageMatrixModel:
	return DamageMatrixModel.from_arrays(PackedStringArray(["kinetic", "siege"]),
			PackedStringArray(["light", "heavy", "building"]),
			PackedFloat32Array([1.0, 0.25, 0.5, 0.5, 1.5, 2.0]))


# The multiplier of every (type, class) pair by name, so a test can check that no cell moved.
func _cells(model: DamageMatrixModel) -> Dictionary:
	var cells := {}
	for row in model.row_count():
		for column in model.column_count():
			cells["%s/%s" % [model.damage_types[row], model.armor_classes[column]]] = model.get_multiplier(row, column)
	return cells


func _assert_kept(before: Dictionary, after: DamageMatrixModel) -> void:
	var cells := _cells(after)
	for key: String in cells:
		if before.has(key):
			assert_float(cells[key]).override_failure_message("cell %s moved" % key).is_equal_approx(before[key], 0.0001)


func test_add_a_row_keeps_every_cell_and_fills_ones() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.add(Axis.DAMAGE_TYPE, "fire", 1)).is_true()
	assert_array(Array(model.damage_types)).is_equal(["kinetic", "fire", "siege"])
	assert_int(model.multipliers.size()).is_equal(9)
	_assert_kept(before, model)
	for column in 3:
		assert_float(model.get_multiplier(1, column)).is_equal(1.0)


func test_add_a_column_keeps_every_cell_and_fills_ones() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.add(Axis.ARMOR_CLASS, "air", 0)).is_true()
	assert_bool(model.add(Axis.ARMOR_CLASS, "naval")).is_true()
	assert_array(Array(model.armor_classes)).is_equal(["air", "light", "heavy", "building", "naval"])
	assert_int(model.multipliers.size()).is_equal(10)
	_assert_kept(before, model)
	for row in 2:
		assert_float(model.get_multiplier(row, 0)).is_equal(1.0)
		assert_float(model.get_multiplier(row, 4)).is_equal(1.0)


func test_remove_a_row_drops_only_its_cells() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.remove(Axis.DAMAGE_TYPE, 0)).is_true()
	assert_array(Array(model.damage_types)).is_equal(["siege"])
	assert_array(Array(model.multipliers)).is_equal([0.5, 1.5, 2.0])
	_assert_kept(before, model)


func test_remove_a_column_drops_only_its_cells() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.remove(Axis.ARMOR_CLASS, 1)).is_true()
	assert_array(Array(model.armor_classes)).is_equal(["light", "building"])
	assert_array(Array(model.multipliers)).is_equal([1.0, 0.5, 0.5, 2.0])
	_assert_kept(before, model)


func test_move_a_row_carries_its_cells() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.move(Axis.DAMAGE_TYPE, 1, 0)).is_true()
	assert_array(Array(model.damage_types)).is_equal(["siege", "kinetic"])
	assert_array(Array(model.multipliers)).is_equal([0.5, 1.5, 2.0, 1.0, 0.25, 0.5])
	_assert_kept(before, model)


func test_move_a_column_carries_its_cells_both_ways() -> void:
	var model := _model()
	var before := _cells(model)
	assert_bool(model.move(Axis.ARMOR_CLASS, 0, 2)).is_true()
	assert_array(Array(model.armor_classes)).is_equal(["heavy", "building", "light"])
	_assert_kept(before, model)
	assert_bool(model.move(Axis.ARMOR_CLASS, 2, 0)).is_true()
	assert_array(Array(model.armor_classes)).is_equal(["light", "heavy", "building"])
	assert_array(Array(model.multipliers)).is_equal(Array(_model().multipliers))


func test_rename_keeps_the_cells_and_refuses_empty_or_duplicate_names() -> void:
	var model := _model()
	assert_bool(model.rename(Axis.DAMAGE_TYPE, 1, "artillery")).is_true()
	assert_bool(model.rename(Axis.ARMOR_CLASS, 2, "structure")).is_true()
	assert_array(Array(model.damage_types)).is_equal(["kinetic", "artillery"])
	assert_array(Array(model.armor_classes)).is_equal(["light", "heavy", "structure"])
	assert_array(Array(model.multipliers)).is_equal(Array(_model().multipliers))
	assert_bool(model.rename(Axis.ARMOR_CLASS, 0, "heavy")).is_false()
	assert_str(model.last_error).contains("already exists")
	assert_bool(model.rename(Axis.DAMAGE_TYPE, 0, " ")).is_false()
	assert_bool(model.add(Axis.DAMAGE_TYPE, "kinetic")).is_false()
	assert_bool(model.rename(Axis.DAMAGE_TYPE, 0, "kinetic")).is_true()  # its own name
	assert_array(Array(model.damage_types)).is_equal(["kinetic", "artillery"])


func test_invalid_indices_and_values_change_nothing() -> void:
	var model := _model()
	assert_bool(model.remove(Axis.DAMAGE_TYPE, 2)).is_false()
	assert_bool(model.move(Axis.ARMOR_CLASS, 0, 3)).is_false()
	assert_bool(model.move(Axis.ARMOR_CLASS, 1, 1)).is_false()
	assert_bool(model.set_multiplier(0, 3, 2.0)).is_false()
	assert_bool(model.set_multiplier(0, 0, -1.0)).is_false()
	assert_bool(model.set_multiplier(0, 0, INF)).is_false()
	# Finite as a 64-bit float, infinite once stored in the float32 cells.
	assert_bool(model.set_multiplier(0, 0, 1e39)).is_false()
	assert_array(Array(model.multipliers)).is_equal(Array(_model().multipliers))


func test_short_multipliers_read_as_ones_and_long_ones_are_cut() -> void:
	var short := DamageMatrixModel.from_arrays(PackedStringArray(["a", "b"]), PackedStringArray(["x"]), PackedFloat32Array([0.5]))
	assert_array(Array(short.multipliers)).is_equal([0.5, 1.0])
	var long := DamageMatrixModel.from_arrays(PackedStringArray(["a"]), PackedStringArray(["x"]), PackedFloat32Array([0.5, 3.0]))
	assert_array(Array(long.multipliers)).is_equal([0.5])


func test_round_trip_through_the_resource() -> void:
	var table := DamageTypeMatrixResource.new()
	table.DamageTypes = PackedStringArray(["kinetic", "siege"])
	table.ArmorClasses = PackedStringArray(["light", "heavy"])
	table.Multipliers = PackedFloat32Array([1.0, 0.25, 0.5, 1.5])
	assert_bool(DamageMatrixModel.handles(table)).is_true()
	assert_bool(DamageMatrixModel.handles(Resource.new())).is_false()
	var model := DamageMatrixModel.from_resource(table)
	assert_bool(model.add(Axis.DAMAGE_TYPE, "fire", 0)).is_true()
	assert_bool(model.set_multiplier(0, 1, 2.0)).is_true()
	assert_bool(model.move(Axis.ARMOR_CLASS, 1, 0)).is_true()
	model.apply_to(table)
	assert_array(Array(table.DamageTypes)).is_equal(["fire", "kinetic", "siege"])
	assert_array(Array(table.ArmorClasses)).is_equal(["heavy", "light"])
	assert_array(Array(table.Multipliers)).is_equal([2.0, 1.0, 0.25, 1.0, 1.5, 0.5])
	# The resource's own lookup agrees with the grid, by name.
	assert_float(table.get_multiplier("siege", "heavy")).is_equal(1.5)
	assert_float(table.get_multiplier("fire", "heavy")).is_equal(2.0)
	assert_int(table.resolve(9, "siege", "heavy")).is_equal(14)
	var again := DamageMatrixModel.from_resource(table)
	assert_dict(again.to_properties()).is_equal(model.to_properties())


func test_preview_uses_the_resource_rounding_and_minimum() -> void:
	var table := DamageTypeMatrixResource.new()
	table.DamageTypes = PackedStringArray(["kinetic", "siege"])
	table.ArmorClasses = PackedStringArray(["light", "heavy"])
	table.Multipliers = PackedFloat32Array([1.0, 0.25, 0.5, 1.5])
	assert_str(DamageMatrixModel.preview(table, 9, "siege", "heavy")).is_equal("9 damage of type siege against class heavy: 14")
	assert_str(DamageMatrixModel.preview(table, 1, "kinetic", "heavy")).is_equal("1 damage of type kinetic against class heavy: 1")
	table.MinimumDamage = 0
	assert_str(DamageMatrixModel.preview(table, 1, "kinetic", "heavy")).is_equal("1 damage of type kinetic against class heavy: 0")
	# A resource without its C# methods (no .NET build) gets a message, not a script error.
	assert_str(DamageMatrixModel.preview(Resource.new(), 1, "kinetic", "heavy")).contains(".NET build")


func test_colour_scale_is_weak_neutral_strong() -> void:
	var weak := DamageMatrixModel.color_for(0.25)
	var neutral := DamageMatrixModel.color_for(1.0)
	var strong := DamageMatrixModel.color_for(2.0)
	assert_bool(weak.r > weak.g).is_true()
	assert_bool(strong.g > strong.r).is_true()
	assert_float(neutral.r).is_equal_approx(neutral.g, 0.001)
	assert_bool(DamageMatrixModel.color_for(0.9).a < weak.a).is_true()
