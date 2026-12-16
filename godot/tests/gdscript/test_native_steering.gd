extends GdUnitTestSuite
## M3-05: the native steering kernels (CohorsSteering) give the C# stages' desired velocities behind
## MovementBackend, within TOLERANCE, for generated crowds with neighbours, coincident agents and
## overlapped obstacles, in 2D and 3D. Skips when the extension is not built, unless
## COHORS_REQUIRE_NATIVE=1 (the CI native job), which makes absence fail.

const BACKEND := "res://addons/cohors/dotnet/Movement/MovementBackend.cs"
## Units per second, per component. The kernels keep the C# operation order in single precision, so
## the observed difference is normally 0; the tolerance only absorbs compiler rounding differences.
const TOLERANCE := 1e-4
const CASES := 100
const CROWD := 1000

var _nodes: Array[Node] = []


func after_test() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()


func _native_available() -> bool:
	if ClassDB.class_exists(&"CohorsSteering"):
		return true
	assert_bool(OS.get_environment("COHORS_REQUIRE_NATIVE") == "1").override_failure_message(
		"CohorsSteering is not loaded; build native/ first (COHORS_REQUIRE_NATIVE=1)").is_false()
	return false


func _profile(backend: int) -> MovementProfile:
	var profile := MovementProfile.new()
	profile.max_speed = 4.0
	profile.separation_radius = 1.5
	profile.steering_backend = backend
	return profile


func _backend(backend: int) -> Node:
	var node: Node = load(BACKEND).new()
	add_child(node)
	_nodes.append(node)
	assert_bool(node.prepare(_profile(backend))).is_true()
	return node


## n agents in a square of side sqrt(n) * 1.2, some coincident, with CSR neighbour lists (every agent
## within 2 units, ascending index, sometimes including the agent itself) and obstacles some agents
## overlap.
func _random_batch(rng: RandomNumberGenerator, n: int) -> Dictionary:
	var side := sqrt(float(n)) * 1.2
	var positions := PackedVector2Array()
	var velocities := PackedVector2Array()
	var targets := PackedVector2Array()
	var modes := PackedByteArray()
	for i in n:
		if i > 0 and rng.randf() < 0.05:
			positions.append(positions[rng.randi() % i])
		else:
			positions.append(Vector2(rng.randf_range(0.0, side), rng.randf_range(0.0, side)))
		velocities.append(Vector2(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0)) if rng.randf() < 0.8 else Vector2.ZERO)
		targets.append(Vector2(rng.randf_range(-5.0, side + 5.0), rng.randf_range(-5.0, side + 5.0)))
		modes.append(rng.randi() % 3)
	var offsets := PackedInt32Array([0])
	var indices := PackedInt32Array()
	for i in n:
		for j in n:
			if positions[i].distance_squared_to(positions[j]) < 4.0 and (j != i or rng.randf() < 0.1):
				indices.append(j)
		offsets.append(indices.size())
	var obstacles := PackedFloat32Array()
	for k in rng.randi_range(0, 12):
		obstacles.append_array([rng.randf_range(0.0, side), rng.randf_range(0.0, side), rng.randf_range(0.2, 2.0)])
	return {
		positions = positions, velocities = velocities, targets = targets, modes = modes,
		offsets = offsets, indices = indices, obstacles = obstacles,
	}


func _compute_2d(backend: Node, b: Dictionary) -> PackedVector2Array:
	return backend.compute_desired_velocities_2d(b.positions, b.velocities, b.targets, b.modes, b.offsets, b.indices, b.obstacles)


func _compute_3d(backend: Node, b: Dictionary) -> PackedVector3Array:
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	var targets := PackedVector3Array()
	for i in b.positions.size():
		positions.append(Vector3(b.positions[i].x, 1.5, b.positions[i].y))
		velocities.append(Vector3(b.velocities[i].x, 0.0, b.velocities[i].y))
		targets.append(Vector3(b.targets[i].x, 0.0, b.targets[i].y))
	return backend.compute_desired_velocities_3d(positions, velocities, targets, b.modes, b.offsets, b.indices, b.obstacles)


## The largest per-component difference.
func _max_difference(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, maxf(absf(a[i].x - b[i].x), absf(a[i].y - b[i].y)))
	return worst


func test_backend_switch_selects_the_implementation() -> void:
	if not _native_available():
		return
	assert_str(_backend(MovementProfile.STEERING_MANAGED).get_steering_backend()).is_equal("managed")
	assert_str(_backend(MovementProfile.STEERING_NATIVE).get_steering_backend()).is_equal("native")
	assert_str(_backend(MovementProfile.STEERING_AUTO).get_steering_backend()).is_equal("native")


func test_native_matches_managed_on_generated_crowds() -> void:
	if not _native_available():
		return
	var managed := _backend(MovementProfile.STEERING_MANAGED)
	var native := _backend(MovementProfile.STEERING_NATIVE)
	var rng := RandomNumberGenerator.new()
	var worst := 0.0
	for case_index in CASES:
		rng.seed = 5000 + case_index
		var b := _random_batch(rng, rng.randi_range(1, 80))
		var expected := _compute_2d(managed, b)
		var actual := _compute_2d(native, b)
		assert_int(actual.size()).is_equal(expected.size())
		var difference := _max_difference(expected, actual)
		worst = maxf(worst, difference)
		assert_float(difference).override_failure_message("case %d differs by %s" % [case_index, difference]).is_less_equal(TOLERANCE)
	print("M3-05 equivalence: %d cases, largest component difference %s" % [CASES, worst])


func test_native_handles_a_1000_agent_crowd_in_one_call_in_2d_and_3d() -> void:
	if not _native_available():
		return
	var managed := _backend(MovementProfile.STEERING_MANAGED)
	var native := _backend(MovementProfile.STEERING_NATIVE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 92
	var b := _random_batch(rng, CROWD)
	var expected := _compute_2d(managed, b)
	var actual := _compute_2d(native, b)
	assert_int(actual.size()).is_equal(CROWD)
	assert_float(_max_difference(expected, actual)).is_less_equal(TOLERANCE)
	var native_3d := _compute_3d(native, b)
	var managed_3d := _compute_3d(managed, b)
	assert_int(native_3d.size()).is_equal(CROWD)
	for i in CROWD:
		assert_float(native_3d[i].y).is_equal(0.0)
		assert_vector(native_3d[i]).is_equal_approx(managed_3d[i], Vector3(TOLERANCE, TOLERANCE, TOLERANCE))
		assert_vector(Vector2(native_3d[i].x, native_3d[i].z)).is_equal(actual[i])


func test_native_results_are_deterministic_for_the_same_input_order() -> void:
	if not _native_available():
		return
	var native := _backend(MovementProfile.STEERING_NATIVE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var b := _random_batch(rng, 300)
	var first := _compute_2d(native, b)
	for run in 3:
		assert_array(_compute_2d(native, b)).is_equal(first)
	# A second instance gives the same result: no state leaks between batches or instances.
	assert_array(_compute_2d(_backend(MovementProfile.STEERING_NATIVE), b)).is_equal(first)


func test_native_rejects_malformed_batches_like_managed() -> void:
	if not _native_available():
		return
	var native := _backend(MovementProfile.STEERING_NATIVE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var b := _random_batch(rng, 20)
	var short_modes := PackedByteArray([1])
	assert_int(native.compute_desired_velocities_2d(b.positions, b.velocities, b.targets, short_modes, b.offsets, b.indices, b.obstacles).size()).is_equal(0)
	var bad_index := PackedInt32Array(b.indices)
	bad_index.append(20)
	var bad_offsets := PackedInt32Array(b.offsets)
	bad_offsets[20] = bad_index.size()
	assert_int(native.compute_desired_velocities_2d(b.positions, b.velocities, b.targets, b.modes, bad_offsets, bad_index, b.obstacles).size()).is_equal(0)
	assert_int(native.compute_desired_velocities_2d(b.positions, b.velocities, b.targets, b.modes, b.offsets, b.indices, PackedFloat32Array([1.0])).size()).is_equal(0)
	# An empty batch is well formed.
	assert_int(native.compute_desired_velocities_2d(PackedVector2Array(), PackedVector2Array(), PackedVector2Array(),
		PackedByteArray(), PackedInt32Array(), PackedInt32Array(), PackedFloat32Array()).size()).is_equal(0)


func test_native_class_refuses_an_impossible_configuration() -> void:
	if not _native_available():
		return
	var steering: RefCounted = ClassDB.instantiate(&"CohorsSteering")
	assert_bool(steering.is_configured()).is_false()
	assert_bool(steering.configure(0.0, 2.0, 0.1, 0.5, 1.5, 1.0, 3.0, 1.0)).is_false()
	assert_bool(steering.configure(4.0, 2.0, 0.1, 0.5, 1.5, 1.0, 3.0, 1.0)).is_true()
	assert_bool(steering.configure(4.0, 2.0, 0.1, 0.5, NAN, 1.0, 3.0, 1.0)).is_false()
	assert_bool(steering.is_configured()).is_false()
