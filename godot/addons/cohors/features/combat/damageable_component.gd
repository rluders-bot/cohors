@tool
extends BaseComponent
class_name DamageableComponent
## Node-entity facade over the C# damage model (C-16, M6-01). Every health rule (clamping, overkill,
## death once, repair limits) lives in DamageModelBridge/DamageModel; this node only forwards calls
## and publishes the results as signals and E-04 events. The owner can be any 2D or 3D entity node that
## exposes `entity_id` and `team` (BaseEntity is one such node).

## Which path a hit came from (the C# DamageSourceKind values). A damage type table may be read per path
## by a C# resolver; the shipped DamageTypeMatrixResource treats every path the same.
enum DamageSource { ATTACK = 0, PROJECTILE = 1, ABILITY = 2, AREA = 3 }

## Emitted when damage is applied (shim for one milestone; prefer `event_channel`).
signal on_damage(damage: int)
## Emitted once when health reaches 0 (shim for one milestone; prefer `event_channel`).
signal on_destroyed()

## Maximum health value for this entity
@export_range(0, 100, 1, "or_greater") var max_health : int = 100
## Whether this entity can be repaired after taking damage
@export var is_repairable : bool = true
## Optional combat channel that receives DAMAGE_APPLIED and ENTITY_DESTROYED (E-04).
@export var event_channel : EventChannel
## Optional damage type table (#337). With it, every hit is multiplied by the cell of its damage type and
## this entity's `armor_class`, rounded once and floored at the table's minimum. Without it, damage types
## are ignored and the raw amount is applied.
@export var damage_types : DamageTypeMatrixResource:
	set(value):
		damage_types = value
		_configure_types()
## This entity's armor class: a name in `damage_types.ArmorClasses`; empty means no armor (unmodified damage).
@export var armor_class : StringName = &"":
	set(value):
		armor_class = value
		_configure_types()

var _model := DamageModelBridge.new()

var current_health : int :
	get:
		return _model.get_current_health()


func _ready() -> void:
	assert(BaseComponent.is_entity(owner), "DamageableComponent's owner must expose `entity_id` and `team` (a BaseEntity, or any 2D/3D node that meets the minimal entity contract).")
	_model.configure(max_health, is_repairable)  # After all properties are set
	_configure_types()


## Applies damage and returns the health actually removed. `amount` is the raw damage; `source` is the
## attacker's EntityId or EntityId.INVALID; `damage_type` a name in `damage_types` (empty = untyped) and
## `kind` the path it came from. With `damage_types` set the amount is resolved once (see the property).
## Dead entities and resolved amounts <= 0 return 0 and emit nothing.
func apply_damage(amount: int, source: int = EntityId.INVALID, damage_type: StringName = &"",
		kind: DamageSource = DamageSource.ATTACK) -> int:
	var result: Dictionary = _model.apply_typed_damage(amount, source, BaseComponent.entity_id_of(owner),
		damage_type, kind)
	var applied: int = result["applied"]
	if applied <= 0:
		return 0
	on_damage.emit(applied)
	_publish(GameEvents.DAMAGE_APPLIED, source, {
		"amount": applied, "overkill": result["overkill"], "remaining": result["remaining"],
	})
	if result["destroyed"]:
		on_destroyed.emit()
		_publish(GameEvents.ENTITY_DESTROYED, source, {})
	return applied


## Restores health up to max_health; returns the health restored.
func repair(amount: int) -> int:
	_model.set_repairable(is_repairable)
	return _model.repair(amount)


func is_alive() -> bool:
	return _model.is_alive()


func _configure_types() -> void:
	_model.set_damage_types(damage_types, armor_class)


func _publish(event_name: StringName, source: int, data: Dictionary) -> void:
	if event_channel == null:
		return
	var subject := BaseComponent.entity_id_of(owner)
	event_channel.emit(GameEvent.create(event_name, subject, source, null, data))
