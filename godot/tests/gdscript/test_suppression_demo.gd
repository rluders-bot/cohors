extends GdUnitTestSuite
## #453: in the suppression demo, the blue line pins the red group in 2D and 3D: pinned units stop, the unit in
## cover takes less, and after a cease fire every unit recovers, loses its status effects and advances again.

const SCENES := ["res://demo/suppression/suppression_2d.tscn", "res://demo/suppression/suppression_3d.tscn"]


func test_blue_pins_red_and_red_recovers_after_a_cease_fire() -> void:
	for path: String in SCENES:
		var demo: Node = load(path).instantiate()
		add_child(demo)
		for i in 240:
			demo.step()
		var red: Array[int] = demo._red
		var pinned := red.filter(func(id: int) -> bool: return demo.suppression.is_in(id, &"pinned"))
		assert_int(pinned.size()).override_failure_message("%s: nobody pinned" % path).is_greater_equal(2)
		for id: int in pinned:
			assert_bool(demo.effects.has_effect(id, "pinned_down")).is_true()
		assert_float(demo.suppression.get_suppression(demo._in_cover)).is_less(demo.suppression.get_suppression(red[1]))
		var held: Vector3 = demo._positions[pinned[0]]
		demo.step()
		assert_vector(demo._positions[pinned[0]]).is_equal(held)
		demo.firing = false
		for i in 300:
			demo.step()
		for id: int in red:
			assert_float(demo.suppression.get_suppression(id)).is_equal(0.0)
			assert_array(demo.suppression.get_thresholds(id)).is_empty()
			assert_bool(demo.effects.has_effect(id, "pinned_down")).is_false()
			assert_bool(demo.effects.has_effect(id, "suppressed_slow")).is_false()
		var moving: Vector3 = demo._positions[red[0]]
		demo.step()
		assert_float(demo._positions[red[0]].x).is_less(moving.x)
		demo.queue_free()
		await get_tree().process_frame
