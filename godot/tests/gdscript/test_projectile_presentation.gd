extends GdUnitTestSuite
## M6-03: projectile visuals follow the simulation in 2D and 3D, share one resolution, and never
## apply damage themselves.

const SRC := ["res://addons/cohors/features/combat/presentation/projectile_presenter.gd",
	"res://addons/cohors/features/combat/presentation/projectile_snapshot.gd",
	"res://addons/cohors/features/combat/presentation/2d/projectile_adapter_2d.gd",
	"res://addons/cohors/features/combat/presentation/3d/projectile_adapter_3d.gd"]

var _target := EntityId.pack(2, 1)
var _source := EntityId.pack(1, 1)
var _damage_calls: Array = []
var _root: Node


func before_test() -> void:
	_damage_calls.clear()
	_root = Node.new()
	add_child(_root)


func after_test() -> void:
	_root.free()


func _sink(target: int, amount: int, source: int, _damage_type: StringName) -> int:
	_damage_calls.append([target, amount, source])
	return amount


func _sim() -> ProjectileSimulationBridge:
	var sim := ProjectileSimulationBridge.new()
	sim.set_damage_sink(_sink)
	sim.set_targets(PackedInt64Array([_target]), PackedVector3Array([Vector3(10, 0, 0)]), PackedInt32Array())
	return sim


func _data(motion: ProjectileData.Motion = ProjectileData.Motion.TRAVELLING) -> ProjectileData:
	var d := ProjectileData.new()
	d.motion = motion
	d.speed = 10.0
	d.damage = 7
	d.arc_height = 3.0
	return d


func _presenters(sim: ProjectileSimulationBridge) -> Array:
	var p2 := ProjectilePresenter.new(sim, ProjectileAdapter2D.factory(), _root)
	var p3 := ProjectilePresenter.new(sim, ProjectileAdapter3D.factory(), _root)
	return [p2, p3]


func test_visual_follows_state_and_damage_comes_from_the_simulation() -> void:
	var sim := _sim()
	var presenters := _presenters(sim)
	_data().spawn(sim, _source, _target, Vector3.ZERO)
	for i in 5:
		sim.step(0.1)
		for p: ProjectilePresenter in presenters:
			p.sync(1.0)
	var v2 := presenters[0].bindings.adapter_for(sim.get_states()["ids"][0]).visual() as Node2D
	var v3 := presenters[1].bindings.adapter_for(sim.get_states()["ids"][0]).visual() as Node3D
	assert_float(v2.position.x).is_equal_approx(5.0, 0.01)
	assert_float(v3.position.x).is_equal_approx(5.0, 0.01)
	assert_int(_damage_calls.size()).is_equal(0)
	for i in 5:
		sim.step(0.1)
	assert_int(_damage_calls.size()).is_equal(1)
	assert_array(_damage_calls[0]).is_equal([_target, 7, _source])


func test_finished_projectile_is_unbound_and_effect_emitted() -> void:
	var sim := _sim()
	var p := ProjectilePresenter.new(sim, ProjectileAdapter3D.factory(), _root)
	var seen: Array = []
	p.effect.connect(func(outcome: String, position: Vector3, _e: Dictionary) -> void: seen.append([outcome, position]))
	_data().spawn(sim, _source, _target, Vector3.ZERO)
	p.sync(1.0)
	assert_int(p.bindings.bound_count()).is_equal(1)
	for i in 12:
		sim.step(0.1)
	assert_int(p.flush_effects()).is_equal(1)
	p.sync(1.0)
	assert_int(p.bindings.bound_count()).is_equal(0)
	assert_str(seen[0][0]).is_equal("hit")
	assert_vector(seen[0][1]).is_equal_approx(Vector3(10, 0, 0), Vector3.ONE * 0.01)


func test_target_gone_in_flight_reports_without_damage() -> void:
	var sim := _sim()
	_data().spawn(sim, _source, _target, Vector3.ZERO)
	sim.step(0.1)
	sim.set_targets(PackedInt64Array(), PackedVector3Array(), PackedInt32Array())
	sim.step(0.1)
	var events: Array = sim.drain_events()
	assert_str(events[0]["outcome"]).is_equal("target_lost")
	assert_int(_damage_calls.size()).is_equal(0)
	assert_int(sim.count).is_equal(0)


func test_timeout_reports_without_damage() -> void:
	var sim := _sim()
	sim.set_targets(PackedInt64Array([_target]), PackedVector3Array([Vector3(1000, 0, 0)]), PackedInt32Array())
	var d := _data()
	d.lifetime = 0.3
	d.spawn(sim, _source, _target, Vector3.ZERO)
	for i in 4:
		sim.step(0.1)
	assert_str(sim.drain_events()[0]["outcome"]).is_equal("timeout")
	assert_int(_damage_calls.size()).is_equal(0)


func test_projectiles_share_a_target_and_arcs_lift_the_visual() -> void:
	var sim := _sim()
	var p2 := ProjectilePresenter.new(sim, ProjectileAdapter2D.factory(), _root)
	_data(ProjectileData.Motion.ARCING).spawn(sim, _source, _target, Vector3.ZERO)
	_data().spawn(sim, _source, _target, Vector3.ZERO)
	for i in 5:
		sim.step(0.1)
	p2.sync(1.0)
	assert_int(p2.bindings.bound_count()).is_equal(2)
	var ids: PackedInt64Array = sim.get_states()["ids"]
	var arc := p2.bindings.adapter_for(ids[0]).visual() as Node2D
	var flat := p2.bindings.adapter_for(ids[1]).visual() as Node2D
	assert_float(arc.position.y).is_less(flat.position.y) # higher on screen
	for i in 6:
		sim.step(0.1)
	assert_int(_damage_calls.size()).is_equal(2)


# #353: the simulation moves the projectile in 3D; the visuals only show the simulated height.
func test_visuals_follow_the_simulated_climb_to_an_aircraft() -> void:
	var sim := _sim()
	sim.set_targets(PackedInt64Array([_target]), PackedVector3Array([Vector3(10, 8, 0)]),
		PackedInt32Array([TargetLayers.AIR]))
	var presenters := _presenters(sim)
	_data().spawn(sim, _source, _target, Vector3.ZERO)
	for i in 5:
		sim.step(0.1)
	for p: ProjectilePresenter in presenters:
		p.sync(1.0)
	var height: float = (sim.get_states()["positions"] as PackedVector3Array)[0].y
	assert_float(height).is_equal_approx(5.0 * 8.0 / Vector3(10, 8, 0).length(), 0.01)
	var v2 := presenters[0].bindings.adapter_for(sim.get_states()["ids"][0]).visual() as Node2D
	var v3 := presenters[1].bindings.adapter_for(sim.get_states()["ids"][0]).visual() as Node3D
	assert_float(v3.position.y).is_equal_approx(height, 0.001)
	assert_float(v2.position.y).is_equal_approx(-height, 0.001)
	for i in 10:
		sim.step(0.1)
	var events: Array = sim.drain_events()
	assert_str(events[0]["outcome"]).is_equal("hit")
	assert_vector(events[0]["position"]).is_equal(Vector3(10, 8, 0))
	assert_int(_damage_calls.size()).is_equal(1)


func test_target_outside_the_projectile_layers_is_not_damaged() -> void:
	var sim := _sim()
	sim.set_targets(PackedInt64Array([_target]), PackedVector3Array([Vector3(10, 8, 0)]),
		PackedInt32Array([TargetLayers.AIR]))
	_data().spawn(sim, _source, _target, Vector3.ZERO, -1, TargetLayers.MASK_GROUND)
	sim.step(0.1)
	var events: Array = sim.drain_events()
	assert_str(events[0]["outcome"]).is_equal("target_layer")
	assert_int(_damage_calls.size()).is_equal(0)
	assert_int(sim.count).is_equal(0)


func test_invalid_target_spawns_nothing() -> void:
	var sim := _sim()
	assert_int(_data().spawn(sim, _source, EntityId.INVALID, Vector3.ZERO)).is_equal(EntityId.INVALID)
	assert_int(sim.count).is_equal(0)


func test_visual_scripts_never_call_apply_damage() -> void:
	for path in SRC:
		var text := FileAccess.get_file_as_string(path)
		assert_bool(text.contains("apply_damage")).is_false()
		assert_bool(text.contains("get_component")).is_false()
