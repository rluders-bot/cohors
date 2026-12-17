@tool
extends AttackComponent
class_name ProjectileAttackComponent
## Ranged facade (M6-02): validates the target and cooldown through the shared C# rules, then spawns a
## projectile. Damage on arrival is M6-03's concern; this component applies none.

## Emitted with the projectile's ID after it is spawned in the simulation.
signal projectile_launched(projectile_id: int)

## The projectile data resource that defines the projectile's properties and behavior
@export var projectile : ProjectileData


## Spawns a projectile from the owner toward `target_id` (an EntityId) in `simulation`. The component
## only spawns; hit resolution and damage belong to the simulation (M6-03). When `target` is given, it is
## validated (range, team, cooldown) through the shared attack rules first, and the cooldown starts.
## A target handle that holds a unit decides the projectile's target: `target_id` is then replaced by that
## unit's ID, so the validated entity is the one that is hit. Point handles use `target_id` as given.
func launch(simulation: ProjectileSimulationBridge, target_id: int, target: AttackTarget = null) -> bool:
	if simulation == null or owner == null or projectile == null:
		return false
	if target != null:
		var reason := check_attack_target(target)
		if not reason.is_empty():
			_fail(reason, target.get_target_unit())
			return false
	if target != null and target.get_target_unit() != null:
		target_id = target.get_target_unit().entity_id
	var source: int = owner.entity_id if owner is BaseEntity else EntityId.INVALID
	var id: int = projectile.spawn(simulation, source, target_id, _start_position())
	if not EntityId.is_valid(id):
		return false
	if target != null:
		_bridge.Start()
	projectile_launched.emit(id)
	return true


# Simulation space: x and z are the ground plane, y is height.
func _start_position() -> Vector3:
	if owner is Node3D:
		return (owner as Node3D).global_position
	if owner is Node2D:
		var p := (owner as Node2D).global_position
		return Vector3(p.x, 0.0, p.y)
	return Vector3.ZERO


func _get_configuration_warnings() -> PackedStringArray:
	var warnings : PackedStringArray = super()
	if projectile == null:
		warnings.append("Missing Projectile")
	return warnings
