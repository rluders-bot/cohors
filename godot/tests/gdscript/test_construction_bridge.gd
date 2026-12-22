extends GdUnitTestSuite
## M8-04: the GDScript facade over placement and construction sites. A BuildingDefinition Resource and a
## request Dictionary go in; the C# core validates, reserves atomically and runs the site lifecycle; a
## GDScript adapter owns the cells; transitions come back as signals.

const APPLIED := 0
const INVALID_AMOUNT := 1
const UNKNOWN_SITE := 2
const DUPLICATE := 3
const STALE_TICK := 4
const INVALID_BUILDER := 5
const BUILDER_A := 1 | (1 << 32) # EntityId(index 1, generation 1), packed
const BUILDER_B := 2 | (1 << 32)


## A host adapter: unit cells, a cell is covered when its centre is inside the outline.
class CellWorld extends RefCounted:
	var size := Vector2i(10, 10)
	var revision := 0
	var cells := {} # Vector2i -> token
	var next_token := 1
	var queries := 0

	func get_revision() -> int:
		return revision

	func _cover(outline: PackedVector2Array) -> Array[Vector2i]:
		var lo := outline[0]
		var hi := outline[0]
		for p in outline:
			lo = lo.min(p)
			hi = hi.max(p)
		var covered: Array[Vector2i] = []
		for x in range(floori(lo.x), ceili(hi.x)):
			for y in range(floori(lo.y), ceili(hi.y)):
				if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), outline):
					covered.append(Vector2i(x, y))
		return covered

	func query(outline: PackedVector2Array) -> int:
		queries += 1
		var covered := _cover(outline)
		for c in covered:
			if c.x < 0 or c.y < 0 or c.x >= size.x or c.y >= size.y:
				return 1
		for c in covered:
			if cells.has(c):
				return 2
		return 0

	func try_reserve(outline: PackedVector2Array) -> int:
		if query(outline) != 0:
			return 0
		var token := next_token
		next_token += 1
		for c in _cover(outline):
			cells[c] = token
		revision += 1
		return token

	func release(token: int) -> bool:
		var gone := cells.keys().filter(func(c: Vector2i) -> bool: return cells[c] == token)
		for c in gone:
			cells.erase(c)
		if not gone.is_empty():
			revision += 1
		return not gone.is_empty()

	func is_reserved(token: int) -> bool:
		return cells.values().has(token)


var bridge: ConstructionBridge
var world: CellWorld
var barracks: BuildingDefinition
var tower: BuildingDefinition
var events: Array[String] = []
var completed: Array[Dictionary] = []
var ended: Array[Array] = []


func before_test() -> void:
	world = CellWorld.new()
	bridge = ConstructionBridge.new()
	assert_bool(bridge.configure(world)).is_true()
	barracks = BuildingDefinition.new()
	barracks.DefinitionKey = "barracks"
	barracks.Size = Vector2(2, 2)
	barracks.RequiredWork = 10
	tower = BuildingDefinition.new()
	tower.DefinitionKey = "tower"
	tower.Outline = PackedVector2Array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])
	tower.RequiredWork = 3
	tower.PassiveWorkPerTick = 1
	events.clear()
	completed.clear()
	ended.clear()
	bridge.site_placed.connect(func(s: Dictionary) -> void: events.append("placed %d" % s.id))
	bridge.site_started.connect(func(s: Dictionary) -> void: events.append("started %d" % s.id))
	bridge.site_completed.connect(func(s: Dictionary) -> void:
		events.append("completed %d" % s.id)
		completed.append(s))
	bridge.site_cancelled.connect(func(s: Dictionary, detail: String, released: bool) -> void:
		events.append("cancelled %d" % s.id)
		ended.append([s, detail, released]))
	bridge.site_failed.connect(func(s: Dictionary, detail: String, released: bool) -> void:
		events.append("failed %d" % s.id)
		ended.append([s, detail, released]))


func _request(definition: BuildingDefinition, id: int, position: Vector2, extra := {}) -> Dictionary:
	var request := {"definition": definition, "request_id": id, "position": position}
	request.merge(extra, true)
	return request


func test_preview_reports_without_changing_the_world() -> void:
	var result := bridge.preview(_request(barracks, 1, Vector2(2, 2)))
	assert_bool(result.accepted).is_true()
	assert_str(result.reason).is_equal("None")
	assert_int(result.world_revision).is_equal(0)
	assert_int(result.site).is_equal(0)
	assert_int(world.revision).is_equal(0)
	assert_dict(world.cells).is_empty()
	assert_int(bridge.get_active_site_count()).is_equal(0)
	assert_array(events).is_empty()


func test_commit_reserves_the_footprint_and_rejects_an_overlap() -> void:
	var first := bridge.commit(_request(barracks, 1, Vector2(2, 2)))
	assert_bool(first.accepted).is_true()
	assert_int(first.site).is_equal(1)
	assert_dict(world.cells).contains_keys([Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2), Vector2i(2, 2)])
	assert_int(world.cells.size()).is_equal(4)
	var second := bridge.commit(_request(tower, 2, Vector2(2.5, 2.5)))
	assert_bool(second.accepted).is_false()
	assert_str(second.reason).is_equal("Occupied")
	assert_int(bridge.get_active_site_count()).is_equal(1)
	assert_array(events).contains_exactly(["placed 1"])
	var site := bridge.get_site(1)
	assert_str(site.definition_key).is_equal("barracks")
	assert_str(site.state).is_equal("Reserved")
	assert_int(site.reservation).is_equal(1)
	assert_that(site.position).is_equal(Vector2(2, 2))


func test_batch_lets_the_lower_request_id_win_whatever_the_input_order() -> void:
	var results := bridge.commit_batch([_request(barracks, 9, Vector2(2, 2)), _request(tower, 4, Vector2(1.5, 1.5))])
	assert_bool(results[0].accepted).is_true()
	assert_str(bridge.get_site(results[0].site).definition_key).is_equal("tower")
	assert_bool(results[1].accepted).is_false()
	assert_str(results[1].reason).is_equal("Occupied")


## Constraints are bound methods: a GDScript lambda does not survive being kept on the C# side.
func _dry_ground(_request: Dictionary, outline: PackedVector2Array) -> String:
	return "water" if outline[0].x < 1.0 else ""


func _key_seen(request: Dictionary, _outline: PackedVector2Array) -> String:
	return "" if request.definition_key == "barracks" and request.payload == "p" else "bad request"


func _never(_request: Dictionary, _outline: PackedVector2Array) -> String:
	return "no"


func _no_string(_request: Dictionary, _outline: PackedVector2Array) -> void:
	pass


func test_constraints_reject_with_every_reason_and_their_name() -> void:
	assert_bool(bridge.add_constraint("dry_ground", _dry_ground)).is_true()
	assert_bool(bridge.add_constraint("key_seen", _key_seen)).is_true()
	assert_bool(bridge.add_constraint("dry_ground", _never)).is_false()
	assert_int(bridge.get_constraint_count()).is_equal(2)
	var result := bridge.preview(_request(tower, 1, Vector2(0.5, 9.5), {"payload": "p"}))
	assert_str(result.reason).is_equal("Constraint")
	var sources := (result.violations as Array).map(func(v: Dictionary) -> String: return "%s:%s" % [v.reason, v.source])
	assert_array(sources).contains_exactly(["Constraint:dry_ground", "Constraint:key_seen"])
	assert_bool(bridge.preview(_request(barracks, 1, Vector2(5, 5), {"payload": "p"})).accepted).is_true()
	assert_bool(bridge.remove_constraint("key_seen")).is_true()
	assert_int(bridge.get_constraint_count()).is_equal(1)


func test_a_lambda_constraint_is_refused() -> void:
	assert_bool(bridge.add_constraint("lambda", func(_r: Dictionary, _o: PackedVector2Array) -> String: return "")).is_false()
	assert_int(bridge.get_constraint_count()).is_equal(0)


func test_a_constraint_that_returns_no_string_rejects() -> void:
	bridge.add_constraint("broken", _no_string)
	var result := bridge.commit(_request(barracks, 1, Vector2(5, 5)))
	assert_bool(result.accepted).is_false()
	assert_str(result.violations[0].source).is_equal("broken")
	assert_str(result.violations[0].detail).is_equal("constraint returned no String")
	assert_dict(world.cells).is_empty()


func test_rejections_for_bounds_request_world_and_stale_revision() -> void:
	assert_str(bridge.preview(_request(barracks, 1, Vector2(0, 0))).reason).is_equal("OutOfBounds")
	assert_str(bridge.preview({"request_id": 1, "position": Vector2(5, 5)}).reason).is_equal("InvalidRequest")
	var preview := bridge.preview(_request(barracks, 1, Vector2(5, 5)))
	bridge.commit(_request(tower, 2, Vector2(8.5, 8.5))) # the world moves on
	var stale := bridge.commit(_request(barracks, 1, Vector2(5, 5), {"expected_revision": preview.world_revision}))
	assert_str(stale.reason).is_equal("StaleRevision")
	assert_int(bridge.get_active_site_count()).is_equal(1)
	var empty := ConstructionBridge.new()
	assert_str(empty.preview(_request(barracks, 1, Vector2(5, 5))).reason).is_equal("NoWorld")


func test_builders_contribute_in_one_batch_and_completion_hands_over_the_token() -> void:
	var site: int = bridge.commit(_request(barracks, 1, Vector2(2, 2))).site
	var statuses := bridge.contribute_batch(
		PackedInt64Array([site, site, site, site, 99, site]),
		PackedInt64Array([BUILDER_A, BUILDER_B, BUILDER_A, BUILDER_B, BUILDER_A, -1]),
		PackedInt64Array([4, 0, 1, 3, 1, 1]), 0)
	assert_array(statuses).is_equal(PackedInt32Array([APPLIED, INVALID_AMOUNT, DUPLICATE, APPLIED, UNKNOWN_SITE, INVALID_BUILDER]))
	assert_int(bridge.get_site(site).completed_work).is_equal(7)
	assert_str(bridge.get_site(site).state).is_equal("UnderConstruction")
	assert_array(bridge.contribute_batch(PackedInt64Array([site]), PackedInt64Array([BUILDER_A]), PackedInt64Array([1]), 0)).is_equal(PackedInt32Array([DUPLICATE]))
	# Work beyond the requirement is clamped and completion fires once.
	bridge.contribute_batch(PackedInt64Array([site, site]), PackedInt64Array([BUILDER_A, BUILDER_B]), PackedInt64Array([5, 5]), 1)
	assert_array(bridge.contribute_batch(PackedInt64Array([site]), PackedInt64Array([BUILDER_A]), PackedInt64Array([1]), 2)).is_equal(PackedInt32Array([UNKNOWN_SITE]))
	assert_array(events).contains_exactly(["placed 1", "started 1", "completed 1"])
	assert_int(completed.size()).is_equal(1)
	assert_int(completed[0].completed_work).is_equal(10)
	assert_str(completed[0].state).is_equal("Completed")
	# The host owns the occupancy now: the framework did not release it.
	assert_bool(world.is_reserved(completed[0].reservation)).is_true()
	assert_dict(bridge.get_site(site)).is_empty()
	assert_int(bridge.get_active_site_count()).is_equal(0)


func test_contribute_batch_with_uneven_arrays_applies_nothing() -> void:
	var site: int = bridge.commit(_request(barracks, 1, Vector2(2, 2))).site
	var statuses := bridge.contribute_batch(PackedInt64Array([site, site]), PackedInt64Array([BUILDER_A]), PackedInt64Array([1, 1]), 0)
	assert_array(statuses).is_empty()
	assert_int(bridge.get_site(site).completed_work).is_equal(0)
	assert_str(bridge.get_site(site).state).is_equal("Reserved")
	assert_array(bridge.contribute_batch(PackedInt64Array([site]), PackedInt64Array([BUILDER_A]), PackedInt64Array([1]), -1)).is_empty()


func test_older_ticks_are_stale() -> void:
	var site: int = bridge.commit(_request(barracks, 1, Vector2(2, 2))).site
	bridge.contribute_batch(PackedInt64Array([site]), PackedInt64Array([BUILDER_A]), PackedInt64Array([1]), 5)
	assert_array(bridge.contribute_batch(PackedInt64Array([site]), PackedInt64Array([BUILDER_B]), PackedInt64Array([1]), 4)).is_equal(PackedInt32Array([STALE_TICK]))


func test_step_adds_passive_work_until_completion() -> void:
	var site: int = bridge.commit(_request(tower, 1, Vector2(5.5, 5.5))).site
	assert_int(bridge.step()).is_equal(0)
	assert_int(bridge.step()).is_equal(0)
	assert_int(bridge.get_site(site).completed_work).is_equal(2)
	assert_int(bridge.step()).is_equal(1)
	assert_int(bridge.get_tick()).is_equal(3)
	assert_array(events).contains_exactly(["placed 1", "started 1", "completed 1"])


func test_cancel_and_fail_release_the_reservation_once() -> void:
	var a: int = bridge.commit(_request(barracks, 1, Vector2(2, 2), {"payload": {"note": "keep"}})).site
	var b: int = bridge.commit(_request(tower, 2, Vector2(7.5, 7.5))).site
	assert_bool(bridge.cancel(a, "player")).is_true()
	assert_bool(bridge.cancel(a, "again")).is_false()
	assert_bool(bridge.fail(b, "destroyed")).is_true()
	assert_dict(world.cells).is_empty()
	assert_array(events).contains_exactly(["placed 1", "placed 2", "cancelled 1", "failed 2"])
	assert_str(ended[0][0].state).is_equal("Cancelled")
	assert_dict(ended[0][0].payload).is_equal({"note": "keep"})
	assert_str(ended[0][1]).is_equal("player")
	assert_bool(ended[0][2]).is_true()
	assert_str(ended[1][1]).is_equal("destroyed")
	assert_bool(ended[1][2]).is_true()
	# The request id is free again once its site ended, and the space is placeable again.
	assert_bool(bridge.commit(_request(barracks, 1, Vector2(2, 2))).accepted).is_true()


func test_configure_needs_every_adapter_method_and_no_live_site() -> void:
	assert_bool(bridge.configure(RefCounted.new())).is_false()
	bridge.commit(_request(barracks, 1, Vector2(2, 2)))
	assert_bool(bridge.configure(CellWorld.new())).is_false()
	assert_int(bridge.get_active_site_count()).is_equal(1)
	bridge.cancel(1, "")
	bridge.add_constraint("never", _never)
	var fresh := CellWorld.new()
	assert_bool(bridge.configure(fresh)).is_true()
	# Constraints survive a new adapter.
	var result := bridge.preview(_request(barracks, 1, Vector2(2, 2)))
	assert_str(result.reason).is_equal("Constraint")
	assert_str(result.violations[0].detail).is_equal("no")
	assert_int(fresh.queries).is_equal(1)
