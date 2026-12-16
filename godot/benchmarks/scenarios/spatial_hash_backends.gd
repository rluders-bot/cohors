extends RefCounted
## Managed versus native spatial hash (M3-04, C-20 shape): the spatial_hash workload (constant density,
## cell size 4, radius 3, cap 32) at 1,000 and 2,000 units, run through SpatialHashIndex with the C#
## backend and with the C++ backend. Per tick, for each backend and unit count, in usec:
##   <backend>_build_nNNNN   clear, then one set_positions batch that inserts every unit
##   <backend>_update_nNNNN  every unit moves a little, then one set_positions batch
##   <backend>_query_nNNNN   one query_neighbors batch over every unit
## Both backends see the same positions; setup checks that their neighbour rows are identical and the
## manifest records it with the index memory. Needs the cohors_native extension; local only, never on CI.

const SPATIAL_HASH_INDEX := "res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs"
const MANAGED := 1
const NATIVE := 2
const BACKENDS := {"managed": MANAGED, "native": NATIVE}
const UNIT_COUNTS: Array[int] = [1000, 2000]
const AREA_PER_UNIT := 4.0
const CELL_SIZE := 4.0
const RADIUS := 3.0
const MAX_RESULTS := 32
const STEP := 0.25

var _rng := RandomNumberGenerator.new()
var _indices := {}
var _builders := {}
var _ids := {}
var _positions := {}
var _extent := {}
var _timings := {}
var _identical := true
var _manifest := {}


func get_id() -> String:
	return "spatial_hash_backends"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return UNIT_COUNTS[-1]


func setup(_root: Node, seed: int) -> String:
	if not ClassDB.class_exists(&"CohorsSpatialHash"):
		return "the cohors_native extension is not loaded; build native/ first (docs/native/README.md)"
	_rng.seed = seed
	_manifest = {}
	_identical = true
	for count in UNIT_COUNTS:
		var extent := sqrt(count * AREA_PER_UNIT)
		var ids := PackedInt64Array()
		var positions := PackedVector2Array()
		for i in count:
			ids.append(EntityId.pack(i, 1))
			positions.append(Vector2(_rng.randf() * extent, _rng.randf() * extent))
		_ids[count] = ids
		_positions[count] = positions
		_extent[count] = extent
		var rows := {}
		for backend: String in BACKENDS:
			var index := _new_index(BACKENDS[backend])
			if index.get_implementation() != backend:
				return "could not select the %s backend" % backend
			if index.set_positions(ids, positions) != count:
				return "the %s backend rejected the %d-unit workload" % [backend, count]
			_indices[_key(backend, count)] = index
			_builders[_key(backend, count)] = _new_index(BACKENDS[backend])
			rows[backend] = index.query_neighbors(ids, RADIUS)
		for field in ["ids", "offsets", "totals"]:
			if rows["managed"][field] != rows["native"][field]:
				_identical = false
	if not _identical:
		return "the native and managed backends disagree"
	return ""


func _key(backend: String, count: int) -> String:
	return "%s_n%04d" % [backend, count]


func _new_index(implementation: int) -> RefCounted:
	var index: RefCounted = load(SPATIAL_HASH_INDEX).new()
	index.set("Implementation", implementation)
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
		var ids: PackedInt64Array = _ids[count]
		for backend: String in BACKENDS:
			var key := _key(backend, count)
			var builder: RefCounted = _builders[key]
			var started := Time.get_ticks_usec()
			builder.clear()
			builder.set_positions(ids, positions)
			_timings["%s_build_n%04d" % [backend, count]] = Time.get_ticks_usec() - started
			var index: RefCounted = _indices[key]
			started = Time.get_ticks_usec()
			index.set_positions(ids, positions)
			_timings["%s_update_n%04d" % [backend, count]] = Time.get_ticks_usec() - started
			started = Time.get_ticks_usec()
			var result: Dictionary = index.query_neighbors(ids, RADIUS)
			_timings["%s_query_n%04d" % [backend, count]] = Time.get_ticks_usec() - started
			if (result["offsets"] as PackedInt32Array).size() != count + 1:
				return "query_neighbors returned the wrong row count at %d units (%s)" % [count, backend]
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	var memory := {}
	for key: String in _indices:
		memory[key] = _indices[key].get_memory_bytes()
	return {"unit_counts": UNIT_COUNTS, "cell_size": CELL_SIZE, "radius": RADIUS, "max_results": MAX_RESULTS,
		"area_per_unit": AREA_PER_UNIT, "index_memory_bytes": memory, "identical": _identical,
		"note": "build, update, and query are timed separately; each is one batch call through SpatialHashIndex"}


func teardown() -> void:
	_manifest = _build_manifest()
	_indices.clear()
	_builders.clear()
	_ids.clear()
	_positions.clear()
	_extent.clear()
