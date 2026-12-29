extends Node
## One footman of the HUD demo (#416), on a Node2D or a Node3D root (hud_footman_2d.tscn, hud_footman_3d.tscn).
## It meets the minimal entity contract (`entity_id`, `team`, a `Components` child): a DamageableComponent
## (its hits reach `combat_channel`, so the selection panel's bars and the minimap's attack alerts follow
## them) and a SelectableComponent (the SelectionManager selects it). `sight_range` makes it a viewer of
## the VisionManager, so it reveals the fog around it on the minimap. Orders from the CommandManager go to
## the demo that holds it (its parent's `on_unit_order`).

const MAX_HEALTH := 60
## Loaded when a unit is made, not named as a type: hud_catalog_*.tres reaches this script, and the editor
## plugin loads every .tres of a fresh project before the C# classes DamageableComponent needs are registered
## (tools/ci/clean-import-check.sh).
const DAMAGEABLE_SCRIPT := "res://addons/cohors/features/combat/damageable_component.gd"

var entity_id := EntityId.INVALID
@export var team := 0
## World units (pixels in 2D) the unit sees.
@export var sight_range := 6.0
## The E-04 channel its DamageableComponent publishes on.
@export var combat_channel: EventChannel

## The unit's DamageableComponent.
var health: Node


func _init() -> void:
	var components := Node.new()
	components.name = "Components"
	add_child(components)
	health = (load(DAMAGEABLE_SCRIPT) as Script).new()
	health.max_health = MAX_HEALTH
	health.is_repairable = false
	components.add_child(health)
	health.owner = self
	var selectable := SelectableComponent.new()
	selectable.root_entity = self
	components.add_child(selectable)


func _enter_tree() -> void:
	health.event_channel = combat_channel


## The CommandManager's call (C-06): a MOVE or ATTACK_MOVE walks to the point, appended with Shift.
func _on_command_issued(command: String, target: Variant, context: Dictionary) -> void:
	var demo := get_parent()
	if demo != null and demo.has_method(&"on_unit_order"):
		demo.on_unit_order(self, StringName(command), target, int(context.get("policy", Command.POLICY_REPLACE)))
