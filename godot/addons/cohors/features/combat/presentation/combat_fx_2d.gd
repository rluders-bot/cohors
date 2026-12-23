class_name CombatFx2D
extends Node2D
## The lighter 2D counterpart of CombatFx3D: pooled, fog-aware muzzle flashes, hitscan tracers, impact
## sparks, destruction bursts and damage smoke, with no light. Pure presentation; pools, events and fog
## live in CombatFxCore. A simulation position (x, height, z) is drawn at local (x, z), so place this
## node under the same transform as your entities (or a scaled root that maps world units to pixels,
## then set `effect_scale` to 1). With a VisionManager, positions must be in its plane: leave this
## node untransformed.

## E-04 channel: DAMAGE_APPLIED plays impacts (and smoke), ENTITY_DESTROYED a destruction burst.
@export var combat_channel: EventChannel
## Optional: effects at cells the local team does not see are hidden; its own effects always show.
@export var vision: VisionManager
## Optional: resolves the EntityIds of events to entity nodes (or set `core.resolve`).
@export var registry: EntityRegistry
## The team whose effects always show when no `vision` is set.
@export var local_team := 0
## Preallocated emitters per burst kind (muzzle, tracer, impact, destruction); the oldest is reused.
@export_range(1, 512, 1) var max_bursts := 48
## Preallocated damage smoke emitters; the oldest is reused.
@export_range(0, 256, 1) var max_smoke := 16
## Smoke plays on entities below this fraction of their max health.
@export_range(0.0, 1.0, 0.01) var smoke_threshold := 0.35
## Size of the effects in local units per world unit (24 for a 24 px/unit map drawn unscaled).
@export_range(0.01, 1000.0, 0.01, "or_greater") var effect_scale := 1.0

var core: CombatFxCore

# kind -> Array of the node per slot (CPUParticles2D, or Line2D for tracers).
var _nodes: Array[Array] = []
# The soft round texture every particle emitter shares.
var _soft_disc: GradientTexture2D


func _ready() -> void:
	core = CombatFxCore.new(self)
	core.max_bursts = max_bursts
	core.max_smoke = max_smoke
	core.smoke_threshold = smoke_threshold
	core.local_team = local_team
	core.registry = registry
	_soft_disc = CombatFxCore.soft_disc()
	for kind in CombatFxCore.Kind.size():
		_nodes.append([])
	core.make_pools()
	core.vision = vision
	if combat_channel != null:
		core.bind_channel(combat_channel)


func _process(delta: float) -> void:
	core.advance(delta)


func _exit_tree() -> void:
	if core != null:
		core.release()


## An attack fired (see CombatFxCore.on_attack).
func on_attack(attacker_id: int, target_id: int, hitscan: bool) -> void:
	core.on_attack(attacker_id, target_id, hitscan)


## Plays effects for an AttackComponent's attacks (see CombatFxCore.watch).
func watch(component: AttackComponent) -> void:
	core.watch(component)


## Plays miss puffs for a ProjectilePresenter's effects.
func bind_projectiles(presenter: ProjectilePresenter) -> void:
	core.bind_projectiles(presenter)


# --- CombatFxCore view --------------------------------------------------------------------------

func _fx_make(kind: int, index: int) -> void:
	var node: Node2D
	if kind == CombatFxCore.Kind.TRACER:
		var line := Line2D.new()
		line.points = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
		line.width = 0.06 * effect_scale
		line.default_color = Color(1.0, 0.9, 0.5)
		line.visible = false
		node = line
	else:
		node = _emitter(kind)
	node.name = "%s%d" % [CombatFxCore.Kind.keys()[kind].capitalize(), index]
	add_child(node)
	_nodes[kind].append(node)


func _fx_play(kind: int, index: int, at: Vector3, to: Vector3) -> void:
	if kind == CombatFxCore.Kind.TRACER:
		var line: Line2D = _nodes[kind][index]
		line.set_point_position(0, Vector2(at.x, at.z))
		line.set_point_position(1, Vector2(to.x, to.z))
		return
	var p: CPUParticles2D = _nodes[kind][index]
	p.position = Vector2(at.x, at.z)
	p.restart()


func _fx_stop(kind: int, index: int) -> void:
	if kind == CombatFxCore.Kind.TRACER:
		(_nodes[kind][index] as Line2D).visible = false
	else:
		(_nodes[kind][index] as CPUParticles2D).emitting = false


func _fx_show(kind: int, index: int, shown: bool) -> void:
	(_nodes[kind][index] as Node2D).visible = shown


func _fx_move(kind: int, index: int, at: Vector3) -> void:
	(_nodes[kind][index] as Node2D).position = Vector2(at.x, at.z)


# amount, lifetime, size, speed, colors, continuous (sizes and speeds in world units)
func _emitter(kind: int) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	var spec: Array
	match kind:
		CombatFxCore.Kind.MUZZLE:
			spec = [4, 0.1, 0.2, 1.5, [Color(1, 1, 0.8), Color(1, 0.6, 0.2, 0)], false]
		CombatFxCore.Kind.IMPACT:
			spec = [8, 0.3, 0.1, 2.5, [Color(1, 0.95, 0.6), Color(1, 0.5, 0.1), Color(0.6, 0.2, 0.1, 0)], false]
		CombatFxCore.Kind.DESTRUCTION:
			spec = [24, 0.9, 0.3, 3.0, [Color(1, 1, 0.8), Color(1, 0.55, 0.15), Color(0.15, 0.15, 0.15, 0)], false]
		_:
			spec = [8, 1.4, 0.4, 0.5, [Color(0.4, 0.4, 0.4, 0.7), Color(0.2, 0.2, 0.2, 0)], true]
	var size: float = spec[2] * effect_scale
	p.amount = spec[0]
	p.lifetime = spec[1]
	p.local_coords = true
	p.texture = _soft_disc
	# The texture is SOFT_DISC_SIZE pixels wide; scale it to `size` local units.
	p.scale_amount_min = size * 0.6 / CombatFxCore.SOFT_DISC_SIZE
	p.scale_amount_max = size / CombatFxCore.SOFT_DISC_SIZE
	p.initial_velocity_min = spec[3] * effect_scale * 0.4
	p.initial_velocity_max = spec[3] * effect_scale
	p.gravity = Vector2(0, -0.6 * effect_scale) if spec[5] else Vector2.ZERO
	p.direction = Vector2.UP
	p.spread = 20.0 if spec[5] else 180.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size * 0.5
	p.one_shot = not spec[5]
	p.explosiveness = 0.0 if spec[5] else 0.9
	p.color_ramp = CombatFxCore.ramp(spec[4])
	p.emitting = false
	return p
