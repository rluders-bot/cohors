extends GdUnitTestSuite
## #405: Catalog and CatalogEntry (what a game can make and do), their validation through
## CohorsValidation, ProductionComponent.request_entry() and Catalog.register_requirements().

const RequirementModuleScript := "res://addons/cohors/dotnet/Requirements/RequirementModule.cs"
const DEMO_CATALOGS: Array[String] = [
	"res://demo/base_builder/base_builder_catalog_2d.tres",
	"res://demo/base_builder/base_builder_catalog_3d.tres",
]


class Host extends Node:
	var entity_id: int = EntityId.pack(7, 1)


func _entry(id: StringName, kind := CatalogEntry.Kind.UNIT, requires: Array[StringName] = [], producers: Array[StringName] = []) -> CatalogEntry:
	var entry := CatalogEntry.new()
	entry.id = id
	entry.kind = kind
	entry.requires = requires
	entry.producer_kinds = producers
	if kind == CatalogEntry.Kind.UNIT or kind == CatalogEntry.Kind.BUILDING:
		entry.scene = PackedScene.new()
	return entry


func _catalog(entries: Array[CatalogEntry]) -> Catalog:
	var catalog := Catalog.new()
	catalog.entries = entries
	return catalog


## barracks (building) <- footman (unit, made by barracks) <- armor (upgrade, made by barracks and
## smithy, needs age_2).
func _game() -> Catalog:
	var catalog := _catalog([
		_entry(&"barracks", CatalogEntry.Kind.BUILDING, [], [&"worker"]),
		_entry(&"footman", CatalogEntry.Kind.UNIT, [&"barracks"], [&"barracks"]),
		_entry(&"armor", CatalogEntry.Kind.UPGRADE, [&"footman", &"age_2"], [&"barracks", &"smithy"]),
	])
	catalog.requirements = {&"age_2": {"type": "integer_at_least", "key": "age", "value": 2}}
	return catalog


func _producer(kind: StringName, max_size := 5, refund := 0.0) -> ProductionComponent:
	var host: Host = auto_free(Host.new())
	var production := ProductionComponent.new()
	production.producer_kind = kind
	production.max_queue_size = max_size
	production.cancel_refund_fraction = refund
	production.auto_step = false
	host.add_child(production)
	production.owner = host
	add_child(host)
	return production


func _priced(cost: Dictionary[String, int], time := 2.0, population := 1) -> CatalogEntry:
	var entry := _entry(&"footman", CatalogEntry.Kind.UNIT, [], [&"barracks"])
	entry.cost = cost
	entry.time = time
	entry.population = population
	return entry


# --- lookups ---

func test_lookup_by_id_returns_the_entry_or_null() -> void:
	var catalog := _game()
	assert_object(catalog.get_entry(&"footman")).is_same(catalog.entries[1])
	assert_bool(catalog.has_entry(&"barracks")).is_true()
	assert_object(catalog.get_entry(&"dragon")).is_null()
	assert_bool(catalog.has_entry(&"age_2")).override_failure_message("a custom requirement is not an entry").is_false()


func test_lookup_by_producer_kind_keeps_catalog_order() -> void:
	var catalog := _game()
	var ids: Array[StringName] = []
	for entry in catalog.get_entries_for_producer(&"barracks"):
		ids.append(entry.id)
	assert_array(ids).is_equal([&"footman", &"armor"])
	assert_int(catalog.get_entries_for_producer(&"smithy").size()).is_equal(1)
	assert_array(catalog.get_entries_for_producer(&"nobody")).is_empty()


func test_total_cost_sums_every_type() -> void:
	assert_int(_priced({"gold": 40, "wood": 15}).total_cost()).is_equal(55)
	assert_int(CatalogEntry.new().total_cost()).is_equal(0)


# --- validation ---

func test_a_valid_catalog_has_no_problems() -> void:
	assert_array(_game().get_warnings()).is_empty()
	assert_array(CohorsValidation.validate_resource(_game())).is_empty()
	assert_bool(CohorsValidation.is_supported(Catalog.new())).is_true()


func test_duplicate_ids_are_reported() -> void:
	var catalog := _catalog([_entry(&"a"), _entry(&"b"), _entry(&"a")])
	assert_array(catalog.get_warnings()).contains_exactly(["duplicate id 'a' (entries 0 and 2)"])


func test_empty_entries_and_ids_are_reported() -> void:
	var catalog := _catalog([null, _entry(&"")])
	assert_array(catalog.get_warnings()).contains_exactly(["entry 0 is empty", "entry 1 has no id"])


func test_unknown_requires_are_reported() -> void:
	var catalog := _game()
	catalog.entries[1].requires = [&"barracks", &"stable", &"age_2"]
	assert_array(catalog.get_warnings()).contains_exactly(["'footman' requires unknown id 'stable'"])


func test_an_entry_id_that_is_also_a_custom_requirement_is_reported() -> void:
	var catalog := _game()
	catalog.requirements[&"barracks"] = {"type": "flag_set", "key": "x"}
	assert_array(catalog.get_warnings()).contains_exactly(["'barracks' is both an entry and a custom requirement"])


func test_cycles_are_reported_once_each() -> void:
	var catalog := _catalog([
		_entry(&"a", CatalogEntry.Kind.UPGRADE, [&"b"]),
		_entry(&"b", CatalogEntry.Kind.UPGRADE, [&"c"]),
		_entry(&"c", CatalogEntry.Kind.UPGRADE, [&"a"]),
		_entry(&"d", CatalogEntry.Kind.UPGRADE, [&"d"]),
		_entry(&"e", CatalogEntry.Kind.UPGRADE, [&"a"]),
	])
	assert_array(catalog.get_warnings()).contains_exactly(["requires cycle: a -> b -> c -> a", "requires cycle: d -> d"])


func test_a_unit_or_building_without_a_scene_is_reported() -> void:
	var unit := _entry(&"footman")
	unit.scene = null
	var building := _entry(&"barracks", CatalogEntry.Kind.BUILDING)
	building.scene = null
	var ability := _entry(&"charge", CatalogEntry.Kind.ABILITY)
	var catalog := _catalog([unit, building, ability])
	assert_array(catalog.get_warnings()).contains_exactly([
		"'footman' is a unit without a scene", "'barracks' is a building without a scene"])
	var results := CohorsValidation.validate_resource(catalog)
	assert_bool(CohorsValidation.has_errors(results)).is_true()
	assert_int(results.size()).is_equal(2)


func test_the_demo_catalogs_are_valid_and_agree() -> void:
	var entries: Array[CatalogEntry] = []
	for path in DEMO_CATALOGS:
		var catalog := load(path) as Catalog
		assert_object(catalog).is_not_null()
		assert_array(catalog.get_warnings()).is_empty()
		entries.append(catalog.get_entry(&"footman"))
	assert_dict(entries[0].cost).is_equal({"gold": 40})
	for property in ["cost", "time", "population", "producer_kinds", "hotkey"]:
		assert_that(entries[1].get(property)).is_equal(entries[0].get(property))
	assert_bool(auto_free(entries[0].scene.instantiate()) is Node2D).is_true()
	assert_bool(auto_free(entries[1].scene.instantiate()) is Node3D).is_true()


# --- request_entry ---

func test_request_entry_charges_and_queues_through_the_existing_paths() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	economy.deposit(stock, "wood", 20)
	var population := PopulationModule.new()
	population.add(EntityId.pack(50, 1), 0, 1, 0)
	var production := _producer(&"barracks")
	production.use_population(population, 0)
	production.use_economy(economy, stock)
	var entry := _priced({"gold": 40, "wood": 15}, 2.0, 1)
	var completed: Array[PackedScene] = []
	var queued: Array[CatalogEntry] = []
	production.production_queued.connect(func(_s: PackedScene, i: int) -> void: queued.append(production.get_entry(i)))
	production.production_completed.connect(func(s: PackedScene, _e: Vector2, _r: Dictionary) -> void: completed.append(s))
	assert_bool(production.request_entry(entry)).is_true()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(60)
	assert_int(economy.stock_amount(stock, "wood")).is_equal(5)
	assert_int(production.get_count()).is_equal(1)
	assert_object(production.get_scene(0)).is_same(entry.scene)
	assert_object(production.get_entry(0)).is_same(entry)
	assert_array(queued).is_equal([entry])
	# Wood is short: nothing is charged or queued.
	assert_bool(production.request_entry(entry)).is_false()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(60)
	assert_int(production.get_count()).is_equal(1)
	# The entry's time and population drive the queue.
	production.advance(0.1)
	assert_int(population.used(0)).is_equal(1)
	production.advance(1.8)
	assert_array(completed).is_empty()
	production.advance(0.2)
	assert_array(completed).is_equal([entry.scene])
	assert_bool(production.is_empty()).is_true()


func test_cancel_refunds_each_type_into_the_charged_stock() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 40)
	economy.deposit(stock, "wood", 15)
	var production := _producer(&"barracks", 5, 0.5)
	production.use_economy(economy, stock)
	assert_bool(production.request_entry(_priced({"gold": 40, "wood": 15}))).is_true()
	assert_int(production.cancel(0)).override_failure_message("the component refunded; it reports 0").is_equal(0)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(20)
	assert_int(economy.stock_amount(stock, "wood")).is_equal(7)


func test_a_listener_paying_out_the_reported_refund_does_not_refund_twice() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks", 5, 0.5)
	production.use_economy(economy, stock)
	# A listener written for request() items: it pays out whatever refund is reported.
	var reported: Array[int] = []
	production.production_cancelled.connect(func(_s: PackedScene, refund: int) -> void:
		reported.append(refund)
		economy.deposit(stock, "gold", refund))
	assert_bool(production.request_entry(_priced({"gold": 40}))).is_true()
	assert_int(production.cancel(0)).is_equal(0)
	assert_array(reported).is_equal([0])
	# 40 paid, half refunded once: 100 - 20.
	assert_int(economy.stock_amount(stock, "gold")).is_equal(80)


func test_use_population_drops_the_queue_and_returns_its_charges_in_full() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks")
	production.use_economy(economy, stock)
	assert_bool(production.request_entry(_priced({"gold": 40}))).is_true()
	assert_bool(production.request_entry(_priced({"gold": 40}))).is_true()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(20)
	production.use_population(PopulationModule.new(), 0)
	assert_bool(production.is_empty()).is_true()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(100)


func test_request_entry_without_an_economy_only_queues() -> void:
	var production := _producer(&"barracks", 5, 1.0)
	var entry := _priced({"gold": 40})
	assert_bool(production.can_afford(entry)).is_true()
	assert_bool(production.request_entry(entry)).is_true()
	assert_int(production.cancel(0)).is_equal(40)


func test_request_entry_refuses_what_this_producer_may_not_make() -> void:
	var production := _producer(&"stable")
	assert_bool(production.request_entry(_priced({}))).is_false()
	assert_bool(production.is_empty()).is_true()
	var anything := _producer(&"")
	assert_bool(anything.request_entry(_priced({}))).override_failure_message("an empty producer_kind takes any entry").is_true()


func test_request_entry_refuses_null_sceneless_and_full_without_charging() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks", 1)
	production.use_economy(economy, stock)
	assert_bool(production.request_entry(null)).is_false()
	var sceneless := _priced({"gold": 10})
	sceneless.scene = null
	assert_bool(production.request_entry(sceneless)).is_false()
	assert_bool(production.request_entry(_priced({"gold": 10}))).is_true()
	assert_bool(production.request_entry(_priced({"gold": 10}))).override_failure_message("the queue is full").is_false()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(90)


func test_request_still_takes_explicit_values_and_is_not_charged() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 10)
	var production := _producer(&"barracks", 5, 1.0)
	production.use_economy(economy, stock)
	assert_bool(production.request(PackedScene.new(), 1.0, 30, 0)).is_true()
	assert_object(production.get_entry(0)).is_null()
	assert_int(production.cancel(0)).is_equal(30)
	assert_int(economy.stock_amount(stock, "gold")).override_failure_message("request() items refund nothing themselves").is_equal(10)


func test_request_entry_on_an_unconfigured_component_keeps_its_charge() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production: ProductionComponent = auto_free(ProductionComponent.new())  # never entered the tree
	production.cancel_refund_fraction = 1.0
	production.use_economy(economy, stock)
	var entry := _priced({"gold": 40})
	assert_bool(production.request_entry(entry)).is_true()
	assert_object(production.get_entry(0)).is_same(entry)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(60)
	assert_int(production.cancel(0)).is_equal(0)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(100)


func test_an_entry_queued_from_a_queued_listener_keeps_its_own_charge() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks", 5, 1.0)
	production.use_economy(economy, stock)
	var outer := _priced({"gold": 40})
	var nested := _priced({"gold": 20})
	var once := [true]
	production.production_queued.connect(func(_s: PackedScene, _i: int) -> void:
		if once[0]:
			once[0] = false
			assert_bool(production.request_entry(nested)).is_true())
	assert_bool(production.request_entry(outer)).is_true()
	assert_int(production.get_count()).is_equal(2)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(40)
	assert_array([production.get_entry(0), production.get_entry(1)]).contains_exactly_in_any_order([outer, nested])
	production.cancel(0)
	production.cancel(0)
	assert_int(economy.stock_amount(stock, "gold")).is_equal(100)


func test_request_entry_refuses_invalid_numbers_before_charging() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(-1)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks")
	production.use_economy(economy, stock)
	var bad_time := _priced({"gold": 10}, -1.0)
	var bad_population := _priced({"gold": 10}, 1.0, -1)
	var bad_cost := _priced({"gold": -10})
	for entry in [bad_time, bad_population, bad_cost]:
		assert_bool(production.request_entry(entry)).is_false()
	assert_int(economy.stock_amount(stock, "gold")).is_equal(100)
	assert_bool(production.is_empty()).is_true()


func test_a_refund_a_full_stock_cannot_take_is_lost_not_kept() -> void:
	var economy := EconomyModule.new()
	var stock := economy.create_stock(100)
	economy.deposit(stock, "gold", 100)
	var production := _producer(&"barracks", 5, 1.0)
	production.use_economy(economy, stock)
	assert_bool(production.request_entry(_priced({"gold": 40}))).is_true()
	economy.deposit(stock, "gold", 30)  # refilled to 90 while the item waits
	assert_int(production.cancel(0)).is_equal(0)
	assert_int(economy.stock_amount(stock, "gold")).override_failure_message("capped at capacity; 30 lost with a warning").is_equal(100)
	assert_bool(production.is_empty()).is_true()


# --- requirements ---

func test_register_requirements_defines_every_entry_and_custom_id() -> void:
	var module: RefCounted = load(RequirementModuleScript).new()
	var catalog := _game()
	assert_bool(catalog.register_requirements(module)).is_true()
	for id in ["barracks", "footman", "armor", "age_2"]:
		assert_bool(module.has(id)).override_failure_message(id).is_true()
	assert_dict(catalog.requirement_definition(catalog.get_entry(&"armor"))).is_equal({"type": "all", "children": [
		{"type": "unlocked", "key": "footman"},
		{"type": "integer_at_least", "key": "age", "value": 2},
	]})


func test_registered_requirements_check_unlocked_entries_and_custom_ids() -> void:
	var module: RefCounted = load(RequirementModuleScript).new()
	_game().register_requirements(module)
	assert_bool(module.check("barracks", {})["passed"]).override_failure_message("no requires passes").is_true()
	assert_bool(module.check("footman", {"unlocked": []})["passed"]).is_false()
	assert_bool(module.check("footman", {"unlocked": ["barracks"]})["passed"]).is_true()
	var denied: Dictionary = module.explain("armor", {"unlocked": ["barracks"], "values": {"age": 1}})
	var codes: Array = []
	for f in denied["failures"]:
		codes.append("%s:%s" % [f["path"], f["code"]])
	assert_array(codes).is_equal(["/0:not_unlocked", "/1:value_below_threshold"])
	assert_bool(module.check("armor", {"unlocked": ["footman"], "values": {"age": 2}})["passed"]).is_true()
	assert_bool(module.check("age_2", {"values": {"age": 3}})["passed"]).is_true()


func test_register_requirements_reports_a_rejected_definition() -> void:
	var module: RefCounted = load(RequirementModuleScript).new()
	var catalog := _game()
	catalog.requirements[&"broken"] = {"type": "not"}
	assert_bool(catalog.register_requirements(module)).is_false()
	assert_bool(module.has("footman")).override_failure_message("the others are still defined").is_true()
	assert_bool(catalog.register_requirements(null)).is_false()
