extends GdUnitTestSuite
## M9-03: ownership changes are validated and committed atomically at a tick boundary.

class RefuseImmune extends OwnershipPolicy:
	func check(request: OwnershipRequest, _current_owner: int, _world: EntityRegistryView) -> String:
		return "immune" if request.payload == "immune" else ""


var root: Node
var registry: EntityRegistry
var channel: EventChannel
var events: Array[GameEvent] = []
var service: OwnershipService


func before_test() -> void:
	root = Node.new()
	add_child(root)
	registry = EntityRegistry.new()
	root.add_child(registry)
	channel = EventChannel.new()
	channel.warn_without_listeners = false
	events.clear()
	channel.subscribe(func(event: GameEvent) -> void: events.append(event))
	service = OwnershipService.new(registry, channel)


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


func test_neutral_is_explicit_and_distinct_from_every_team() -> void:
	assert_int(Ownership.NEUTRAL).is_equal(-1)
	assert_bool(Ownership.is_valid_owner(Ownership.NEUTRAL)).is_true()
	assert_bool(Ownership.is_valid_owner(0)).is_true()
	assert_bool(Ownership.is_valid_owner(-2)).is_false()
	assert_bool(Ownership.is_valid_owner(Ownership.MAX_TEAM + 1)).is_false()


func test_transfer_commits_only_at_commit_and_emits_one_event() -> void:
	var building := _entity(0)
	var actor := _entity(1)
	service.tick = 7
	service.submit(OwnershipRequest.create(building.entity_id, 1, actor.entity_id, {"kind": "capture"}))
	assert_int(building.team).is_equal(0)  # queued, not applied
	assert_int(service.pending_count()).is_equal(1)
	var results := service.commit()
	assert_int(results.size()).is_equal(1)
	assert_bool(results[0].accepted).is_true()
	assert_int(results[0].previous_owner).is_equal(0)
	assert_int(results[0].new_owner).is_equal(1)
	assert_int(building.team).is_equal(1)
	assert_int(service.revision).is_equal(1)
	assert_int(events.size()).is_equal(1)
	var event := events[0]
	assert_str(event.name).is_equal(GameEvents.OWNERSHIP_CHANGED)
	assert_int(event.subject).is_equal(building.entity_id)
	assert_int(event.other).is_equal(actor.entity_id)
	assert_int(event.payload["previous_owner"]).is_equal(0)
	assert_int(event.payload["new_owner"]).is_equal(1)
	assert_int(event.payload["tick"]).is_equal(7)
	assert_str(event.validate()).is_empty()
	assert_int(service.owner_of(building.entity_id)).is_equal(1)


func test_neutralize_and_capture_from_neutral() -> void:
	var objective := _entity(2)
	service.submit(OwnershipRequest.create(objective.entity_id, Ownership.NEUTRAL))
	assert_bool(service.commit()[0].accepted).is_true()
	assert_int(objective.team).is_equal(Ownership.NEUTRAL)
	service.submit(OwnershipRequest.create(objective.entity_id, 0, EntityId.INVALID, null, Ownership.NEUTRAL))
	assert_bool(service.commit()[0].accepted).is_true()
	assert_int(objective.team).is_equal(0)
	assert_int(events.size()).is_equal(2)


func test_rejections_leave_state_events_and_revision_unchanged() -> void:
	var building := _entity(0)
	var other := _entity(1)
	var stale := _entity(1)
	var stale_id := stale.entity_id
	stale.get_parent().remove_child(stale)
	stale.free()
	var cases := {
		Ownership.REASON_NULL_REQUEST: null,
		Ownership.REASON_INVALID_OWNER: OwnershipRequest.create(building.entity_id, -5),
		Ownership.REASON_TARGET_MISSING: OwnershipRequest.create(stale_id, 1),
		Ownership.REASON_ACTOR_MISSING: OwnershipRequest.create(building.entity_id, 1, stale_id),
		Ownership.REASON_UNCHANGED: OwnershipRequest.create(building.entity_id, 0),
		Ownership.REASON_REVISION_MISMATCH: OwnershipRequest.create(building.entity_id, 2, other.entity_id, null, OwnershipRequest.ANY_OWNER, 5),
		Ownership.REASON_OWNER_MISMATCH: OwnershipRequest.create(building.entity_id, 2, other.entity_id, null, 1),
	}
	for reason: String in cases:
		service.submit(cases[reason])
		var result := service.commit()[0]
		assert_bool(result.accepted).is_false()
		assert_str(result.reason).is_equal(reason)
		assert_int(result.new_owner).is_equal(result.previous_owner)
	assert_int(building.team).is_equal(0)
	assert_int(other.team).is_equal(1)
	assert_int(service.revision).is_equal(0)
	assert_int(events.size()).is_equal(0)


func test_non_node_target_is_not_ownable() -> void:
	var plain := Node.new()
	root.add_child(plain)
	var id := registry.register(plain)
	service.submit(OwnershipRequest.create(id, 1))
	assert_str(service.commit()[0].reason).is_equal(Ownership.REASON_NOT_OWNABLE)


func test_policy_refusal_is_structured_and_leaves_state() -> void:
	var building := _entity(0)
	service.policy = RefuseImmune.new()
	service.submit(OwnershipRequest.create(building.entity_id, 1, EntityId.INVALID, "immune"))
	var result := service.commit()[0]
	assert_str(result.reason).is_equal(Ownership.REASON_POLICY)
	assert_str(result.detail).is_equal("immune")
	assert_int(building.team).is_equal(0)
	assert_int(events.size()).is_equal(0)
	service.submit(OwnershipRequest.create(building.entity_id, 1))
	assert_bool(service.commit()[0].accepted).is_true()


func test_same_tick_conflict_first_request_wins_in_submission_order() -> void:
	var building := _entity(0)
	service.submit(OwnershipRequest.create(building.entity_id, 1))
	service.submit(OwnershipRequest.create(building.entity_id, 2))
	var results := service.commit()
	assert_bool(results[0].accepted).is_true()
	assert_str(results[1].reason).is_equal(Ownership.REASON_CONFLICT)
	assert_int(building.team).is_equal(1)
	assert_int(events.size()).is_equal(1)


func test_per_request_commit_applies_valid_requests_around_a_rejected_one() -> void:
	var a := _entity(0)
	var b := _entity(0)
	service.submit(OwnershipRequest.create(a.entity_id, 1))
	service.submit(OwnershipRequest.create(b.entity_id, -9))
	service.submit(OwnershipRequest.create(b.entity_id, 1))
	var results := service.commit()
	assert_array(results.map(func(r: OwnershipResult) -> bool: return r.accepted)).is_equal([true, false, true])
	assert_int(a.team).is_equal(1)
	assert_int(b.team).is_equal(1)


func test_atomic_batch_applies_nothing_when_one_request_is_rejected() -> void:
	var a := _entity(0)
	var b := _entity(0)
	service.submit(OwnershipRequest.create(a.entity_id, 1))
	service.submit(OwnershipRequest.create(b.entity_id, -9))
	var results := service.commit_atomic()
	assert_str(results[0].reason).is_equal(Ownership.REASON_BATCH_ABORTED)
	assert_str(results[1].reason).is_equal(Ownership.REASON_INVALID_OWNER)
	assert_bool(results[0].accepted).is_false()
	assert_int(results[0].new_owner).is_equal(0)
	assert_int(a.team).is_equal(0)
	assert_int(b.team).is_equal(0)
	assert_int(events.size()).is_equal(0)
	assert_int(service.revision).is_equal(0)


func test_atomic_batch_applies_all_in_order_and_notifies_after_all_mutations() -> void:
	var a := _entity(0)
	var b := _entity(0)
	var seen: Array = []
	service.ownership_changed.connect(func(_result: OwnershipResult) -> void: seen.append([a.team, b.team]))
	service.submit(OwnershipRequest.create(a.entity_id, 1))
	service.submit(OwnershipRequest.create(b.entity_id, 2))
	var results := service.commit_atomic()
	assert_bool(results[0].accepted and results[1].accepted).is_true()
	assert_array(seen).is_equal([[1, 2], [1, 2]])  # no listener saw a half-applied batch
	assert_int(events.size()).is_equal(2)
	assert_int(events[0].subject).is_equal(a.entity_id)
	assert_int(events[1].subject).is_equal(b.entity_id)
	assert_int(service.revision).is_equal(2)


func test_selection_drops_an_entity_that_changes_team() -> void:
	var manager := SelectionManager.new()
	manager.ownership_events = channel
	manager.set_process(false)
	root.add_child(manager)
	var unit := _entity(0)
	var components := Node.new()
	components.name = "Components"
	unit.add_child(components)
	var selectable := SelectableComponent.new()
	selectable.root_entity = unit
	components.add_child(selectable)
	manager.select_ids([unit.entity_id] as Array[int])
	assert_bool(manager.is_selected(unit.entity_id)).is_true()
	service.submit(OwnershipRequest.create(unit.entity_id, 1))
	service.commit()
	assert_bool(manager.is_selected(unit.entity_id)).is_false()


func test_expected_revision_detects_an_owner_changed_and_changed_back() -> void:
	var building := _entity(0)
	var seen := service.revision_of(building.entity_id)
	assert_int(seen).is_equal(0)
	service.submit(OwnershipRequest.create(building.entity_id, 1))
	service.submit(OwnershipRequest.create(building.entity_id, 0))  # same commit: conflict, only the first applies
	service.commit()
	service.submit(OwnershipRequest.create(building.entity_id, 0))
	service.commit()  # back to the owner the requester saw, but two changes later
	assert_int(building.team).is_equal(0)
	assert_int(service.revision_of(building.entity_id)).is_equal(2)
	# expected_owner alone cannot tell; expected_revision can.
	service.submit(OwnershipRequest.create(building.entity_id, 3, EntityId.INVALID, null, 0, seen))
	var stale := service.commit()[0]
	assert_bool(stale.accepted).is_false()
	assert_str(stale.reason).is_equal(Ownership.REASON_REVISION_MISMATCH)
	assert_int(building.team).is_equal(0)
	service.submit(OwnershipRequest.create(building.entity_id, 3, EntityId.INVALID, null, 0, 2))
	assert_bool(service.commit()[0].accepted).is_true()
	assert_int(building.team).is_equal(3)
	assert_int(events.back().payload["target_revision"]).is_equal(3)


func test_simulated_units_are_ownable_through_the_service() -> void:
	var sim := SimulationFacade.new()
	var sim_service := OwnershipService.new(registry, channel, null, sim)
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO, Vector2(5, 0)]))
	assert_int(sim.get_team(ids[0])).is_equal(0)
	assert_int(sim_service.owner_of(ids[0])).is_equal(0)
	var actor := _entity(1)
	sim_service.tick = 4
	sim_service.submit(OwnershipRequest.create(ids[0], 1, actor.entity_id, null, 0))
	assert_int(sim.get_team(ids[0])).is_equal(0)  # queued, not applied
	var result := sim_service.commit()[0]
	assert_bool(result.accepted).is_true()
	assert_int(result.previous_owner).is_equal(0)
	assert_int(sim.get_team(ids[0])).is_equal(1)
	assert_int(sim.get_team(ids[1])).is_equal(0)  # the other unit is untouched
	assert_int(sim_service.revision_of(ids[0])).is_equal(1)
	assert_int(events.size()).is_equal(1)
	assert_int(events[0].subject).is_equal(ids[0])
	assert_int(events[0].payload["new_owner"]).is_equal(1)
	# Stale expectations and conflicts are rejected like for Node entities.
	sim_service.submit(OwnershipRequest.create(ids[0], 2, EntityId.INVALID, null, 0))
	assert_str(sim_service.commit()[0].reason).is_equal(Ownership.REASON_OWNER_MISMATCH)
	sim_service.submit(OwnershipRequest.create(ids[1], Ownership.NEUTRAL))
	sim_service.submit(OwnershipRequest.create(ids[1], 2))
	var batch := sim_service.commit()
	assert_bool(batch[0].accepted).is_true()
	assert_str(batch[1].reason).is_equal(Ownership.REASON_CONFLICT)
	assert_int(sim.get_team(ids[1])).is_equal(Ownership.NEUTRAL)
	# A change survives stepping.
	sim.step_once()
	assert_int(sim.get_team(ids[0])).is_equal(1)
	sim.free()


func test_simulated_units_need_a_simulation_and_a_live_id() -> void:
	var sim := SimulationFacade.new()
	var ids := sim.create_units(PackedVector2Array([Vector2.ZERO]))
	service.submit(OwnershipRequest.create(ids[0], 1))  # this service has no simulation
	assert_str(service.commit()[0].reason).is_equal(Ownership.REASON_TARGET_MISSING)
	assert_int(sim.get_team(ids[0])).is_equal(0)
	var sim_service := OwnershipService.new(registry, channel, null, sim)
	sim_service.submit(OwnershipRequest.create(ids[0] + 1000, 1))
	assert_str(sim_service.commit()[0].reason).is_equal(Ownership.REASON_TARGET_MISSING)
	sim_service.submit(OwnershipRequest.create(ids[0], 1, ids[0] + 1000))
	assert_str(sim_service.commit()[0].reason).is_equal(Ownership.REASON_ACTOR_MISSING)
	assert_bool(sim.set_team(ids[0], -2)).is_false()
	assert_int(sim.get_team(ids[0])).is_equal(0)
	assert_object(sim.get_team(ids[0] + 1000)).is_null()
	sim.free()


func test_a_simulated_unit_can_be_captured_atomically_with_a_node_entity() -> void:
	var sim := SimulationFacade.new()
	var sim_service := OwnershipService.new(registry, channel, null, sim)
	var unit := sim.create_units(PackedVector2Array([Vector2.ZERO]))[0]
	var building := _entity(0)
	sim_service.submit(OwnershipRequest.create(unit, 1))
	sim_service.submit(OwnershipRequest.create(building.entity_id, 1, EntityId.INVALID, null, 5))  # wrong expectation
	var results := sim_service.commit_atomic()
	assert_str(results[0].reason).is_equal(Ownership.REASON_BATCH_ABORTED)
	assert_int(sim.get_team(unit)).is_equal(0)
	assert_int(building.team).is_equal(0)
	sim.free()


func test_commit_request_applies_one_request_now_and_leaves_the_queue() -> void:
	var objective := _entity(0)
	var other := _entity(0)
	service.tick = 4
	service.submit(OwnershipRequest.create(other.entity_id, 2))
	var result := service.commit_request(OwnershipRequest.create(objective.entity_id, 1))
	assert_bool(result.accepted).is_true()
	assert_int(result.tick).is_equal(4)
	assert_int(objective.team).is_equal(1)
	assert_int(other.team).is_equal(0)  # still queued
	assert_int(service.pending_count()).is_equal(1)
	assert_int(service.revision_of(objective.entity_id)).is_equal(1)
	assert_int(events.size()).is_equal(1)
	assert_int(events[0].payload["new_owner"]).is_equal(1)
	service.tick = 5
	var refused := service.commit_request(OwnershipRequest.create(objective.entity_id, 1))
	assert_str(refused.reason).is_equal(Ownership.REASON_UNCHANGED)
	assert_int(events.size()).is_equal(1)


func test_commit_request_wins_over_a_queued_request_of_the_same_tick() -> void:
	var objective := _entity(0)
	service.tick = 9
	assert_bool(service.commit_request(OwnershipRequest.create(objective.entity_id, 1)).accepted).is_true()
	assert_str(service.commit_request(OwnershipRequest.create(objective.entity_id, 2)).reason).is_equal(Ownership.REASON_CONFLICT)
	service.submit(OwnershipRequest.create(objective.entity_id, 3))
	assert_str(service.commit()[0].reason).is_equal(Ownership.REASON_CONFLICT)
	assert_int(objective.team).is_equal(1)
	# That commit closed the tick boundary: the next one validates normally.
	service.submit(OwnershipRequest.create(objective.entity_id, 3))
	assert_bool(service.commit()[0].accepted).is_true()
	# A later tick never inherits an earlier immediate change.
	assert_bool(service.commit_request(OwnershipRequest.create(objective.entity_id, 1)).accepted).is_true()
	service.tick = 10
	service.submit(OwnershipRequest.create(objective.entity_id, 2))
	assert_bool(service.commit()[0].accepted).is_true()
	assert_int(objective.team).is_equal(2)
