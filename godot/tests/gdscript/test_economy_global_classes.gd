extends GdUnitTestSuite
## #388: EconomyModule and PopulationModule are C# global classes, so GDScript creates them by name and
## types variables with them, without loading the .cs file by path.


func test_economy_module_is_created_by_name() -> void:
	var economy: EconomyModule = EconomyModule.new()
	var node := EntityId.pack(1, 1)
	assert_bool(economy.add_node(node, "gold", 10)).is_true()
	var stock: int = economy.create_stock(-1)
	assert_int(economy.extract_into(node, "gold", stock, 4, EntityId.INVALID, -1)).is_equal(4)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(4)
	assert_int(economy.remaining(node)).is_equal(6)


func test_population_module_is_created_by_name() -> void:
	var population: PopulationModule = PopulationModule.new()
	assert_bool(population.add(EntityId.pack(1, 1), 0, 10, 0)).is_true()
	assert_bool(population.add(EntityId.pack(2, 1), 0, 0, 3)).is_true()
	assert_int(population.capacity(0)).is_equal(10)
	assert_int(population.used(0)).is_equal(3)


func test_both_are_listed_as_global_classes() -> void:
	var names := ProjectSettings.get_global_class_list().map(func(entry: Dictionary) -> StringName: return entry["class"])
	assert_array(names).contains([&"EconomyModule", &"PopulationModule"])
