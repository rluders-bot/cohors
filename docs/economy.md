# Resource economy (C-17, M6-04)

Source: `godot/addons/cohors/dotnet/Economy/`. Tests: `tests/csharp/ResourceEconomyTest.cs`,
`tests/gdscript/test_collectable_component.gd`.

## Resource node versus stockpile or wallet

| | Resource node (`ResourceEconomy`) | Stockpile / player wallet (`ResourceStock`) |
|---|---|---|
| What it is | World state: an entity with an `EntityId`, one resource type and an amount | What an owner already holds, per resource type |
| Operations | `Collect`, `Deplete`, `CollectInto` | `Deposit`, `Withdraw` |
| Capacity | None; it only has what is left | Optional per-type capacity; deposits over it are refused |
| End state | Depletes at zero, emits `ResourceDepleted` once | Never "depletes"; withdrawing to zero is normal |
| Identity | Keyed by `EntityId` (Node or simulation entity) | Owned by a player, building or unit; no entity ID needed |

Amounts are integers. A collection never returns more than was requested, remains, or (for
`CollectInto`) fits in the stock, and a node only loses what the stock accepted.

## Contract

- `Collect(node, requested, collector)` returns the amount actually taken. Zero, negative, unknown and
  depleted requests return 0 and emit nothing. Each call mutates the node before it returns, so two
  collectors never receive the same unit.
- `ResourceCollected(Node, Type, Amount, Remaining, Collector)` is raised after the node changed.
  `ResourceDepleted(Node, Type)` follows it exactly once, when the node reaches zero. A node created at 0
  never emits it.
- Works through the `EntityId`, not a scene node, so it does not require a `BaseEntity` owner.

## Resource sources and salvage (M11-03)

A node is the single-type, finite case of a *source*: an entity holding one or more `ResourceQuantity`
values under a `SourcePolicy`. Natural deposits and wreckage share one accounting path.

- `AddSource(id, quantities, policy)`; `AddSalvage(wreck, yield)` is the finite adapter and refuses a yield
  with nothing positive in it. **Creating salvage is a host/game decision**: destroying an entity never
  registers a source, so nothing is minted without an explicit call. The yield is game data.
- `ExtractInto(source, type, stock, requested, collector, expectedRevision)` is the atomic extraction. The
  amount is limited by the source and by the stock's room, the source loses exactly what the stock accepted,
  and a full stock leaves the source untouched. `Collect` / `CollectInto` use the node's first type.
- Policies: `Finite` (only shrinks), `Renewable` (host calls `Replenish`, capped at the registered amount),
  `ExternallyReplenished` (host calls `Replenish`, no ceiling). The economy never replenishes by itself.
- `Revision(id)` increases on every change; passing it as `expectedRevision` makes a stale extraction return 0.
- `ResourceDepleted` is raised when every type reaches zero, once per depletion; refilling a depleted
  replenishable source re-arms it. `Remaining` in `ResourceCollected` is the remaining of that type.
- `RemoveNode` drops the source silently; later extractions return 0. Concurrent collectors are served in
  call order, each seeing the result of the previous one.
- Task workflows (M8-01/M8-03) call `ExtractInto`; selecting a source is theirs, not the economy's.
  GDScript reaches this through `EconomyModule` (`add_source`, `add_salvage`, `extract_into`, `replenish`,
  `revision`, `remaining_of`).

## GDScript side

`CollectableComponent` keeps its `on_collected(amount)` / `on_depleted()` signals for one milestone and
delegates all arithmetic to `EconomyModule`. Assign `channel` to also emit `GameEvents.RESOURCE_COLLECTED`
(subject = node, other = collector, payload `resource_type`, `amount`, `remaining`) and
`GameEvents.RESOURCE_DEPLETED` (E-05). Call `use_economy()` to share one `EconomyModule` between nodes.
`ResourceEntity` creates a `CollectableComponent` when its scene has none.

Out of scope here: harvesting AI, worker states, drop-off pathing, UI and trading.
