extends GdUnitTestSuite
## M5-02: the vision_grid_backends scenario compares the managed and native vision backends.


func test_scenario_compares_backends_when_the_extension_is_loaded() -> void:
	var scenario: Object = load("res://benchmarks/scenarios/vision_grid_backends.gd").new()
	assert_array(BenchmarkScenarioContract.missing_methods(scenario)).is_empty()
	assert_str(scenario.get_id()).is_equal("vision_grid_backends")
	var root: Node = auto_free(Node.new())
	add_child(root)
	var error: String = scenario.setup(root, 7)
	if not ClassDB.class_exists(&"CohorsVision"):
		assert_bool(OS.get_environment("COHORS_REQUIRE_NATIVE") == "1").override_failure_message(
			"CohorsVision is not loaded; build native/ first (COHORS_REQUIRE_NATIVE=1)").is_false()
		assert_str(error).is_not_empty()
		return
	assert_str(error).is_empty()
	assert_str(scenario.tick()).is_empty()
	assert_str(scenario.tick()).is_empty()
	var timings: Dictionary = scenario.get_system_timings()
	for backend in ["managed", "native"]:
		for count in [100, 500, 1000]:
			assert_bool(timings.has("step_%s_n%04d" % [backend, count])).is_true()
	scenario.teardown()
	var manifest: Dictionary = scenario.get_manifest()
	assert_bool(manifest["identical_visible_cells"]).is_true()
	assert_int(manifest["native_memory_bytes"]["n1000"]).is_less(4_000_000)
