extends Node
## Control-point demo (M11-02): a sample objective mode built on ControlPointsBridge. Three points (A, B, C)
## are anchored to neutral flag entities; blue and red squads walk a scripted route between them. Each
## 30 Hz tick the demo (the host) gathers presence by distance and hands it to the bridge in one batch;
## captures and neutralizations are committed to the flags' owner through the OwnershipService.
##
## The sample mode ("hold the line") is demo code, not framework: each team scores one point per second
## for every control point it owns, and the event log shows the transitions the bridge reports. Space
## locks or unlocks point B. Same script for 2D and 3D; only `dimension` differs.

const TICK := 1.0 / 30.0
const TICKS_PER_SECOND := 30
const SPEED := 3.0
const LEG_TICKS := 240
const POLICY := {
	"capture_threshold": 60, "capture_rate": 1, "neutralize_rate": 2, "decay_rate": 1,
	"min_presence": 1, "rate_per_extra_unit": 1, "max_counted_units": 3, "radius": 1.5,
}
const POINTS := {1: Vector2(2, 5), 2: Vector2(5, 5), 3: Vector2(8, 5)}
const POINT_NAMES := {1: "A", 2: "B", 3: "C"}
const TEAM_COLORS := {-1: Color.GRAY, 0: Color.CORNFLOWER_BLUE, 1: Color.INDIAN_RED}
## Each squad's route, one point per leg; legs advance together every LEG_TICKS.
const ROUTES := {0: [1, 2, 2, 3, 1], 1: [3, 2, 3, 1, 3]}
const SQUAD_SIZE := 3

@export_enum("2D:2", "3D:3") var dimension := 2

var points := ControlPointsBridge.new()
var registry := EntityRegistry.new()
var service: OwnershipService
var tick := 0
var scores := {0: 0, 1: 0}
var log_lines: Array[String] = []

var _units: Array[Dictionary] = []  # {entity, team, pos, offset, marker}
var _point_markers := {}
var _root: Node
var _scale := 1.0
var _origin := Vector3.ZERO
var _acc := 0.0
var _b_locked := false
var _label := Label.new()


func _ready() -> void:
	add_child(registry)
	service = OwnershipService.new(registry)
	points.configure(service)
	_root = Node3D.new() if dimension == 3 else Node2D.new()
	add_child(_root)
	if dimension == 3:
		var cam := Camera3D.new()
		add_child(cam)
		cam.position = Vector3(5, 12, 12)
		cam.rotation_degrees = Vector3(-50, 0, 0)
	else:
		_scale = 60.0
		_origin = Vector3(60, 0, 0)
	for id: int in POINTS:
		var flag := _spawn_entity(Ownership.NEUTRAL)
		points.add_point(id, POLICY, POINTS[id], flag.entity_id)
		_point_markers[id] = _make_marker(POINTS[id], Color.GRAY, 0.8)
	for team: int in ROUTES:
		for i in SQUAD_SIZE:
			var start: Vector2 = POINTS[ROUTES[team][0]]
			var offset := Vector2((i - 1) * 0.4, 0.6 if team == 0 else -0.6)
			_units.append({
				"entity": _spawn_entity(team), "team": team, "pos": start + offset, "offset": offset,
				"marker": _make_marker(start + offset, TEAM_COLORS[team], 0.3),
			})
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_b_locked = not _b_locked
		points.set_locked(2, _b_locked, tick)


func _process(delta: float) -> void:
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		step()
	_refresh()


## One simulation tick: move squads, gather presence, evaluate, consume events, score.
func step() -> void:
	tick += 1
	service.tick = tick
	_move_units()
	var ids := PackedInt32Array()
	var entities := PackedInt64Array()
	var teams := PackedInt32Array()
	# Host-side presence adapter: a distance check per point (a game would use its spatial query).
	for id: int in POINTS:
		var radius: float = points.get_radius(id)
		for unit in _units:
			if (unit["pos"] as Vector2).distance_to(POINTS[id]) <= radius:
				ids.append(id)
				entities.append((unit["entity"] as BaseEntity).entity_id)
				teams.append(unit["team"])
	points.evaluate(tick, ids, entities, teams)
	for event in points.drain_events():
		_log(event)
	if tick % TICKS_PER_SECOND == 0:
		for id: int in POINTS:
			var owner: int = points.get_owner(id)
			if scores.has(owner):
				scores[owner] += 1


func _move_units() -> void:
	var leg := tick / LEG_TICKS
	for unit in _units:
		var route: Array = ROUTES[unit["team"]]
		var target: Vector2 = POINTS[route[leg % route.size()]] + (unit["offset"] as Vector2)
		unit["pos"] = (unit["pos"] as Vector2).move_toward(target, SPEED * TICK)


func _log(event: Dictionary) -> void:
	var name: String = POINT_NAMES.get(event["point"], "?")
	var line := ""
	match event["type"]:
		"captured":
			line = "%s captured by team %d" % [name, event["team"]]
		"neutralized":
			line = "%s neutralized (was team %d)" % [name, event["previous_owner"]]
		"transfer_rejected":
			line = "%s transfer refused: %s" % [name, event["reason"]]
		_:
			return
	log_lines.append("t%d %s" % [event["tick"], line])
	if log_lines.size() > 6:
		log_lines.pop_front()


func _refresh() -> void:
	var states := ["neutral", "owned", "contested", "locked", "disabled"]
	var rows: Array[String] = []
	for id: int in POINTS:
		var owner: int = points.get_owner(id)
		var state: int = points.get_state(id)
		var color: Color = Color.GOLD if state == 2 else TEAM_COLORS.get(owner, Color.GRAY)
		_set_color(_point_markers[id], color)
		rows.append("%s: %s owner %d progress %d/%d (team %d)" % [POINT_NAMES[id], states[state], owner,
			points.get_progress(id), POLICY["capture_threshold"], points.get_capturer(id)])
	for unit in _units:
		_place(unit["marker"], unit["pos"], 0.3)
	_label.text = "Hold the line: 1 score per owned point per second. Space: lock B.\nscore blue %d  red %d\n%s\n%s" % [
		scores[0], scores[1], "\n".join(rows), "\n".join(log_lines)]


func _spawn_entity(team: int) -> BaseEntity:
	var node := Node3D.new()
	node.set_script(BaseEntity)
	var entity := node as Node as BaseEntity
	entity.team = team
	registry.add_child(node)
	return entity


func _make_marker(plane: Vector2, color: Color, size: float) -> Node:
	var marker: Node
	if dimension == 3:
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * size
		m.mesh = box
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # no light in this scene
		m.material_override = mat
		marker = m
	else:
		var r := ColorRect.new()
		r.size = Vector2.ONE * size * _scale
		marker = r
	_root.add_child(marker)
	_set_color(marker, color)
	_place(marker, plane, size)
	return marker


func _place(marker: Node, plane: Vector2, size: float) -> void:
	if marker is MeshInstance3D:
		(marker as MeshInstance3D).position = Vector3(plane.x, size / 2.0, plane.y)
	else:
		var r := marker as ColorRect
		r.position = Vector2(_origin.x + plane.x * _scale, _origin.y + plane.y * _scale) - r.size / 2.0


func _set_color(marker: Node, color: Color) -> void:
	if marker is MeshInstance3D:
		((marker as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = color
	else:
		(marker as ColorRect).color = color
