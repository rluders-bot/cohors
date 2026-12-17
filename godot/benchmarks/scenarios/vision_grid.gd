extends RefCounted
## Grid vision benchmark (M5-01, C-15): the C# GridVisionBackend at 100, 500, and 1,000 viewers on a
## 256 x 256 grid with scattered walls and two teams. Each tick, per viewer count, every viewer
## wanders a little and one batch update plus one Compute runs (step_nNNNN, usec). The manifest
## reports viewer counts, grid size, and the cells changed in the last tick. Local only. M5-02 adds
## vision_grid_backends for the managed-versus-native comparison.

const BENCHMARK := "res://addons/cohors/dotnet/Vision/VisionBenchmark.cs"
const VIEWER_COUNTS: Array[int] = [100, 500, 1000]
const MANAGED := 1
const GRID_SIZE := 256
const RADIUS := 8.0

var _runs := {}
var _timings := {}
var _changed := {}
var _manifest := {}


func get_id() -> String:
	return "vision_grid"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return VIEWER_COUNTS[-1]


func setup(_root: Node, seed: int) -> String:
	_manifest = {}
	for count in VIEWER_COUNTS:
		var run: RefCounted = load(BENCHMARK).new()
		if run.populate(count, GRID_SIZE, RADIUS, seed, MANAGED) != count:
			return "vision backend rejected the %d-viewer workload" % count
		_runs[count] = run
	return ""


func tick() -> String:
	_timings = {}
	for count in VIEWER_COUNTS:
		var started := Time.get_ticks_usec()
		_changed["n%04d" % count] = _runs[count].step()
		_timings["step_n%04d" % count] = Time.get_ticks_usec() - started
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	return {"viewer_counts": VIEWER_COUNTS, "grid_width": GRID_SIZE, "grid_height": GRID_SIZE, "teams": 2,
		"radius": RADIUS, "changed_cells_last_tick": _changed,
		"note": "step_nNNNN is one batched viewer update plus Compute; walls cover about 4 % of cells"}


func teardown() -> void:
	_manifest = _build_manifest()
	_runs.clear()
