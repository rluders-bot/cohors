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
