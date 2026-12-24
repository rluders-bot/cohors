extends Resource
class_name AttackTarget

## Manages a target for combat operations, supporting both entities and spatial points.
## Use has_target() to verify target validity before accessing position or other properties.
## One AttackTarget is meant to be shared by reference (many projectiles or attackers, one target):
## it stores the entity, never a copy of its position, so every holder sees the target move, and
## has_target() turns false for all of them when the target is freed. Mirrors the C# AttackTarget (C-16).

enum TARGET_TYPE {NONE, POINT, ENTITY}
var target_type : TARGET_TYPE :
	set(value): # Prevent setting value
		return
	get:
		if is_instance_valid(_target_entity):
			return TARGET_TYPE.ENTITY
		elif _target_point != Vector3.INF:
			return TARGET_TYPE.POINT
		else:
			return TARGET_TYPE.NONE

## The combat target: any BaseEntity (a unit, a building, ...) or a Vector3 position (#380). Any other
## value clears the target.
## When set, internal tracking variables are updated based on the value type.
## This property is the main interface for setting and retrieving the current target.
var target :
	set(value):
		# Reset values
		_target_entity = null
		_target_point = Vector3.INF
		if value is BaseEntity:
			_target_entity = value
		elif value is Vector3:
			_target_point = value
	get:
		if not is_instance_valid(_target_entity):
			return _target_point
		return _target_entity
var _target_entity : BaseEntity = null
var _target_point : Vector3 = Vector3.INF

func get_target_position() -> Vector3:
	match self.target_type:
		TARGET_TYPE.ENTITY:
			return target.global_position
		TARGET_TYPE.POINT:
			return target
		_:
			return Vector3.INF

func has_target() -> bool:
	return self.target_type != TARGET_TYPE.NONE

## The held entity (a unit, a building, ...), or null for a point, no target or a freed entity.
func get_target_entity() -> BaseEntity:
	return _target_entity if is_instance_valid(_target_entity) else null

## The held entity when it is a UnitEntity, otherwise null (a building, a point, no target).
func get_target_unit() -> UnitEntity:
	return get_target_entity() as UnitEntity
