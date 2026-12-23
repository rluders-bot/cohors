extends Node
## Projectile demo (M6-03): a shooter fires an instant, a travelling and an arcing projectile at a
## moving target. The simulation (ProjectileSimulationBridge) resolves hits at a fixed 30 Hz; the
## visuals only follow it, and damage reaches the "target" through one sink callable, the same in 2D
## and 3D. The two scenes differ only in `dimension`.

const TICK := 1.0 / 30.0
const VOLLEY_EVERY := 1.5

@export_enum("2D:2", "3D:3") var dimension := 2

var presenter: ProjectilePresenter
var simulation := ProjectileSimulationBridge.new()
var health := 100

var _shooter := EntityId.pack(1, 1)
var _target := EntityId.pack(2, 1)
var _target_pos := Vector3.ZERO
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
	_label.text = "target health %d  in flight %d" % [health, simulation.count]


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
	simulation.step(TICK)
	presenter.flush_effects()


func _move_target() -> void:
	_target_pos = _origin + Vector3(6.0, 0.0, sin(_clock) * 3.0) * _scale
	simulation.set_targets(PackedInt64Array([_target]), PackedVector3Array([_target_pos]))


# The only place damage happens: the demo's stand-in for a DamageableComponent.
func _apply_damage(_target_id: int, amount: int, _source: int, _damage_type: StringName) -> int:
	var applied := mini(amount, health)
	health -= applied
	if health == 0:
		health = 100
	return applied
