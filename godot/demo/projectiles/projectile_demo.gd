extends Node
## Projectile demo (M6-03, #353): a shooter fires an instant, a travelling and an arcing projectile at a
## moving ground target, and a travelling and an arcing one at an aircraft circling at altitude. The
## simulation (ProjectileSimulationBridge) resolves hits in 3D at a fixed 30 Hz: shots climb to the
## aircraft and arcs come down at its height. The visuals only follow the simulated position, and damage
## reaches each target through one sink callable, the same in 2D and 3D. The two scenes differ only in
## `dimension`; in 2D, height lifts a visual up the screen.

const TICK := 1.0 / 30.0
const VOLLEY_EVERY := 1.5
const AIRCRAFT_HEIGHT := 4.0

@export_enum("2D:2", "3D:3") var dimension := 2

var presenter: ProjectilePresenter
var simulation := ProjectileSimulationBridge.new()
var health := {}  # target id -> health

var _shooter := EntityId.pack(1, 1)
var _target := EntityId.pack(2, 1)
var _aircraft := EntityId.pack(3, 1)
var _target_pos := Vector3.ZERO
var _aircraft_pos := Vector3.ZERO
var _markers := {}  # target id -> Node2D or Node3D
var _origin := Vector3.ZERO
var _scale := 1.0
var _acc := 0.0
var _clock := 0.0
var _next_volley := 0.0
var _root: Node
var _label := Label.new()
var _data: Array[ProjectileData] = []


func _ready() -> void:
	_root = Node3D.new() if dimension == 3 else Node2D.new()
	add_child(_root)
	if dimension == 3:
		var cam := Camera3D.new()
		add_child(cam)
		cam.position = Vector3(0, 14, 10)
		cam.rotation_degrees = Vector3(-55, 0, 0)
		_scale = 1.0
	else:
		_origin = Vector3(576, 0, 324)
		_scale = 20.0
	var factory := ProjectileAdapter3D.factory() if dimension == 3 else ProjectileAdapter2D.factory()
	presenter = ProjectilePresenter.new(simulation, factory, _root)
	simulation.set_damage_sink(_apply_damage)
	health = {_target: 100, _aircraft: 100}
	_markers = {_target: _marker(Color(0.9, 0.4, 0.3)), _aircraft: _marker(Color(0.4, 0.7, 1.0))}
	for m in [ProjectileData.Motion.INSTANT, ProjectileData.Motion.TRAVELLING, ProjectileData.Motion.ARCING]:
		var d := ProjectileData.new()
		d.motion = m
		d.speed = 6.0 * _scale
		d.hit_radius = 0.4 * _scale
		d.arc_height = 3.0 * _scale
		d.damage = 3
		_data.append(d)
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_move_target()


func _process(delta: float) -> void:
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		_tick()
	presenter.sync(_acc / TICK)
	for id: int in _markers:
		_place(_markers[id], _target_pos if id == _target else _aircraft_pos)
	_label.text = "ground target %d  aircraft %d  in flight %d" % [health[_target], health[_aircraft], simulation.count]


func _exit_tree() -> void:
	if presenter != null:
		presenter.release()


func _tick() -> void:
	_clock += TICK
	_move_target()
	if _clock >= _next_volley:
		_next_volley = _clock + VOLLEY_EVERY
		var start := _origin + Vector3(-6, 0, 0) * _scale
		for d in _data:
			d.spawn(simulation, _shooter, _target, start)
			if d.motion != ProjectileData.Motion.INSTANT:
				d.spawn(simulation, _shooter, _aircraft, start)
	simulation.step(TICK)
	presenter.flush_effects()


func _move_target() -> void:
	_target_pos = _origin + Vector3(6.0, 0.0, sin(_clock) * 3.0) * _scale
	_aircraft_pos = _origin + Vector3(cos(_clock * 0.7) * 3.0, AIRCRAFT_HEIGHT, sin(_clock * 0.7) * 3.0 - 2.0) * _scale
	simulation.set_targets(PackedInt64Array([_target, _aircraft]), PackedVector3Array([_target_pos, _aircraft_pos]),
		PackedInt32Array([TargetLayers.GROUND, TargetLayers.AIR]))


# A plain marker for a target; projectiles are drawn by the presenter.
func _marker(color: Color) -> Node:
	if dimension == 3:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.5
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		box.material = material
		mesh.mesh = box
		_root.add_child(mesh)
		return mesh
	var square := Polygon2D.new()
	square.polygon = PackedVector2Array([Vector2(-6, -6), Vector2(6, -6), Vector2(6, 6), Vector2(-6, 6)])
	square.color = color
	_root.add_child(square)
	return square


# Simulation space to the scene: 3D as is; 2D maps (x, z) to the screen and lifts by the height.
func _place(marker: Node, at: Vector3) -> void:
	if marker is Node3D:
		(marker as Node3D).position = at
	else:
		(marker as Node2D).position = Vector2(at.x, at.z - at.y)


# The only place damage happens: the demo's stand-in for a DamageableComponent.
func _apply_damage(target_id: int, amount: int, _source: int, _damage_type: StringName) -> int:
	var applied := mini(amount, int(health[target_id]))
	health[target_id] -= applied
	if health[target_id] == 0:
		health[target_id] = 100
	return applied
