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

signal production_queued(scene: PackedScene, index: int)
signal production_started(scene: PackedScene)
signal production_progress(scene: PackedScene, progress: float)
signal production_completed(scene: PackedScene)
## `refund` is 0 unless the policy refunds.
signal production_cancelled(scene: PackedScene, refund: int)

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


func _ready() -> void:
	super()
	_configure()  # exports are set by now; re-reads them, keeping nothing queued before _ready


func _exit_tree() -> void:
	unfollow_simulation()


## Queues `scene`. Returns false (with a warning) when the queue is full or the item is invalid.
## `duration` < 0 uses default_production_time.
func request(scene: PackedScene, duration: float = -1.0, cost: int = 0) -> bool:
	if scene == null:
		push_warning("ProductionComponent: cannot queue a null scene.")
		return false
	_ensure_configured()
	var handle := _next_handle
	var seconds := default_production_time if duration < 0.0 else duration
	_scenes[handle] = scene
	if not _model.enqueue(handle, scene.resource_path, seconds, cost):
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
	driver.connect(&"Stepped", _on_simulation_stepped)
	set_physics_process(false)


func unfollow_simulation() -> void:
	if is_instance_valid(_driver) and _driver.is_connected(&"Stepped", _on_simulation_stepped):
		_driver.disconnect(&"Stepped", _on_simulation_stepped)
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
	var producer := EntityId.INVALID
	if owner != null and "entity_id" in owner:
		producer = owner.entity_id
	_configured = true
	_model = load(MODEL_SCRIPT).new()
	_model.configure(producer, max_queue_size, cancel_refund_fraction)
	_model.connect(&"Queued", _on_queued)
	_model.connect(&"Started", _on_started)
	_model.connect(&"Progress", _on_progress)
	_model.connect(&"Completed", _on_completed)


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


func _emit_event(event_name: StringName, handle: int, data: Dictionary) -> void:
	if channel == null or owner == null or not "entity_id" in owner or not EntityId.is_valid(owner.entity_id):
		return
	var scene: PackedScene = _scenes.get(handle)
	data["kind"] = scene.resource_path if scene != null else ""
	channel.emit(GameEvent.create(event_name, owner.entity_id, EntityId.INVALID, null, data))
