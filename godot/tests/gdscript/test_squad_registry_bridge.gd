extends GdUnitTestSuite
## #269 (M9-01): SquadRegistryBridge, the GDScript face over one shared SquadRegistry. The one-squad rule,
## transfer, batches, dissolution and the despawn adapter hold across every squad of the registry.

const A := 0x0000000100000001
const B := 0x0000000100000002
const C := 0x0000000100000003
const D := 0x0000000100000004
const ENEMY := 0x0000000100000009

var log: Array[String] = []


func _registry() -> SquadRegistryBridge:
	var registry := SquadRegistryBridge.new()
	registry.squad_created.connect(func(s: int) -> void: log.append("created %d" % s))
	registry.squad_dissolved.connect(func(s: int) -> void: log.append("dissolved %d" % s))
	registry.member_added.connect(func(s: int, m: int) -> void: log.append("added %d %d" % [s, m]))
	registry.member_removed.connect(func(s: int, m: int, r: String) -> void: log.append("removed %d %d %s" % [s, m, r]))
	registry.leader_changed.connect(func(s: int, l: int) -> void: log.append("leader %d %d" % [s, l]))
	return registry


func before_test() -> void:
	log.clear()


func test_an_entity_joins_at_most_one_squad_of_the_registry() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	assert_bool(alpha.add(A)).is_true()
	assert_bool(bravo.add(A)).is_false()
	assert_bool(bravo.contains(A)).is_false()
	assert_int(registry.squad_of(A)).is_equal(alpha.get_squad())
	assert_int(registry.squad_of(B)).is_equal(0)
	assert_array(registry.get_squads()).contains_exactly([alpha.get_squad(), bravo.get_squad()])
	assert_int(alpha.get_squad()).is_not_equal(bravo.get_squad())


func test_standalone_squads_keep_private_registries() -> void:
	var one := SquadBridge.new()
	var two := SquadBridge.new()
	assert_bool(one.add(A)).is_true()
	assert_bool(two.add(A)).is_true()
	assert_object(one.get_registry()).is_not_same(two.get_registry())


func test_transfer_moves_a_member_atomically_and_signals_both_handles() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	for id in [A, B]:
		alpha.add(id)
	bravo.add(C)
	var handle_log: Array[String] = []
	alpha.member_removed.connect(func(s: int, m: int) -> void: handle_log.append("%d removed %d" % [s, m]))
	alpha.leader_changed.connect(func(s: int, l: int) -> void: handle_log.append("%d leader %d" % [s, l]))
	bravo.member_added.connect(func(s: int, m: int) -> void: handle_log.append("%d added %d" % [s, m]))
	log.clear()
	assert_bool(registry.transfer(A, bravo.get_squad())).is_true()
	assert_array(alpha.get_members()).contains_exactly([B])
	assert_array(bravo.get_members()).contains_exactly([C, A])
	assert_int(alpha.get_leader()).is_equal(B)
	assert_int(bravo.get_leader()).is_equal(C)
	assert_array(handle_log).is_equal(["1 removed %d" % A, "1 leader %d" % B, "2 added %d" % A])
	assert_array(log).is_equal([
		"removed %d %d transferred" % [alpha.get_squad(), A],
		"leader %d %d" % [alpha.get_squad(), B],
		"added %d %d" % [bravo.get_squad(), A]])


func test_a_failed_transfer_leaves_membership_unchanged() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	alpha.add(A)
	log.clear()
	assert_bool(registry.transfer(A, alpha.get_squad())).is_false()
	assert_bool(registry.transfer(B, bravo.get_squad())).is_false()
	assert_bool(registry.transfer(A, 0)).is_false()
	assert_int(registry.squad_of(A)).is_equal(alpha.get_squad())
	assert_int(bravo.get_size()).is_equal(0)
	assert_array(log).is_empty()


func test_a_batch_is_all_or_nothing_and_reports_every_failure() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	alpha.add(A)
	log.clear()
	var failures := registry.apply([
		{"op": "add", "squad": bravo.get_squad(), "member": B},
		{"op": "add", "squad": bravo.get_squad(), "member": A},
		{"op": "remove", "squad": bravo.get_squad(), "member": C}])
	assert_array(failures).is_equal([{"index": 1, "reason": "already_member"}, {"index": 2, "reason": "not_member"}])
	assert_int(bravo.get_size()).is_equal(0)
	assert_array(log).is_empty()
	failures = registry.apply([
		{"op": "add", "squad": bravo.get_squad(), "member": B},
		{"op": "transfer", "squad": bravo.get_squad(), "member": A},
		{"op": "set_leader", "squad": bravo.get_squad(), "member": A}])
	assert_array(failures).is_empty()
	assert_array(bravo.get_members()).contains_exactly([B, A])
	assert_int(bravo.get_leader()).is_equal(A)
	assert_int(alpha.get_size()).is_equal(0)
	assert_int(alpha.get_leader()).is_equal(EntityId.INVALID)


func test_an_unknown_op_rejects_the_batch() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var failures := registry.apply([{"op": "add", "squad": alpha.get_squad(), "member": A}, {"op": "merge"}])
	assert_array(failures).is_equal([{"index": 1, "reason": "unknown_op"}])
	assert_int(alpha.get_size()).is_equal(0)


func test_a_dissolved_squad_goes_stale_and_frees_its_members() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	for id in [A, B]:
		alpha.add(id)
	var old := alpha.get_squad()
	log.clear()
	assert_bool(registry.dissolve(old)).is_true()
	assert_array(log).is_equal([
		"removed %d %d dissolved" % [old, A], "removed %d %d dissolved" % [old, B],
		"leader %d %d" % [old, EntityId.INVALID], "dissolved %d" % old])
	assert_bool(alpha.is_valid()).is_false()
	assert_bool(registry.has_squad(old)).is_false()
	assert_bool(registry.dissolve(old)).is_false()
	assert_int(alpha.get_size()).is_equal(0)
	assert_bool(alpha.add(C)).is_false()
	assert_int(alpha.issue_attack(ENEMY)).is_equal(0)
	assert_int(registry.squad_of(A)).is_equal(0)
	# The slot is reused with a new generation: the stale ID never resolves to the new squad.
	var bravo := registry.create_squad(2)
	assert_int(bravo.get_squad()).is_not_equal(old)
	assert_bool(bravo.add(A)).is_true()
	assert_bool(alpha.contains(A)).is_false()


func test_despawn_adapter_removes_the_member_from_whichever_squad_holds_it() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	alpha.add(A)
	bravo.add(B)
	bravo.add(C)
	var channel := EventChannel.new()
	assert_bool(registry.bind_entity_events(channel)).is_true()
	log.clear()
	channel.emit(GameEvent.create(GameEvents.ENTITY_DESPAWNED, B))
	assert_array(bravo.get_members()).contains_exactly([C])
	assert_int(bravo.get_leader()).is_equal(C)
	assert_array(alpha.get_members()).contains_exactly([A])
	assert_array(log).is_equal([
		"removed %d %d despawned" % [bravo.get_squad(), B], "leader %d %d" % [bravo.get_squad(), C]])
	registry.unbind_entity_events()
	channel.emit(GameEvent.create(GameEvents.ENTITY_DESPAWNED, A))
	assert_bool(alpha.contains(A)).is_true()


func test_liveness_is_shared_by_every_squad_of_the_registry() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	alpha.add(A)
	alpha.add(B)
	registry.set_alive(C, false)
	assert_bool(bravo.add(C)).is_false()
	alpha.set_alive(B, false)
	var received: Array[int] = []
	alpha.attack_requested.connect(func(m: int, t: int) -> void: received.append(m))
	assert_int(alpha.issue_attack(ENEMY)).is_equal(1)
	assert_array(received).contains_exactly([A])
	assert_bool(bravo.add(B)).is_false()


func test_configure_on_a_shared_handle_restarts_only_its_squad() -> void:
	var registry := _registry()
	var alpha := registry.create_squad(1)
	var bravo := registry.create_squad(2)
	alpha.add(A)
	bravo.add(B)
	registry.set_alive(C, false)
	var old := alpha.get_squad()
	alpha.configure(7)
	assert_int(alpha.get_id()).is_equal(7)
	assert_bool(registry.has_squad(old)).is_false()
	assert_bool(alpha.is_valid()).is_true()
	assert_int(alpha.get_size()).is_equal(0)
	assert_array(bravo.get_members()).contains_exactly([B])
	assert_bool(alpha.add(C)).override_failure_message("liveness belongs to the registry").is_false()
	assert_bool(alpha.add(A)).is_true()


func test_equal_inputs_give_equal_signals() -> void:
	var runs: Array = []
	for run in 2:
		log.clear()
		var registry := _registry()
		var alpha := registry.create_squad(1)
		var bravo := registry.create_squad(2)
		registry.apply([
			{"op": "add", "squad": alpha.get_squad(), "member": A},
			{"op": "add", "squad": alpha.get_squad(), "member": B},
			{"op": "add", "squad": bravo.get_squad(), "member": C}])
		registry.transfer(A, bravo.get_squad())
		registry.notify_destroyed(C)
		bravo.add(D)
		registry.dissolve(alpha.get_squad())
		runs.append(log.duplicate())
	assert_array(runs[0]).is_not_empty()
	assert_array(runs[0]).is_equal(runs[1])
