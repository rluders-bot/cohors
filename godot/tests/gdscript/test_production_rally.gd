extends GdUnitTestSuite
## #344: a selected producer takes its rally point from the `command` action (right-click) through the
## CommandManager: the ground sets a point rally, an own entity an entity rally. RouteMarkers draws a
## selected producer's rally route with the waypoint marker, and only while it is selected.


class Building extends BuildingEntity:
	pass


class Unit extends BaseEntity:
	func _on_command_issued(_command: String, _target: Variant, _context: Dictionary) -> void:
		pass


var viewport: SubViewport
var camera: Camera3D
var manager: CommandManager
var selection: EventChannel


func before_test() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	add_child(viewport)
	camera = Camera3D.new()
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 20.0, 20.0), Vector3.ZERO)
	viewport.add_child(EntityRegistry.new())
	var ground := StaticBody3D.new()
	ground.add_to_group("surface")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	ground.add_child(shape)
	viewport.add_child(ground)
	selection = EventChannel.new()
	manager = CommandManager.new()
	manager.selection_events = selection
	manager.set_process(false)
	viewport.add_child(manager)


func after_test() -> void:
	remove_child(viewport)
	viewport.free()


## A body with `script` at `position`, pickable on the command mask.
func _body(script: Script, position: Vector3) -> Node3D:
	var body := StaticBody3D.new()
	body.set_script(script)
	body.position = position
	body.collision_layer = 2
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.position = Vector3(0, 0.5, 0)
	body.add_child(shape)
	return body


func _building(position: Vector3) -> ProductionComponent:
	var building := _body(Building, position)
	var components := Node.new()
	components.name = "Components"
	building.add_child(components)
	var production := ProductionComponent.new()
	components.add_child(production)
	production.owner = building
	viewport.add_child(building)
	production.set_physics_process(false)
	return production


func _select(ids: Array[int]) -> void:
	selection.emit(GameEvent.create(GameEvents.SELECTION_CHANGED, EntityId.INVALID, EntityId.INVALID, null, {"selected": ids}))


func test_right_click_on_the_ground_sets_a_point_rally() -> void:
	var production := _building(Vector3(-4, 0, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_select([production.owner.entity_id] as Array[int])
	var issued := manager.issue_at(camera.unproject_position(Vector3(3, 0, 6)))
	assert_str(issued[0].type).is_equal(Command.MOVE)
	manager.dispatch()
	var rally := production.get_rally()
	assert_str(String(rally["kind"])).is_equal(String(ProductionComponent.RALLY_POINT))
	assert_float((rally["position"] as Vector2).distance_to(Vector2(3, 6))).is_less(0.05)


func test_right_click_on_an_own_entity_sets_an_entity_rally() -> void:
	var production := _building(Vector3(-4, 0, 0))
	var mine := _body(Unit, Vector3(4, 0, 0))
	viewport.add_child(mine)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_select([production.owner.entity_id] as Array[int])
	var issued := manager.issue_at(camera.unproject_position(mine.global_position + Vector3(0, 0.5, 0)))
	assert_str(issued[0].type).is_equal(Command.FOLLOW)
	manager.dispatch()
	assert_dict(production.get_rally()).is_equal({"kind": ProductionComponent.RALLY_ENTITY,
		"position": Vector2(4, 0), "target": mine.entity_id})
	# The completion hands the entity rally to the spawner.
	var done: Array[Dictionary] = []
	production.production_completed.connect(func(_s: PackedScene, _e: Vector2, r: Dictionary) -> void: done.append(r))
	production.request(PackedScene.new(), 0.1)
	production.advance(0.1)
	assert_int(done[0]["target"]).is_equal(mine.entity_id)


func test_route_markers_draw_a_selected_producers_rally() -> void:
	var production := _building(Vector3(-4, 0, 0))
	await get_tree().physics_frame
	var id: int = production.owner.entity_id
	var presenter := RouteMarkers3D.new()
	viewport.add_child(presenter)
	production.rally_changed.connect(func(_r: Dictionary) -> void: presenter.markers.set_rally(id, production.rally_route()))
	production.set_rally_point(Vector2(2, 5))
	presenter.markers.refresh()
	assert_int(presenter.markers.marker_count()).override_failure_message("not selected: no rally drawn").is_equal(0)
	presenter.markers.set_selection([id] as Array[int])
	presenter.markers.refresh()
	assert_int(presenter.markers.marker_count()).is_equal(1)
	assert_vector(presenter.markers.routes[0]["start"]).is_equal(Vector2(-4, 0))
	assert_array(Array(presenter.markers.routes[0]["waypoints"])).is_equal([Vector2(2, 5)])
	assert_array(presenter.first_segment_starts()).is_equal([Vector2(-4, 0)])
	assert_array(presenter.label_texts()).is_equal(["1"])
	production.clear_rally()
	presenter.markers.refresh()
	assert_int(presenter.markers.marker_count()).is_equal(0)
