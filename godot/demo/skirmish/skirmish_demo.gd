extends Node
## Squad-skirmish demo (M6-07): a squad forms up, attacks, takes damage and destroys a target. One
## script for 2D and 3D; the scenes differ only in `dimension`.
##
## Built from public modules only: FormationLayout (C-11) for the slots, AttackBridge and
## DamageModelBridge (C-16) for every attack and health rule, and an EventChannel carrying E-03 and
## E-04. This file does no combat arithmetic: damage, overkill, death-once and the attack cooldown
## all come back from the C# bridges.
##
## Two things the framework does not offer yet are done here in a few lines and listed in
## docs/tutorials/genre-demos.md as follow-up extension points: C-19 `Squad`/`Ability` have no
## GDScript surface (the squad below is just an array of IDs), and DamageableComponent needs a Node3D
## BaseEntity, so a 2D unit cannot use it (the demo uses the same C# bridge it wraps).

const STEP := 1.0 / 30.0
const SPEED := 4.0
const SQUAD_SIZE := 4
const MELEE_RANGE := 1.0

@export_enum("2D:2", "3D:3") var dimension := 2
## Steps itself from _process when true; tests turn it off and call step().
@export var autoplay := true

signal target_destroyed(id: int)

var layout := FormationLayout.new()
var combat_channel := EventChannel.new()
var orders_channel := EventChannel.new()
var log_combat: Array[StringName] = []
var log_orders: Array[StringName] = []
## EntityId -> Unit
var units: Dictionary = {}
var squad: Array[int] = []
var target_id := EntityId.INVALID
var formed := false

var _slots_goal := Vector2.ZERO
var _attack_ordered := false
var _next := 1
var _acc := 0.0
var _label := Label.new()


class Unit extends RefCounted:
	var id := EntityId.INVALID
	var team := 0
	var pos := Vector2.ZERO
	var goal := Vector2.ZERO
	var health := DamageModelBridge.new()
	var attack := AttackBridge.new()
	var mobile := true
	var node: Node


func _ready() -> void:
	GenreDemoView.camera(dimension, self)
	layout.kind = FormationLayout.Kind.GRID
	layout.spacing = 1.5
	layout.ranks = 2
	combat_channel.domain = &"combat"
	orders_channel.domain = &"orders"
	combat_channel.warn_without_listeners = false
	orders_channel.warn_without_listeners = false
	combat_channel.subscribe(func(e: GameEvent) -> void: log_combat.append(e.name))
	orders_channel.subscribe(func(e: GameEvent) -> void: log_orders.append(e.name))
	for i in SQUAD_SIZE:
		squad.append(_spawn(0, Vector2(-9, -3 + i * 2.0), 50, 10, 5.0, 0.5, Color(0.3, 0.6, 0.9)))
	target_id = _spawn(1, Vector2(7, 0), 60, 0, 0.0, 1.0, Color(0.85, 0.2, 0.2), false, 2.0)
	_spawn(1, Vector2(4, -2), 30, 5, 3.0, 0.8, Color(0.9, 0.5, 0.2))
	_spawn(1, Vector2(4, 2), 30, 5, 3.0, 0.8, Color(0.9, 0.5, 0.2))
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)


func _process(delta: float) -> void:
	if not autoplay:
		return
	_acc_step(delta)



func _acc_step(delta: float) -> void:
	_acc += delta
	while _acc >= STEP:
		_acc -= STEP
		step()
	if not formed and not _attack_ordered:
		order_formation(Vector2(-1, 0))
	elif formed and not _attack_ordered:
		order_attack(target_id)


## Sends every live squad member to its slot of `layout` around `anchor`.
func order_formation(anchor: Vector2) -> int:
	var live := _live_squad()
	var slots := layout.get_slots_2d(live.size())
	_slots_goal = anchor
	formed = false
	for i in mini(live.size(), slots.size()):
		var unit: Unit = units[live[i]]
		unit.goal = anchor + slots[i]
		orders_channel.emit(GameEvent.create(GameEvents.ORDER_ISSUED, unit.id, EntityId.INVALID, unit.goal, {"kind": "move"}))
	return live.size()


## Orders every live squad member to attack `target`. 0 when the target is not a live unit.
func order_attack(target: int) -> int:
	if not units.has(target):
		return 0
	_attack_ordered = true
	var live := _live_squad()
	for id in live:
		orders_channel.emit(GameEvent.create(GameEvents.ORDER_ISSUED, id, target, null, {"kind": "attack"}))
	return live.size()


func is_alive(id: int) -> bool:
	return units.has(id) and (units[id] as Unit).health.is_alive()


func health_of(id: int) -> int:
	return (units[id] as Unit).health.get_current_health() if units.has(id) else 0


## One fixed step: movement, then each unit's attack, in ID order so a run repeats.
func step() -> void:
	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Unit = units[id]
		unit.attack.tick(STEP)
		if not unit.health.is_alive():
			continue
		_move(unit)
	formed = _is_formed()
	for id in ids:
		var unit: Unit = units[id]
		if unit.health.is_alive() and unit.attack.get_damage() > 0:
			_try_attack(unit)
	_refresh()


func _move(unit: Unit) -> void:
	if not unit.mobile:
		return
	var goal := unit.goal
	if _attack_ordered and unit.team == 0 and is_alive(target_id):
		var enemy: Unit = units[target_id]
		goal = enemy.pos if unit.pos.distance_to(enemy.pos) > unit.attack.get_range() * 0.9 else unit.pos
	unit.pos = unit.pos.move_toward(goal, SPEED * STEP)
	GenreDemoView.place(dimension, unit.node, unit.pos)


func _try_attack(unit: Unit) -> void:
	var enemy: Unit = null
	if unit.team == 0:
		if _attack_ordered and is_alive(target_id):
			enemy = units[target_id]
	else:
		enemy = _nearest_enemy(unit)
	if enemy == null:
		return
	var reason: String = unit.attack.check(unit.pos, 0.0, unit.team, enemy.pos, 0.0, enemy.team, enemy.health.is_alive(), true)
	if reason == "on_cooldown":
		return
	if not reason.is_empty():
		if reason != "out_of_range":
			orders_channel.emit(GameEvent.create(GameEvents.ORDER_FAILED, unit.id, enemy.id, null, {"reason": reason}))
		return
	unit.attack.start()
	var result: Dictionary = enemy.health.apply_damage(unit.attack.get_damage())
	var applied: int = result["applied"]
	if applied <= 0:
		return
	combat_channel.emit(GameEvent.create(GameEvents.DAMAGE_APPLIED, enemy.id, unit.id, null,
			{"amount": applied, "overkill": result["overkill"], "remaining": result["remaining"]}))
	if result["destroyed"]:
		combat_channel.emit(GameEvent.create(GameEvents.ENTITY_DESTROYED, enemy.id, unit.id))
		if enemy.node != null:
			enemy.node.queue_free()
		if enemy.id == target_id:
			target_destroyed.emit(enemy.id)


func _nearest_enemy(unit: Unit) -> Unit:
	var best: Unit = null
	var best_d := INF
	for other: Unit in units.values():
		if other.team != unit.team and other.health.is_alive():
			var d := unit.pos.distance_to(other.pos)
			if d < best_d:
				best = other
				best_d = d
	return best


func _live_squad() -> Array[int]:
	var live: Array[int] = []
	for id in squad:
		if is_alive(id):
			live.append(id)
	return live


func _is_formed() -> bool:
	for id in _live_squad():
		var unit: Unit = units[id]
		if unit.pos.distance_to(unit.goal) > 0.05:
			return false
	return true


func _spawn(team: int, pos: Vector2, hp: int, dmg: int, reach: float, cooldown: float, color: Color,
		mobile := true, size := 1.0) -> int:
	var unit := Unit.new()
	unit.id = EntityId.pack(_next, 1)
	_next += 1
	unit.team = team
	unit.pos = pos
	unit.goal = pos
	unit.mobile = mobile and team == 0
	unit.health.configure(hp, false)
	unit.attack.configure(reach, dmg, cooldown, -1.0)
	unit.node = GenreDemoView.marker(dimension, self, color, size)
	GenreDemoView.place(dimension, unit.node, pos)
	units[unit.id] = unit
	return unit.id


func _refresh() -> void:
	var squad_hp := 0
	for id in _live_squad():
		squad_hp += health_of(id)
	_label.text = "squad %d alive, %d hp | target %d hp | %s" % [
		_live_squad().size(), squad_hp, health_of(target_id),
		"target destroyed" if not is_alive(target_id) else ("attacking" if _attack_ordered else "forming up")]
