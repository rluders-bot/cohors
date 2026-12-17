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

## GDScript side

`CollectableComponent` keeps its `on_collected(amount)` / `on_depleted()` signals for one milestone and
delegates all arithmetic to `EconomyModule`. Assign `channel` to also emit `GameEvents.RESOURCE_COLLECTED`
(subject = node, other = collector, payload `resource_type`, `amount`, `remaining`) and
`GameEvents.RESOURCE_DEPLETED` (E-05). Call `use_economy()` to share one `EconomyModule` between nodes.
`ResourceEntity` creates a `CollectableComponent` when its scene has none.

Out of scope here: harvesting AI, worker states, drop-off pathing, UI and trading.
