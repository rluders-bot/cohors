extends GdUnitTestSuite
## M4-04: presentation adapters bind by EntityId, follow a fake snapshot, and pool on despawn.

class FakeSnapshot:
	extends PresentationSnapshot
	var cur := {}
	var prev := {}
	var face := {}
	var prev_face := {}

	func put(id: int, p0: Vector3, p1: Vector3, f0 := 0.0, f1 := 0.0) -> void:
		prev[id] = p0
		cur[id] = p1
		prev_face[id] = f0
		face[id] = f1

	func has_entity(id: int) -> bool:
		return cur.has(id)

	func entity_ids() -> PackedInt64Array:
		return PackedInt64Array(cur.keys())

	func position_of(id: int) -> Vector3:
		return cur[id]

	func previous_position_of(id: int) -> Vector3:
		return prev[id]

	func facing_of(id: int) -> float:
		return face[id]

	func previous_facing_of(id: int) -> float:
		return prev_face[id]


var _root: Node
var _id_a := EntityId.pack(1, 1)
var _id_b := EntityId.pack(2, 1)


func before_test() -> void:
	_root = Node.new()
	add_child(_root)


func after_test() -> void:
	_root.free()


func _factories() -> Dictionary:
	return {
		"3d": func() -> IPresentationAdapter: return PresentationAdapter3D.new(),
		"2d": func() -> IPresentationAdapter: return PresentationAdapter2D.new(),
	}


func _snap() -> FakeSnapshot:
	var s := FakeSnapshot.new()
	s.put(_id_a, Vector3(0, 0, 0), Vector3(10, 0, 20))
	return s


func _pos(adapter: IPresentationAdapter) -> Vector2:
	var n := adapter.visual()
	if n is Node3D:
		return Vector2(n.position.x, n.position.z)
	return n.position


func test_duplicate_bind_returns_existing_binding() -> void:
	for kind in _factories():
		var b := PresentationBindings.new(_factories()[kind], _root)
		var first := b.bind(_id_a)
		assert_object(b.bind(_id_a)).is_same(first)
		assert_int(b.bound_count()).is_equal(1)
		assert_int(first.bound_id()).is_equal(_id_a)
		b.release()


func test_update_applies_snapshot_and_interpolates_with_alpha() -> void:
	for kind in _factories():
		var b := PresentationBindings.new(_factories()[kind], _root)
		var a := b.bind(_id_a)
		var s := _snap()
		assert_bool(b.update_entity(_id_a, s, 0.0)).is_true()
		assert_vector(_pos(a)).is_equal(Vector2(0, 0))
		b.update_entity(_id_a, s, 0.25)
		assert_vector(_pos(a)).is_equal(Vector2(2.5, 5))
		b.update_entity(_id_a, s, 1.0)
		assert_vector(_pos(a)).is_equal(Vector2(10, 20))
		b.release()


func test_facing_interpolates_by_shortest_angle() -> void:
	for kind in _factories():
		var b := PresentationBindings.new(_factories()[kind], _root)
		var a := b.bind(_id_a)
		var s := FakeSnapshot.new()
		s.put(_id_a, Vector3.ZERO, Vector3.ZERO, 0.0, PI / 2.0)
		b.update_entity(_id_a, s, 0.5)
		var n := a.visual()
		var rot: float = n.rotation.y if n is Node3D else n.rotation
		assert_float(rot).is_equal_approx(PI / 4.0, 0.0001)
		b.release()


func test_unknown_id_update_is_ignored_with_one_warning() -> void:
	for kind in _factories():
		var b := PresentationBindings.new(_factories()[kind], _root)
		assert_bool(b.update_entity(_id_b, _snap(), 0.5)).is_false()
		assert_bool(b.update_entity(_id_b, _snap(), 0.5)).is_false()
		assert_int(b.warning_count).is_equal(1)
		assert_int(b.bound_count()).is_equal(0)
		b.release()


func test_despawn_unbinds_and_pools_then_rebind_reuses_visual() -> void:
	for kind in _factories():
		var b := PresentationBindings.new(_factories()[kind], _root)
		var a := b.bind(_id_a)
		var s := _snap()
		b.update_all(s, 1.0)
		s.cur.erase(_id_a)
		var gone := b.update_all(s, 1.0)
		assert_array(Array(gone)).contains_exactly([_id_a])
		assert_bool(b.is_bound(_id_a)).is_false()
		assert_int(b.pooled_count()).is_equal(1)
		assert_int(a.bound_id()).is_equal(EntityId.INVALID)
		assert_bool(a.visual().visible).is_false()
		var again := b.bind(_id_b)
		assert_object(again).is_same(a)
		assert_int(b.created_count).is_equal(1)
		assert_bool(again.visual().visible).is_true()
		b.release()


func test_adapter_does_not_mutate_snapshot() -> void:
	var b := PresentationBindings.new(_factories()["3d"], _root)
	var a := b.bind(_id_a)
	var s := _snap()
	b.update_entity(_id_a, s, 1.0)
	(a.visual() as Node3D).position = Vector3(99, 99, 99)  # moving the visual must not feed back
	assert_vector(s.cur[_id_a]).is_equal(Vector3(10, 0, 20))
	b.release()


func test_invalid_id_bind_is_rejected() -> void:
	var b := PresentationBindings.new(_factories()["2d"], _root)
	assert_object(b.bind(EntityId.INVALID)).is_null()
	assert_int(b.bound_count()).is_equal(0)


## #350: a Node adapter over the committed SnapshotBuffer tick places a 3D node at the interpolated
## height; the 2D adapter reads the plane position only.
func test_snapshot_buffer_presentation_carries_height_to_3d_only() -> void:
	var feed := MultiMeshFeed.new()
	var ids := PackedInt64Array([_id_a])
	var one := PackedFloat32Array([0.0])
	var teams := PackedInt32Array([0])
	var radii := PackedFloat32Array([1.0])
	var states := PackedInt32Array([0])
	feed.begin_tick()
	feed.set_units(ids, PackedVector2Array([Vector2(0, 0)]), one, teams, radii, states, PackedFloat32Array([8.0]))
	feed.commit()
	feed.begin_tick()
	feed.set_units(ids, PackedVector2Array([Vector2(10, 20)]), one, teams, radii, states, PackedFloat32Array([12.0]))
	feed.commit()
	var snapshot := SnapshotBufferPresentation.from_feed(feed)
	assert_bool(snapshot.has_entity(_id_a)).is_true()
	assert_bool(snapshot.has_entity(_id_b)).is_false()
	assert_vector(snapshot.position_of(_id_a)).is_equal(Vector3(10, 12, 20))
	assert_vector(snapshot.previous_position_of(_id_a)).is_equal(Vector3(0, 8, 0))
	var b3 := PresentationBindings.new(_factories()["3d"], _root)
	var node3: Node3D = b3.bind(_id_a).visual()
	b3.update_entity(_id_a, snapshot, 0.5)
	assert_vector(node3.position).is_equal(Vector3(5, 10, 10))
	b3.release()
	var b2 := PresentationBindings.new(_factories()["2d"], _root)
	var node2: Node2D = b2.bind(_id_a).visual()
	b2.update_entity(_id_a, snapshot, 0.5)
	assert_vector(node2.position).is_equal(Vector2(5, 10))
	b2.release()
