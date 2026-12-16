class_name PresentationBindings
extends RefCounted
## One binding per EntityId, backed by a pool of adapters (C-14, M4-04).
##
## `factory` is a Callable returning a new IPresentationAdapter (2D or 3D). Visuals are parented
## under `parent` once and reused: unbinding returns the adapter to the pool instead of freeing it.
## Reads the snapshot only; never writes simulation data.

var _factory: Callable
var _parent: Node
var _bound: Dictionary = {}  # id -> IPresentationAdapter
var _pool: Array[IPresentationAdapter] = []
var _warned: Dictionary = {}  # id -> true, one warning per unknown ID
var created_count: int = 0
var warning_count: int = 0


func _init(factory: Callable, parent: Node) -> void:
	_factory = factory
	_parent = parent


## Binds `id`; a second bind for the same ID returns the existing adapter. Null for an invalid ID.
func bind(id: int) -> IPresentationAdapter:
	if not EntityId.is_valid(id):
		_warn(id, "bind of invalid id")
		return null
	if _bound.has(id):
		return _bound[id]
	var adapter: IPresentationAdapter = _pool.pop_back() if not _pool.is_empty() else _create()
	adapter.bind(id)
	_bound[id] = adapter
	_warned.erase(id)
	return adapter


## Unbinds `id` and returns its visual to the pool. False when it was not bound.
func unbind(id: int) -> bool:
	if not _bound.has(id):
		return false
	var adapter: IPresentationAdapter = _bound[id]
	_bound.erase(id)
	adapter.unbind()
	_pool.append(adapter)
	return true


func adapter_for(id: int) -> IPresentationAdapter:
	return _bound.get(id)


func is_bound(id: int) -> bool:
	return _bound.has(id)


func bound_count() -> int:
	return _bound.size()


func pooled_count() -> int:
	return _pool.size()


## Updates one entity. An ID that is not bound is ignored with a single warning per ID.
func update_entity(id: int, snapshot: PresentationSnapshot, alpha: float) -> bool:
	var adapter: IPresentationAdapter = _bound.get(id)
	if adapter == null:
		_warn(id, "update for unbound id")
		return false
	adapter.set_interpolation_alpha(alpha)
	return adapter.update_from_snapshot(snapshot)


## Updates every bound entity and unbinds those the snapshot no longer holds (despawn).
## Returns the IDs that were despawned.
func update_all(snapshot: PresentationSnapshot, alpha: float) -> PackedInt64Array:
	var despawned := PackedInt64Array()
	for id: int in _bound.keys():
		if snapshot == null or not snapshot.has_entity(id):
			despawned.append(id)
			continue
		update_entity(id, snapshot, alpha)
	for id in despawned:
		unbind(id)
	return despawned


func clear() -> void:
	for id: int in _bound.keys():
		unbind(id)


## Frees pooled and bound visuals; call when the owner goes away.
func release() -> void:
	clear()
	for adapter in _pool:
		var node := adapter.visual()
		if is_instance_valid(node):
			node.free()
	_pool.clear()


func _create() -> IPresentationAdapter:
	var adapter: IPresentationAdapter = _factory.call()
	created_count += 1
	if _parent != null and adapter.visual() != null:
		_parent.add_child(adapter.visual())
	return adapter


func _warn(id: int, what: String) -> void:
	if _warned.has(id):
		return
	_warned[id] = true
	warning_count += 1
	push_warning("PresentationBindings: %s (%s)" % [what, EntityId.format(id)])
