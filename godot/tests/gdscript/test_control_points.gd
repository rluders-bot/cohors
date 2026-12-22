extends GdUnitTestSuite
## M11-02: the GDScript face of control points, with ownership committed through the M9-03 service.

const NEUTRAL_STATE := 0
const OWNED_STATE := 1
const CONTESTED_STATE := 2
const POLICY := {"capture_threshold": 3, "capture_rate": 1, "neutralize_rate": 1}


class RefuseLocked extends OwnershipPolicy:
	var refuse := true

	func check(_request: OwnershipRequest, _current_owner: int, _world: EntityRegistryView) -> String:
		return "locked_objective" if refuse else ""


var root: Node
var registry: EntityRegistry
var channel: EventChannel
var ownership_events: Array[GameEvent] = []
var service: OwnershipService
var points: ControlPointsBridge
var flag: BaseEntity
var tick := 0


func before_test() -> void:
	root = Node.new()
	add_child(root)
	registry = EntityRegistry.new()
	root.add_child(registry)
	channel = EventChannel.new()
	channel.warn_without_listeners = false
	ownership_events.clear()
	channel.subscribe(func(event: GameEvent) -> void: ownership_events.append(event))
	service = OwnershipService.new(registry, channel)
	points = ControlPointsBridge.new()
	assert_bool(points.configure(service)).is_true()
	flag = _entity(Ownership.NEUTRAL)
	tick = 0


func after_test() -> void:
	remove_child(root)
	root.free()


func _entity(team: int) -> BaseEntity:
	var node := Node3D.new()
	node.set_script(BaseEntity)
	var entity := node as Node as BaseEntity
	entity.team = team
	root.add_child(node)
	return entity


## One tick: the service's tick follows the simulation, then one presence snapshot.
func _step(samples: Array = []) -> Array[Dictionary]:
	tick += 1
	service.tick = tick
	var ids := PackedInt32Array()
	var entities := PackedInt64Array()
	var teams := PackedInt32Array()
	for sample: Array in samples:
		ids.append(sample[0])
		entities.append(sample[1])
		teams.append(sample[2])
	assert_bool(points.evaluate(tick, ids, entities, teams)).is_true()
	return points.drain_events()


func _types(events: Array[Dictionary]) -> Array:
	return events.map(func(e: Dictionary) -> String: return e["type"])


func test_capture_commits_the_anchor_owner_through_the_service() -> void:
	var unit := _entity(1)
	assert_bool(points.add_point(7, POLICY, Vector2(4, 5), flag.entity_id)).is_true()
	assert_int(points.get_state(7)).is_equal(NEUTRAL_STATE)
	assert_int(points.get_owner(7)).is_equal(Ownership.NEUTRAL)
	assert_array(_types(_step([[7, unit.entity_id, 1]]))).is_empty()
	assert_int(points.get_progress(7)).is_equal(1)
	assert_int(points.get_capturer(7)).is_equal(1)
	_step([[7, unit.entity_id, 1]])
	var events := _step([[7, unit.entity_id, 1]])
	assert_array(_types(events)).contains_exactly(["state_changed", "captured"])
	assert_int(events[0]["from"]).is_equal(NEUTRAL_STATE)
	assert_int(events[0]["to"]).is_equal(OWNED_STATE)
	assert_int(events[1]["team"]).is_equal(1)
	assert_int(events[1]["previous_owner"]).is_equal(Ownership.NEUTRAL)
	assert_int(events[1]["tick"]).is_equal(3)
	# The anchor holds the owner; the service validated, counted and announced the change.
	assert_int(flag.team).is_equal(1)
	assert_int(points.get_owner(7)).is_equal(1)
	assert_int(service.revision_of(flag.entity_id)).is_equal(1)
	assert_int(ownership_events.size()).is_equal(1)
	assert_int(ownership_events[0].subject).is_equal(flag.entity_id)
	assert_int(ownership_events[0].payload["new_owner"]).is_equal(1)
	assert_int(ownership_events[0].payload["tick"]).is_equal(3)
	# Holding the point is not a transition: nothing more is emitted.
	assert_array(_step([[7, unit.entity_id, 1]])).is_empty()
	assert_int(ownership_events.size()).is_equal(1)


func test_enemy_neutralizes_then_captures_an_owned_point() -> void:
	flag.team = 0
	var enemy := _entity(1)
	assert_bool(points.add_point(1, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	assert_int(points.get_state(1)).is_equal(OWNED_STATE)
	assert_int(points.get_progress(1)).is_equal(3)
	_step([[1, enemy.entity_id, 1]])
	_step([[1, enemy.entity_id, 1]])
	var events := _step([[1, enemy.entity_id, 1]])
	assert_array(_types(events)).contains_exactly(["state_changed", "neutralized"])
	assert_int(events[1]["previous_owner"]).is_equal(0)
	assert_int(flag.team).is_equal(Ownership.NEUTRAL)
	for i in 2:
		_step([[1, enemy.entity_id, 1]])
	events = _step([[1, enemy.entity_id, 1]])
	assert_array(_types(events)).contains_exactly(["state_changed", "captured"])
	assert_int(flag.team).is_equal(1)
	assert_int(ownership_events.size()).is_equal(2)


func test_contested_point_pauses_and_invalid_teams_are_ignored() -> void:
	var blue := _entity(0)
	var red := _entity(1)
	assert_bool(points.add_point(2, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	_step([[2, blue.entity_id, 0]])
	var events := _step([[2, red.entity_id, 1], [2, blue.entity_id, 0]])
	assert_array(_types(events)).contains_exactly(["state_changed"])
	assert_int(events[0]["to"]).is_equal(CONTESTED_STATE)
	assert_int(points.get_progress(2)).is_equal(1)
	# NEUTRAL and an out-of-range team never count as present, so blue holds the point alone.
	events = _step([[2, blue.entity_id, 0], [2, red.entity_id, Ownership.NEUTRAL], [2, red.entity_id, 0x10000]])
	assert_int(events[0]["to"]).is_equal(NEUTRAL_STATE)
	assert_int(points.get_progress(2)).is_equal(2)
	assert_int(flag.team).is_equal(Ownership.NEUTRAL)


func test_refused_transfer_keeps_the_owner_and_reports_once_per_streak() -> void:
	var refusing := RefuseLocked.new()
	service.policy = refusing
	var unit := _entity(1)
	assert_bool(points.add_point(3, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	_step([[3, unit.entity_id, 1]])
	_step([[3, unit.entity_id, 1]])
	var events := _step([[3, unit.entity_id, 1]])
	assert_array(_types(events)).contains_exactly(["transfer_rejected"])
	assert_int(events[0]["requested_owner"]).is_equal(1)
	assert_str(events[0]["reason"]).is_equal("policy_rejected:locked_objective")
	assert_int(flag.team).is_equal(Ownership.NEUTRAL)
	assert_array(_step([[3, unit.entity_id, 1]])).is_empty()  # retried, not reported again
	refusing.refuse = false
	assert_array(_types(_step([[3, unit.entity_id, 1]]))).contains_exactly(["state_changed", "captured"])
	assert_int(flag.team).is_equal(1)


func test_owner_changed_outside_resets_progress() -> void:
	var unit := _entity(1)
	assert_bool(points.add_point(4, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	_step([[4, unit.entity_id, 1]])
	service.submit(OwnershipRequest.create(flag.entity_id, 2))
	assert_bool(service.commit()[0].accepted).is_true()
	assert_int(points.get_owner(4)).is_equal(2)
	var events := _step()
	assert_array(_types(events)).contains_exactly(["state_changed"])
	assert_int(events[0]["to"]).is_equal(OWNED_STATE)
	assert_int(points.get_progress(4)).is_equal(3)


func test_anchor_removed_makes_the_point_neutral_and_refuses_capture() -> void:
	var unit := _entity(1)
	assert_bool(points.add_point(5, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	var anchor_id := flag.entity_id
	root.remove_child(flag)
	flag.free()
	assert_int(points.get_owner(5)).is_equal(Ownership.NEUTRAL)
	_step([[5, unit.entity_id, 1]])
	_step([[5, unit.entity_id, 1]])
	var events := _step([[5, unit.entity_id, 1]])
	assert_array(_types(events)).contains_exactly(["transfer_rejected"])
	assert_str(events[0]["reason"]).is_equal(Ownership.REASON_TARGET_MISSING)
	assert_int(points.get_anchor(5)).is_equal(anchor_id)


func test_registry_validates_points() -> void:
	assert_bool(points.add_point(1, POLICY, Vector2(1, 2), flag.entity_id)).is_true()
	assert_bool(points.add_point(1, POLICY, Vector2.ZERO, flag.entity_id)).is_false()  # id taken
	assert_bool(points.add_point(2, {"capture_threshold": 0, "capture_rate": 1, "neutralize_rate": 1}, Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(2, {"capture_rate": 1}, Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(2, POLICY, Vector2.ZERO, EntityId.INVALID)).is_false()
	assert_bool(points.add_point(2, POLICY, Vector2.ZERO, EntityId.pack(999, 1))).is_false()  # not a live entity
	assert_bool(points.add_point(2, POLICY.merged({"radius": 2.5}, true), Vector2.ZERO, flag.entity_id)).is_true()
	assert_array(Array(points.get_ids())).contains_exactly([1, 2])
	assert_vector(points.get_position(1)).is_equal(Vector2(1, 2))
	assert_float(points.get_radius(2)).is_equal(2.5)
	assert_bool(points.evaluate(1, PackedInt32Array([1]), PackedInt64Array(), PackedInt32Array([0]))).is_false()
	assert_bool(points.remove_point(1)).is_true()
	assert_bool(points.has_point(1)).is_false()
	assert_int(points.get_state(1)).is_equal(-1)
	assert_bool(ControlPointsBridge.new().add_point(1, POLICY, Vector2.ZERO, flag.entity_id)).is_false()  # not configured


func test_locked_point_freezes_progress() -> void:
	var unit := _entity(1)
	assert_bool(points.add_point(6, POLICY, Vector2.ZERO, flag.entity_id)).is_true()
	assert_bool(points.set_locked(6, true, 0)).is_true()
	var events := points.drain_events()
	assert_int(events[0]["to"]).is_equal(3)
	for i in 5:
		_step([[6, unit.entity_id, 1]])
	assert_int(points.get_progress(6)).is_equal(0)
	assert_int(flag.team).is_equal(Ownership.NEUTRAL)


func test_listener_changing_the_registry_does_not_abort_evaluation() -> void:
	var flags := [flag, _entity(Ownership.NEUTRAL), _entity(Ownership.NEUTRAL)]
	var unit := _entity(1)
	var fast := POLICY.merged({"capture_threshold": 1}, true)
	for i in 3:
		assert_bool(points.add_point(i + 1, fast, Vector2.ZERO, flags[i].entity_id)).is_true()
	var extra := _entity(Ownership.NEUTRAL)
	var mutate := func(_result: OwnershipResult) -> void:
		if points.has_point(3):
			points.remove_point(3)
			points.add_point(9, fast, Vector2.ZERO, extra.entity_id)
	service.ownership_changed.connect(mutate)
	var events := _step([[1, unit.entity_id, 1], [2, unit.entity_id, 1], [3, unit.entity_id, 1], [9, unit.entity_id, 1]])
	service.ownership_changed.disconnect(mutate)
	# Point 1's capture removed 3 and added 9; point 2 was still evaluated in the same pass.
	assert_int(flags[0].team).is_equal(1)
	assert_int(flags[1].team).is_equal(1)
	assert_int(flags[2].team).is_equal(Ownership.NEUTRAL)
	assert_int(extra.team).is_equal(Ownership.NEUTRAL)  # added mid-pass: evaluated from the next tick
	assert_array(events.filter(func(e: Dictionary) -> bool: return e["type"] == "captured").map(
		func(e: Dictionary) -> int: return e["point"])).contains_exactly([1, 2])
	_step([[9, unit.entity_id, 1]])
	assert_int(extra.team).is_equal(1)


func test_point_locked_by_a_transfer_listener_stays_locked() -> void:
	var unit := _entity(1)
	assert_bool(points.add_point(8, POLICY.merged({"capture_threshold": 1}, true), Vector2.ZERO, flag.entity_id)).is_true()
	var lock := func(_result: OwnershipResult) -> void: points.set_locked(8, true, tick)
	service.ownership_changed.connect(lock)
	var events := _step([[8, unit.entity_id, 1]])
	service.ownership_changed.disconnect(lock)
	assert_int(flag.team).is_equal(1)
	assert_int(points.get_state(8)).is_equal(3)
	var states := events.filter(func(e: Dictionary) -> bool: return e["type"] == "state_changed")
	assert_int(states.size()).is_equal(1)
	assert_int(states[0]["to"]).is_equal(3)


func test_policy_values_are_not_narrowed() -> void:
	assert_bool(points.add_point(1, POLICY.merged({"capture_rate": -4294967295}, true), Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(1, POLICY.merged({"capture_threshold": 4294967296 + 3}, true), Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(1, POLICY.merged({"decay_rate": "1"}, true), Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(1, POLICY.merged({"capture_rate": 1.5}, true), Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(1, POLICY.merged({"radius": "2"}, true), Vector2.ZERO, flag.entity_id)).is_false()
	assert_bool(points.add_point(1, POLICY.merged({"radius": 2}, true), Vector2.ZERO, flag.entity_id)).is_true()
