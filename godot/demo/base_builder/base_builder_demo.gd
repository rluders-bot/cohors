extends Node
## Base-builder demo (M6-07): place a building, harvest a resource, queue a unit, and produce it.
## One script for 2D and 3D; the scenes differ only in `dimension`.
##
## Built from public modules only: the economy (C-17: CollectableComponent + EconomyModule stock),
## the population ledger (#343: PopulationModule), the production queue (C-18: ProductionComponent)
## and the event channels (E-05, E-06). The building provides BUILDING_POPULATION and each unit costs
## UNIT_POPULATION, so the third unit waits (population blocked) until one is removed. The demo
## never reads a framework field that starts with an underscore. Time advances in step(), a fixed
## step, so a run is the same on every machine and tests call it directly.

const STEP := 1.0 / 30.0
const START_GOLD := 120
const UNIT_COST := 40
const UNIT_SECONDS := 2.0
const HARVEST_AMOUNT := 10
const HARVEST_EVERY := 0.5
const TEAM := 0
const BUILDING_POPULATION := 2
const UNIT_POPULATION := 1

@export_enum("2D:2", "3D:3") var dimension := 2
## Steps itself from _process when true; tests turn it off and call step().
@export var autoplay := true

signal unit_produced(unit: Node)

var economy: RefCounted
var population: RefCounted
var stock := -1
var building: Node
var production: ProductionComponent
var mine: CollectableComponent
var units: Array[Node] = []
var unit_ids: Array[int] = []
var economy_channel := EventChannel.new()
var production_channel := EventChannel.new()
var log_economy: Array[StringName] = []
var log_production: Array[StringName] = []

var _acc := 0.0
var _harvest_timer := 0.0
var _worker := EntityId.pack(900, 1)
var _label := Label.new()
var _unit_scene: PackedScene
var _next_unit_x := 0.0
var _next_entity := 100


func _ready() -> void:
	GenreDemoView.camera(dimension, self)
	economy = load("res://addons/cohors/dotnet/Economy/EconomyModule.cs").new()
	stock = economy.create_stock(-1)
	population = load("res://addons/cohors/dotnet/Economy/PopulationModule.cs").new()
	population.population_changed.connect(_on_population_changed)
	economy_channel.domain = &"economy"
	production_channel.domain = &"production"
	economy_channel.warn_without_listeners = false
	production_channel.warn_without_listeners = false
	economy_channel.subscribe(func(e: GameEvent) -> void: log_economy.append(e.name))
	production_channel.subscribe(func(e: GameEvent) -> void: log_production.append(e.name))
	_make_mine()
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_unit_scene = _pack_unit()
	_refresh()


func _process(delta: float) -> void:
	if not autoplay:
		return
	_acc += delta
	while _acc >= STEP:
		_acc -= STEP
		step()
	# Scripted scenario: build, then keep one unit queued while there is gold.
	if building == null:
		place_building(Vector2(-4, 0))
	elif production.get_count() == 0:
		queue_unit()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and event is InputEventKey:
		match (event as InputEventKey).keycode:
			KEY_B:
				place_building(Vector2(-4, 0))
			KEY_Q:
				queue_unit()
			KEY_K:
				remove_unit()


## Puts the building down. False when there already is one.
func place_building(ground: Vector2) -> bool:
	if building != null:
		return false
	var host := _make_host(ground)
	building = host
	GenreDemoView.marker(dimension, host, Color(0.55, 0.4, 0.25), 2.0)
	production = ProductionComponent.new()
	production.max_queue_size = 3
	production.cancel_refund_fraction = 1.0
	production.channel = production_channel
	host.add_child(production)
	production.owner = host
	production.set_physics_process(false)  # step() drives it
	production.production_completed.connect(_on_produced)
	production.production_blocked.connect(func(_scene: PackedScene) -> void: _refresh())
	add_child(host)  # after the owner is set, so the queue configures with the building's EntityId
	production.use_population(population, TEAM)
	# Placement is instant here, so construction completes now: the building starts providing.
	population.add(host.entity_id, TEAM, BUILDING_POPULATION, 0)
	_refresh()
	return true


## Pays for and queues one unit. False when there is no building, the queue is full, or gold is short.
func queue_unit() -> bool:
	if production == null or production.is_full() or economy.stock_amount(stock, "gold") < UNIT_COST:
		return false
	economy.withdraw(stock, "gold", UNIT_COST)
	if not production.request(_unit_scene, UNIT_SECONDS, UNIT_COST, UNIT_POPULATION):
		economy.deposit(stock, "gold", UNIT_COST)
		return false
	_refresh()
	return true


## Cancels the unit in progress and gives back what the queue reports as refund.
func cancel_unit() -> int:
	if production == null:
		return -1
	var refund := production.cancel(0)
	if refund > 0:
		economy.deposit(stock, "gold", refund)
	return refund


func gold() -> int:
	return economy.stock_amount(stock, "gold")


## Removes the oldest unit, as if it died: its population is freed and a blocked queue resumes.
func remove_unit() -> bool:
	if units.is_empty():
		return false
	population.remove(unit_ids.pop_front())
	units.pop_front().queue_free()
	_refresh()
	return true


## One fixed step: the worker harvests on its timer and the queue advances.
func step() -> void:
	if not mine.is_depleted:
		_harvest_timer += STEP
		if _harvest_timer >= HARVEST_EVERY:
			_harvest_timer -= HARVEST_EVERY
			mine.collect_into(stock, HARVEST_AMOUNT, _worker)
	if production != null:
		production.advance(STEP)
	_refresh()


func _make_mine() -> void:
	var host := _make_host(Vector2(5, 0))
	GenreDemoView.marker(dimension, host, Color(0.9, 0.8, 0.2), 1.5)
	mine = CollectableComponent.new()
	mine.resource_type = "gold"
	mine.resource_amount = START_GOLD
	mine.channel = economy_channel
	host.add_child(mine)
	mine.owner = host
	add_child(host)
	mine.use_economy(economy)


func _make_host(ground: Vector2) -> Node:
	var host: Node = HostNode2D.new() if dimension == 2 else HostNode3D.new()
	_next_entity += 1
	host.entity_id = EntityId.pack(_next_entity, 1)
	GenreDemoView.place(dimension, host, ground)
	return host


func _pack_unit() -> PackedScene:
	var root: Node = Node2D.new() if dimension == 2 else Node3D.new()
	root.name = "Footman"
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


func _on_produced(scene: PackedScene) -> void:
	var unit := scene.instantiate()
	add_child(unit)
	GenreDemoView.marker(dimension, unit, Color(0.3, 0.6, 0.9), 0.9)
	_next_unit_x += 1.2
	GenreDemoView.place(dimension, unit, Vector2(-4 + _next_unit_x, 3))
	units.append(unit)
	# The unit takes the population its production reserved.
	_next_entity += 1
	var id := EntityId.pack(_next_entity, 1)
	unit_ids.append(id)
	population.add(id, TEAM, 0, UNIT_POPULATION)
	unit_produced.emit(unit)
	_refresh()


func _on_population_changed(team: int, used: int, capacity: int) -> void:
	economy_channel.emit(GameEvent.create(GameEvents.POPULATION_CHANGED, EntityId.INVALID, EntityId.INVALID, null,
		{"team": team, "used": used, "capacity": capacity}))
	_refresh()


func _refresh() -> void:
	var blocked := production != null and production.is_population_blocked()
	_label.text = "gold %d | mine %d | building %s | population %d/%d | queue %d (%.0f%%)%s | units %d\nB: place building  Q: queue a unit  K: remove a unit" % [
		gold() if stock >= 0 else 0, mine.resource_amount if mine != null else 0,
		"yes" if building != null else "no",
		population.used(TEAM) if population != null else 0, population.capacity(TEAM) if population != null else 0,
		production.get_count() if production != null else 0,
		(production.get_progress() * 100.0) if production != null else 0.0,
		" population blocked" if blocked else "", units.size()]


class HostNode2D extends Node2D:
	var entity_id: int = EntityId.INVALID
	var team := 0


class HostNode3D extends Node3D:
	var entity_id: int = EntityId.INVALID
	var team := 0
