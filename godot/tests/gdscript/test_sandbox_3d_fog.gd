extends GdUnitTestSuite
## #329: the 3D sandbox's fog of war covers its ground, not an arbitrary 500 × 500 area, and each soldier
## reveals a disc that reads on screen. Explored ground stays dimmed after the soldiers leave.

const SANDBOX_3D := "res://demo/sandbox/sandbox_3d.tscn"
## Physics frames the sandbox runs before the fog is read.
const FRAMES := 30
## Lowest sight range, in metres, that reads on screen at the sandbox camera's zoom.
const MIN_SIGHT := 8.0


func _boot() -> Node:
	var scene: Node = auto_free(load(SANDBOX_3D).instantiate())
	add_child(scene)
	await await_idle_frame()
	for i in FRAMES:
		await get_tree().physics_frame
	return scene


func _vision(scene: Node) -> VisionManager:
	return scene.get_node("RTSController/VisionManager")


func _soldiers(scene: Node) -> Array[UnitEntity]:
	var out: Array[UnitEntity] = []
	for node: Node in scene.find_children("*", "UnitEntity", true, false):
		out.append(node)
	return out


# Visible texels (value 255) whose centre lies within `radius` + one cell of `center` (a world x/z point).
func _visible_texels_around(vision: VisionManager, center: Vector2, radius: float) -> int:
	var image := vision.get_fog_image()
	var cell := vision.grid_cell_size
	var reach := radius + cell
	var visible := 0
	for y in image.get_height():
		for x in image.get_width():
			var texel_center := (Vector2(x, y) + Vector2(0.5, 0.5)) * cell
			if texel_center.distance_to(center) <= reach and image.get_pixel(x, y).r8 == 255:
				visible += 1
	return visible


func _texel_value(vision: VisionManager, world: Vector2) -> int:
	var texel := Vector2i((world / vision.grid_cell_size).floor())
	return vision.get_fog_image().get_pixelv(texel).r8


func test_fog_image_covers_the_sandbox_ground_from_the_fog_origin() -> void:
	var scene := await _boot()
	var vision := _vision(scene)
	var ground: MeshInstance3D = scene.get_node("Map/NavigationRegion3D/MeshInstance3D")
	var bounds := ground.global_transform * ground.get_aabb()
	# The fog texture's texel (0, 0) sits at the world origin: the ground must start there to be covered.
	assert_vector(Vector2(bounds.position.x, bounds.position.z)).is_equal_approx(Vector2.ZERO, Vector2(0.001, 0.001))
	var ground_size := Vector2(bounds.size.x, bounds.size.z)
	assert_vector(Vector2(vision.fog_size)).is_equal_approx(ground_size, Vector2(0.001, 0.001))
	var expected := Vector2i((ground_size / vision.grid_cell_size).ceil())
	assert_vector(vision.get_fog_image().get_size()).is_equal(expected)
	# The scenery stands on the fogged ground, not outside it (where the overlay is opaque).
	var fog_area := Rect2(Vector2.ZERO, Vector2(vision.get_fog_image().get_size()) * vision.grid_cell_size)
	for dressing: DemoDressing3D in scene.find_children("*", "DemoDressing3D", true, false):
		for prop in dressing.prop_nodes():
			var at := Vector2(prop.global_position.x, prop.global_position.z)
			assert_bool(fog_area.has_point(at)).override_failure_message(
				"a prop at %s is outside the fog area %s" % [at, fog_area]).is_true()


func test_each_soldier_reveals_at_least_the_disc_of_its_sight_range() -> void:
	var scene := await _boot()
	var vision := _vision(scene)
	var soldiers := _soldiers(scene)
	assert_int(soldiers.size()).is_equal(3)
	for soldier in soldiers:
		assert_float(float(soldier.sight_range)).is_greater_equal(MIN_SIGHT)
		# The fog shows the observing team's sight: look through each soldier's team in turn.
		vision.observing_team = soldier.team
		vision.step_backend()
		var radius := float(soldier.sight_range)
		var center := Vector2(soldier.global_position.x, soldier.global_position.z)
		var disc := PI * radius * radius
		var visible := _visible_texels_around(vision, center, radius)
		assert_float(float(visible)).override_failure_message(
			"%s (team %d) at %s: %d visible texels, the disc of radius %.1f is %.0f" % [
				soldier.name, soldier.team, center, visible, radius, disc]).is_greater_equal(disc)


func test_explored_ground_stays_dimmed_after_the_soldiers_leave() -> void:
	var scene := await _boot()
	var vision := _vision(scene)
	assert_int(vision.explored_alpha).is_between(1, 254)
	var watched := {}
	for soldier in _soldiers(scene):
		if soldier.team == vision.observing_team:
			var at := Vector2(soldier.global_position.x, soldier.global_position.z)
			assert_int(_texel_value(vision, at)).is_equal(255)
			watched[soldier] = at
	assert_int(watched.size()).is_greater(0)
	# Walk them out of sight of where they stood: far across the map, still on the ground.
	for soldier: UnitEntity in watched:
		soldier.global_position += Vector3(60, 0, 60)
	for i in 3:
		await get_tree().physics_frame
	for soldier: UnitEntity in watched:
		assert_int(_texel_value(vision, watched[soldier])).is_equal(vision.explored_alpha)


func test_the_camera_opens_on_the_soldiers_in_revealed_ground() -> void:
	var scene: Node = auto_free(load(SANDBOX_3D).instantiate())
	add_child(scene)
	await get_tree().physics_frame
	await get_tree().process_frame
	var vision := _vision(scene)
	var rig: CameraController = scene.get_node("CameraHolder")
	var camera := rig.camera
	# The view centre's ground hit: the camera's forward ray meets the ground plane (y = 0).
	var forward := -camera.global_basis.z
	var hit := camera.global_position + forward * (-camera.global_position.y / forward.y)
	var centroid := Vector2.ZERO
	var soldiers := _soldiers(scene)
	for soldier in soldiers:
		centroid += Vector2(soldier.global_position.x, soldier.global_position.z)
	centroid /= soldiers.size()
	var ground_hit := Vector2(hit.x, hit.z)
	assert_float(ground_hit.distance_to(centroid)).override_failure_message(
		"the view centre hits %s, the soldiers stand around %s" % [ground_hit, centroid]).is_less_equal(3.0)
	assert_int(_texel_value(vision, ground_hit)).is_equal(255)
