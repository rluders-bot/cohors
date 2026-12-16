class_name PresentationSnapshot
extends RefCounted
## Read-only snapshot view that presentation adapters consume (C-13 read side, consumed by C-14).
##
## The M4-03 SnapshotBuffer is expected to expose this surface. Presentation only reads: nothing on
## this class or on an adapter writes back to the simulation. Positions are simulation-space
## (x, y, z); facing is yaw in radians. Previous values are the prior tick, used to interpolate with
## the alpha passed to adapters (never frame time).

## True when the entity is live in this snapshot.
func has_entity(_id: int) -> bool:
	return false


## IDs live in this snapshot, in deterministic order.
func entity_ids() -> PackedInt64Array:
	return PackedInt64Array()


func position_of(_id: int) -> Vector3:
	return Vector3.ZERO


func previous_position_of(id: int) -> Vector3:
	return position_of(id)


func facing_of(_id: int) -> float:
	return 0.0


func previous_facing_of(id: int) -> float:
	return facing_of(id)


## Opaque visual state flag (animation selection stays out of scope).
func visual_state_of(_id: int) -> int:
	return 0
