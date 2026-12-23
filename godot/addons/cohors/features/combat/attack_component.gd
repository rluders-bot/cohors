@tool
extends BaseComponent
class_name AttackComponent
## Node-entity facade over the C# attack rules (C-16, M6-02). Target validation, the range check and the
## cooldown live in AttackBridge/AttackRules; this node reads positions and teams, forwards them, and
## publishes the outcome as signals and E-03 events. Damage goes through the target's
## DamageableComponent (M6-01), which emits E-04.
##
## Range is measured on the ground plane: (x, z) for Node3D entities, (x, y) for Node2D entities, and
## a target exactly at `attack_range` is in range. The 3D height rule: height is ignored unless
## `max_height_difference` is set (>= 0), then the vertical gap must not exceed it. Target layers (#338):
## an entity target's layer (TargetLayers.of) must be in `target_layers`, checked before range.
## Line of fire (#351): with `requires_line_of_fire`, the straight segment from the owner to the target must
## be clear in `line_of_fire_geometry` (AttackRules.CheckLineOfFire, the rule AttackSystem uses), checked
## last, so a blocked shot never starts the cooldown. 3D uses the owner's and the target's `y`; 2D has no
## height axis, so both ends lie on `line_of_fire_plane_height`. No geometry bound fails closed.

## Emitted after `try_attack` attacked `target` and removed `applied` health (presentation hooks, e.g.
## CombatFx3D.watch).
signal attack_performed(target: Node, applied: int)
## Emitted when `try_attack` is refused. `reason` is an E-03 reason such as "out_of_range".
signal attack_failed(reason: String)

## Maximum ground-plane distance, in world units, at which a target can be attacked.
@export_range(0, 100, 0.1, "or_greater") var attack_range: float = 10.0:
	set(value):
		attack_range = value
		_configure()
## Health removed per attack.
@export_range(0, 100, 1, "or_greater") var damage: int = 10:
	set(value):
		damage = value
		_configure()
## Damage type of every hit (#337): a name in the target's `DamageableComponent.damage_types`; empty is untyped.
@export var damage_type: StringName = &""
## Seconds between attacks.
@export_range(0, 10, 0.05, "or_greater") var cooldown: float = 1.0:
	set(value):
		cooldown = value
		_configure()
## Largest vertical gap an attack can bridge (3D); negative ignores height.
@export var max_height_difference: float = -1.0:
	set(value):
		max_height_difference = value
		_configure()
## Target layers this weapon may engage (#338): a TargetLayers mask. Unchecking a layer makes targets on it
## fail with "target_layer". The default accepts every layer; game layers (bits 8-31) are set from code.
@export_flags("Ground:1", "Water:2", "Air:4", "Structure:8") var target_layers: int = TargetLayers.ALL:
	set(value):
		target_layers = value
		_configure()
## Direct-fire weapon (M8-08): the shot must not cross an occluder whose top is above the segment. Fails
## with "line_of_fire_blocked", or "line_of_fire_unavailable" when it cannot be checked (no geometry bound,
## an endpoint off the grid, an occluder without a known top).
@export var requires_line_of_fire: bool = false:
	set(value):
		requires_line_of_fire = value
		_configure()
## 2D only: the height of the plane both ends of the shot lie on, compared with occluder tops (an aircraft's
## weapon flies above a ridge, a ground weapon below it). 3D ignores it and uses the entities' heights.
@export var line_of_fire_plane_height: float = 0.0
## Optional channel that receives ORDER_FAILED for refused attacks (E-03).
@export var event_channel: EventChannel
## A ContainmentBridge, optional (M9-02): a target inside a container cannot be attacked ("target_missing").
var containment: RefCounted
## The direct-fire geometry `requires_line_of_fire` reads: a LineOfFireBridge or an
## EnvironmentGeometryRuntime (its committed snapshot). Null fails closed.
var line_of_fire_geometry: Object

var _bridge := AttackBridge.new()


func _ready() -> void:
	super()
	_configure()


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		tick(delta)


## Advances the attack cooldown by `delta` seconds.
func tick(delta: float) -> void:
	_bridge.tick(delta)


func get_cooldown_remaining() -> float:
	return _bridge.get_cooldown_remaining()


func target_in_range(target: Node) -> bool:
	return in_range(_ground_of(target))


func surface_in_range(point: Vector3) -> bool:
	return in_range(Vector2(point.x, point.z))


func in_range(target_ground: Vector2) -> bool:
	return _bridge.in_range(_ground_of(owner), target_ground)


## "" when `target` (an entity node) can be attacked now, otherwise the reason: no_target,
## target_missing (also for a target inside a container), target_dead, target_friendly, target_layer,
## out_of_range, height_out_of_range, on_cooldown, line_of_fire_blocked or line_of_fire_unavailable.
func check_target(target: Node) -> String:
	if target == null or not is_instance_valid(target):
		return "no_target"
	var damageable := BaseComponent.find_on(target, DamageableComponent) as DamageableComponent
	if damageable == null or (containment != null and not containment.is_spatial(_entity_id_of(target))):
		return "target_missing"
	return _bridge.check(_ground_of(owner), _height_of(owner), _team_of(owner),
		_ground_of(target), _height_of(target), _team_of(target), damageable.is_alive(), true,
		TargetLayers.of(target), line_of_fire_geometry)


## Like check_target, for a shared AttackTarget (entity or point).
func check_attack_target(target: AttackTarget) -> String:
	if target == null or not target.has_target():
		return "no_target"
	if target.get_target_unit() != null:
		return check_target(target.get_target_unit())
	var point := target.get_target_position()
	return _bridge.check(_ground_of(owner), _height_of(owner), _team_of(owner),
		Vector2(point.x, point.z), point.y if owner is Node3D else line_of_fire_plane_height, -1, true, false,
		TargetLayers.GROUND, line_of_fire_geometry)


## Attacks `target` once if it is valid, in range and off cooldown. Returns the damage applied, or 0
## after emitting `attack_failed` (and ORDER_FAILED, except for cooldown, which is not an order error).
func try_attack(target: Node) -> int:
	var reason := check_target(target)
	if not reason.is_empty():
		_fail(reason, target)
		return 0
	_bridge.start()
	var damageable := BaseComponent.find_on(target, DamageableComponent) as DamageableComponent
	var applied := damageable.apply_damage(_bridge.get_damage(), _entity_id_of(owner), damage_type,
		DamageableComponent.DamageSource.ATTACK)
	attack_performed.emit(target, applied)
	return applied


func _configure() -> void:
	_bridge.configure(attack_range, damage, cooldown, max_height_difference, target_layers, requires_line_of_fire)


func _fail(reason: String, target: Node) -> void:
	attack_failed.emit(reason)
	if event_channel == null or reason == "on_cooldown":
		return
	var other := _entity_id_of(target) if target != null and is_instance_valid(target) else EntityId.INVALID
	event_channel.emit(GameEvent.create(GameEvents.ORDER_FAILED, _entity_id_of(owner), other, null,
		{"reason": reason}))


static func _ground_of(node: Node) -> Vector2:
	if node is Node3D:
		return Vector2(node.global_position.x, node.global_position.z)
	if node is Node2D:
		return node.global_position
	return Vector2.ZERO


## The height a check uses: `y` in 3D; in 2D (no height axis) the line-of-fire plane, the same for both
## ends, so the height rule sees no gap.
func _height_of(node: Node) -> float:
	return node.global_position.y if node is Node3D else line_of_fire_plane_height


static func _team_of(node: Node) -> int:
	return node.team if node != null and "team" in node else -1


static func _entity_id_of(node: Node) -> int:
	return node.entity_id if node != null and "entity_id" in node else EntityId.INVALID
