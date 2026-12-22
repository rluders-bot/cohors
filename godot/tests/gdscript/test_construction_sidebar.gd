extends GdUnitTestSuite
## #14: the Command & Conquer style ConstructionSidebar. Queue -> progress -> ready -> ghost preview -> place or
## cancel, through the sidebar's public methods (and one pass through real input events). Placement goes through
## a ConstructionBridge over a cell adapter; no pixels are checked.

const PlacementWorld := preload("res://demo/construction/demo_placement_world.gd")
const YARD := 3 | (1 << 32) # packed EntityId(index 3, generation 1)

var bridge: ConstructionBridge
var world: PlacementWorld
var sidebar: ConstructionSidebar
var tower: BuildingDefinition
var barracks: BuildingDefinition
var completed_sites: Array[Dictionary] = []


func before_test() -> void:
	tower = _definition("tower", Vector2(1, 1), 30)     # 3 s at 10 work/s
	barracks = _definition("barracks", Vector2(2, 2), 40) # 4 s
	world = PlacementWorld.new(Vector2i(10, 10))
	bridge = ConstructionBridge.new()
	bridge.configure(world)
	completed_sites.clear()
	bridge.site_completed.connect(func(site: Dictionary) -> void: completed_sites.append(site))
	sidebar = auto_free(ConstructionSidebar.new())
	sidebar.auto_advance = false
	sidebar.max_queue_size = 3
	add_child(sidebar)
	assert_bool(sidebar.configure(bridge, YARD, [tower, barracks])).is_true()


func _definition(key: String, size: Vector2, work: int) -> BuildingDefinition:
	var d := BuildingDefinition.new()
	d.DefinitionKey = key
	d.Size = size
	d.RequiredWork = work
	return d


func _make_ready(definition: BuildingDefinition) -> void:
	assert_bool(sidebar.queue_building(definition)).is_true()
	sidebar.advance(definition.RequiredWork / sidebar.work_per_second)
	assert_int(sidebar.get_status(definition).ready).is_equal(1)


func test_queue_progress_and_ready() -> void:
	var events: Array[String] = []
	sidebar.build_queued.connect(func(d: BuildingDefinition) -> void: events.append("queued " + d.DefinitionKey))
	sidebar.build_started.connect(func(d: BuildingDefinition) -> void: events.append("started " + d.DefinitionKey))
	sidebar.build_ready.connect(func(d: BuildingDefinition) -> void: events.append("ready " + d.DefinitionKey))
	assert_bool(sidebar.press(tower)).is_true() # nothing ready: a click queues
	sidebar.advance(1.5)
	var status := sidebar.get_status(tower)
	assert_int(status.queued).is_equal(1)
	assert_bool(status.building).is_true()
	assert_float(status.progress).is_equal_approx(0.5, 0.0001)
	assert_int(status.ready).is_equal(0)
	sidebar.advance(1.5)
	status = sidebar.get_status(tower)
	assert_int(status.queued).is_equal(0)
	assert_int(status.ready).is_equal(1)
	assert_array(events).contains_exactly(["queued tower", "started tower", "ready tower"])


func test_queue_holds_while_a_building_is_ready() -> void:
	_make_ready(tower)
	assert_bool(sidebar.queue_building(barracks)).is_true()
	sidebar.advance(10.0)
	assert_float(sidebar.get_status(barracks).progress).is_equal(0.0) # C&C: place the ready one first
	assert_bool(sidebar.press(tower)).is_true()
	sidebar.move_placement(Vector2(0.5, 0.5))
	assert_bool(sidebar.confirm_placement().accepted).is_true()
	sidebar.advance(2.0)
	assert_float(sidebar.get_status(barracks).progress).is_equal_approx(0.5, 0.0001)


func test_idle_advance_does_not_rewrite_the_rows() -> void:
	# #309: advance() runs every physics frame; with nothing building it must leave the labels and bars alone.
	var button: Button = sidebar._rows[tower].button
	var bar: ProgressBar = sidebar._rows[tower].bar
	button.text = "untouched"
	bar.value = 0.25
	for i in 5:
		sidebar.advance(0.1)
	assert_str(button.text).is_equal("untouched")
	assert_float(bar.value).is_equal(0.25)
	# Holding on a ready building is idle too.
	_make_ready(tower)
	button.text = "untouched"
	sidebar.advance(0.1)
	assert_str(button.text).is_equal("untouched")


func test_advance_redraws_the_building_in_progress() -> void:
	sidebar.queue_building(barracks)
	var button: Button = sidebar._rows[barracks].button
	sidebar.advance(1.0)
	assert_str(button.text).is_equal("Barracks  25%")
	assert_float(sidebar._rows[barracks].bar.value).is_equal_approx(0.25, 0.0001)
	sidebar.advance(3.0)
	assert_str(button.text).is_equal("Barracks  READY")
	assert_float(sidebar._rows[barracks].bar.value).is_equal(1.0)


func test_full_queue_and_unlisted_building_are_rejected() -> void:
	for i in 3:
		assert_bool(sidebar.queue_building(tower)).is_true()
	assert_bool(sidebar.queue_building(tower)).is_false()
	assert_int(sidebar.get_status(tower).queued).is_equal(3)
	assert_bool(sidebar.queue_building(_definition("wall", Vector2.ONE, 5))).is_false()


func test_configure_needs_a_bridge_and_a_valid_producer() -> void:
	var other: ConstructionSidebar = auto_free(ConstructionSidebar.new())
	assert_bool(other.configure(null, YARD, [tower])).is_false()
	assert_bool(other.configure(bridge, EntityId.INVALID, [tower])).is_false()
	assert_bool(other.is_configured()).is_false()
	assert_bool(other.queue_building(tower)).is_false()


func test_right_click_cancels_last_queued_then_drops_ready() -> void:
	var cancelled: Array[String] = []
	sidebar.build_cancelled.connect(func(d: BuildingDefinition) -> void: cancelled.append(d.DefinitionKey))
	_make_ready(tower)
	sidebar.queue_building(tower)
	sidebar.queue_building(barracks)
	assert_bool(sidebar.cancel_building(tower)).is_true() # the queued tower, not the ready one
	assert_int(sidebar.get_status(tower).queued).is_equal(0)
	assert_int(sidebar.get_status(tower).ready).is_equal(1)
	assert_int(sidebar.get_status(barracks).queued).is_equal(1)
	sidebar.begin_placement(tower)
	assert_bool(sidebar.cancel_building(tower)).is_true() # now the ready one, ending its placement
	assert_bool(sidebar.is_placing()).is_false()
	assert_int(sidebar.get_status(tower).ready).is_equal(0)
	assert_bool(sidebar.cancel_building(tower)).is_false()
	assert_array(cancelled).contains_exactly(["tower", "tower"])


func test_ghost_preview_reports_validity_and_changes_nothing() -> void:
	_make_ready(barracks)
	var updates: Array[bool] = []
	sidebar.placement_updated.connect(func(_d: BuildingDefinition, _p: Vector2, _r: float, result: Dictionary) -> void:
		updates.append(result.accepted))
	assert_bool(sidebar.press(barracks)).is_true() # ready: a click starts placing
	assert_bool(sidebar.is_placing()).is_true()
	assert_object(sidebar.get_placing()).is_same(barracks)
	assert_bool(sidebar.move_placement(Vector2(3, 3)).accepted).is_true()
	assert_str(sidebar.move_placement(Vector2(0, 0)).reason).is_equal("OutOfBounds")
	assert_bool(sidebar.rotate_placement(PI / 2.0).accepted).is_false()
	assert_array(updates).contains_exactly([true, false, false])
	assert_int(world.get_revision()).is_equal(0)
	assert_int(bridge.get_active_site_count()).is_equal(0)


func test_confirm_places_a_completed_building() -> void:
	_make_ready(barracks)
	var placed: Array[Dictionary] = []
	sidebar.building_placed.connect(func(_d: BuildingDefinition, site: Dictionary) -> void: placed.append(site))
	sidebar.begin_placement(barracks)
	sidebar.move_placement(Vector2(3, 3))
	var result := sidebar.confirm_placement()
	assert_bool(result.accepted).is_true()
	assert_bool(sidebar.is_placing()).is_false()
	assert_int(sidebar.get_status(barracks).ready).is_equal(0)
	assert_int(placed.size()).is_equal(1)
	# The host's site_completed handler saw the same site: it spawns the building and owns the token.
	assert_int(completed_sites.size()).is_equal(1)
	assert_int(placed[0].id).is_equal(result.site)
	assert_str(placed[0].state).is_equal("Completed")
	assert_int(placed[0].owner).is_equal(EntityId.INVALID)
	assert_bool(world.is_reserved(placed[0].reservation)).is_true()
	assert_int(world.occupied_cells()).is_equal(4)
	assert_int(bridge.get_active_site_count()).is_equal(0)


func test_rejected_confirm_keeps_placing_and_the_building() -> void:
	_make_ready(tower)
	sidebar.begin_placement(tower)
	sidebar.move_placement(Vector2(0.5, 0.5))
	sidebar.confirm_placement()
	_make_ready(tower)
	sidebar.begin_placement(tower)
	sidebar.move_placement(Vector2(0.5, 0.5))
	var result := sidebar.confirm_placement() # same cell: occupied by the first tower
	assert_bool(result.accepted).is_false()
	assert_str(result.reason).is_equal("Occupied")
	assert_bool(sidebar.is_placing()).is_true()
	assert_int(sidebar.get_status(tower).ready).is_equal(1)
	assert_str(sidebar.get_placement_result().reason).is_equal("Occupied")
	sidebar.move_placement(Vector2(1.5, 0.5))
	assert_bool(sidebar.confirm_placement().accepted).is_true()
	assert_int(completed_sites.size()).is_equal(2)


func test_cancel_placement_returns_the_building_to_ready() -> void:
	_make_ready(tower)
	var cancelled: Array[String] = []
	sidebar.placement_cancelled.connect(func(d: BuildingDefinition) -> void: cancelled.append(d.DefinitionKey))
	sidebar.begin_placement(tower)
	sidebar.move_placement(Vector2(2.5, 2.5))
	sidebar.cancel_placement()
	assert_bool(sidebar.is_placing()).is_false()
	assert_int(sidebar.get_status(tower).ready).is_equal(1) # nothing lost
	assert_array(cancelled).contains_exactly(["tower"])
	assert_int(world.occupied_cells()).is_equal(0)
	assert_bool(sidebar.confirm_placement().is_empty()).is_true() # not placing: no commit
	assert_bool(sidebar.press(tower)).is_true()
	sidebar.move_placement(Vector2(2.5, 2.5))
	assert_bool(sidebar.confirm_placement().accepted).is_true()


func test_a_listener_that_cancels_the_site_keeps_the_building_ready() -> void:
	_make_ready(tower)
	bridge.site_started.connect(func(site: Dictionary) -> void: bridge.cancel(site.id, "host said no"))
	sidebar.begin_placement(tower)
	sidebar.move_placement(Vector2(0.5, 0.5))
	sidebar.confirm_placement()
	assert_bool(sidebar.is_placing()).is_true()
	assert_int(sidebar.get_status(tower).ready).is_equal(1)
	assert_int(completed_sites.size()).is_equal(0)
	assert_int(world.occupied_cells()).is_equal(0)


func test_mouse_and_keys_drive_the_same_placement() -> void:
	# Screen -> ground: 50 pixels a cell, starting well right of the sidebar so the GUI never takes the event.
	sidebar.screen_to_ground = func(screen: Vector2, _d: BuildingDefinition) -> Vector2:
		return ((screen - Vector2(400, 0)) / 50.0).floor() + Vector2(0.5, 0.5)
	_make_ready(tower)
	sidebar.press(tower)
	_mouse_move(Vector2(575, 75)) # cell (3, 1)
	assert_bool(sidebar.get_placement_result().accepted).is_true()
	_key(KEY_E)
	_key(KEY_ESCAPE)
	assert_bool(sidebar.is_placing()).is_false()
	sidebar.press(tower)
	_click(MOUSE_BUTTON_RIGHT, Vector2(575, 75))
	assert_bool(sidebar.is_placing()).is_false()
	assert_int(sidebar.get_status(tower).ready).is_equal(1)
	sidebar.press(tower)
	_click(MOUSE_BUTTON_LEFT, Vector2(575, 75))
	assert_bool(sidebar.is_placing()).is_false()
	assert_int(completed_sites.size()).is_equal(1)
	assert_vector(completed_sites[0].position).is_equal(Vector2(3.5, 1.5))


func _mouse_move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	get_viewport().push_input(e)


func _click(button: MouseButton, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = at
	e.global_position = at
	get_viewport().push_input(e)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	get_viewport().push_input(e)
