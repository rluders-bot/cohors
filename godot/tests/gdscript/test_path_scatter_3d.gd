extends GdUnitTestSuite
## #46: PathScatter3D places copies of a scene along its parent Path3D.

var _world: Node3D
var _post: PackedScene


func before_test() -> void:
	_world = Node3D.new()
	get_tree().root.add_child(_world)
	var post := Node3D.new()
	post.name = "Post"
	_post = PackedScene.new()
	_post.pack(post)
	post.free()


func after_test() -> void:
	if is_instance_valid(_world):
		_world.free()


# A Path3D along +X from (0, 0, 0) to (length, 0, 0), with a PathScatter3D configured by `setup`.
func _scatter(length := 10.0, setup := Callable()) -> PathScatter3D:
	var path := Path3D.new()
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(length, 0, 0))
	_world.add_child(path)
	var scatter := PathScatter3D.new()
	scatter.scene = _post
	if setup.is_valid():
		setup.call(scatter)
	path.add_child(scatter)
	return scatter


func _origins(nodes: Array[Node]) -> Array:
	return nodes.map(func(node: Node) -> Vector3: return (node as Node3D).global_position.snappedf(0.001))


func _assert_points(actual: Array, expected: Array) -> void:
	assert_int(actual.size()).is_equal(expected.size())
	for i in mini(actual.size(), expected.size()):
		assert_vector(actual[i]).is_equal_approx(expected[i], Vector3.ONE * 0.001)


func _transforms(scatter: PathScatter3D) -> Array:
	return scatter.generated_nodes().map(func(node: Node) -> Transform3D: return (node as Node3D).transform)


func test_spacing_places_a_copy_every_spacing_metres_including_both_ends() -> void:
	var offsets := PathScatter3D.placement_offsets(10.0, PathScatter3D.Mode.SPACING, 2.0, 0, 0.0, 0.0)
	assert_array(Array(offsets)).is_equal([0.0, 2.0, 4.0, 6.0, 8.0, 10.0])
	# The remainder past the last whole step stays empty.
	offsets = PathScatter3D.placement_offsets(10.0, PathScatter3D.Mode.SPACING, 3.0, 0, 0.0, 0.0)
	assert_array(Array(offsets)).is_equal([0.0, 3.0, 6.0, 9.0])


func test_start_and_end_offsets_trim_the_path() -> void:
	var offsets := PathScatter3D.placement_offsets(10.0, PathScatter3D.Mode.SPACING, 2.0, 0, 1.0, 1.0)
	assert_array(Array(offsets)).is_equal([1.0, 3.0, 5.0, 7.0, 9.0])
	offsets = PathScatter3D.placement_offsets(10.0, PathScatter3D.Mode.COUNT, 0.0, 3, 2.0, 2.0)
	assert_array(Array(offsets)).is_equal([2.0, 5.0, 8.0])
	# Offsets that overlap leave no room.
	offsets = PathScatter3D.placement_offsets(10.0, PathScatter3D.Mode.COUNT, 0.0, 3, 6.0, 6.0)
	assert_array(Array(offsets)).is_empty()


func test_count_spreads_copies_evenly_and_handles_edge_counts() -> void:
	var offsets := PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.COUNT, 0.0, 5, 0.0, 0.0)
	assert_array(Array(offsets)).is_equal([0.0, 2.0, 4.0, 6.0, 8.0])
	assert_array(Array(PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.COUNT, 0.0, 1, 0.0, 0.0))).is_equal([0.0])
	assert_array(Array(PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.COUNT, 0.0, 0, 0.0, 0.0))).is_empty()
	assert_array(Array(PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.SPACING, 0.0, 5, 0.0, 0.0))).is_empty()
	# A tiny spacing on a long path is capped.
	assert_int(PathScatter3D.placement_offsets(1000.0, PathScatter3D.Mode.SPACING, 0.01, 0, 0.0, 0.0).size()).is_equal(
		PathScatter3D.MAX_COPIES)


func test_closed_path_does_not_stack_the_last_copy_on_the_first() -> void:
	var offsets := PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.COUNT, 0.0, 4, 0.0, 0.0, true)
	assert_array(Array(offsets)).is_equal([0.0, 2.0, 4.0, 6.0])
	offsets = PathScatter3D.placement_offsets(8.0, PathScatter3D.Mode.SPACING, 2.0, 0, 0.0, 0.0, true)
	assert_array(Array(offsets)).is_equal([0.0, 2.0, 4.0, 6.0])


func test_ready_generates_copies_on_the_path() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.spacing = 5.0)
	var nodes := scatter.generated_nodes()
	_assert_points(_origins(nodes), [Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(10, 0, 0)])
	for node in nodes:
		assert_object(node.owner).is_null()


func test_align_to_path_turns_forward_along_the_tangent() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.mode = PathScatter3D.Mode.COUNT; s.count = 2)
	for node: Node3D in scatter.generated_nodes():
		# Forward is -Z: along +X, so the basis z axis points to -X.
		assert_vector(node.global_basis.z).is_equal_approx(Vector3(-1, 0, 0), Vector3.ONE * 0.001)
		assert_vector(node.global_basis.y).is_equal_approx(Vector3.UP, Vector3.ONE * 0.001)
	scatter.align_to_path = false
	for node: Node3D in scatter.regenerate():
		assert_vector(node.global_basis.z).is_equal_approx(Vector3.BACK, Vector3.ONE * 0.001)


func test_same_seed_gives_the_same_copies_and_another_seed_differs() -> void:
	var setup := func(s: PathScatter3D) -> void:
		s.random_seed = 42
		s.random_yaw = 90.0
		s.random_offset = Vector3(1, 0, 1)
		s.random_scale = Vector2(0.5, 1.5)
	var first := _transforms(_scatter(10.0, setup))
	var second := _scatter(10.0, setup)
	assert_array(_transforms(second)).is_equal(first)
	second.random_seed = 7
	second.regenerate()
	assert_array(_transforms(second)).is_not_equal(first)
	# Random scale stays in its range.
	for node: Node3D in second.generated_nodes():
		var size := node.basis.get_scale().x
		assert_float(size).is_between(0.5, 1.5)


func test_changing_a_setting_regenerates_and_replaces_the_old_copies() -> void:
	var scatter := _scatter(10.0)
	var kept := Node3D.new()
	kept.name = "HandPlaced"
	scatter.add_child(kept)
	var old := scatter.generated_nodes()
	assert_int(old.size()).is_equal(6)
	scatter.spacing = 5.0
	await get_tree().process_frame
	var fresh := scatter.generated_nodes()
	assert_int(fresh.size()).is_equal(3)
	assert_int(scatter.get_child_count()).is_equal(4)
	assert_object(kept.get_parent()).is_same(scatter)
	await get_tree().process_frame
	for node in old:
		assert_bool(is_instance_valid(node)).is_false()


func test_editing_the_curve_regenerates() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.spacing = 5.0)
	var path := scatter.get_parent() as Path3D
	path.curve.set_point_position(1, Vector3(20, 0, 0))
	await get_tree().process_frame
	assert_int(scatter.generated_nodes().size()).is_equal(5)
	assert_vector((scatter.generated_nodes()[4] as Node3D).global_position).is_equal_approx(
		Vector3(20, 0, 0), Vector3.ONE * 0.01)


func test_ready_keeps_saved_copies() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.spacing = 5.0)
	var path := scatter.get_parent() as Path3D
	path.owner = null
	for node in [scatter] + scatter.generated_nodes():
		node.owner = path
	var packed := PackedScene.new()
	assert_int(packed.pack(path)).is_equal(OK)
	var loaded: Path3D = packed.instantiate()
	var copy: PathScatter3D = loaded.get_child(0)
	var saved := copy.generated_nodes()
	assert_int(saved.size()).is_equal(3)
	_world.add_child(loaded)
	assert_array(copy.generated_nodes()).is_equal(saved)


func test_bake_moves_the_copies_to_the_path_and_removes_the_node() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.spacing = 5.0)
	var path := scatter.get_parent() as Path3D
	path.position = Vector3(0, 0, 3)
	scatter.position = Vector3(1, 0, 0)
	await get_tree().process_frame
	var expected := _origins(scatter.generated_nodes())
	var baked := scatter.bake()
	assert_array(_origins(baked)).is_equal(expected)
	_assert_points(expected, [Vector3(0, 0, 3), Vector3(5, 0, 3), Vector3(10, 0, 3)])
	for node in baked:
		assert_object(node.get_parent()).is_same(path)
		assert_bool(node.has_meta(PathScatter3D.GENERATED_META)).is_false()
	assert_int(path.get_child_count()).is_equal(3)
	await get_tree().process_frame
	assert_bool(is_instance_valid(scatter)).is_false()


func test_bake_through_undo_redo_can_be_undone_and_redone() -> void:
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void: s.spacing = 5.0)
	var path := scatter.get_parent() as Path3D
	var history := UndoRedo.new()
	var baked := scatter.bake(history)
	assert_int(path.get_child_count()).is_equal(3)
	assert_bool(scatter.is_inside_tree()).is_false()
	assert_bool(history.undo()).is_true()
	assert_object(scatter.get_parent()).is_same(path)
	assert_array(scatter.generated_nodes()).is_equal(baked)
	assert_int(path.get_child_count()).is_equal(1)
	assert_bool(history.redo()).is_true()
	assert_object(baked[0].get_parent()).is_same(path)
	assert_bool(scatter.is_inside_tree()).is_false()
	history.free()
	assert_bool(is_instance_valid(scatter)).is_false()


func test_snap_to_ground_puts_copies_on_the_collider_below() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 2, 40)
	shape.shape = box
	ground.add_child(shape)
	ground.position = Vector3(0, -3, 0)  # top face at y = -2
	_world.add_child(ground)
	var scatter := _scatter(10.0, func(s: PathScatter3D) -> void:
		s.spacing = 5.0
		s.snap_to_ground = true
		s.ground_ray_length = 10.0)
	for node: Node3D in scatter.generated_nodes():
		assert_float(node.global_position.y).is_equal_approx(-2.0, 0.01)


func test_without_a_path_parent_nothing_is_placed() -> void:
	var scatter := PathScatter3D.new()
	scatter.scene = _post
	_world.add_child(scatter)
	assert_array(scatter.generated_nodes()).is_empty()
	assert_bool(scatter._get_configuration_warnings().is_empty()).is_false()


func test_demo_scene_places_posts_and_snaps_trees_to_the_ground_and_hill() -> void:
	var demo: Node3D = load("res://demo/path_scatter/path_scatter_3d.tscn").instantiate()
	_world.add_child(demo)
	var posts: PathScatter3D = demo.get_node("FencePath/FencePosts")
	assert_int(posts.generated_nodes().size()).is_greater(10)
	var trees: PathScatter3D = demo.get_node("TreePath/Trees")
	assert_int(trees.generated_nodes().size()).is_greater(10)
	var on_hill := 0
	for tree: Node3D in trees.generated_nodes():
		var y := tree.global_position.y
		assert_bool(is_equal_approx(y, 0.0) or is_equal_approx(y, 1.0)).override_failure_message(
			"tree %s at height %f is not on the ground or the hill" % [tree.name, y]).is_true()
		on_hill += 1 if is_equal_approx(y, 1.0) else 0
	assert_int(on_hill).is_greater(0)
