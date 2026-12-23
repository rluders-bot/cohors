extends GdUnitTestSuite
## M6-05: ProductionComponent, the Node path of the production module (C-18, E-06). The queue rules
## are covered in C# (ProductionQueueTest); here the Node wrapper, its signals, and its events.

const STEP := 1.0 / 30.0

var scene_a: PackedScene
var scene_b: PackedScene
var trail: Array[StringName] = []


class Host extends Node:
	var entity_id: int = EntityId.pack(5, 1)


func before_test() -> void:
	scene_a = PackedScene.new()
	scene_b = PackedScene.new()
	trail.clear()


func _make(max_size: int = 5, refund: float = 0.0, channel: EventChannel = null) -> ProductionComponent:
	var host: Host = auto_free(Host.new())
	var production := ProductionComponent.new()
	production.max_queue_size = max_size
	production.cancel_refund_fraction = refund
	production.channel = channel
	host.add_child(production)
	production.owner = host
	add_child(host)
	production.set_physics_process(false)
	production.production_queued.connect(func(_s: PackedScene, _i: int) -> void: trail.append(&"queued"))
	production.production_started.connect(func(_s: PackedScene) -> void: trail.append(&"started"))
	production.production_progress.connect(func(_s: PackedScene, _p: float) -> void: trail.append(&"progress"))
	production.production_completed.connect(func(_s: PackedScene) -> void: trail.append(&"completed"))
	return production


func test_item_completes_after_its_own_duration_and_each_event_fires_once() -> void:
	var production := _make()
	assert_bool(production.request(scene_a, 1.0)).is_true()
	for i in 29:
		production.advance(STEP)
	assert_array(trail).not_contains([&"completed"])
	production.advance(STEP)
	assert_int(trail.count(&"queued")).is_equal(1)
	assert_int(trail.count(&"started")).is_equal(1)
	assert_int(trail.count(&"completed")).is_equal(1)
	assert_bool(production.is_empty()).is_true()


func test_completion_hands_over_the_scene_without_spawning_it() -> void:
	var production := _make()
	var done: Array[PackedScene] = []
	production.production_completed.connect(func(s: PackedScene) -> void: done.append(s))
	var children_before := production.get_child_count() + production.owner.get_child_count()
	production.request(scene_a, 0.5)
	production.advance(1.0)
	assert_array(done).contains_exactly([scene_a])
	assert_int(production.get_child_count() + production.owner.get_child_count()).is_equal(children_before)


func test_order_is_preserved_and_durations_differ_per_item() -> void:
	var production := _make()
	var done: Array[PackedScene] = []
	production.production_completed.connect(func(s: PackedScene) -> void: done.append(s))
	production.request(scene_a, 1.0)
	production.request(scene_b, 0.5)
	assert_object(production.get_scene(0)).is_same(scene_a)
	production.advance(1.0)
	assert_array(done).contains_exactly([scene_a])
	production.advance(0.5)
	assert_array(done).contains_exactly([scene_a, scene_b])


func test_full_queue_rejects_with_a_warning() -> void:
	var production := _make(1)
	assert_bool(production.request(scene_a, 1.0)).is_true()
	assert_bool(production.request(scene_b, 1.0)).is_false()
	assert_int(production.get_count()).is_equal(1)
	assert_bool(production.is_full()).is_true()


func test_cancel_refunds_nothing_by_default_and_the_fraction_when_set() -> void:
	var plain := _make()
	plain.request(scene_a, 1.0, 100)
	assert_int(plain.cancel()).is_equal(0)
	assert_int(plain.cancel()).is_equal(-1)
	var refunding := _make(5, 0.5)
	refunding.request(scene_a, 1.0, 100)
	assert_int(refunding.cancel()).is_equal(50)


func test_progress_is_reported_and_never_exceeds_one() -> void:
	var production := _make()
	var seen: Array[float] = []
	production.production_progress.connect(func(_s: PackedScene, p: float) -> void: seen.append(p))
	production.request(scene_a, 1.0)
	for i in 40:
		production.advance(STEP)
	assert_float(seen.back()).is_equal(1.0)
	for i in range(1, seen.size()):
		assert_bool(seen[i] > seen[i - 1] and seen[i] <= 1.0).is_true()


func test_events_reach_the_channel_with_the_building_as_subject() -> void:
	var channel := EventChannel.new()
	channel.warn_without_listeners = false
	var events: Array[GameEvent] = []
	channel.subscribe(func(e: GameEvent) -> void: events.append(e))
	var production := _make(5, 0.0, channel)
	production.request(scene_a, 0.5)
	production.advance(0.5)
	var names := events.map(func(e: GameEvent) -> StringName: return e.name)
	assert_array(names).contains_exactly([GameEvents.PRODUCTION_QUEUED, GameEvents.PRODUCTION_STARTED,
		GameEvents.PRODUCTION_PROGRESS, GameEvents.PRODUCTION_COMPLETED])
	assert_int(events[0].subject).is_equal(EntityId.pack(5, 1))
	assert_object(events[3].payload["scene"]).is_same(scene_a)


func test_simulation_ticks_advance_it_by_the_fixed_step() -> void:
	var production := _make()
	var driver: Node = auto_free(load("res://addons/cohors/dotnet/Simulation/Hosting/SimulationDriver.cs").new())
	add_child(driver)
	production.follow_simulation(driver)
	production.request(scene_a, 3.0 / float(driver.TickRate))
	driver.emit_signal(&"stepped", 1, 2, 0)
	assert_bool(production.is_empty()).is_false()
	driver.emit_signal(&"stepped", 3, 1, 0)
	assert_bool(production.is_empty()).is_true()
	assert_int(trail.count(&"completed")).is_equal(1)


func _population() -> RefCounted:
	return load("res://addons/cohors/dotnet/Economy/PopulationModule.cs").new()


func test_population_blocks_the_start_and_resumes_when_a_provider_is_built() -> void:
	var population := _population()
	var changes: Array = []
	population.population_changed.connect(func(team: int, used: int, capacity: int) -> void: changes.append([team, used, capacity]))
	var channel := EventChannel.new()
	channel.warn_without_listeners = false
	var names: Array[StringName] = []
	channel.subscribe(func(e: GameEvent) -> void: names.append(e.name))
	var production := _make(5, 0.0, channel)
	production.production_blocked.connect(func(_s: PackedScene) -> void: trail.append(&"blocked"))
	production.use_population(population, 0)
	# Queued, not refused: nothing provides population yet.
	assert_bool(production.request(scene_a, 1.0, 0, 2)).is_true()
	assert_bool(production.is_population_blocked()).is_true()
	assert_bool(production.is_producing()).is_false()
	production.advance(1.0)
	assert_float(production.get_progress()).is_equal(0.0)
	assert_array(trail).is_equal([&"queued", &"blocked"])
	# A house completes construction: the next advance starts the unit.
	assert_bool(population.add(EntityId.pack(40, 1), 0, 5, 0)).is_true()
	production.advance(STEP)
	assert_bool(production.is_producing()).is_true()
	assert_int(population.used(0)).is_equal(2)
	assert_int(population.reserved(0)).is_equal(2)
	assert_array(names.slice(0, 3)).is_equal([GameEvents.PRODUCTION_QUEUED, GameEvents.PRODUCTION_BLOCKED, GameEvents.PRODUCTION_STARTED])
	assert_array(changes).is_equal([[0, 0, 5], [0, 2, 5]])


func test_population_cancel_and_freeing_release_and_teams_are_apart() -> void:
	var population := _population()
	population.add(EntityId.pack(40, 1), 0, 2, 0)
	population.add(EntityId.pack(41, 1), 1, 2, 0)
	var a := _make()
	var b := _make()
	a.use_population(population, 0)
	b.use_population(population, 1)
	a.request(scene_a, 1.0, 0, 2)
	b.request(scene_b, 1.0, 0, 1)
	b.request(scene_b, 1.0, 0, 1)
	assert_int(population.used(0)).is_equal(2)
	assert_int(population.used(1)).is_equal(1)
	assert_bool(b.is_population_blocked()).is_false()
	assert_int(a.cancel(0)).is_equal(0)
	assert_int(population.used(0)).is_equal(0)
	# Freeing a producer gives back what its item in progress held.
	b.free()
	assert_int(population.used(1)).is_equal(0)
