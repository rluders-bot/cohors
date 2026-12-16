class_name IPresentationAdapter
extends RefCounted
## IPresentationAdapter (C-14, M4-04): binds one EntityId to one visual node and updates it from a
## snapshot. The entity ID is the join key; the visual never owns or feeds back simulation state.
##
## Contract (the same for the 2D and 3D adapters):
##   - bind(id) attaches the adapter to an ID; unbind() releases it. bound_id() reports the ID, or
##     EntityId.INVALID when unbound.
##   - update_from_snapshot(snapshot) reads the snapshot; it returns false (and leaves the visual
##     untouched) when the ID is not live in it.
##   - set_interpolation_alpha(alpha) sets the 0..1 blend between the previous and current tick. It
##     is the only time input: adapters never read frame time.
## Subclasses override the underscore hooks.

var _bound_id: int = EntityId.INVALID
var _alpha: float = 1.0


func bind(id: int) -> bool:
	if not EntityId.is_valid(id) or is_bound():
		return false
	_bound_id = id
	_on_bind()
	return true


func unbind() -> void:
	if not is_bound():
		return
	_bound_id = EntityId.INVALID
	_alpha = 1.0
	_on_unbind()


func is_bound() -> bool:
	return _bound_id != EntityId.INVALID


func bound_id() -> int:
	return _bound_id


func set_interpolation_alpha(alpha: float) -> void:
	_alpha = clampf(alpha, 0.0, 1.0)


func interpolation_alpha() -> float:
	return _alpha


func update_from_snapshot(snapshot: PresentationSnapshot) -> bool:
	if not is_bound() or snapshot == null or not snapshot.has_entity(_bound_id):
		return false
	_apply(snapshot)
	return true


## The visual node this adapter drives.
func visual() -> Node:
	return null


func _on_bind() -> void:
	pass


func _on_unbind() -> void:
	pass


func _apply(_snapshot: PresentationSnapshot) -> void:
	pass
