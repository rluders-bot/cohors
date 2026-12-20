extends GdUnitTestSuite
## M10-01: the attribute_evaluation benchmark scenario times churn, recompute, and batch evaluation per unit count.


func test_benchmark_scenario_times_every_phase() -> void:
	var scenario: Object = load("res://benchmarks/scenarios/attribute_evaluation.gd").new()
	assert_array(BenchmarkScenarioContract.missing_methods(scenario)).is_empty()
	assert_str(scenario.get_id()).is_equal("attribute_evaluation")
	var root: Node = auto_free(Node.new())
	add_child(root)
	assert_str(scenario.setup(root, 7)).is_empty()
	assert_str(scenario.tick()).is_empty()
	assert_str(scenario.tick()).is_empty()
	var timings: Dictionary = scenario.get_system_timings()
	for count in [1000, 5000, 10000]:
		for phase in ["churn", "recompute", "evaluate"]:
			assert_bool(timings.has("%s_n%05d" % [phase, count])).is_true()
	scenario.teardown()
	var manifest: Dictionary = scenario.get_manifest()
	assert_int(manifest["modifier_counts"]["n10000"]).is_greater_equal(22000)
