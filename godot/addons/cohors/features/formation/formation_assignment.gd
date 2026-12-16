class_name FormationAssignment
extends RefCounted
## Formation slot assignment (C-11, M3-07): a planning step that places a group of entities in the
## slots of a FormationLayout around an anchor and returns one world target per entity. It never
## moves anything; CommandManager turns each target into one MOVE order for one recipient.
##
## The work runs in C# (FormationAssignment.cs) in one call per group. Determinism: the result depends
## on the set of live IDs and their positions, not on selection order; ties go to the lower slot, then
## the lower ID. Up to GREEDY_LIMIT units the assignment is greedy by distance (O(n² log n)); larger
## groups use an O(n log n) front-to-back sweep. See docs/formation.md.
##
## 2D and 3D share the plane: in 3D the anchor, facing, and positions are read as (x, z), and every
## target has the anchor's height, so movement resolves the final approach on the ground.

## Groups up to this size are assigned greedily by distance (FormationAssignment.GreedyLimit in C#).
const GREEDY_LIMIT := 64


## `ids` mapped to their world targets, in slot order: Vector2 for a Vector2 anchor, Vector3 for a
## Vector3 anchor. Dead, stale, and duplicate IDs are skipped (dead and stale with a warning). See
## plan() for the details.
static func assign(layout: FormationLayout, ids: Array[int], world: EntityRegistryView, anchor: Variant,
		facing: Variant = null) -> Dictionary:
	return plan(layout, ids, world, anchor, facing).targets


## The full assignment:
## - `targets`: Dictionary EntityId -> world target, in slot order;
## - `slots`: Dictionary EntityId -> slot index in the layout's order;
## - `skipped`: dead or stale IDs, and live entities with no position in the anchor's dimension;
## - `unassigned`: live IDs left over when the layout has fewer slots than units (max_slots);
## - `facing`: the facing used, on the plane (Vector2).
## `facing` may be a Vector2 or Vector3 direction; when it is null or zero, the group faces from its
## centroid towards the anchor, and the layout's own forward when that is degenerate too.
static func plan(layout: FormationLayout, ids: Array[int], world: EntityRegistryView, anchor: Variant,
		facing: Variant = null) -> Dictionary:
	var result := {"targets": {}, "slots": {}, "skipped": [] as Array[int], "unassigned": [] as Array[int], "facing": Vector2(0, -1)}
	var is_3d := anchor is Vector3
	if layout == null or not (is_3d or anchor is Vector2):
		push_warning("FormationAssignment: needs a FormationLayout and a Vector2 or Vector3 anchor")
		return result
	var live_ids := PackedInt64Array()
	var positions := PackedVector2Array()
	var seen := {}
	# Simulated units (M4-06) have no Node: their positions come from the world, in one call.
	var simulated: Dictionary = world.simulated_positions(ids) if world != null else {}
	for id in ids:
		if seen.has(id):
			continue
		seen[id] = true
		var entity: Object = world.resolve(id) if world != null else null
		var position: Variant = simulated[id] if simulated.has(id) else _plane_position(entity, is_3d)
		if position == null:
			result.skipped.append(id)
			push_warning("FormationAssignment: skipped %s (dead, stale, or not a %s entity)" % [EntityId.format(id), "3D" if is_3d else "2D"])
			continue
		live_ids.append(id)
		positions.append(position)
	if live_ids.is_empty():
		return result
	var plane_anchor := _to_plane(anchor)
	var plane_facing := _to_plane(facing) if facing is Vector2 or facing is Vector3 else Vector2.ZERO
	if plane_facing.is_zero_approx():
		# Sum in ID order, so float rounding (and so the facing) cannot depend on selection order.
		var order: Array[int] = []
		order.assign(range(live_ids.size()))
		order.sort_custom(func(a: int, b: int) -> bool: return live_ids[a] < live_ids[b])
		var centroid := Vector2.ZERO
		for i in order:
			centroid += positions[i]
		plane_facing = plane_anchor - centroid / positions.size()
	plane_facing = plane_facing.normalized() if not plane_facing.is_zero_approx() else Vector2(0, -1)
	result.facing = plane_facing
	var assigned: Dictionary = _generator().assign(layout, live_ids, positions, plane_anchor, plane_facing)
	var targets_ids := PackedInt64Array(assigned.ids)
	var targets := PackedVector2Array(assigned.positions)
	var slots := PackedInt32Array(assigned.slots)
	for i in targets_ids.size():
		var target := targets[i]
		result.targets[targets_ids[i]] = Vector3(target.x, anchor.y, target.y) if is_3d else target
		result.slots[targets_ids[i]] = slots[i]
	for id in live_ids:
		if not result.targets.has(id):
			result.unassigned.append(id)
	if not result.unassigned.is_empty():
		push_warning("FormationAssignment: %d units, but the layout has %d slots; %d get no order" % [
			live_ids.size(), targets_ids.size(), result.unassigned.size()])
	return result


static func _plane_position(entity: Object, is_3d: bool) -> Variant:
	if is_3d and entity is Node3D:
		var p: Vector3 = (entity as Node3D).global_position
		return Vector2(p.x, p.z)
	if not is_3d and entity is Node2D:
		return (entity as Node2D).global_position
	return null


static func _to_plane(value: Variant) -> Vector2:
	return Vector2(value.x, value.z) if value is Vector3 else value


static func _generator() -> RefCounted:
	return FormationLayout._get_generator()
