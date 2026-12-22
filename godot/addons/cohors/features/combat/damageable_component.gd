@tool
extends BaseComponent
class_name DamageableComponent
## Node-entity facade over the C# damage model (C-16, M6-01). Every health rule (clamping, overkill,
## death once, repair limits) lives in DamageModelBridge/DamageModel; this node only forwards calls
## and publishes the results as signals and E-04 events. The owner can be any 2D or 3D entity node that
## exposes `entity_id` and `team` (BaseEntity is one such node).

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

var _model := DamageModelBridge.new()

var current_health : int :
	get:
		return _model.get_current_health()


func _ready() -> void:
	assert(BaseComponent.is_entity(owner), "DamageableComponent's owner must expose `entity_id` and `team` (a BaseEntity, or any 2D/3D node that meets the minimal entity contract).")
	_model.configure(max_health, is_repairable)  # After all properties are set


## Applies damage and returns the health actually removed. `source` is the attacker's EntityId or
## EntityId.INVALID. Dead entities and amounts <= 0 return 0 and emit nothing.
func apply_damage(amount: int, source: int = EntityId.INVALID) -> int:
	var result: Dictionary = _model.apply_damage(amount)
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


func _publish(event_name: StringName, source: int, data: Dictionary) -> void:
	if event_channel == null:
		return
	var subject := BaseComponent.entity_id_of(owner)
	event_channel.emit(GameEvent.create(event_name, subject, source, null, data))
