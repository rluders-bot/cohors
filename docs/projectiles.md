# Projectiles (C-16, M6-03)

Hit resolution is simulation logic. The visible projectile is presentation: it follows simulation
state by ID and never applies damage.

## Simulation

`ProjectileSimulation` (`addons/cohors/dotnet/Combat/ProjectileSimulation.cs`) is pure managed code with
no Godot types and no Node references. A projectile is data, `ProjectileSpec`:

| Field | Meaning |
|---|---|
| `Motion` | `Instant` resolves on its first step; `Travelling` homes on the target at `Speed`; `Arcing` travels the same way with a parabolic height of `ArcHeight` |
| `Speed`, `HitRadius`, `Lifetime`, `Damage` | ground-plane units per second, hit distance, seconds before timeout (0 = never), amount sent to the damage model |
| `DamageType` | the `DamageTypeId` sent with the hit (#337); untyped by default |
| `Blast` | an `AreaEffect` (#341): with a radius above 0 the hit is area damage around the target; none by default |

There is one class for all three kinds. Rules, applied each `Step(dt)` in spawn order:

1. If the target is no longer in the `IProjectileTargetView`, the projectile ends as `TargetLost`. No damage.
2. If the ground-plane distance to the target is at most `HitRadius + step`, the projectile snaps onto the
   target and ends as `Hit`, handing `Damage` to the `IProjectileDamageSink`. A fast projectile cannot tunnel.
   With a `Blast`, the hit goes to the `IAreaDamageSink` instead: area damage centred on the target's ground
   position, sparing the `sourceTeam` given to `Spawn` (unless the blast hits all teams). The event's
   `Applied` is the total over every target. See [combat.md](combat.md#area-damage-341).
3. Otherwise it moves; if its age reached `Lifetime` it ends as `Timeout`. No damage.

Hits use the ground plane (`X`, `Z`) only. Height (`Y`) is presentation, so a 2D and a 3D world resolve
identically. Spawning never applies damage; only a hit does, and only through the sink.

Targets are read through `IProjectileTargetView` by `EntityId` (a snapshot or a table, never a Node), so any
number of projectiles share one target reference and all see it move or die. The view is only as fresh as the host makes it: a target killed during a `Step`
stays visible to later projectiles in that step, and they report `Hit` if they are within hit distance of its last known position, until the host updates the snapshot
or table (for example from the damage sink). Damage leaves through
`IProjectileDamageSink.Apply(in DamageRequest)`: one `Projectile` request with the spec's raw `Damage` and
`DamageType` (#337, untyped by default). The host wires it to the damage model: a `DamageSystem` (which
implements the sink and resolves the request once, see [combat.md](combat.md)), or a Node entity's
`DamageableComponent`.

Each end of flight appends a `ProjectileEvent` (outcome, projectile, source, target, position, applied) that
presentation uses for effects. `States` lists live projectiles with this and the previous tick position.
Deterministic: no clocks, no randomness. Projectile IDs come from their own allocator, so bind them only in
projectile bindings, not next to unit IDs.

## Line of fire

Projectile hit resolution does not consult obstruction. A direct-fire weapon is validated before launch by
the line-of-fire query (see [combat.md](combat.md#direct-fire-line-of-fire-m8-08)); that clear answer is a
launch-time check, not an impact rule. `AttackSystem` runs it for attacks; `ProjectileAttackComponent.launch`
and `AttackBridge.check` do not, so the host must call `LineOfFire` and reject non-clear results before it
spawns a direct-fire projectile. Presentation never calls it and never applies damage.

## Presentation

`ProjectileSimulationBridge` exposes the simulation to GDScript (`spawn`, `step`, `set_targets`,
`set_damage_sink`, `get_states`, `drain_events`, and for blasts `set_area_damage` and `spawn_blast`); the sink is `func(target, amount, source, damage_type: StringName) -> int`
and receives the damage type name given to `spawn_typed` (`ProjectileData.damage_type`; `spawn` and `&""` are untyped). `ProjectilePresenter`
(`features/combat/presentation/projectile_presenter.gd`) reads states through `ProjectileSnapshot`, binds one
visual per projectile with `PresentationBindings`, and re-emits `effect(outcome, position, event)`. The 2D
(`ProjectileAdapter2D`) and 3D (`ProjectileAdapter3D`) adapters are the only difference; both take an optional
visual scene (sprite or mesh) and none of them touches damage. `ProjectileData` is the data resource;
`ProjectileData.spawn(..., source_team)` spawns it (a blast when `blast_radius` > 0, through the
`AreaDamageBridge` given to `set_area_damage`), and `ProjectileAttackComponent.launch(...)` spawns from a unit
with the owner's team.

Demo: `demo/projectiles/projectile_2d.tscn`, `projectile_3d.tscn`. Tests: `tests/csharp/ProjectileSimulationTest.cs`,
`tests/gdscript/test_projectile_presentation.gd`.
