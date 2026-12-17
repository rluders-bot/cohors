class_name ProjectileSnapshot
extends PresentationSnapshot
## A PresentationSnapshot over the projectile simulation's states (M6-03). Built from
## ProjectileSimulationBridge.get_states(); read-only, so a visual can follow a projectile by ID and
## never reach back into the simulation.

var _index := {}  # id -> slot
var _positions := PackedVector3Array()
var _previous := PackedVector3Array()
var _facings := PackedFloat32Array()
var _ids := PackedInt64Array()


func load_states(states: Dictionary) -> void:
	_ids = states["ids"]
	_positions = states["positions"]
	_previous = states["previous"]
	_facings = states["facings"]
	_index.clear()
	for i in _ids.size():
		_index[_ids[i]] = i


func has_entity(id: int) -> bool:
	return _index.has(id)


func entity_ids() -> PackedInt64Array:
	return _ids


func position_of(id: int) -> Vector3:
	return _positions[_index[id]]


func previous_position_of(id: int) -> Vector3:
	return _previous[_index[id]]


func facing_of(id: int) -> float:
	return _facings[_index[id]]
