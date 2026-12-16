class_name EntityRegistryView
extends RefCounted
## A read-only view of an EntityRegistry (C-02) for code that must not change the world, such as
## command validators (M1-09). It exposes lookups only; it has no register or unregister.

var _registry: EntityRegistry
## The simulation whose units are also part of this world (M4-06); optional. Simulated units have no
## Node: resolve() never returns them, is_simulated() and simulated_positions() answer for them.
var _simulation: SimulationFacade
## id -> true, for IDs already checked against the simulation (one batched call in prefetch()).
var _simulated := {}


func _init(registry: EntityRegistry, simulation: SimulationFacade = null) -> void:
	_registry = registry
	_simulation = simulation


## True when a simulation is attached to this view.
func has_simulation() -> bool:
	return _simulation != null


## True for a live Node entity or a live simulated unit.
func contains(id: int) -> bool:
	return (_registry != null and _registry.contains(id)) or is_simulated(id)


## True when `id` is a live simulated unit that is not a Node entity of the registry.
func is_simulated(id: int) -> bool:
	if _simulation == null or (_registry != null and _registry.contains(id)):
		return false
	if not _simulated.has(id):
		_simulated[id] = _simulation.contains(id)
	return _simulated[id]


## Checks `ids` against the simulation in one call, so later is_simulated() calls cost no boundary
## crossing. Call it with a whole recipient list before testing the IDs one by one.
func prefetch(ids: Array[int]) -> void:
	if _simulation == null or ids.is_empty():
		return
	var unknown := PackedInt64Array()
	for id in ids:
		if not _simulated.has(id) and not (_registry != null and _registry.contains(id)):
			unknown.append(id)
			_simulated[id] = false
	if unknown.is_empty():
		return
	for id in _simulation.filter_live(unknown):
		_simulated[id] = true


## Simulation-plane positions (x, y; x, z in 3D) of the simulated units among `ids`, as id -> Vector2.
## One call for the whole group.
func simulated_positions(ids: Array[int]) -> Dictionary:
	var result := {}
	if _simulation == null:
		return result
	prefetch(ids)
	var live := PackedInt64Array()
	for id in ids:
		if is_simulated(id):
			live.append(id)
	var positions := _simulation.get_positions(live)
	for i in live.size():
		result[live[i]] = positions[i]
	return result


func resolve(id: int) -> Object:
	return _registry.resolve(id) if _registry != null else null


func id_of(entity: Object) -> int:
	return _registry.id_of(entity) if _registry != null else EntityId.INVALID


func live_ids() -> Array[int]:
	return _registry.live_ids() if _registry != null else ([] as Array[int])
