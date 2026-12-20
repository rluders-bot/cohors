extends GdUnitTestSuite
## M11-01: movement domains, domain-aware queries, and explicit connectors. Backends are the GDScript
## fake (straight lines, blocked rectangles): ground is blocked over a lake, water is blocked over land,
## air is open. Connectors: a shore between ground and water, a landing pad between ground and air.

const FAKE_GD := "res://tests/fixtures/navigation/fake_navigation_backend.gd"
const WATER := &"water"
const AIR := &"air"
const LAKE := Rect2(10, -5, 10, 10)


func _backend(domain: StringName, blocked: Array[Rect2]) -> Node:
	var profile := NavigationProfile.new()
	profile.domain = domain
	profile.agent_radius = 0.4
	profile.max_path_points = 64
	var backend: Node = auto_free((load(FAKE_GD) as Script).new())
	assert_bool(backend.prepare(profile, RID())).is_true()
	for area in blocked:
		backend.block(area)
	return backend


func _profile(domain: StringName) -> NavigationProfile:
	var profile := NavigationProfile.new()
	profile.domain = domain
	profile.agent_radius = 0.4
	return profile


func _world() -> DomainNavigation:
	var registry := MovementDomainRegistry.new()
	assert_bool(registry.register(MovementDomain.make(WATER, SpatialDimension.DIM_3D))).is_true()
	assert_bool(registry.register(MovementDomain.make(AIR, SpatialDimension.DIM_3D))).is_true()
	var nav := DomainNavigation.new(registry)
	assert_bool(nav.bind_backend(MovementDomain.GROUND, _backend(MovementDomain.GROUND, [LAKE]))).is_true()
	assert_bool(nav.bind_backend(WATER, _backend(WATER, [Rect2(-100, -100, 110, 200), Rect2(20, -100, 100, 200)]))).is_true()
	assert_bool(nav.bind_backend(AIR, _backend(AIR, []))).is_true()
	assert_bool(nav.add_connector(DomainConnector.make(&"shore_west", &"shore", MovementDomain.GROUND, Vector3(9, 0, 0), WATER, Vector3(11, 0, 0)))).is_true()
	assert_bool(nav.add_connector(DomainConnector.make(&"pad", &"landing", MovementDomain.GROUND, Vector3(0, 0, 5), AIR, Vector3(0, 8, 5), 2.0))).is_true()
	return nav


func test_profile_defaults_to_ground_and_rejects_an_empty_domain() -> void:
	var profile := NavigationProfile.new()
	assert_str(profile.domain).is_equal(MovementDomain.GROUND)
	assert_bool(profile.is_valid()).is_true()
	profile.domain = &""
	assert_bool(profile.is_valid()).is_false()


func test_registry_starts_with_ground_and_rejects_duplicates_and_invalid_domains() -> void:
	var registry := MovementDomainRegistry.new()
	assert_array(registry.ids()).contains_exactly([MovementDomain.GROUND])
	assert_bool(registry.register(MovementDomain.make(MovementDomain.GROUND))).is_false()
	assert_bool(registry.register(MovementDomain.make(&""))).is_false()
	assert_bool(registry.register(MovementDomain.make(&"zeta"))).is_true()
	assert_bool(registry.register(MovementDomain.make(&"alpha"))).is_true()
	assert_array(registry.ids()).contains_exactly([&"alpha", MovementDomain.GROUND, &"zeta"])


func test_ground_only_setup_answers_exactly_what_the_backend_answers() -> void:
	var ground := _backend(MovementDomain.GROUND, [LAKE])
	var nav := DomainNavigation.new()
	assert_bool(nav.bind_backend(MovementDomain.GROUND, ground)).is_true()
	var profile := _profile(MovementDomain.GROUND)
	var queries := [[Vector3.ZERO, Vector3(5, 0, 0)], [Vector3.ZERO, Vector3(30, 0, 0)], [Vector3(0, 0, 3), Vector3(8, 0, 3)]]
	assert_array(nav.find_paths(profile, queries)).is_equal(ground.find_paths(queries))
	for query in queries:
		assert_array(nav.find_path(profile, query[0], query[1])).is_equal(ground.find_path(query[0], query[1]))
	assert_array(nav.find_route(MovementDomain.GROUND, Vector3.ZERO, MovementDomain.GROUND, Vector3(5, 0, 0))[0].path).is_equal(ground.find_path(Vector3.ZERO, Vector3(5, 0, 0)))


func test_ground_unit_cannot_route_through_water() -> void:
	var nav := _world()
	var ground := _profile(MovementDomain.GROUND)
	assert_array(nav.find_path(ground, Vector3.ZERO, Vector3(30, 0, 0))).is_empty()
	assert_bool(nav.is_reachable(ground, Vector3.ZERO, Vector3(30, 0, 0))).is_false()
	assert_array(nav.find_route(MovementDomain.GROUND, Vector3.ZERO, MovementDomain.GROUND, Vector3(30, 0, 0))).is_empty()
	# Water-only space is not on the ground map: the goal is unreachable for a ground profile.
	assert_array(nav.find_path(ground, Vector3.ZERO, Vector3(15, 0, 0))).is_empty()
	# A water unit swims there, and cannot leave the water.
	var water := _profile(WATER)
	assert_array(nav.find_path(water, Vector3(12, 0, 0), Vector3(18, 0, 0))).is_not_empty()
	assert_array(nav.find_path(water, Vector3(12, 0, 0), Vector3(5, 0, 0))).is_empty()


func test_unregistered_or_unbound_domains_answer_empty_and_say_why() -> void:
	var nav := _world()
	assert_str(nav.validate_domain(&"lava")).contains("not registered")
	nav.registry.register(MovementDomain.make(&"lava"))
	assert_str(nav.validate_domain(&"lava")).contains("no navigation backend")
	assert_str(nav.validate_domain(WATER)).is_empty()
	assert_array(nav.find_path(_profile(&"lava"), Vector3.ZERO, Vector3.ONE)).is_empty()
	assert_array(nav.find_paths(_profile(&"lava"), [[Vector3.ZERO, Vector3.ONE]])).has_size(1)
	assert_array(nav.find_route(&"lava", Vector3.ZERO, MovementDomain.GROUND, Vector3.ONE)).is_empty()


func test_binding_rejects_bad_backends_and_connectors() -> void:
	var nav := _world()
	assert_bool(nav.bind_backend(&"nope", _backend(&"nope", []))).is_false()
	assert_bool(nav.bind_backend(WATER, auto_free(Node.new()))).is_false()
	var flat := MovementDomain.make(&"deck", SpatialDimension.DIM_2D)
	nav.registry.register(flat)
	assert_bool(nav.bind_backend(&"deck", _backend(&"deck", []))).is_false()
	assert_bool(nav.add_connector(DomainConnector.make(&"pad", &"landing", MovementDomain.GROUND, Vector3.ZERO, AIR, Vector3.ONE))).is_false()
	assert_bool(nav.add_connector(DomainConnector.make(&"x", &"portal", MovementDomain.GROUND, Vector3.ZERO, &"lava", Vector3.ONE))).is_false()
	assert_bool(nav.add_connector(DomainConnector.make(&"y", &"portal", MovementDomain.GROUND, Vector3.ZERO, WATER, Vector2.ONE))).is_false()
	assert_bool(nav.add_connector(DomainConnector.make(&"z", &"portal", WATER, Vector3.ZERO, WATER, Vector3.ONE))).is_false()


func test_a_connector_is_the_only_way_across_domains() -> void:
	var nav := _world()
	var route := nav.find_route(MovementDomain.GROUND, Vector3(3, 0, 0), WATER, Vector3(15, 0, 0))
	assert_int(route.size()).is_equal(2)
	assert_str(route[0].domain).is_equal(MovementDomain.GROUND)
	assert_str(route[0].connector).is_equal(&"shore_west")
	assert_vector(route[0].path[route[0].path.size() - 1]).is_equal(Vector3(9, 0, 0))
	assert_str(route[1].domain).is_equal(WATER)
	assert_vector(route[1].path[0]).is_equal(Vector3(11, 0, 0))
	assert_vector(route[1].path[route[1].path.size() - 1]).is_equal(Vector3(15, 0, 0))
	# Bidirectional by default: back out of the water the same way.
	assert_int(nav.find_route(WATER, Vector3(15, 0, 0), MovementDomain.GROUND, Vector3(3, 0, 0)).size()).is_equal(2)
	# Air is joined to ground only: water to air has no connector chain of its own, but goes via ground.
	var via_ground := nav.find_route(WATER, Vector3(15, 0, 0), AIR, Vector3(0, 8, 9))
	assert_array(via_ground.map(func(leg: Dictionary) -> StringName: return leg.domain)).contains_exactly([WATER, MovementDomain.GROUND, AIR])
	# Remove the shore and the water becomes unreachable from the ground.
	assert_bool(nav.remove_connector(&"shore_west")).is_true()
	assert_array(nav.find_route(MovementDomain.GROUND, Vector3(3, 0, 0), WATER, Vector3(15, 0, 0))).is_empty()
	assert_array(nav.find_route(WATER, Vector3(15, 0, 0), AIR, Vector3(0, 8, 9))).is_empty()


func test_one_way_connectors_do_not_cross_backwards() -> void:
	var nav := _world()
	assert_bool(nav.add_connector(DomainConnector.make(&"drop", &"portal", MovementDomain.GROUND, Vector3(1, 0, -4), AIR, Vector3(1, 8, -4), 0.0, false))).is_true()
	assert_bool(nav.remove_connector(&"pad")).is_true()
	assert_int(nav.find_route(MovementDomain.GROUND, Vector3.ZERO, AIR, Vector3(1, 8, 0)).size()).is_equal(2)
	assert_array(nav.find_route(AIR, Vector3(1, 8, 0), MovementDomain.GROUND, Vector3.ZERO)).is_empty()


func test_cheapest_route_wins_and_ties_break_on_connector_id_regardless_of_insertion_order() -> void:
	var first := _world()
	var second := _world()
	for nav in [first, second]:
		nav.remove_connector(&"pad")
	var twin_a := DomainConnector.make(&"a_pad", &"landing", MovementDomain.GROUND, Vector3(0, 0, 5), AIR, Vector3(0, 8, 5), 1.0)
	var twin_b := DomainConnector.make(&"b_pad", &"landing", MovementDomain.GROUND, Vector3(0, 0, -5), AIR, Vector3(0, 8, -5), 1.0)
	first.add_connector(twin_b)
	first.add_connector(twin_a)
	second.add_connector(twin_a.duplicate())
	second.add_connector(twin_b.duplicate())
	# From the origin both pads are 5 away and the goal is symmetric: a tie.
	var tie_1 := first.find_route(MovementDomain.GROUND, Vector3.ZERO, AIR, Vector3(0, 8, 0))
	var tie_2 := second.find_route(MovementDomain.GROUND, Vector3.ZERO, AIR, Vector3(0, 8, 0))
	assert_str(tie_1[0].connector).is_equal(&"a_pad")
	assert_array(tie_1).is_equal(tie_2)
	# Closer to the south pad: the cheaper route is chosen over the lower id.
	assert_str(first.find_route(MovementDomain.GROUND, Vector3(0, 0, -3), AIR, Vector3(0, 8, -3))[0].connector).is_equal(&"b_pad")


func test_batch_keeps_order_mixes_domains_and_malformed_queries() -> void:
	var nav := _world()
	var queries := [
		[MovementDomain.GROUND, Vector3.ZERO, MovementDomain.GROUND, Vector3(5, 0, 0)],
		[MovementDomain.GROUND, Vector3.ZERO, WATER, Vector3(15, 0, 0)],
		[MovementDomain.GROUND, Vector3.ZERO, MovementDomain.GROUND, Vector3(30, 0, 0)],
		"bad",
		[WATER, Vector3(12, 0, 0), WATER, Vector3(18, 0, 0)],
		[&"lava", Vector3.ZERO, &"lava", Vector3.ONE],
	]
	var results := nav.find_routes(queries)
	assert_int(results.size()).is_equal(6)
	assert_int(results[0].size()).is_equal(1)
	assert_int(results[1].size()).is_equal(2)
	assert_array(results[2]).is_empty()
	assert_array(results[3]).is_empty()
	assert_int(results[4].size()).is_equal(1)
	assert_array(results[5]).is_empty()
	assert_array(nav.find_routes(queries)).is_equal(results)
	for i in queries.size():
		if queries[i] is Array:
			assert_array(nav.find_routes([queries[i]])[0]).is_equal(results[i])


func test_route_cache_is_invalidated_by_revisions_of_each_domain_and_the_connector_set() -> void:
	var nav := _world()
	var start := Vector3(3, 0, 0)
	var goal := Vector3(15, 0, 0)
	var revision := nav.get_revision()
	var route := nav.find_route(MovementDomain.GROUND, start, WATER, goal)
	assert_dict(nav.get_route_cache_stats()).contains_key_value("misses", 1)
	assert_array(nav.find_route(MovementDomain.GROUND, start, WATER, goal)).is_equal(route)
	assert_dict(nav.get_route_cache_stats()).contains_key_value("hits", 1)
	# A change in the water domain changes the revision and the next answer is recomputed.
	nav.get_backend(WATER).block(Rect2(12, -1, 2, 2))
	assert_bool(nav.get_revision() == revision).is_false()
	assert_array(nav.find_route(MovementDomain.GROUND, start, WATER, goal)).is_empty()
	assert_dict(nav.get_route_cache_stats()).contains_key_value("misses", 2)
	# A change in the ground domain alone does too.
	var after_water := nav.get_revision()
	nav.get_backend(MovementDomain.GROUND).block(Rect2(40, 40, 1, 1))
	assert_bool(nav.get_revision() == after_water).is_false()
	# So does the connector set.
	var after_ground := nav.get_revision()
	nav.remove_connector(&"pad")
	assert_bool(nav.get_revision() == after_ground).is_false()


func test_flatten_joins_the_legs_in_order() -> void:
	var nav := _world()
	var route := nav.find_route(MovementDomain.GROUND, Vector3(3, 0, 0), WATER, Vector3(15, 0, 0))
	var joined: PackedVector3Array = DomainNavigation.flatten(route)
	assert_int(joined.size()).is_equal(route[0].path.size() + route[1].path.size())
	assert_vector(joined[0]).is_equal(Vector3(3, 0, 0))
	assert_vector(joined[joined.size() - 1]).is_equal(Vector3(15, 0, 0))
	assert_array(DomainNavigation.flatten([])).is_empty()
