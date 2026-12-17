@tool
extends AttackComponent
class_name ProjectileAttackComponent
## Ranged facade (M6-02): validates the target and cooldown through the shared C# rules, then spawns a
## projectile. Damage on arrival is M6-03's concern; this component applies none.

signal generated_projectile(proj : Projectile)

## The projectile data resource that defines the projectile's properties and behavior
@export var projectile : ProjectileData


## Spawns a projectile at `target` (a shared AttackTarget) when it is valid, in range and off cooldown.
func generate_projectile(target: AttackTarget) -> bool:
	if owner == null or projectile == null:
		return false
	var reason := check_attack_target(target)
	if not reason.is_empty():
		_fail(reason, target.get_target_unit() if target != null else null)
		return false
	if not projectile.projectile_can_instantiate():
		return false
	_bridge.Start()
	var proj = projectile.projectile_instantiate(owner.position)
	proj.target = target
	generated_projectile.emit(proj)
	return true

func _get_configuration_warnings() -> PackedStringArray:
	var warnings : PackedStringArray = super()
	if projectile == null:
		warnings.append("Missing Projectile")
	return warnings
