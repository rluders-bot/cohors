extends GdUnitTestSuite
## #382: CameraController zooms the property of its camera's projection (`fov` in perspective, `size`
## in orthographic), clamps to min_zoom/max_zoom, and a new zoom step ends the running zoom tween.

## A rig that does not pan or edge-scroll by itself.
class StillRig extends CameraController:
	func _process(_delta: float) -> void:
		pass

var viewport: SubViewport


func before_test() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	add_child(viewport)


func after_test() -> void:
	remove_child(viewport)
	viewport.free()


func _rig(projection: Camera3D.ProjectionType, tilt_degrees: float = -45.0) -> StillRig:
	var rig := StillRig.new()
	rig.tween_duration = 0.05
	var lens := Camera3D.new()
	lens.projection = projection
	lens.position = Vector3(0, 30, 30)
	lens.rotation_degrees = Vector3(tilt_degrees, 0, 0)
	lens.current = true
	rig.add_child(lens)
	rig.camera = lens
	viewport.add_child(rig)
	return rig


func _settle(seconds: float = 0.2) -> void:
	await get_tree().create_timer(seconds).timeout


func test_perspective_zoom_changes_fov() -> void:
	var rig := _rig(Camera3D.PROJECTION_PERSPECTIVE)
	var size_before := rig.camera.size
	rig.zoom_to(12.0)
	await _settle()
	assert_float(rig.camera.fov).is_equal_approx(12.0, 0.0001)
	assert_float(rig.camera.size).is_equal(size_before)
	assert_float(rig.current_zoom).is_equal(12.0)


func test_orthographic_zoom_changes_size() -> void:
	var rig := _rig(Camera3D.PROJECTION_ORTHOGONAL)
	var fov_before := rig.camera.fov
	rig.zoom_to(12.0)
	await _settle()
	assert_float(rig.camera.size).is_equal_approx(12.0, 0.0001)
	assert_float(rig.camera.fov).is_equal(fov_before)
	assert_float(rig.current_zoom).is_equal(12.0)


func test_orthographic_ready_applies_the_start_zoom_to_size() -> void:
	var rig := _rig(Camera3D.PROJECTION_ORTHOGONAL)
	assert_float(rig.camera.size).is_equal(rig.current_zoom)


func test_zoom_is_clamped_to_the_limits_in_both_projections() -> void:
	for projection in [Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		var rig := _rig(projection)
		var property := "size" if projection == Camera3D.PROJECTION_ORTHOGONAL else "fov"
		rig.zoom_to(rig.min_zoom - 100.0)
		await _settle()
		assert_float(rig.camera.get(property)).is_equal_approx(rig.min_zoom, 0.0001)
		rig.zoom_to(rig.max_zoom + 100.0)
		await _settle()
		assert_float(rig.camera.get(property)).is_equal_approx(rig.max_zoom, 0.0001)
		assert_float(rig.current_zoom).is_equal(rig.max_zoom)


func test_ready_clamps_the_start_zoom_to_the_limits() -> void:
	var rig := StillRig.new()
	rig.min_zoom = 30.0
	rig.max_zoom = 80.0
	var lens := Camera3D.new()
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	rig.add_child(lens)
	rig.camera = lens
	viewport.add_child(rig)
	assert_float(rig.current_zoom).is_equal(30.0)
	assert_float(lens.size).is_equal(30.0)


func test_two_quick_zoom_steps_end_at_the_second_target() -> void:
	for projection in [Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		var rig := _rig(projection)
		var property := "size" if projection == Camera3D.PROJECTION_ORTHOGONAL else "fov"
		var start := rig.current_zoom
		rig.zoom_to(rig.current_zoom - rig.zoom_speed)
		rig.zoom_to(rig.current_zoom - rig.zoom_speed)
		await _settle()
		assert_float(rig.camera.get(property)).is_equal_approx(start - 2.0 * rig.zoom_speed, 0.0001)


func test_a_new_zoom_step_ends_the_running_tween() -> void:
	# The first step is slow and still running when the fast second one finishes: if it were not ended,
	# it would keep writing and finish on its own (stale) target.
	var rig := _rig(Camera3D.PROJECTION_ORTHOGONAL)
	rig.tween_duration = 1.0
	rig.zoom_to(10.0)
	rig.tween_duration = 0.05
	rig.zoom_to(8.0)
	await _settle(0.3)
	assert_float(rig.camera.size).is_equal_approx(8.0, 0.0001)
	await _settle(0.9)
	assert_float(rig.camera.size).is_equal_approx(8.0, 0.0001)


func test_orthographic_centering_puts_the_point_in_the_view_centre() -> void:
	var rig := _rig(Camera3D.PROJECTION_ORTHOGONAL)
	var point := Vector3(12, 0, -5)
	rig.position = rig.centering_position(point)
	var camera := rig.camera
	var centre := Vector2(viewport.size) * 0.5
	var origin := camera.project_ray_origin(centre)
	var direction := camera.project_ray_normal(centre)
	var hit := origin + direction * (-origin.y / direction.y)
	assert_vector(hit).is_equal_approx(point, Vector3(0.001, 0.001, 0.001))
	assert_float(rig.position.y).is_equal(0.0)
