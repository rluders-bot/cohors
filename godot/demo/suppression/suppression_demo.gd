extends Node
## Suppression demo (#453): a blue firing line pins an advancing red group. Blue's projectiles carry
## `ProjectileData.suppression` and a near-miss radius but no damage: nobody is hurt, yet every shot and every
## near miss raises the suppression of the red units around it. Two thresholds hold status effects that the demo
## defines: "suppressed" halves a unit's speed, "pinned" stops it. The rightmost red unit is in cover, so the demo's
## hit multiplier halves what reaches it. Press space to cease fire: after the recovery delay the red group gets up
## and advances again. Fixed 30 Hz tick; same script for 2D and 3D, only `dimension` differs.

const TICK := 1.0 / 30.0
const FIRE_EVERY := 0.25
const RED_SPEED := 1.2
const BLUE := 0
const RED := 1

@export_enum("2D:2", "3D:3") var dimension := 2

var suppression := SuppressionBridge.new()
var simulation := ProjectileSimulationBridge.new()
var attributes := AttributeBridge.new()
var effects := StatusEffectBridge.new()
var presenter: ProjectilePresenter
var firing := true

var _blue: Array[int] = []
var _red: Array[int] = []
var _positions := {}  # entity id -> Vector3 in simulation space
var _markers := {}  # entity id -> Node
var _in_cover := 0
var _speed := -1
var _shot := ProjectileData.new()
var _scale := 1.0
var _origin := Vector3.ZERO
var _acc := 0.0
var _clock := 0.0
var _tick := 0
var _next_shot := 0.0
var _volley := 0
var _root: Node
var _label := Label.new()


func _ready() -> void:
	_root = Node3D.new() if dimension == 3 else Node2D.new()
	add_child(_root)
	if dimension == 3:
		var cam := Camera3D.new()
		add_child(cam)
		cam.position = Vector3(0, 16, 12)
		cam.rotation_degrees = Vector3(-55, 0, 0)
	else:
		_scale = 32.0
		_origin = Vector3(576, 0, 360)
	_configure_effects()
	suppression.recovery_delay = 1.5
	suppression.recovery_rate = 0.3
	suppression.add_threshold(&"suppressed", 0.35, 0.2, "suppressed_slow")
	suppression.add_threshold(&"pinned", 0.75, 0.5, "pinned_down")
	suppression.set_status_effects(effects)
	suppression.set_hit_multiplier(_cover_multiplier)
	suppression.threshold_entered.connect(_on_threshold_changed)
	suppression.threshold_exited.connect(_on_threshold_changed)
	simulation.set_suppression(suppression)
	_shot.motion = ProjectileData.Motion.TRAVELLING
	_shot.speed = 18.0 * _scale
	_shot.hit_radius = 0.3 * _scale
	_shot.damage = 0
	_shot.suppression = 0.1
	_shot.suppression_radius = 1.6 * _scale
	for i in 4:
		_blue.append(_spawn(EntityId.pack(1 + i, 1), BLUE, Vector3(-7, 0, -2.25 + i * 1.5), Color.CORNFLOWER_BLUE))
	for i in 4:
		_red.append(_spawn(EntityId.pack(10 + i, 1), RED, Vector3(7, 0, -2.25 + i * 1.5), Color(0.9, 0.3, 0.25)))
	_in_cover = _red[3]
	var factory := ProjectileAdapter3D.factory() if dimension == 3 else ProjectileAdapter2D.factory()
	presenter = ProjectilePresenter.new(simulation, factory, _root)
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_publish_positions()


func _exit_tree() -> void:
	if suppression.threshold_entered.is_connected(_on_threshold_changed):
		suppression.threshold_entered.disconnect(_on_threshold_changed)
	if suppression.threshold_exited.is_connected(_on_threshold_changed):
		suppression.threshold_exited.disconnect(_on_threshold_changed)
	if presenter != null:
		presenter.release()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		firing = not firing


func _process(delta: float) -> void:
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		step()
	presenter.sync(_acc / TICK)
	for id: int in _markers:
		_place(_markers[id], _positions[id])
	_label.text = _status()


## One fixed tick: blue fires, projectiles move and report, suppression recovers, red advances at the speed its
## status effects leave it.
func step() -> void:
	_clock += TICK
	_tick += 1
	effects.tick(_tick)
	if firing and _clock >= _next_shot:
		_next_shot = _clock + FIRE_EVERY
		var shooter := _blue[_volley % _blue.size()]
		var target := _red[(_volley * 3 + 1) % _red.size()]
		_volley += 1
		_shot.spawn(simulation, shooter, target, _positions[shooter], BLUE)
	simulation.step(TICK)
	presenter.flush_effects()
	suppression.step(TICK)
	var speeds := attributes.evaluate_batch(PackedInt64Array(_red), _speed)
	for i in _red.size():
		var id := _red[i]
		var p: Vector3 = _positions[id]
		p.x -= speeds[i] * TICK * _scale
		if p.x < _origin.x - 3.0 * _scale:
			p.x = _origin.x + 7.0 * _scale  # reached the blue line: back to the start
		_positions[id] = p
	_publish_positions()


func _configure_effects() -> void:
	attributes.configure([{"id": 0, "key": "speed", "default": RED_SPEED, "min": 0.0, "max": 10.0}])
	_speed = attributes.get_attribute_id("speed")
	effects.configure(attributes)
	# What suppression means is the game's call: here, slower, then not moving at all.
	effects.register_effect(_effect("suppressed_slow", 0.5))
	effects.register_effect(_effect("pinned_down", 0.0))


func _effect(id: String, speed_factor: float) -> StatusEffectData:
	var data := StatusEffectData.new()
	data.Id = id
	data.Stacking = "reject"
	data.DurationTicks = 0  # held until suppression removes it
	data.Modifiers = [{"attribute": "speed", "op": 1, "value": speed_factor}] as Array[Dictionary]
	return data


func _spawn(id: int, team: int, ground: Vector3, color: Color) -> int:
	_positions[id] = _origin + ground * _scale
	_markers[id] = _marker(color)
	if team == RED:
		suppression.track(id, RED, 1.0)
		attributes.set_base_batch(PackedInt64Array([id]), _speed, PackedFloat32Array([RED_SPEED]))
	return id


func _publish_positions() -> void:
	var ids := PackedInt64Array(_red)
	var points := PackedVector3Array()
	for id in _red:
		points.append(_positions[id])
	simulation.set_targets(ids, points, PackedInt32Array())
	suppression.set_positions(ids, points)


## The demo's cover rule (the per-hit multiplier): the unit in cover takes half.
func _cover_multiplier(entity: int, _source: int, _impact: Vector3) -> float:
	return 0.5 if entity == _in_cover else 1.0


func _on_threshold_changed(entity: int, _threshold: StringName) -> void:
	var states := suppression.get_thresholds(entity)
	var color := Color(0.9, 0.3, 0.25)
	if states.has(&"pinned"):
		color = Color(1.0, 0.85, 0.2)
	elif states.has(&"suppressed"):
		color = Color(1.0, 0.55, 0.15)
	_set_color(_markers[entity], color)


func _status() -> String:
	var parts: PackedStringArray = []
	for id in _red:
		var states := suppression.get_thresholds(id)
		var state := "pinned" if states.has(&"pinned") else ("suppressed" if states.has(&"suppressed") else "advancing")
		parts.append("%3d%% %s%s" % [roundi(suppression.get_suppression(id) * 100.0), state, " (cover)" if id == _in_cover else ""])
	return "%s  (space: %s)\n%s" % ["blue firing" if firing else "cease fire", "cease fire" if firing else "open fire",
		"\n".join(parts)]


func _marker(color: Color) -> Node:
	if dimension == 3:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.6
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material_override = material
		mesh.mesh = box
		_root.add_child(mesh)
		return mesh
	var square := Polygon2D.new()
	square.polygon = PackedVector2Array([Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8)])
	square.color = color
	_root.add_child(square)
	return square


func _set_color(marker: Node, color: Color) -> void:
	if marker is MeshInstance3D:
		((marker as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = color
	else:
		(marker as Polygon2D).color = color


# Simulation space to the scene: 3D as is; 2D maps (x, z) to the screen.
func _place(marker: Node, at: Vector3) -> void:
	if marker is Node3D:
		(marker as Node3D).position = at
	else:
		(marker as Node2D).position = Vector2(at.x, at.z)
