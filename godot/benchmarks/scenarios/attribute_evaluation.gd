extends RefCounted
## Attribute and modifier evaluation benchmark (M10-01): the C# AttributeSet at 1,000, 5,000, and 10,000
## units, four attributes and about 2.2 modifiers per unit. Each tick, per unit count: a buff wave that
## removes and re-adds 10 % of the modifiers (churn_nNNNNN), the explicit cache refresh (recompute_nNNNNN),
## and one batch evaluation of every attribute of every unit (evaluate_nNNNNN), all in usec. The manifest
## reports the modifier count per unit count. Local only.

const BENCHMARK := "res://addons/cohors/dotnet/Attributes/AttributeBenchmark.cs"
const UNIT_COUNTS: Array[int] = [1000, 5000, 10000]

var _sets := {}
var _timings := {}
var _manifest := {}


func get_id() -> String:
	return "attribute_evaluation"


func get_dimension() -> String:
	return "none"


func get_unit_count() -> int:
	return UNIT_COUNTS[-1]


func setup(_root: Node, _seed: int) -> String:
	_manifest = {}
	for count in UNIT_COUNTS:
		var attrs: RefCounted = load(BENCHMARK).new()
		if attrs.populate(count) < count:
			return "attribute attrs rejected the %d-unit workload" % count
		_sets[count] = attrs
	return ""


func tick() -> String:
	_timings = {}
	for count in UNIT_COUNTS:
		var attrs: RefCounted = _sets[count]
		var started := Time.get_ticks_usec()
		attrs.churn()
		_timings["churn_n%05d" % count] = Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		attrs.recompute()
		_timings["recompute_n%05d" % count] = Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		var missing: int = attrs.evaluate()
		_timings["evaluate_n%05d" % count] = Time.get_ticks_usec() - started
		if missing != 0:
			return "evaluate missed %d of %d units" % [missing, count]
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	var modifiers := {}
	for count: int in _sets:
		modifiers["n%05d" % count] = _sets[count].get_stats()["modifiers"]
	return {"unit_counts": UNIT_COUNTS, "modifier_counts": modifiers, "attributes_per_unit": 4}


func teardown() -> void:
	_manifest = _build_manifest()
	_sets.clear()
