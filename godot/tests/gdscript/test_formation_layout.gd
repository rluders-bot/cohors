extends GdUnitTestSuite
## M3-06: FormationLayout, the authorable formation Resource (C-11), through its GDScript facade.

const SAVE_PATH := "user://test_formation_layout.tres"


func after_test() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _layout(kind: FormationLayout.Kind, spacing := 2.0) -> FormationLayout:
	var layout := FormationLayout.new()
	layout.kind = kind
	layout.spacing = spacing
	return layout


func test_every_kind_produces_the_requested_slot_count_with_center_to_center_spacing() -> void:
	for kind in [FormationLayout.Kind.LINE, FormationLayout.Kind.GRID, FormationLayout.Kind.WEDGE, FormationLayout.Kind.CIRCLE]:
		var layout := _layout(kind, 3.0)
		assert_array(layout.get_warnings()).is_empty()
		var slots := layout.get_slots_2d(7)
		assert_int(slots.size()).is_equal(7)
		assert_int(layout.get_slot_count(7)).is_equal(7)
		var closest := INF
		for i in slots.size():
			for j in range(i + 1, slots.size()):
				closest = minf(closest, slots[i].distance_to(slots[j]))
		assert_float(closest).is_equal_approx(3.0, 0.001)


func test_line_slot_order_is_left_to_right() -> void:
	var slots := _layout(FormationLayout.Kind.LINE).get_slots_2d(3)
	assert_vector(slots[0]).is_equal_approx(Vector2(-2, 0), Vector2(0.001, 0.001))
	assert_vector(slots[1]).is_equal_approx(Vector2(0, 0), Vector2(0.001, 0.001))
	assert_vector(slots[2]).is_equal_approx(Vector2(2, 0), Vector2(0.001, 0.001))


func test_3d_slots_lie_on_the_ground_plane_and_match_2d() -> void:
	var layout := _layout(FormationLayout.Kind.WEDGE)
	layout.orientation_degrees = 30.0
	var flat := layout.get_slots_2d(5)
	var ground := layout.get_slots_3d(5)
	assert_int(ground.size()).is_equal(5)
	for i in flat.size():
		assert_float(ground[i].y).is_equal(0.0)
		assert_float(ground[i].x).is_equal(flat[i].x)
		assert_float(ground[i].z).is_equal(flat[i].y)


func test_order_is_stable_between_calls_and_instances() -> void:
	var a := _layout(FormationLayout.Kind.GRID)
	var b := _layout(FormationLayout.Kind.GRID)
	assert_array(a.get_slots_2d(11)).is_equal(a.get_slots_2d(11))
	assert_array(a.get_slots_2d(11)).is_equal(b.get_slots_2d(11))


func test_grid_uses_every_authored_rank() -> void:
	var layout := _layout(FormationLayout.Kind.GRID)
	layout.ranks = 4
	var rows := {}
	for slot in layout.get_slots_2d(5):
		rows[snappedf(slot.y, 0.001)] = true
	assert_int(rows.size()).is_equal(4)


func test_invalid_values_warn_and_return_no_slots() -> void:
	var layout := _layout(FormationLayout.Kind.GRID, 0.0)
	layout.ranks = 0
	var warnings := layout.get_warnings()
	assert_int(warnings.size()).is_greater_equal(2)
	assert_str(" ".join(warnings)).contains("spacing").contains("ranks")
	assert_int(layout.get_slots_2d(4).size()).is_equal(0)
	assert_int(layout.get_slots_3d(4).size()).is_equal(0)
	var preview := layout.get_preview_2d(4)
	assert_int((preview.slots as PackedVector2Array).size()).is_equal(0)
	assert_array(preview.warnings).is_not_empty()


func test_slot_counts_above_the_limit_warn_and_are_clamped() -> void:
	var layout := _layout(FormationLayout.Kind.LINE)
	layout.max_slots = 4
	assert_int(layout.get_slots_2d(10).size()).is_equal(4)
	assert_int(layout.get_slot_capacity()).is_equal(4)
	layout.max_slots = FormationLayout.HARD_SLOT_LIMIT + 1
	assert_str(" ".join(layout.get_warnings())).contains("max_slots")


func test_custom_layout_uses_the_authored_offsets() -> void:
	var layout := _layout(FormationLayout.Kind.CUSTOM)
	layout.anchor = FormationLayout.Anchor.FRONT
	layout.slot_offsets = PackedVector2Array([Vector2(0, 1), Vector2(-1, 2), Vector2(1, 2)])
	assert_array(layout.get_warnings()).is_empty()
	assert_array(layout.get_slots_2d(5)).is_equal(PackedVector2Array([Vector2(0, 0), Vector2(-1, 1), Vector2(1, 1)]))


func test_previews_describe_slots_bounds_and_facing_without_a_scene() -> void:
	var layout := _layout(FormationLayout.Kind.LINE)
	var preview := layout.get_preview_2d(3)
	assert_float(preview.slot_radius).is_equal(1.0)
	assert_object(preview.bounds).is_equal(Rect2(-3, -1, 6, 2))
	var facing: PackedVector2Array = preview.facing
	assert_bool(facing[1].y < 0.0).is_true()
	var preview_3d := layout.get_preview_3d(3)
	assert_int((preview_3d.slots as PackedVector3Array).size()).is_equal(3)
	assert_object(preview_3d.bounds).is_equal(AABB(Vector3(-3, 0, -1), Vector3(6, 0, 2)))


func test_changing_a_value_emits_changed() -> void:
	var layout := _layout(FormationLayout.Kind.LINE)
	var count := [0]
	layout.changed.connect(func() -> void: count[0] += 1)
	layout.spacing = 4.0
	layout.kind = FormationLayout.Kind.CIRCLE
	assert_int(count[0]).is_equal(2)


func test_the_resource_saves_and_loads_without_loss() -> void:
	var layout := _layout(FormationLayout.Kind.WEDGE, 1.75)
	layout.ranks = 3
	layout.orientation_degrees = -45.5
	layout.anchor = FormationLayout.Anchor.BACK
	layout.max_slots = 12
	layout.slot_offsets = PackedVector2Array([Vector2(0.25, -0.5), Vector2(0, 0.125)])
	assert_int(ResourceSaver.save(layout, SAVE_PATH)).is_equal(OK)
	var loaded := ResourceLoader.load(SAVE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as FormationLayout
	assert_object(loaded).is_not_null()
	assert_int(loaded.kind).is_equal(FormationLayout.Kind.WEDGE)
	assert_float(loaded.spacing).is_equal(1.75)
	assert_int(loaded.ranks).is_equal(3)
	assert_float(loaded.orientation_degrees).is_equal(-45.5)
	assert_int(loaded.anchor).is_equal(FormationLayout.Anchor.BACK)
	assert_int(loaded.max_slots).is_equal(12)
	assert_array(loaded.slot_offsets).is_equal(layout.slot_offsets)
	assert_array(loaded.get_slots_2d(9)).is_equal(layout.get_slots_2d(9))
