extends GdUnitTestSuite
## #316: the CC0 model kit in the 3D demos. DemoDressing3D places seeded props outside keep-clear
## shapes, with no collision unless asked; the touched 3D demos show the infantry model on their units,
## crystals on the harvesting resource nodes, and stay within the prop budget.

const DRESSED := {
	"res://demo/sandbox/sandbox_3d.tscn": [Rect2(24, 24, 100, 100)],
	"res://demo/combat/combat_3d.tscn": [Rect2(-13, -7.5, 24, 15)], # the barriers stand behind it, at x = 13
	"res://demo/harvesting/harvesting_3d.tscn": [Rect2(-10.5, -9.5, 21, 17)],
	"res://demo/construction/construction_3d.tscn": [Rect2(0, 0, 12, 8)],
}
## Every touched 3D demo stays at about 40 prop instances (#316).
const PROP_BUDGET := 40


func _dressing(random_seed := 7) -> DemoDressing3D:
	var dressing := DemoDressing3D.new()
	dressing.props = DemoModels.scenes([DemoModels.ROCK_SMALL, DemoModels.ROCK_MEDIUM, DemoModels.DRY_BUSH])
	dressing.count = 30
	dressing.region = Rect2(-20, -20, 40, 40)
	dressing.keep_clear_rects = [Rect2(-6, -6, 12, 12)] as Array[Rect2]
	dressing.keep_clear_circles = PackedVector3Array([Vector3(12, 12, 3)])
	dressing.random_seed = random_seed
	return dressing


func _boot(path: String) -> Node:
	var scene: Node = auto_free(load(path).instantiate())
	if "autoplay" in scene:
		scene.autoplay = false
	add_child(scene)
	await await_idle_frame()
	return scene


## Every generated prop in the scene: DemoDressing3D props and PathScatter3D copies.
func _props(scene: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for dressing: DemoDressing3D in scene.find_children("*", "DemoDressing3D", true, false):
		out.append_array(dressing.prop_nodes())
	for scatter: PathScatter3D in scene.find_children("*", "PathScatter3D", true, false):
		for node in scatter.generated_nodes():
			out.append(node as Node3D)
	return out


func test_placements_are_seeded_inside_the_region_and_off_the_keep_clear_shapes() -> void:
	var dressing: DemoDressing3D = auto_free(_dressing())
	var first := dressing.placements()
	assert_int(first.size()).is_greater(10)
	var again := dressing.placements()
	for i in first.size():
		assert_vector(again[i].position).is_equal(first[i].position)
	for placement in first:
		var point: Vector2 = placement.position
		var radius: float = placement.radius
		assert_bool(dressing.region.grow(0.001).has_point(point)).is_true()
		# The whole footprint, plus the spacing, stays out of the rect and the circle.
		assert_bool(Rect2(-6, -6, 12, 12).grow(radius + dressing.spacing).has_point(point)).is_false()
		assert_float(point.distance_to(Vector2(12, 12))).is_greater_equal(3.0 + radius + dressing.spacing)
		for other in first:
			if other != placement:
				assert_float(point.distance_to(other.position)).is_greater_equal(radius + float(other.radius))
	var moved: DemoDressing3D = auto_free(_dressing(8))
	assert_bool(moved.placements()[0].position == first[0].position).is_false()


func test_props_have_no_collision_unless_asked() -> void:
	var dressing := _dressing()
	add_child(dressing)
	var props := dressing.prop_nodes()
	assert_int(props.size()).is_equal(dressing.placements().size())
	assert_array(dressing.find_children("*", "CollisionObject3D", true, false)).is_empty()
	assert_array(dressing.find_children("*", "CollisionShape3D", true, false)).is_empty()
	for prop in props:
		assert_object(prop.owner).is_null() # never saved into the scene
	dressing.collision = true
	dressing.regenerate()
	assert_int(dressing.find_children("*", "StaticBody3D", true, false).size()).is_equal(props.size())
	dressing.free()


func test_count_is_capped_at_the_prop_budget() -> void:
	var dressing: DemoDressing3D = auto_free(DemoDressing3D.new())
	dressing.count = 500
	assert_int(dressing.count).is_equal(DemoDressing3D.MAX_PROPS)


func test_crystal_stage_follows_the_remaining_amount() -> void:
	assert_str(DemoModels.crystal_for(60, 60)).is_equal(DemoModels.CRYSTAL_LARGE)
	assert_str(DemoModels.crystal_for(41, 60)).is_equal(DemoModels.CRYSTAL_LARGE)
	assert_str(DemoModels.crystal_for(40, 60)).is_equal(DemoModels.CRYSTAL_MEDIUM)
	assert_str(DemoModels.crystal_for(21, 60)).is_equal(DemoModels.CRYSTAL_MEDIUM)
	assert_str(DemoModels.crystal_for(20, 60)).is_equal(DemoModels.CRYSTAL_SMALL)
	assert_str(DemoModels.crystal_for(1, 60)).is_equal(DemoModels.CRYSTAL_SMALL)
	assert_str(DemoModels.crystal_for(0, 60)).is_equal(DemoModels.CRYSTAL_DEBRIS)


func test_dressed_demos_stay_in_budget_and_keep_their_play_area_clear() -> void:
	for path: String in DRESSED:
		var scene := await _boot(path)
		var props := _props(scene)
		assert_int(props.size()).override_failure_message("%s has no props" % path).is_greater(0)
		assert_int(props.size()).override_failure_message("%s has %d props" % [path, props.size()]).is_less_equal(PROP_BUDGET)
		for prop in props:
			var ground := Vector2(prop.global_position.x, prop.global_position.z)
			for rect: Rect2 in DRESSED[path]:
				assert_bool(rect.has_point(ground)).override_failure_message(
					"%s: a prop at %s is inside %s" % [path, ground, rect]).is_false()
		# Dressing is visual: no prop may collide with units or the picking rays.
		for prop in props:
			assert_array(prop.find_children("*", "CollisionObject3D", true, false)).is_empty()
		scene.queue_free()
		await await_idle_frame()


func test_sandbox_soldiers_show_the_infantry_on_their_capsule_collider() -> void:
	var scene := await _boot("res://demo/sandbox/sandbox_3d.tscn")
	var soldiers := scene.find_children("*", "UnitEntity", true, false)
	assert_int(soldiers.size()).is_equal(3)
	for soldier: Node in soldiers:
		var model: Node3D = soldier.get_node("Model")
		assert_str(model.scene_file_path).is_equal(DemoModels.INFANTRY)
		var collider: CollisionShape3D = soldier.get_node("CollisionShape3D")
		assert_object(collider.shape).is_instanceof(CapsuleShape3D)
		# The model's height matches the capsule's, feet on the unit's origin.
		var height := DemoModels.INFANTRY_HEIGHT * model.scale.y
		assert_float(height).is_equal_approx((collider.shape as CapsuleShape3D).height, 0.01)
		assert_float(model.position.y).is_equal(0.0)
		assert_bool(soldier.find_children("*", "MeshInstance3D", true, false).any(
			func(m: MeshInstance3D) -> bool: return m.mesh is CapsuleMesh)).is_false()
	# The benchmark reference map spawns soldier.tscn itself: it keeps its capsule and gets no model.
	var measured: Node = auto_free(load("res://demo/common/scenes/entities/units/soldier.tscn").instantiate())
	assert_bool(measured.has_node("Model")).is_false()
	assert_object((measured.get_node("MeshInstance3D") as MeshInstance3D).mesh).is_instanceof(CapsuleMesh)


func test_movement_and_squads_3d_units_show_the_infantry() -> void:
	var movement := await _boot("res://demo/movement/movement_3d.tscn")
	for unit: Node in movement.units:
		assert_bool(unit.get_children().any(func(n: Node) -> bool: return n.has_meta(DemoModels.UNIT_MODEL))).is_true()
	var squads := await _boot("res://demo/squads/squads_3d.tscn")
	for id: int in squads.units:
		var node: Node = squads.units[id].node
		assert_bool(node.get_children().any(func(n: Node) -> bool: return n.has_meta(DemoModels.UNIT_MODEL))).is_true()
	# The 2D scenes keep their primitives.
	var squads_2d := await _boot("res://demo/squads/squads_2d.tscn")
	assert_array(squads_2d.find_children("*", "Node3D", true, false)).is_empty()


func test_harvesting_nodes_show_crystals_by_remaining_amount() -> void:
	var demo := await _boot("res://demo/harvesting/harvesting_3d.tscn")
	for node: int in demo.mines:
		assert_str(demo.crystal_of(node)).is_equal(DemoModels.CRYSTAL_LARGE)
	var node: int = demo.mines[0]
	var collector: int = demo.collectors[0]
	var half: int = demo.economy.remaining(node) >> 1
	assert_int(demo.economy.extract(node, "gold", half, collector)).is_equal(half)
	demo.step()
	assert_str(demo.crystal_of(node)).is_equal(DemoModels.CRYSTAL_MEDIUM)
	demo.economy.deplete(node, collector)
	demo.step()
	assert_str(demo.crystal_of(node)).is_equal(DemoModels.CRYSTAL_DEBRIS)
	var harvesting_2d := await _boot("res://demo/harvesting/harvesting_2d.tscn")
	assert_str(harvesting_2d.crystal_of(harvesting_2d.mines[0])).is_equal("")
