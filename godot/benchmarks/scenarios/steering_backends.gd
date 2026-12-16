extends RefCounted
## Managed versus native steering (M3-05, C-20 shape). A seeded crowd of up to 2,000 agents walks
## through a choke point between obstacles; neighbour lists (every agent within the separation
## radius) are built once per tick outside the timings, as a spatial index would provide them. Per
## tick, per group size, one MovementBackend batch call computes every desired velocity with the C#
## stages and one with the C++ kernels; positions then advance with the managed integration step so
## the neighbour sets change. Systems: managed_nNNNN, native_nNNNN (ms per batch call). The
## reference workload is 1,000 agents. Needs the cohors_native extension; local only, never on CI.

const BACKEND := "res://addons/cohors/dotnet/Movement/MovementBackend.cs"
const GROUP_SIZES: Array[int] = [100, 500, 1000, 2000]
const SEPARATION_RADIUS := 1.5
const DELTA := 1.0 / 30.0

var _rng := RandomNumberGenerator.new()
var _managed: Node
var _native: Node
var _crowds := {}
var _obstacles := PackedFloat32Array()
var _timings := {}


func get_id() -> String:
	return "steering_backends"


func get_dimension() -> String:
	return "2d"


func get_unit_count() -> int:
	return GROUP_SIZES.max()


func setup(root: Node, seed: int) -> String:
	if not ClassDB.class_exists(&"CohorsSteering"):
		return "the cohors_native extension is not loaded; build native/ first (docs/native/README.md)"
	_rng.seed = seed
	_managed = _make_backend(root, MovementProfile.STEERING_MANAGED)
	_native = _make_backend(root, MovementProfile.STEERING_NATIVE)
	if _managed == null or _native == null:
		return "MovementBackend rejected the benchmark profile"
	# A wall at x = 0 with a gap around y = 0, as circles, plus a few scattered pillars.
	for k in 21:
		var y := -30.0 + k * 3.0
		if absf(y) > 4.0:
			_obstacles.append_array([0.0, y, 1.5])
	for k in 8:
		_obstacles.append_array([_rng.randf_range(-25.0, -5.0), _rng.randf_range(-25.0, 25.0), _rng.randf_range(0.5, 1.5)])
	for size in GROUP_SIZES:
		var positions := PackedVector2Array()
		var velocities := PackedVector2Array()
		var targets := PackedVector2Array()
		var modes := PackedByteArray()
		var side := sqrt(float(size)) * 1.1
		for i in size:
			positions.append(Vector2(-10.0 - _rng.randf() * side, _rng.randf_range(-side, side) * 0.5))
			velocities.append(Vector2.ZERO)
			targets.append(Vector2(20.0, 0.0))
			modes.append(2)
		_crowds[size] = {positions = positions, velocities = velocities, targets = targets, modes = modes}
	return ""


func _make_backend(root: Node, implementation: int) -> Node:
	var profile := MovementProfile.new()
	profile.max_speed = 4.0
	profile.separation_radius = SEPARATION_RADIUS
	profile.steering_backend = implementation
	var backend: Node = load(BACKEND).new()
	root.add_child(backend)
	return backend if backend.prepare(profile) else null


## CSR neighbour lists over a uniform grid of SEPARATION_RADIUS cells, ascending index per agent.
func _neighbors(positions: PackedVector2Array) -> Array:
	var cells := {}
	for i in positions.size():
		var key := Vector2i((positions[i] / SEPARATION_RADIUS).floor())
		if not cells.has(key):
			cells[key] = []
		cells[key].append(i)
	var offsets := PackedInt32Array([0])
	var indices := PackedInt32Array()
	var radius_squared := SEPARATION_RADIUS * SEPARATION_RADIUS
	for i in positions.size():
		var cell := Vector2i((positions[i] / SEPARATION_RADIUS).floor())
		var found := PackedInt32Array()
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j: int in cells.get(cell + Vector2i(dx, dy), []):
					if j != i and positions[i].distance_squared_to(positions[j]) < radius_squared:
						found.append(j)
		found.sort()
		indices.append_array(found)
		offsets.append(indices.size())
	return [offsets, indices]


func tick() -> String:
	_timings = {}
	for size in GROUP_SIZES:
		var crowd: Dictionary = _crowds[size]
		var csr := _neighbors(crowd.positions)
		var desired := PackedVector2Array()
		for name: String in ["managed", "native"]:
			var backend := _managed if name == "managed" else _native
			var started := Time.get_ticks_usec()
			desired = backend.compute_desired_velocities_2d(crowd.positions, crowd.velocities, crowd.targets, crowd.modes,
				csr[0], csr[1], _obstacles)
			_timings["%s_n%04d" % [name, size]] = Time.get_ticks_usec() - started
		if desired.size() != size:
			return "steering returned %d velocities for %d agents" % [desired.size(), size]
		var facings := PackedVector2Array()
		facings.resize(size)
		var stepped: Array = _managed.integrate_2d(crowd.positions, crowd.velocities, desired, facings, DELTA)
		crowd.positions = stepped[0]
		crowd.velocities = stepped[1]
	return ""


func get_system_timings() -> Dictionary:
	return _timings


func get_manifest() -> Dictionary:
	return {"group_sizes": GROUP_SIZES, "reference_agents": 1000, "obstacles": _obstacles.size() / 3,
		"separation_radius": SEPARATION_RADIUS,
		"note": "one MovementBackend batch call per backend and group; neighbour lists are built outside the timings"}


func teardown() -> void:
	for backend in [_managed, _native]:
		if is_instance_valid(backend):
			backend.queue_free()
	_managed = null
	_native = null
	_crowds.clear()
	_obstacles = PackedFloat32Array()
