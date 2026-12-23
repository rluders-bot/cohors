class_name ProjectileData
extends Resource
## Data that defines a projectile (C-16, M6-03). Instant, travelling, and arcing projectiles are values
## of this resource, not classes. It holds no scene: the visual is a presentation concern (see
## ProjectilePresenter) and never owns damage.

enum Motion { INSTANT = 0, TRAVELLING = 1, ARCING = 2 }

@export var motion: Motion = Motion.TRAVELLING
## Ground-plane units per second (ignored by INSTANT).
@export_range(0.0, 1000.0, 0.1, "or_greater") var speed: float = 12.0
## The projectile hits when its ground-plane distance to the target is at most this.
@export_range(0.0, 100.0, 0.05, "or_greater") var hit_radius: float = 0.5
## Seconds before an unresolved projectile times out; 0 means never.
@export_range(0.0, 600.0, 0.1, "or_greater") var lifetime: float = 5.0
## Raw damage handed to the damage sink on a hit.
@export var damage: int = 10
## Damage type handed to the damage sink with every hit (#337); empty is untyped.
@export var damage_type: StringName = &""
## Peak height of an ARCING projectile; presentation only, hits ignore height.
@export_range(0.0, 100.0, 0.1, "or_greater") var arc_height: float = 0.0


## Spawns this projectile in `simulation`. Returns its ID, or EntityId.INVALID for an invalid target.
func spawn(simulation: ProjectileSimulationBridge, source: int, target: int, start: Vector3) -> int:
	return simulation.spawn_typed(source, target, start, motion, speed, hit_radius, lifetime, damage, arc_height,
		damage_type)
