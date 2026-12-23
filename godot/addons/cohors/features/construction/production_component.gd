extends BaseComponent
class_name ProductionComponent
## Production queue of one building (C-18, M6-05). Replaces QueueComponent and ConstructionManager.
##
## The rules live in the C# ProductionModel; this node only holds what each queued item means (a
## PackedScene) and forwards the E-06 events. It never instantiates anything: when `production_completed`
## fires, the listener (your game) decides what to spawn and where.
##
## Time: by default the node advances in _physics_process with the physics step. Call
## follow_simulation(driver) to advance from the simulation tick instead (a fixed step per tick, never
## the frame delta). Both paths call the same ProductionModel.advance, so the rules are identical.
##
## Cancel refunds nothing unless `cancel_refund_fraction` > 0; the refund is only reported
## (`production_cancelled`), the listener applies it to its economy.
##
## Population (#343): after use_population(module, team), an item queued with a `population` cost
## reserves it from the PopulationModule when it would start. If it does not fit, the queue holds
## (`production_blocked`, is_population_blocked()) and starts it on the first advance that fits. Cancel
## releases the reservation; completion releases it right before `production_completed`, so the
## listener adds the spawned unit to the module in its place. Freeing the component releases it too.

signal production_queued(scene: PackedScene, index: int)
signal production_started(scene: PackedScene)
signal production_progress(scene: PackedScene, progress: float)
signal production_completed(scene: PackedScene)
## `refund` is 0 unless the policy refunds.
signal production_cancelled(scene: PackedScene, refund: int)
## The item at the head waits for population capacity; `production_started` follows when it fits.
signal production_blocked(scene: PackedScene)

## Most items the queue holds, the one in progress included.
@export var max_queue_size: int = 5
## Seconds an item takes when request() is given no duration.
@export var default_production_time: float = 5.0
## Fraction (0..1) of an item's cost reported as refund when cancelled. 0 = no refund.
@export_range(0.0, 1.0) var cancel_refund_fraction: float = 0.0
## Optional: E-06 events are emitted here (GameEvents.PRODUCTION_*), with this building's EntityId as
## the subject. Skipped while the building has no EntityId.
@export var channel: EventChannel

const MODEL_SCRIPT := "res://addons/cohors/dotnet/Production/ProductionModel.cs"

## The C# ProductionModel (C-18); the rules live there.
var _model: RefCounted = load(MODEL_SCRIPT).new()
var _scenes: Dictionary = {}
var _durations: Dictionary = {}
var _next_handle: int = 1
var _driver: Node
var _step_seconds: float = 0.0
var _configured := false
var _population: RefCounted
var _team := 0


func _ready() -> void:
	super()
	_configure()  # exports are set by now; re-reads them, keeping nothing queued before _ready


func _exit_tree() -> void:
	unfollow_simulation()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _model != null:
		_model.clear()  # a destroyed building gives back the population its item in progress held


## Items reserve their population from `population` (a PopulationModule) for `team`; null removes
## the limit. Drops anything queued (and what it held); call it before queueing.
func use_population(population: RefCounted, team: int) -> void:
	_population = population
	_team = team
	_ensure_configured()
	_scenes.clear()
	_model.use_population(_population, _team)


## True while the head item waits for population capacity.
func is_population_blocked() -> bool:
	return _model.is_population_blocked()


## Queues `scene`. Returns false (with a warning) when the queue is full or the item is invalid.
## `duration` < 0 uses default_production_time. `population` is what the produced unit will cost in
## its team's population; it is checked when the item would start, not here.
func request(scene: PackedScene, duration: float = -1.0, cost: int = 0, population: int = 0) -> bool:
	if scene == null:
		push_warning("ProductionComponent: cannot queue a null scene.")
		return false
	_ensure_configured()
	var handle := _next_handle
	var seconds := default_production_time if duration < 0.0 else duration
	_scenes[handle] = scene
	if not _model.enqueue_with_population(handle, scene.resource_path, seconds, cost, population):
		_scenes.erase(handle)
		return false
	_next_handle += 1
	return true


## Cancels the item at `index` (0 = in progress). Returns the refund (0 by default), -1 if no such item.
func cancel(index: int = 0) -> int:
	var scene := get_scene(index)
	var handle: int = _model.get_handle(index)
	var refund: int = _model.cancel(index)
	if refund >= 0:
		_scenes.erase(handle)
		production_cancelled.emit(scene, refund)
	return refund


## Advances the queue by `seconds`. Called by the node or the simulation tick; call it directly in tests.
func advance(seconds: float) -> int:
	return _model.advance(seconds)


## Advance from the simulation tick of `driver` (a SimulationDriver or SimulationFacade.driver) instead of _physics_process.
func follow_simulation(driver: Node) -> void:
	unfollow_simulation()
	if driver == null:
		return
	_driver = driver
	_step_seconds = float(driver.get_step_seconds())
	driver.connect(&"stepped", _on_simulation_stepped)
	set_physics_process(false)


func unfollow_simulation() -> void:
	if is_instance_valid(_driver) and _driver.is_connected(&"stepped", _on_simulation_stepped):
		_driver.disconnect(&"stepped", _on_simulation_stepped)
	_driver = null
	set_physics_process(true)


func is_full() -> bool:
	return _model.is_full()


func is_empty() -> bool:
	return _model.is_empty()


func is_producing() -> bool:
	return _model.is_producing()


func get_count() -> int:
	return _model.get_count()


## Progress of the item in progress, 0..1.
func get_progress() -> float:
	return _model.get_progress()


## The scene queued at `index` (0 = in progress), or null.
func get_scene(index: int) -> PackedScene:
	return _scenes.get(_model.get_handle(index)) as PackedScene


func _physics_process(delta: float) -> void:
	_model.advance(delta)


func _on_simulation_stepped(_tick: int, steps_run: int, _dropped: int) -> void:
	for i in steps_run:
		_model.advance(_step_seconds)


func _ensure_configured() -> void:
	if not _configured:
		_configure()


func _configure() -> void:
	var producer := BaseComponent.entity_id_of(owner)
	_configured = true
	if _model != null:
		_model.clear()  # releases the population the replaced queue held
	_model = load(MODEL_SCRIPT).new()
	_model.configure(producer, max_queue_size, cancel_refund_fraction)
	if _population != null:
		_model.use_population(_population, _team)
	_model.connect(&"queued", _on_queued)
	_model.connect(&"started", _on_started)
	_model.connect(&"progress", _on_progress)
	_model.connect(&"completed", _on_completed)
	_model.connect(&"blocked", _on_blocked)


func _on_queued(handle: int, index: int) -> void:
	production_queued.emit(_scenes.get(handle), index)
	_emit_event(GameEvents.PRODUCTION_QUEUED, handle, {"index": index})


func _on_started(handle: int) -> void:
	production_started.emit(_scenes.get(handle))
	_emit_event(GameEvents.PRODUCTION_STARTED, handle, {})


func _on_progress(handle: int, progress: float) -> void:
	production_progress.emit(_scenes.get(handle), progress)
	_emit_event(GameEvents.PRODUCTION_PROGRESS, handle, {"progress": progress})


func _on_completed(handle: int) -> void:
	var scene := _scenes.get(handle) as PackedScene
	_scenes.erase(handle)
	production_completed.emit(scene)
	_emit_event(GameEvents.PRODUCTION_COMPLETED, handle, {"scene": scene})


func _on_blocked(handle: int) -> void:
	production_blocked.emit(_scenes.get(handle))
	_emit_event(GameEvents.PRODUCTION_BLOCKED, handle, {})


func _emit_event(event_name: StringName, handle: int, data: Dictionary) -> void:
	if channel == null or not EntityId.is_valid(BaseComponent.entity_id_of(owner)):
		return
	var scene: PackedScene = _scenes.get(handle)
	data["kind"] = scene.resource_path if scene != null else ""
	channel.emit(GameEvent.create(event_name, owner.entity_id, EntityId.INVALID, null, data))
