class_name SnapshotBufferPresentation
extends PresentationSnapshot
## A PresentationSnapshot over the committed tick of a SnapshotBuffer (C-13, #350), so Node presentation
## adapters can follow simulated units. Load it once per tick from MultiMeshFeed.get_presentation_states()
## (one boundary crossing, not one per entity). Positions are Vector3(x, height, y): the 3D adapter places
## the node at the unit's height, the 2D adapter reads (x, z) and ignores it. Read-only.

var _index := {}  # id -> row
var _ids := PackedInt64Array()
var _positions := PackedVector3Array()
var _previous := PackedVector3Array()
var _facings := PackedFloat32Array()
var _visual_states := PackedInt32Array()


static func from_feed(feed: MultiMeshFeed) -> SnapshotBufferPresentation:
	var snapshot := SnapshotBufferPresentation.new()
	snapshot.load_states(feed.get_presentation_states())
	return snapshot


func load_states(states: Dictionary) -> void:
	_ids = states.get("ids", PackedInt64Array())
	_positions = states.get("positions", PackedVector3Array())
	_previous = states.get("previous", PackedVector3Array())
	_facings = states.get("facings", PackedFloat32Array())
	_visual_states = states.get("visual_states", PackedInt32Array())
	_index.clear()
	for i in _ids.size():
		_index[_ids[i]] = i


func has_entity(id: int) -> bool:
	return _index.has(id)


func entity_ids() -> PackedInt64Array:
	return _ids


func position_of(id: int) -> Vector3:
	return _positions[_index[id]] if _index.has(id) else Vector3.ZERO


func previous_position_of(id: int) -> Vector3:
	return _previous[_index[id]] if _index.has(id) else Vector3.ZERO


func facing_of(id: int) -> float:
	return _facings[_index[id]] if _index.has(id) else 0.0


func visual_state_of(id: int) -> int:
	return _visual_states[_index[id]] if _index.has(id) else 0
