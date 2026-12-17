extends RefCounted
## Managed versus native grid vision (M5-02, C-15, C-20 shape): the vision_grid workload (256 x 256
## grid, ~4 % walls, two teams, radius 8, viewers wander each tick) at 100, 500, and 1,000 viewers, run
## with the C# GridVisionBackend and with the C++ CohorsVision. Per tick, per backend and viewer count,
## step_<backend>_nNNNN is one batched viewer update plus one Compute, in usec. Both backends get the
## same seed, so they see the same walls and the same movement; setup and teardown compare their visible
## cells for both teams and the manifest records it with the native memory. Needs the cohors_native
## extension; local only, never on CI.

const BENCHMARK := "res://addons/cohors/dotnet/Vision/VisionBenchmark.cs"
const MANAGED := 1
const NATIVE := 2
const BACKENDS := {"managed": MANAGED, "native": NATIVE}
const VIEWER_COUNTS: Array[int] = [100, 500, 1000]
const GRID_SIZE := 256
const RADIUS := 8.0

var _runs := {}
var _timings := {}
var _identical := true
var _memory := {}
var _manifest := {}


func get_id() -> String:
	return "vision_grid_backends"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return VIEWER_COUNTS[-1]


func setup(_root: Node, seed: int) -> String:
	if not ClassDB.class_exists(&"CohorsVision"):
		return "the cohors_native extension is not loaded; build native/ first (docs/native/README.md)"
	_manifest = {}
	_identical = true
	for count in VIEWER_COUNTS:
		for backend: String in BACKENDS:
			var run: RefCounted = load(BENCHMARK).new()
			if run.populate(count, GRID_SIZE, RADIUS, seed, BACKENDS[backend]) != count:
				return "the %s backend rejected the %d-viewer workload" % [backend, count]
			if run.get_implementation() != backend:
				return "could not select the %s backend" % backend
			_runs["%s_n%04d" % [backend, count]] = run
	return ""


func tick() -> String:
	_timings = {}
	for count in VIEWER_COUNTS:
		for backend: String in BACKENDS:
			var run: RefCounted = _runs["%s_n%04d" % [backend, count]]
			var started := Time.get_ticks_usec()
			run.step()
			_timings["step_%s_n%04d" % [backend, count]] = Time.get_ticks_usec() - started
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _compare() -> void:
	_identical = true
	for count in VIEWER_COUNTS:
		for team in 2:
			var managed: String = _runs["managed_n%04d" % count].visible_digest(team)
			var native: String = _runs["native_n%04d" % count].visible_digest(team)
			if managed != native:
				_identical = false
		_memory["n%04d" % count] = _runs["native_n%04d" % count].get_memory_bytes()


func _build_manifest() -> Dictionary:
	return {"viewer_counts": VIEWER_COUNTS, "grid_width": GRID_SIZE, "grid_height": GRID_SIZE, "teams": 2,
		"radius": RADIUS, "identical_visible_cells": _identical, "native_memory_bytes": _memory,
		"note": "step is one batched viewer update plus Compute; the backends share seed, walls, and movement"}


func teardown() -> void:
	if not _runs.is_empty():
		_compare()
	_manifest = _build_manifest()
	_runs.clear()
