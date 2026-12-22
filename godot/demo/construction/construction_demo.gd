extends Node
## Construction demo (M8-04): building placement and construction sites through ConstructionBridge. The
## scenario runs by itself at 10 ticks per second:
##   1. preview a barracks on the river (rejected by the demo's "dry_ground" rule) and on dry land (accepted);
##   2. commit the dry-land barracks pinned to the revision its preview saw;
##   3. commit two towers in one batch, one overlapping the barracks: the lower request id wins;
##   4. commit a second barracks and cancel it at tick 15: its cells are released;
##   5. two builders add work to the first barracks in one batch per tick; the tower builds itself (passive work);
##   6. on completion THIS SCRIPT (the host, not Cohors) spawns the building and binds it to the token.
## Same script for 2D and 3D; only `dimension` differs (3D maps the ground plane to XZ). R restarts.

const TICK := 0.1
const WORLD_SIZE := Vector2i(12, 8)
const RIVER_X := 6
const CANCEL_TICK := 15
const BUILDERS := [1 | (1 << 32), 2 | (1 << 32)] # packed EntityIds; who builds where is the game's policy
const BARRACKS: BuildingDefinition = preload("res://demo/construction/barracks.tres")
const TOWER: BuildingDefinition = preload("res://demo/construction/tower.tres")
const PlacementWorld := preload("res://demo/construction/demo_placement_world.gd")

@export_enum("2D:2", "3D:3") var dimension := 2

var bridge: ConstructionBridge
var world: PlacementWorld
## Buildings the host spawned, by reservation token: the host owns that occupancy now.
var buildings := {}
var log_lines: Array[String] = []
var tick := 0
var _site_nodes := {} # site id -> marker
var _worked_site := 0
var _cancel_site := 0
var _acc := 0.0
var _scale := 1.0
var _origin := Vector2.ZERO
var _root: Node
var _label := Label.new()


func _ready() -> void:
	if dimension == 3:
		var cam := Camera3D.new()
		add_child(cam)
		cam.position = Vector3(WORLD_SIZE.x / 2.0, 11, WORLD_SIZE.y + 4)
		cam.rotation_degrees = Vector3(-60, 0, 0)
	else:
		_scale = 48.0
		_origin = Vector2(520, 60) # the log sits on the left
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	start()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_R:
		start()


## (Re)builds the world, the bridge and the scripted placements.
func start() -> void:
	if _root != null:
		_root.queue_free()
	_root = Node3D.new() if dimension == 3 else Node2D.new()
	add_child(_root)
	buildings.clear()
	_site_nodes.clear()
	log_lines.clear()
	tick = 0
	_acc = 0.0
	world = PlacementWorld.new(WORLD_SIZE)
	bridge = ConstructionBridge.new()
	bridge.configure(world)
	bridge.add_constraint("dry_ground", _dry_ground)
	bridge.site_placed.connect(_on_placed)
	bridge.site_started.connect(func(site: Dictionary) -> void: _log("site %d started" % site.id))
	bridge.site_completed.connect(_on_completed)
	bridge.site_cancelled.connect(_on_ended)
	bridge.site_failed.connect(_on_ended)
	_draw_ground()

	var wet := bridge.preview(_request(BARRACKS, 1, Vector2(RIVER_X, 2)))
	_log("preview barracks on the river: %s" % _verdict(wet))
	var dry := bridge.preview(_request(BARRACKS, 1, Vector2(3, 3)))
	_log("preview barracks on dry land: %s (revision %d)" % [_verdict(dry), dry.world_revision])
	var committed := bridge.commit(_request(BARRACKS, 1, Vector2(3, 3), {"expected_revision": dry.world_revision}))
	_worked_site = committed.site
	var towers := bridge.commit_batch([
		_request(TOWER, 3, Vector2(3.5, 3.5)), # overlaps the barracks
		_request(TOWER, 2, Vector2(9.5, 1.5)),
	])
	for result in towers:
		_log("tower batch: %s" % _verdict(result))
	_cancel_site = bridge.commit(_request(BARRACKS, 4, Vector2(9, 6))).site
	_refresh()


## The demo's terrain rule: no footprint cell may be in the river. Pure: it only reads.
func _dry_ground(_request: Dictionary, outline: PackedVector2Array) -> String:
	for cell in world.cover(outline):
		if cell.x == RIVER_X:
			return "covers the river"
	return ""


func _request(definition: BuildingDefinition, id: int, position: Vector2, extra := {}) -> Dictionary:
	var request := {"definition": definition, "request_id": id, "position": position}
	request.merge(extra, true)
	return request


func _process(delta: float) -> void:
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		step_tick()


## One fixed tick: the builders' work as one batch, then the passive work.
func step_tick() -> void:
	if _worked_site != 0 and not bridge.get_site(_worked_site).is_empty():
		var sites := PackedInt64Array()
		var amounts := PackedInt64Array()
		for b in BUILDERS:
			sites.append(_worked_site)
			amounts.append(1)
		bridge.contribute_batch(sites, PackedInt64Array(BUILDERS), amounts, tick)
	if tick == CANCEL_TICK and _cancel_site != 0:
		bridge.cancel(_cancel_site, "player cancelled")
	bridge.step()
	tick += 1
	_refresh()


func _on_placed(site: Dictionary) -> void:
	_log("site %d placed: %s, token %d" % [site.id, site.definition_key, site.reservation])
	_site_nodes[site.id] = _make_box(site, Color(1.0, 0.85, 0.2, 0.6), 0.2)


## The completion handoff: Cohors reports, the host spawns and binds the building to the reservation token.
func _on_completed(site: Dictionary) -> void:
	_drop_marker(site.id)
	buildings[site.reservation] = _make_box(site, Color.SEA_GREEN, 1.0)
	_log("site %d completed: host spawned a %s on token %d" % [site.id, site.definition_key, site.reservation])


func _on_ended(site: Dictionary, detail: String, released: bool) -> void:
	_drop_marker(site.id)
	_log("site %d %s (%s), reservation released: %s, cells occupied: %d" % [
		site.id, site.state.to_lower(), detail, released, world.occupied_cells()])


func _drop_marker(id: int) -> void:
	if _site_nodes.has(id):
		_site_nodes[id].queue_free()
		_site_nodes.erase(id)


func _refresh() -> void:
	var lines: Array[String] = ["tick %d  revision %d  active sites %d  buildings %d  (R restarts)" % [
		tick, world.get_revision(), bridge.get_active_site_count(), buildings.size()]]
	for id in _site_nodes:
		var site := bridge.get_site(id)
		if site.is_empty():
			continue
		lines.append("site %d %s %s %d/%d" % [id, site.definition_key, site.state, site.completed_work, site.required_work])
		_grow(_site_nodes[id], site.progress)
	lines.append_array(log_lines)
	_label.text = "\n".join(lines)


func _log(line: String) -> void:
	log_lines.append(line)
	if log_lines.size() > 16:
		log_lines.pop_front()


func _verdict(result: Dictionary) -> String:
	if result.accepted:
		return "accepted" + (" as site %d" % result.site if result.site != 0 else "")
	var reasons := (result.violations as Array).map(func(v: Dictionary) -> String:
		return "%s%s %s" % [v.reason, "" if v.source.is_empty() else " (" + v.source + ")", v.detail])
	return "rejected: " + ", ".join(reasons)


func _draw_ground() -> void:
	for x in WORLD_SIZE.x:
		for y in WORLD_SIZE.y:
			var color := Color(0.2, 0.4, 0.9) if x == RIVER_X else Color(0.3, 0.3, 0.3) if (x + y) % 2 == 0 else Color(0.35, 0.35, 0.35)
			_make_rect(Vector2(x + 0.5, y + 0.5), Vector2.ONE, color, 0.02)


func _make_box(site: Dictionary, color: Color, height: float) -> Node:
	var definition := BARRACKS if site.definition_key == "barracks" else TOWER
	return _make_rect(site.position, definition.Size, color, height)


## A marker on the ground plane: a ColorRect in 2D, an unshaded box in 3D (ground (x, y) -> (x, 0, y)).
func _make_rect(center: Vector2, size: Vector2, color: Color, height: float) -> Node:
	if dimension == 3:
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size.x * 0.95, height, size.y * 0.95)
		m.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # no light in this scene
		if color.a < 1.0:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.material_override = mat
		m.position = Vector3(center.x, height / 2.0, center.y)
		_root.add_child(m)
		return m
	var r := ColorRect.new()
	r.color = color
	r.size = size * _scale * 0.95
	r.position = _origin + center * _scale - r.size / 2.0
	_root.add_child(r)
	return r


## Shows a site's progress: a taller box in 3D, a more opaque rectangle in 2D.
func _grow(marker: Node, progress: float) -> void:
	if marker is MeshInstance3D:
		var box: BoxMesh = marker.mesh
		box.size.y = 0.2 + progress
		marker.position.y = box.size.y / 2.0
	elif marker is ColorRect:
		marker.color.a = 0.4 + 0.6 * progress
