extends RefCounted
## Spatial hash micro-benchmark (M3-03, C-20 shape): the C# SpatialHashIndex at 100, 500, 1,000, and
## 2,000 units. Units are spread at a constant density (about one per 4 square units, so a
## separation radius of 3 finds about 7 neighbours). Each tick every unit moves a little; then, per
## unit count, one set_positions batch (update_nNNNN) and one query_neighbors batch that resolves
## every unit's neighbours in one call (query_nNNNN), in usec. clustered_query_n2000 repeats the
## 2,000-unit query with the units packed into 8 dense clusters (ADR-007 compares distributions).
## The manifest reports the index memory per unit count. Always the C# backend, even with the native
## extension loaded. Local only; never on CI.

const SPATIAL_HASH_INDEX := "res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs"
## The C# backend; spatial_hash_backends (M3-04) compares it with the C++ one.
const MANAGED := 1
const UNIT_COUNTS: Array[int] = [100, 500, 1000, 2000]
const CLUSTERED_COUNT := 2000
const CLUSTERS := 8
const AREA_PER_UNIT := 4.0
const CELL_SIZE := 4.0
const RADIUS := 3.0
const MAX_RESULTS := 32
const STEP := 0.25

var _rng := RandomNumberGenerator.new()
var _indices := {}
var _ids := {}
var _positions := {}
var _extent := {}
var _timings := {}
var _clustered: RefCounted
var _clustered_ids := PackedInt64Array()
var _manifest := {}


func get_id() -> String:
	return "spatial_hash"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return UNIT_COUNTS[-1]


func setup(_root: Node, seed: int) -> String:
	_rng.seed = seed
	_manifest = {}
	for count in UNIT_COUNTS:
		var extent := sqrt(count * AREA_PER_UNIT)
		var ids := PackedInt64Array()
		var positions := PackedVector2Array()
		for i in count:
			ids.append(EntityId.pack(i, 1))
			positions.append(Vector2(_rng.randf() * extent, _rng.randf() * extent))
		var index := _new_index()
		if index.set_positions(ids, positions) != count:
			return "spatial hash rejected the %d-unit workload" % count
		_indices[count] = index
		_ids[count] = ids
		_positions[count] = positions
		_extent[count] = extent
	_clustered = _new_index()
	var extent: float = _extent[CLUSTERED_COUNT]
	var centres := PackedVector2Array()
	for c in CLUSTERS:
		centres.append(Vector2(_rng.randf() * extent, _rng.randf() * extent))
	var clustered_positions := PackedVector2Array()
	for i in CLUSTERED_COUNT:
		_clustered_ids.append(EntityId.pack(i, 1))
		clustered_positions.append(centres[i % CLUSTERS] + Vector2(_rng.randfn(), _rng.randfn()) * 2.0)
	if _clustered.set_positions(_clustered_ids, clustered_positions) != CLUSTERED_COUNT:
		return "spatial hash rejected the clustered workload"
	return ""


func _new_index() -> RefCounted:
	var index: RefCounted = load(SPATIAL_HASH_INDEX).new()
	index.set("Implementation", MANAGED)
	index.set("CellSize", CELL_SIZE)
	index.set("MaxResults", MAX_RESULTS)
	return index


func tick() -> String:
	_timings = {}
	for count in UNIT_COUNTS:
		var positions: PackedVector2Array = _positions[count]
		var extent: float = _extent[count]
		for i in positions.size():
			var moved := positions[i] + Vector2(_rng.randf_range(-STEP, STEP), _rng.randf_range(-STEP, STEP))
			positions[i] = moved.clamp(Vector2.ZERO, Vector2(extent, extent))
		_positions[count] = positions
		var index: RefCounted = _indices[count]
		var started := Time.get_ticks_usec()
		index.set_positions(_ids[count], positions)
		_timings["update_n%04d" % count] = Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		var result: Dictionary = index.query_neighbors(_ids[count], RADIUS)
		_timings["query_n%04d" % count] = Time.get_ticks_usec() - started
		if (result["offsets"] as PackedInt32Array).size() != count + 1:
			return "query_neighbors returned the wrong row count at %d units" % count
	var clustered_started := Time.get_ticks_usec()
	_clustered.query_neighbors(_clustered_ids, RADIUS)
	_timings["clustered_query_n%04d" % CLUSTERED_COUNT] = Time.get_ticks_usec() - clustered_started
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	var memory := {}
	var cells := {}
	for count: int in _indices:
		var stats: Dictionary = _indices[count].get_stats()
		memory["n%04d" % count] = stats["memory_bytes"]
		cells["n%04d" % count] = stats["cells"]
	if _clustered != null:
		memory["clustered_n%04d" % CLUSTERED_COUNT] = _clustered.get_memory_bytes()
		cells["clustered_n%04d" % CLUSTERED_COUNT] = _clustered.get_stats()["cells"]
	return {"unit_counts": UNIT_COUNTS, "cell_size": CELL_SIZE, "radius": RADIUS, "max_results": MAX_RESULTS,
		"area_per_unit": AREA_PER_UNIT, "index_memory_bytes": memory, "occupied_cells": cells,
		"note": "query_nNNNN is one query_neighbors batch over every unit; index_memory_bytes is SpatialHash.EstimatedBytes"}


func teardown() -> void:
	_manifest = _build_manifest()
	_indices.clear()
	_ids.clear()
	_positions.clear()
	_extent.clear()
	_clustered = null
	_clustered_ids = PackedInt64Array()
