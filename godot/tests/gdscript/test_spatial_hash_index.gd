extends GdUnitTestSuite
## M3-03: SpatialHashIndex (C-10) from GDScript: packed-array batches, batch equals single, removal,
## the result cap, and the spatial_hash benchmark scenario.

const SPATIAL_HASH_INDEX := "res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs"

var _index: RefCounted


func before_test() -> void:
	_index = load(SPATIAL_HASH_INDEX).new()
	_index.set("CellSize", 2.0)
	_index.set("MaxResults", 64)


func after_test() -> void:
	_index = null


func _lattice(size: int) -> PackedInt64Array:
	# Points on every cell corner and edge midpoint of a size x size lattice with spacing 1.
	var ids := PackedInt64Array()
	var positions := PackedVector2Array()
	for y in size:
		for x in size:
			ids.append(EntityId.pack(y * size + x, 1))
			positions.append(Vector2(x, y))
	assert_int(_index.set_positions(ids, positions)).is_equal(ids.size())
	return ids


func test_radius_query_returns_ids_inside_nearest_first() -> void:
	_lattice(9)
	var result: PackedInt64Array = _index.query_radius(Vector2(4, 4), 1.0, 0)
	# The centre, then its four neighbours at distance 1 (ID order breaks the tie).
	assert_int(result.size()).is_equal(5)
	assert_int(result[0]).is_equal(EntityId.pack(40, 1))
	assert_array(Array(result.slice(1))).is_equal([EntityId.pack(31, 1), EntityId.pack(39, 1),
		EntityId.pack(41, 1), EntityId.pack(49, 1)])
	assert_int(_index.get_last_total()).is_equal(5)
	assert_int(_index.query_radius(Vector2(4, 4), 1.0, EntityId.pack(40, 1)).size()).is_equal(4)
	assert_int(_index.query_radius(Vector2(100, 100), 5.0, 0).size()).is_equal(0)


func test_batch_matches_single_queries() -> void:
	var ids := _lattice(12)
	var centres := PackedVector2Array([Vector2(0, 0), Vector2(5.5, 5.5), Vector2(4, 6), Vector2(-3, -3), Vector2(11, 0)])
	var radii := PackedFloat32Array([1.0, 2.0, 2.0, 1.0, 3.0])
	var exclude := PackedInt64Array([0, 0, EntityId.pack(6 * 12 + 4, 1), 0, EntityId.pack(11, 1)])
	var batch: Dictionary = _index.query_radius_batch(centres, radii, exclude)
	var offsets: PackedInt32Array = batch["offsets"]
	var batch_ids: PackedInt64Array = batch["ids"]
	assert_int(offsets.size()).is_equal(centres.size() + 1)
	for i in centres.size():
		var single: PackedInt64Array = _index.query_radius(centres[i], radii[i], exclude[i])
		assert_array(Array(batch_ids.slice(offsets[i], offsets[i + 1]))).is_equal(Array(single))
		assert_int(batch["totals"][i]).is_equal(_index.get_last_total())
	var neighbors: Dictionary = _index.query_neighbors(ids, 1.0)
	assert_int((neighbors["offsets"] as PackedInt32Array).size()).is_equal(ids.size() + 1)
	# A corner has two neighbours at distance 1, an interior point four.
	assert_int(neighbors["totals"][0]).is_equal(2)
	assert_int(neighbors["totals"][13]).is_equal(4)


func test_removal_and_reinsertion_leave_no_stale_entries() -> void:
	var ids := _lattice(4)
	assert_int(_index.remove_many(PackedInt64Array([ids[0], ids[1], ids[0]]))).is_equal(2)
	assert_bool(_index.has(ids[0])).is_false()
	assert_int(_index.get_count()).is_equal(14)
	assert_bool(_index.insert(ids[0], Vector2(50, 50))).is_true()
	assert_bool(_index.insert(ids[0], Vector2(0, 0))).is_false()
	assert_array(Array(_index.query_radius(Vector2(0, 0), 0.5, 0))).is_empty()
	assert_array(Array(_index.query_radius(Vector2(50, 50), 0.5, 0))).is_equal([ids[0]])
	assert_bool(_index.update(ids[0], Vector2(0, 0))).is_true()
	assert_array(Array(_index.query_radius(Vector2(50, 50), 0.5, 0))).is_empty()
	_index.clear()
	assert_int(_index.get_count()).is_equal(0)
	assert_array(Array(_index.query_radius(Vector2(0, 0), 100.0, 0))).is_empty()


func test_result_cap_keeps_nearest_and_reports_total() -> void:
	_index.set("MaxResults", 3)
	_lattice(9)
	var result: PackedInt64Array = _index.query_radius(Vector2(4, 4), 2.0, 0)
	assert_int(result.size()).is_equal(3)
	assert_int(_index.get_last_total()).is_equal(13)
	var batch: Dictionary = _index.query_radius_batch(PackedVector2Array([Vector2(4, 4)]), PackedFloat32Array([2.0]),
		PackedInt64Array())
	assert_array(Array(batch["ids"])).is_equal(Array(result))
	assert_int(batch["totals"][0]).is_equal(13)
	assert_int(_index.get_stats()["max_results"]).is_equal(3)


func test_malformed_batches_are_rejected() -> void:
	assert_int(_index.set_positions(PackedInt64Array([EntityId.pack(1, 1)]), PackedVector2Array())).is_equal(-1)
	var batch: Dictionary = _index.query_radius_batch(PackedVector2Array([Vector2.ZERO, Vector2.ONE]),
		PackedFloat32Array([1.0, 2.0, 3.0]), PackedInt64Array())
	assert_bool(batch.has("error")).is_true()
	batch = _index.query_radius_batch(PackedVector2Array(), PackedFloat32Array([1.0, 2.0]), PackedInt64Array())
	assert_bool(batch.has("error")).is_true()
	batch = _index.query_radius_batch(PackedVector2Array(), PackedFloat32Array([1.0]), PackedInt64Array())
	assert_bool(batch.has("error")).is_false()
	assert_int(_index.set_positions(PackedInt64Array([0]), PackedVector2Array([Vector2.ZERO]))).is_equal(0)


func test_benchmark_scenario_conforms_and_reports_every_unit_count() -> void:
	var scenario: Object = load("res://benchmarks/scenarios/spatial_hash.gd").new()
	assert_array(BenchmarkScenarioContract.missing_methods(scenario)).is_empty()
	assert_str(scenario.get_id()).is_equal("spatial_hash")
	var root: Node = auto_free(Node.new())
	add_child(root)
	assert_str(scenario.setup(root, 7)).is_empty()
	assert_str(scenario.tick()).is_empty()
	var timings: Dictionary = scenario.get_system_timings()
	for count in [100, 500, 1000, 2000]:
		assert_bool(timings.has("update_n%04d" % count)).is_true()
		assert_bool(timings.has("query_n%04d" % count)).is_true()
	assert_bool(timings.has("clustered_query_n2000")).is_true()
	scenario.teardown()
	# The harness reads the manifest after teardown.
	var manifest: Dictionary = scenario.get_manifest()
	assert_int(manifest["index_memory_bytes"]["n2000"]).is_greater(manifest["index_memory_bytes"]["n0100"])
