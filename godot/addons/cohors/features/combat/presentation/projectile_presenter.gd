class_name ProjectilePresenter
extends RefCounted
## Makes projectile simulation state visible (M6-03). It reads states from a ProjectileSimulationBridge,
## binds one visual per projectile ID through PresentationBindings, and re-emits the end-of-flight
## effects (hit, timeout, target_lost, target_layer) for particles or sounds. It never steps the simulation and never
## applies damage: the visual only follows. The same class serves 2D and 3D; only `factory` differs
## (ProjectileAdapter2D.factory(...) or ProjectileAdapter3D.factory(...)).

## An effect for presentation. `outcome` is "hit", "timeout", "target_lost" or "target_layer"; `event` is the raw
## bridge event (projectile, source, target, position, applied).
signal effect(outcome: String, position: Vector3, event: Dictionary)

var bindings: PresentationBindings

var _simulation: ProjectileSimulationBridge
var _snapshot := ProjectileSnapshot.new()


func _init(simulation: ProjectileSimulationBridge, factory: Callable, parent: Node) -> void:
	_simulation = simulation
	bindings = PresentationBindings.new(factory, parent)


## Call once per rendered frame with the interpolation alpha. Binds new projectiles, moves bound ones,
## and unbinds those the simulation finished.
func sync(alpha: float) -> void:
	_snapshot.load_states(_simulation.get_states())
	for id in _snapshot.entity_ids():
		if not bindings.is_bound(id):
			bindings.bind(id)
	bindings.update_all(_snapshot, alpha)


## Drains the simulation's events and emits `effect` for each. Call after the simulation tick; if the
## host drains events itself, skip this and call `emit_effect` per event.
func flush_effects() -> int:
	var events: Array = _simulation.drain_events()
	for e in events:
		emit_effect(e)
	return events.size()


func emit_effect(event: Dictionary) -> void:
	effect.emit(event["outcome"], event["position"], event)


func release() -> void:
	bindings.release()
