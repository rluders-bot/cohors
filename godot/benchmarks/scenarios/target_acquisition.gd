extends RefCounted
## Target acquisition benchmark (#339): the C# TargetAcquisition at 2,000 units (1,000 per team), aggressive, a
## 30-unit acquisition radius at one unit per 64 square units, through the spatial hash. Per tick every unit
## drifts and the index takes one position batch (move_nNNNN), then every unit updates once with the default
## scan interval of 10 ticks (update_nNNNN) and, as the worst case, a second set scans every tick
## (update_every_tick_nNNNN), all in usec. Every 25th tick each unit's target dies, so units re-scan. The
## manifest reports the scans per set. Local only.

const BENCHMARK := "res://addons/cohors/dotnet/Combat/TargetAcquisitionBenchmark.cs"
const UNITS := 2000

var _interval: RefCounted
var _every_tick: RefCounted
var _timings := {}
var _manifest := {}


func get_id() -> String:
	return "target_acquisition"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return UNITS


func setup(_root: Node, seed: int) -> String:
	_manifest = {}
	_interval = load(BENCHMARK).new()
	_every_tick = load(BENCHMARK).new()
	if _interval.populate(UNITS, 10, seed) != UNITS or _every_tick.populate(UNITS, 1, seed) != UNITS:
		return "target acquisition rejected the %d-unit workload" % UNITS
	return ""


func tick() -> String:
	_timings = {}
	var started := Time.get_ticks_usec()
	_interval.move()
	_timings["move_n%04d" % UNITS] = Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	_interval.update()
	_timings["update_n%04d" % UNITS] = Time.get_ticks_usec() - started
	_every_tick.move()
	started = Time.get_ticks_usec()
	_every_tick.update()
	_timings["update_every_tick_n%04d" % UNITS] = Time.get_ticks_usec() - started
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	return {"units": UNITS, "scan_interval": 10, "acquisition_radius": 30.0,
		"scans": _interval.get_scan_count() if _interval != null else 0,
		"scans_every_tick": _every_tick.get_scan_count() if _every_tick != null else 0}


func teardown() -> void:
	_manifest = _build_manifest()
	_interval = null
	_every_tick = null
