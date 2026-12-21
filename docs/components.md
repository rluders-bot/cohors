# Component access (C-22)

Components are child nodes of an entity's `Components` node, and they extend `BaseComponent`.
Framework and user code resolve them **by type**, never by node name:

```gdscript
var selectable := unit.get_component(SelectableComponent) as SelectableComponent
if selectable != null:
    selectable.select()

if unit.has_component(AttackComponent):  # MeleeAttackComponent and ProjectileAttackComponent match
    ...
```

- `get_component(type: Script)` returns the first child of `Components` that is an instance of
  `type` or of a subclass, in scene order. It returns `null`, with no error, when nothing matches,
  when the entity has no `Components` node, or when `type` is `null`.
- `has_component(type)` is `get_component(type) != null`.
- Renaming a component node changes nothing. Strings are not accepted; pass the class
  (`class_name`) or any `Script`.
- When several components match, the first in scene order wins. There is no priority and no cache.

Tests: `tests/gdscript/test_typed_components.gd`. It also checks that no `get_component("...")` or
`has_component("...")` remains in the addon or the demos.

## Minimal entity contract (any host, 2D or 3D)

Feature components (`DamageableComponent`, `AttackComponent`, `ProductionComponent`,
`CollectableComponent`) do not require a `BaseEntity` (a `Node3D`). Their owner can be any node,
`Node2D` included, that meets this contract (`BaseComponent.is_entity(node)`):

| Member | Meaning |
|---|---|
| `entity_id: int` | The node's packed `EntityId`; `EntityId.INVALID` while it has none. Components read it, never write it. |
| `team: int` | The team used by hostile/friendly checks. |
| `Components` child node | Parent of the component nodes; `BaseComponent.find_on(entity, type)` looks there. |
| `global_position` | Optional: `Node2D` gives ground `(x, y)`, `Node3D` gives `(x, z)` for range checks. |

Components must be owned by the entity (`component.owner = entity`). `DamageableComponent` asserts the
contract in `_ready`; `ProductionComponent` and `CollectableComponent` fall back to `EntityId.INVALID` or a
process-local ID when the contract is missing. `UnitEntity2D` and `BaseEntity` already satisfy it.

## Squads and abilities from GDScript (C-19)

`SquadRegistryBridge`, `SquadBridge`, `AbilityLibraryBridge` and `AbilityBridge` (`dotnet/Gameplay/`) expose `SquadRegistry` and `Ability`.
`SquadRegistryBridge` is one shared registry (transfer, batches, dissolve, despawn adapter) and
`create_squad()` returns a `SquadBridge` handle per squad; see [squads.md](squads.md).
IDs cross as packed `int`s. `SquadBridge` emits `member_added`, `member_removed`, `leader_changed`,
`order_issued`, and one `move_requested` / `attack_requested` per live member when an order is issued;
liveness is the host's (`set_alive`) and positions are passed as a Dictionary. `AbilityBridge.try_use()`
takes the target state as a Dictionary, returns `""` or the E-03 reason and emits `ability_used` /
`ability_failed`. Effects are signals: `AbilityLibraryBridge.register_effect(effect_id)` reserves the id
and `effect_requested` carries the use to the game. No GDScript `Callable` is stored on the C# side,
because lambdas do not survive crossing the boundary.
