extends GdUnitTestSuite
## M5-01: the vision_grid benchmark scenario reports viewer counts and grid size.


func test_benchmark_scenario_reports_viewers_and_grid_size() -> void:
	var scenario: Object = load("res://benchmarks/scenarios/vision_grid.gd").new()
	assert_array(BenchmarkScenarioContract.missing_methods(scenario)).is_empty()
	assert_str(scenario.get_id()).is_equal("vision_grid")
	var root: Node = auto_free(Node.new())
	add_child(root)
	assert_str(scenario.setup(root, 7)).is_empty()
	assert_str(scenario.tick()).is_empty()
	assert_str(scenario.tick()).is_empty()
	var timings: Dictionary = scenario.get_system_timings()
	for count in [100, 500, 1000]:
		assert_bool(timings.has("step_n%04d" % count)).is_true()
	scenario.teardown()
	var manifest: Dictionary = scenario.get_manifest()
	assert_array(manifest["viewer_counts"]).is_equal([100, 500, 1000])
	assert_int(manifest["grid_width"]).is_equal(256)
	assert_int(manifest["grid_height"]).is_equal(256)
