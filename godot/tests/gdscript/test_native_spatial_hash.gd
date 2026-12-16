extends GdUnitTestSuite
## M3-04: the C++ spatial hash (CohorsSpatialHash, through SpatialHashIndex) is equivalent to the C#
## SpatialHash: the same IDs, order, and totals on generated point sets, deterministic, one boundary
## call per batch, and the managed backend stays selectable. Skips the native cases when the extension
## is not built, unless COHORS_REQUIRE_NATIVE=1 (the CI native job), which makes absence fail.

const SPATIAL_HASH_INDEX := "res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs"
const AUTO := 0
const MANAGED := 1
const NATIVE := 2


func _native_available() -> bool:
	if ClassDB.class_exists(&"CohorsSpatialHash"):
		return true
	assert_bool(OS.get_environment("COHORS_REQUIRE_NATIVE") == "1").override_failure_message(
		"CohorsSpatialHash is not loaded; build native/ first (COHORS_REQUIRE_NATIVE=1)").is_false()
	return false


func _index(implementation: int, cell_size: float, max_results: int) -> RefCounted:
	var index: RefCounted = load(SPATIAL_HASH_INDEX).new()
	index.set("Implementation", implementation)
	index.set("CellSize", cell_size)
	index.set("MaxResults", max_results)
	return index


## A generated point set: uniform, snapped onto a lattice (cell boundaries and equal-distance ties),
## clustered, or far from the origin (clamped cells), with random IDs and generations.
func _points(rng: RandomNumberGenerator, kind: int, count: int, extent: float) -> Dictionary:
	var ids := PackedInt64Array()
	var positions := PackedVector2Array()
	var used := {}
	var centres := PackedVector2Array()
	for c in 4:
		centres.append(Vector2(rng.randf_range(-extent, extent), rng.randf_range(-extent, extent)) * 0.5)
	while ids.size() < count:
		var id := EntityId.pack(rng.randi_range(0, 99999), maxi(1, rng.randi()))
		if used.has(id):
			continue
		used[id] = true
		var p := Vector2(rng.randf_range(-extent, extent), rng.randf_range(-extent, extent)) * 0.5
		match kind:
			1:
				p = p.snapped(Vector2(0.5, 0.5))
			2:
				p = centres[ids.size() % centres.size()] + Vector2(rng.randfn(), rng.randfn())
			3:
				p = Vector2(1e9, -1e9) + p * 1e7
		ids.append(id)
		positions.append(p)
	return {"ids": ids, "positions": positions}


func _assert_rows(native: Dictionary, managed: Dictionary, label: String) -> void:
	assert_bool(native.has("error")).override_failure_message(label).is_false()
	assert_array(Array(native["offsets"])).override_failure_message(label + " offsets").is_equal(Array(managed["offsets"]))
	assert_array(Array(native["totals"])).override_failure_message(label + " totals").is_equal(Array(managed["totals"]))
	assert_array(Array(native["ids"])).override_failure_message(label + " ids").is_equal(Array(managed["ids"]))


func test_managed_stays_selectable_and_auto_follows_the_extension() -> void:
	var managed := _index(MANAGED, 4.0, 32)
	assert_str(managed.get_implementation()).is_equal("managed")
	assert_int(managed.get("Implementation")).is_equal(MANAGED)
	var auto := _index(AUTO, 4.0, 32)
	var expected := "native" if ClassDB.class_exists(&"CohorsSpatialHash") else "managed"
	assert_str(auto.get_implementation()).is_equal(expected)
	assert_str(auto.get_stats()["implementation"]).is_equal(expected)
	# Switching keeps the settings, and only while empty.
	auto.set("Implementation", MANAGED)
	assert_str(auto.get_implementation()).is_equal("managed")
	assert_float(auto.get("CellSize")).is_equal(4.0)
	assert_bool(auto.insert(EntityId.pack(1, 1), Vector2.ZERO)).is_true()
	if ClassDB.class_exists(&"CohorsSpatialHash"):
		auto.set("Implementation", NATIVE)
		assert_str(auto.get_implementation()).is_equal("managed")
		assert_int(auto.get("Implementation")).is_equal(MANAGED)


func test_native_and_managed_agree_on_120_generated_cases() -> void:
	if not _native_available():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	var compared_rows := 0
	for trial in 120:
		var kind := trial % 4
		var extent := rng.randf_range(4.0, 120.0)
		var cap := rng.randi_range(1, 40)
		# Different cell sizes: the results must not depend on the layout.
		var managed := _index(MANAGED, rng.randf_range(0.5, 8.0), cap)
		var native := _index(NATIVE, rng.randf_range(0.5, 8.0), cap)
		assert_str(native.get_implementation()).is_equal("native")
		var points := _points(rng, kind, rng.randi_range(1, 400), extent)
		var ids: PackedInt64Array = points["ids"]
		var positions: PackedVector2Array = points["positions"]
		var accepted: int = managed.set_positions(ids, positions)
		assert_int(native.set_positions(ids, positions)).is_equal(accepted)
		# Move some, remove some, re-insert a few: no stale entries in either backend.
		for i in ids.size():
			if rng.randf() < 0.3:
				positions[i] += Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))
		assert_int(native.set_positions(ids, positions)).is_equal(managed.set_positions(ids, positions))
		var removed := PackedInt64Array()
		for i in ids.size():
			if rng.randf() < 0.1:
				removed.append(ids[i])
		assert_int(native.remove_many(removed)).is_equal(managed.remove_many(removed))
		for i in mini(3, removed.size()):
			assert_bool(native.insert(removed[i], Vector2.ZERO)).is_equal(managed.insert(removed[i], Vector2.ZERO))
		assert_int(native.get_count()).is_equal(managed.get_count())
		# Queries: random centres, stored positions (exact boundary distances on the lattice), radius 0,
		# an infinite radius, and per-query excludes.
		var centres := PackedVector2Array()
		var radii := PackedFloat32Array()
		var excludes := PackedInt64Array()
		for q in 24:
			var at := rng.randi() % ids.size()
			var centre := positions[at] if q % 3 == 0 else (
				Vector2(rng.randf_range(-extent, extent), rng.randf_range(-extent, extent)) * 0.5)
			if kind == 3 and q % 3 != 0:
				centre = Vector2(1e9, -1e9) + centre * 1e7
			centres.append(centre)
			var radius := rng.randf_range(0.0, extent * 0.4) if kind != 3 else rng.randf_range(0.0, 1e8)
			if kind == 1 and q % 2 == 0:
				radius = float(rng.randi_range(0, 8)) * 0.5
			radii.append(0.0 if q == 1 else (INF if q == 2 else radius))
			excludes.append(ids[at] if q % 2 == 0 else 0)
		var label := "trial %d (kind %d)" % [trial, kind]
		_assert_rows(native.query_radius_batch(centres, radii, excludes), managed.query_radius_batch(centres, radii, excludes), label)
		_assert_rows(native.query_neighbors(ids, radii[3]), managed.query_neighbors(ids, radii[3]), label + " neighbours")
		for q in 4:
			var single: PackedInt64Array = native.query_radius(centres[q], radii[q], excludes[q])
			assert_array(Array(single)).is_equal(Array(managed.query_radius(centres[q], radii[q], excludes[q])))
			assert_int(native.get_last_total()).is_equal(managed.get_last_total())
		compared_rows += centres.size() + ids.size()
	assert_int(compared_rows).is_greater(120 * 24)


func test_a_1000_agent_batch_is_identical_deterministic_and_one_call() -> void:
	if not _native_available():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000
	var points := _points(rng, 0, 1000, sqrt(1000 * 4.0) * 2.0)
	var ids: PackedInt64Array = points["ids"]
	var positions: PackedVector2Array = points["positions"]
	var managed := _index(MANAGED, 4.0, 32)
	var native := _index(NATIVE, 4.0, 32)
	managed.set_positions(ids, positions)
	var calls: int = native.get_boundary_calls()
	assert_int(native.set_positions(ids, positions)).is_equal(1000)
	assert_int(native.get_boundary_calls()).is_equal(calls + 1)
	var rows: Dictionary = native.query_neighbors(ids, 3.0)
	assert_int(native.get_boundary_calls()).is_equal(calls + 2)
	native.query_radius_batch(positions, PackedFloat32Array([3.0]), ids)
	assert_int(native.get_boundary_calls()).is_equal(calls + 3)
	_assert_rows(rows, managed.query_neighbors(ids, 3.0), "1,000 agents")
	assert_int((rows["offsets"] as PackedInt32Array).size()).is_equal(1001)
	# Deterministic: the same call again, and a fresh index fed in reverse order, give the same rows.
	_assert_rows(native.query_neighbors(ids, 3.0), rows, "repeat")
	var reversed_ids := ids.duplicate()
	var reversed_positions := positions.duplicate()
	reversed_ids.reverse()
	reversed_positions.reverse()
	var fresh := _index(NATIVE, 2.5, 32)
	fresh.set_positions(reversed_ids, reversed_positions)
	_assert_rows(fresh.query_neighbors(ids, 3.0), rows, "reverse insertion")


func test_native_rejects_malformed_input_like_managed() -> void:
	if not _native_available():
		return
	var native := _index(NATIVE, 4.0, 8)
	assert_int(native.set_positions(PackedInt64Array([EntityId.pack(1, 1)]), PackedVector2Array())).is_equal(-1)
	assert_int(native.set_positions(PackedInt64Array([0, EntityId.pack(1, 1)]), PackedVector2Array([Vector2.ZERO, Vector2(NAN, 0)]))).is_equal(0)
	var batch: Dictionary = native.query_radius_batch(PackedVector2Array([Vector2.ZERO]), PackedFloat32Array([1.0, 2.0]), PackedInt64Array())
	assert_bool(batch.has("error")).is_true()
	batch = native.query_radius_batch(PackedVector2Array(), PackedFloat32Array([1.0]), PackedInt64Array())
	assert_array(Array(batch["offsets"])).is_equal([0])
	# The raw extension class reports its own errors the same way.
	var raw: RefCounted = ClassDB.instantiate(&"CohorsSpatialHash")
	assert_bool(raw.set_cell_size(0.0)).is_false()
	assert_bool(raw.set_max_results(0)).is_false()
	assert_bool(raw.query_radius_batch(PackedVector2Array([Vector2.ZERO]), PackedFloat32Array(),
		PackedInt64Array()).has("error")).is_true()
	assert_int(raw.get_memory_bytes()).is_equal(0)
	assert_bool(raw.insert(EntityId.pack(1, 1), Vector2.ONE)).is_true()
	assert_int(raw.get_memory_bytes()).is_greater(0)


func test_backends_benchmark_scenario_reports_each_cost_separately() -> void:
	if not _native_available():
		return
	var scenario: Object = load("res://benchmarks/scenarios/spatial_hash_backends.gd").new()
	assert_array(BenchmarkScenarioContract.missing_methods(scenario)).is_empty()
	assert_str(scenario.get_id()).is_equal("spatial_hash_backends")
	var root: Node = auto_free(Node.new())
	add_child(root)
	assert_str(scenario.setup(root, 7)).is_empty()
	assert_str(scenario.tick()).is_empty()
	var timings: Dictionary = scenario.get_system_timings()
	for backend in ["managed", "native"]:
		for count in [1000, 2000]:
			for cost in ["build", "update", "query"]:
				assert_bool(timings.has("%s_%s_n%04d" % [backend, cost, count])).override_failure_message(
					"%s_%s_n%04d" % [backend, cost, count]).is_true()
	scenario.teardown()
	var manifest: Dictionary = scenario.get_manifest()
	assert_int(manifest["index_memory_bytes"]["native_n2000"]).is_greater(0)
	assert_bool(manifest["identical"]).is_true()
