extends Node
## Squad coexistence demo (M9-01, slice 5): two squads and two individual units on one shared
## SquadRegistryBridge. A squad order fans out into one move per live member (formation slots from
## FormationLayout, C-11); an individual unit is ordered directly. Members stay independent units: each
## moves on its own, and a transfer or despawn changes membership without touching the unit.
## One script for 2D and 3D; the scenes differ only in `dimension`.
##
## Keys: 1 / 2 move Alpha / Bravo, 3 moves the individual units, T transfers Alpha's leader to Bravo,
## K despawns Bravo's leader (through the EntityRegistry despawn event), D dissolves Bravo.

const STEP := 1.0 / 30.0
const SPEED := 4.0
const ALPHA_COLOR := Color(0.3, 0.6, 0.9)
const BRAVO_COLOR := Color(0.95, 0.65, 0.2)
const SOLO_COLOR := Color(0.6, 0.6, 0.6)
## Height of a 3D unit (the demo kit's infantry), in world units.
const UNIT_HEIGHT_3D := 1.2

@export_enum("2D:2", "3D:3") var dimension := 2
## Steps itself from _process when true; tests turn it off and call step().
@export var autoplay := true

var registry := SquadRegistryBridge.new()
## The channel an EntityRegistry would publish ENTITY_DESPAWNED on; the registry's despawn adapter listens.
var entity_events := EventChannel.new()
var layout := FormationLayout.new()
var alpha: SquadBridge
var bravo: SquadBridge
## EntityId -> Unit. Squad members and individual units live in the same table.
var units: Dictionary = {}
var solo: Array[int] = []
var last_event := ""

var _next := 1
var _acc := 0.0
var _flip := 1.0
var _label := Label.new()


class Unit extends RefCounted:
	var id := EntityId.INVALID
	var pos := Vector2.ZERO
	var goal := Vector2.ZERO
	var node: Node


func _ready() -> void:
	GenreDemoView.camera(dimension, self)
	layout.kind = FormationLayout.Kind.GRID
	layout.spacing = 1.5
	layout.ranks = 2
	entity_events.warn_without_listeners = false
	registry.bind_entity_events(entity_events)
	registry.member_added.connect(_on_member_added)
	registry.member_removed.connect(_on_member_removed)
	registry.leader_changed.connect(func(_squad: int, _leader: int) -> void: _recolor())
	alpha = registry.create_squad(1)
	bravo = registry.create_squad(2)
	for handle: SquadBridge in [alpha, bravo]:
		handle.move_requested.connect(_on_move_requested)
	var batch := []
	for i in 4:
		batch.append({"op": "add", "squad": alpha.get_squad(), "member": _spawn(Vector2(-8, -3 + i * 2.0))})
	for i in 3:
		batch.append({"op": "add", "squad": bravo.get_squad(), "member": _spawn(Vector2(8, -2 + i * 2.0))})
	registry.apply(batch)
	for i in 2:
		solo.append(_spawn(Vector2(-1 + i * 2.0, 6)))
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_recolor()
	order_squad(alpha, Vector2(-4, -2))
	order_squad(bravo, Vector2(4, -2))
	_refresh()


func _process(delta: float) -> void:
	if not autoplay:
		return
	_acc += delta
	while _acc >= STEP:
		_acc -= STEP
		step()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_1:
			order_squad(alpha, Vector2(-4, -2 * _flip))
		KEY_2:
			order_squad(bravo, Vector2(4, -2 * _flip))
		KEY_3:
			for id in solo:
				order_unit(id, (units[id] as Unit).goal + Vector2(0, -4 * _flip))
		KEY_T:
			transfer_leader(alpha, bravo)
		KEY_K:
			despawn(bravo.get_leader())
		KEY_D:
			registry.dissolve(bravo.get_squad())
	_flip = -_flip
	_refresh()


## Squad order: one move per live member, to its formation slot around `anchor`. Returns the recipients.
func order_squad(squad: SquadBridge, anchor: Vector2) -> int:
	var positions := {}
	for id in squad.get_members():
		positions[id] = (units[id] as Unit).pos
	var slots := PackedVector2Array()
	for offset in layout.get_slots_2d(squad.get_size()):
		slots.append(anchor + offset)
	return squad.issue_move(anchor, slots, positions)


## Individual order: the unit is in no squad and takes its order directly.
func order_unit(id: int, goal: Vector2) -> void:
	if units.has(id):
		(units[id] as Unit).goal = goal


## Moves `from`'s leader into `to` as one atomic change. False when `from` has no leader or `to` is gone.
func transfer_leader(from: SquadBridge, to: SquadBridge) -> bool:
	var leader := from.get_leader()
	return leader != EntityId.INVALID and registry.transfer(leader, to.get_squad())


## Removes a unit from the world. Its squad hears about it from the despawn event, not from this script.
func despawn(id: int) -> void:
	if not units.has(id):
		return
	var unit: Unit = units[id]
	units.erase(id)
	solo.erase(id)
	unit.node.queue_free()
	entity_events.emit(GameEvent.create(GameEvents.ENTITY_DESPAWNED, id))


## One fixed step: every unit moves toward its own goal, in ID order.
func step() -> void:
	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Unit = units[id]
		unit.pos = unit.pos.move_toward(unit.goal, SPEED * STEP)
		GenreDemoView.place(dimension, unit.node, unit.pos)
	_refresh()


func position_of(id: int) -> Vector2:
	return (units[id] as Unit).pos if units.has(id) else Vector2.ZERO


func _on_move_requested(member: int, destination: Vector2) -> void:
	order_unit(member, destination)


func _on_member_added(squad: int, member: int) -> void:
	last_event = "%s joined %s" % [_name_of(member), _squad_name(squad)]
	_recolor()


func _on_member_removed(squad: int, member: int, reason: String) -> void:
	last_event = "%s left %s (%s)" % [_name_of(member), _squad_name(squad), reason]
	if reason != "despawned" and reason != "transferred" and units.has(member) and not solo.has(member):
		solo.append(member)
	_recolor()


func _squad_name(squad: int) -> String:
	if squad == alpha.get_squad():
		return "Alpha"
	if squad == bravo.get_squad():
		return "Bravo"
	return "squad %d" % squad


func _name_of(id: int) -> String:
	return "unit %d" % EntityId.index_of(id)


func _spawn(pos: Vector2) -> int:
	var unit := Unit.new()
	unit.id = EntityId.pack(_next, 1)
	_next += 1
	unit.pos = pos
	unit.goal = pos
	unit.node = _unit_node()
	GenreDemoView.place(dimension, unit.node, pos)
	units[unit.id] = unit
	return unit.id


## A unit's visual. 2D: a coloured square. 3D: the demo kit's infantry standing on a disc that carries
## the colour.
func _unit_node() -> Node:
	if dimension != 3:
		return GenreDemoView.marker(dimension, self, SOLO_COLOR, 0.8)
	var node := Node3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.45
	disc.bottom_radius = 0.45
	disc.height = 0.05
	var material := StandardMaterial3D.new()
	material.albedo_color = SOLO_COLOR
	disc.material = material
	var base := MeshInstance3D.new()
	base.name = "Base"
	base.mesh = disc
	base.position.y = disc.height * 0.5
	node.add_child(base)
	node.add_child(DemoModels.unit_visual(UNIT_HEIGHT_3D))
	add_child(node)
	return node


## Squad colour per member, solo grey; a leader is drawn larger.
func _recolor() -> void:
	if alpha == null or bravo == null:
		return
	for id: int in units:
		var unit: Unit = units[id]
		var squad := registry.squad_of(id)
		var color := SOLO_COLOR
		if squad == alpha.get_squad():
			color = ALPHA_COLOR
		elif squad == bravo.get_squad():
			color = BRAVO_COLOR
		var leader := id == alpha.get_leader() or id == bravo.get_leader()
		if unit.node is Polygon2D:
			(unit.node as Polygon2D).color = color
			(unit.node as Node2D).scale = Vector2.ONE * (1.4 if leader else 1.0)
		else:
			(((unit.node.get_node("Base") as MeshInstance3D).mesh as CylinderMesh).material as StandardMaterial3D).albedo_color = color
			(unit.node as Node3D).scale = Vector3.ONE * (1.4 if leader else 1.0)


func _refresh() -> void:
	_label.text = "Alpha %d (leader %s) | Bravo %s | solo %d | %s\n1/2: move a squad  3: move solo units  T: transfer Alpha's leader  K: despawn Bravo's leader  D: dissolve Bravo" % [
		alpha.get_size(), _name_of(alpha.get_leader()) if alpha.get_leader() != EntityId.INVALID else "none",
		("%d (leader %s)" % [bravo.get_size(), _name_of(bravo.get_leader()) if bravo.get_leader() != EntityId.INVALID else "none"]) if bravo.is_valid() else "dissolved",
		solo.size(), last_event]
