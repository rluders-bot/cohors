# Damage model (C-16)

Health, damage, overkill, death, and repair are defined once, in `DamageModel`
(`addons/cohors/dotnet/Combat/DamageModel.cs`). It is pure managed code with no Godot types, so a
native port can mirror it.

## Rules

- `Apply(amount)` removes `min(amount, current)` health and returns a `DamageResult`: `Applied`,
  `Overkill` (the excess), `Remaining`, and `Destroyed`.
- `Destroyed` is true for the one call that takes health to zero. A dead model ignores damage, so
  death and its events happen once.
- Zero and negative amounts change nothing.
- `Repair(amount)` restores up to `MaxHealth`, returns the health restored, and does nothing for a
  dead model or when `IsRepairable` is false.
- Extension point: armor, resistances, and damage types would transform the amount before `Apply`
  subtracts it. They are not implemented (M6-01).

## How damage reaches each entity kind

| Entity | Entry point | Events |
|---|---|---|
| Simulation entity | `DamageSystem.Apply(target, amount, source)` looks up the model by `EntityId` | `DamageApplied` and `EntityDestroyed` records, in call order, drained by the host with `ClearEvents()` and forwarded to the combat channel |
| Node entity | `DamageableComponent.apply_damage(amount, source)` calls `DamageModelBridge`, which wraps the same `DamageModel` | `GameEvents.DAMAGE_APPLIED` and `ENTITY_DESTROYED` on the component's optional `event_channel` (E-04, see [events.md](events.md)) |

`DamageableComponent` keeps the `on_damage(amount)` and `on_destroyed()` signals for one milestone.
It holds no health arithmetic. Tests: `tests/csharp/DamageModelTest.cs`,
`tests/gdscript/test_damageable_component.gd`.

# Attack, targeting, and range (C-16, M6-02)

`AttackRules`, `AttackModel`, and `AttackSystem` (`addons/cohors/dotnet/Combat/`) decide whether an
attacker may hit a target and then apply damage through the damage model above. No Godot types, no clocks.

## Rules

- Check order: target dead, target friendly (same team, including the attacker itself), out of range,
  height, cooldown. A cooldown never hides an invalid target.
- **Range** is a ground-plane distance in world units (2D: x,y; 3D: x,z), compared as
  `dx² + dy² <= Range²`: a target exactly at `Range` is in range. Entity radii are not added.
- **3D height rule:** height does not change range. `AttackProfile.MaxHeightDifference` is infinite by
  default (ignored); when finite, `|Δheight|` above it fails with `height_out_of_range`.
- **Cooldown:** `AttackModel.Start()` after a landed attack, `Tick(delta)` with caller-supplied seconds.
  Refused attacks never start it.
- Failure reasons (the E-03 `ORDER_FAILED` `payload.reason`): `no_target`, `target_missing`,
  `target_dead`, `target_friendly`, `out_of_range`, `height_out_of_range`, `on_cooldown`.
  `on_cooldown` is reported to the attacker but not published as an order failure.
- `AttackTarget` is a shared handle: it holds an `EntityId` (or a fixed point), never a copied position
  or health. Every attacker or projectile holding the same instance resolves it through an
  `ITargetSource` on each check, so they all see the target move or die; `Retarget` switches all holders.
  A point target is range-checked only and cannot be damaged (projectile resolution is M6-03).
- Target acquisition is not part of this module.

## Entry points

| Entity | Entry point | Events |
|---|---|---|
| Simulation entity | `AttackSystem.TryAttack(attackerId, state, model, target)` | `AttackStarted`, `AttackCompleted`, `AttackFailed` buffers, plus the damage model's `DamageApplied`/`EntityDestroyed` (E-04) |
| Node entity | `AttackComponent.try_attack(target)` (`MeleeAttackComponent.attack`) via `AttackBridge` | `ORDER_FAILED` on the component's `event_channel`; damage through the target's `DamageableComponent` |
| Node entity, ranged | `ProjectileAttackComponent.launch(simulation, target_id, target)` spawns through `ProjectileSimulationBridge`; an optional `AttackTarget` (which must hold a unit; point handles are refused) is validated by the same `AttackBridge` rules | `projectile_launched(id)`; hits, timeouts and the damage sink are in [projectiles.md](projectiles.md). The host must provide targets (`SetTargets`) and call `SetDamageSink`; without a sink a hit applies zero damage |

`attack_failed(reason)` and `applied_damage(damage)` / `projectile_launched(id)` signals remain for
one milestone. Tests: `tests/csharp/AttackSystemTest.cs`, `tests/gdscript/test_attack_component.gd`.

# Squads and abilities (C-19, M6-06)

`Squad` and `Ability` (`addons/cohors/dotnet/Gameplay/`) are a grouping layer and a data-plus-hook
model. Neither runs a simulation of its own; no Godot types except the `AbilityDefinition` Resource.

## Squads

- Members are unique `EntityId`s in join order. The first member leads; when the leader is removed or
  destroyed (`NotifyDestroyed`), the earliest remaining live member leads, or `Leader` is
  `EntityId.Invalid` and a `SquadLeaderChanged` event reports it.
- `IssueMove` / `IssueAttack` deliver one order to each live member exactly once through an
  `ISquadOrderSink` (the command layer or a test double). Move slots come from the M3-07
  `FormationAssignment`; a member without a slot goes to the anchor. Removed or dead members get nothing.
- Events (`SquadMemberAdded`, `SquadMemberRemoved`, `SquadLeaderChanged`, `SquadOrderIssued`) are
  buffered for the host to drain with `ClearEvents()`. No catalog event was added.

## Abilities

- `AbilityDefinition` (Resource) holds id, cooldown, range, target rule (`Hostile`, `Friendly`, `Any`),
  an `EffectId`, and an `Amount`.
- `Ability.TryUse` checks cooldown, target existence, liveness, team rule, then range (inclusive).
  A refusal returns an `AbilityFailure` (reason string for E-03 `OrderFailed`) and never starts the
  cooldown; a success starts it and runs the effect once.
- **Extension point:** implement `IAbilityEffect.Apply(in AbilityContext)` using public contracts
  (`DamageSystem`, economy, commands) and register it under an effect id in `AbilityLibrary`.
  `DamageBoltEffect` is the one shipped example. Buffs, auras and scripting are out of scope.

Tests: `tests/csharp/SquadAbilityTest.cs`.
