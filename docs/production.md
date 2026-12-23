# Production queues (C-18, M6-05)

A building holds an ordered queue of items. One item is in progress at a time; progress advances only when
time is handed to the queue. The module reports what happened (E-06) and never spawns anything: **the game
listens for `ProductionCompleted` and decides what to instantiate and where.** The module never
instantiates a scene.

## Pieces

| Piece | Where | Role |
|---|---|---|
| `ProductionQueue` | `addons/cohors/dotnet/Production/ProductionQueue.cs` | The rules: order, capacity, per-item duration, progress, cancel, completion. Plain C#. |
| `ProductionSystem` | `.../ProductionSystem.cs` | One queue per producer `EntityId`, all advanced by `Step()` once per simulation tick. For simulation entities. |
| `ProductionModel` | `.../ProductionModel.cs` | GDScript-facing handle on one queue; Godot signals `queued`, `started`, `progress`, `completed`. |
| `PopulationLedger` | `addons/cohors/dotnet/Economy/PopulationLedger.cs` | Population capacity per team (#343). Queues reserve from it when an item starts. |
| `PopulationModule` | `addons/cohors/dotnet/Economy/PopulationModule.cs` | GDScript face of the ledger; `population_changed(team, used, capacity)`. |
| `ProductionComponent` | `addons/cohors/features/construction/production_component.gd` | The Node path for buildings. Maps item handles to `PackedScene`s, emits GDScript signals and E-06 events. Replaces `QueueComponent` and `ConstructionManager` (ADR-027: deleted, no shim). |

Both paths run the same `ProductionQueue`, so a Node building and a simulation building follow the same rules.

## Rules

- An item is `(Handle, Kind, DurationSeconds, Cost)`. `Handle` is an opaque key the caller owns (the component
  keeps the `PackedScene` under it). Duration is **per item**; a negative or non-finite duration or negative
  cost is rejected.
- `ProductionPolicy`: `MaxQueueSize` (default 5, the item in progress counts) and `CancelRefundFraction`
  (default 0). A full queue rejects the item, leaves the queue unchanged, and the caller warns.
- Events on one call, in order: `Queued`, then `Started` (or `Blocked`, see Population) if the queue was idle; on advance, per item touched
  `Progress`, `Completed`, then the next item's `Started`. Each fires once. Progress is strictly increasing,
  ends at exactly 1, and never exceeds it. Time left over after a completion carries into the next item.
  A zero-duration item completes on the next advance.
- Cancel (`index` 0 is the item in progress) refunds `floor(cost * CancelRefundFraction)`, so **nothing
  unless the policy says so**. The queue only reports the amount; the listener applies it to its economy
  (C-17). Cancelling the active item starts the next one from zero.

## Population (#343)

`PopulationLedger` holds, per team (an `int`, negative = neutral, refused), **capacity** = the sum of what its
entities `provide`, never above the ledger's hard maximum (200 by default, `SetHardMaximum`), and **used** = the
sum of what its entities `cost` plus what production has reserved. The host keeps it in step with the world:

- `Add(entity, team, provides, costs)` when a unit spawns or a building's **construction completes** (a site
  under construction provides nothing); `Remove(entity)` when it dies or is removed.
- When a provider dies, capacity drops and can fall below used. Nothing is killed; production only waits.
- `Changed` (`population_changed` on `PopulationModule`) fires once per call that changes a team's numbers.
  Forward it to a channel as `GameEvents.POPULATION_CHANGED` (payload `team`, `used`, `capacity`).

A queue built with a ledger and a team (`new ProductionQueue(producer, policy, sink, ledger, team)`,
`new ProductionSystem(step, sink, ledger)` + `Register(producer, policy, team)`, or
`ProductionComponent.use_population(module, team)`) uses `ProductionItem.Population`:

- **Checked when the item would start, not when queued.** A queue full of items that do not fit is fine.
- If the head item does not fit, the queue holds: `Status == PopulationBlocked`, one `Blocked` event
  (`production_blocked`, `PRODUCTION_BLOCKED`), the items stay, time does not count. Each `Advance` / `Step`
  retries; when it fits, `Started` fires and that advance's time counts.
- **Reserve on start, release on cancel.** Cancelling the item in progress releases its population;
  cancelling a blocked or waiting item releases nothing. `ProductionSystem.Unregister` and freeing a
  `ProductionComponent` drop the items and release.
- On completion the reservation is released **right before** `Completed`, so the listener that spawns the unit
  calls `Add` with its cost in the reservation's place, and the next item then checks the updated numbers.
- Population 0 never waits; without a ledger, `Population` is ignored.

## Time

- Simulation producers: the host that owns the tick calls `ProductionSystem.Step()` once per fixed step
  (progress advances by `StepSeconds`, never by a frame delta). Producers step in registration order.
- Node buildings: `ProductionComponent` advances from `_physics_process` by default, or from the simulation
  tick with `follow_simulation(driver)` (a fixed step per tick). It does not use `_process`.

## Events (E-06)

`GameEvents.PRODUCTION_QUEUED/STARTED/PROGRESS/COMPLETED`, subject = the producer's `EntityId`
(see [events.md](events.md)). `ProductionComponent` emits them to its optional `channel` while the building
has an `EntityId`.

## Not here

Build placement, construction sites, worker assignment, tech trees, UI. Prerequisites are checked by the caller through the generic
`IRequirementGate` (see [requirements.md](requirements.md)) before it enqueues. The economy and
demo (M6-04, M6-07) consume this module through the events and `CancelResult.RefundAmount`.

Tests: `tests/csharp/ProductionQueueTest.cs`, `tests/csharp/PopulationLedgerTest.cs`,
`tests/gdscript/test_production_component.gd`, `tests/gdscript/test_genre_demos.gd` (the base-builder counter).
