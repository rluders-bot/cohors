# Logical squads and group membership (C-19, M9-01)

A **squad** is persistent logical membership: a set of `EntityId`s that a player or game commands
together while every member stays an independently simulated entity. It replaces the M6-06 `Squad`
prototype (ADR-027); `Ability` is unchanged ([combat.md](combat.md)).

| Concept | What it is | Lifetime | Where |
|---|---|---|---|
| Squad | persistent logical membership, optional leader | until dissolved | `SquadRegistry` (this page) |
| Selection | the player's current picks | transient, per player | [selection.md](selection.md) |
| Formation | spatial slot arrangement for one move order | per order | [formation.md](formation.md) |

A squad owns no position, health, movement or Node, and is never a simulated entity. Aggregate health,
morale, reinforcement, loadouts and squad AI are out of scope; a game keeps them next to the squad,
keyed by `SquadId`.

Code: `godot/addons/cohors/dotnet/Gameplay/SquadRegistry.cs` (membership kernel) and `SquadOrders.cs`
(order fan-out). Tests: `godot/tests/csharp/SquadRegistryTest.cs`.

## Invariants

1. An entity belongs to at most one squad. Larger groupings are made by grouping squads, not by
   overlapping membership.
2. `SquadId` is slot index plus generation, scoped to one `SquadRegistry` (one world). A dissolved
   squad's ID stays stale after its slot is reused.
3. Members are `EntityId`s, validated against a liveness callback (for example
   `EntityRegistryView.contains`). Invalid and stale IDs are never added.
4. Members are ordered by join sequence, squads by index. Events carry one registry-wide, increasing
   sequence number, so equivalent inputs give equal snapshots and events.
5. The leader is optional metadata: always a member or `EntityId.Invalid`. It does not own the squad.
6. Snapshots (`SquadSnapshot`) are immutable copies; later changes never alter them.

## Lifecycle policies

| Operation | Policy |
|---|---|
| Join (`Add`) | The entity must be live and in no squad. The first member becomes leader. Otherwise `AlreadyMember`, `StaleEntity`, `InvalidEntity` or `UnknownSquad`. |
| Leave (`Remove`) | The member must be in that squad (`NotMember` otherwise). A leaving leader is replaced by the leader policy. |
| Transfer | One atomic change: leaves the old squad (reason `Transferred`) and joins the new one. On any failure the old membership is unchanged. `SameSquad` and `NotMember` are rejected. |
| Despawn | `Despawn(id)` / `Prune()` remove members that left the world (reason `Despawned`). The host calls them, typically from the `ENTITY_DESPAWNED` event of the `EntityRegistry`; `Prune()` is the safety net. |
| Empty squad | `EmptySquadPolicy.Keep` (default): the squad stays, empty, with no leader. `Dissolve`: it ends when its last member leaves. |
| Dissolve | Every member leaves (reason `Dissolved`, join order), then the squad ends and its ID goes stale. |
| Leader | Default election is the earliest surviving join (`EarliestJoinLeaderPolicy`); a game passes its own `ISquadLeaderPolicy`. A policy answer that is not a member falls back to the earliest member. `SetLeader(squad, member)` designates one; `SetLeader(squad, EntityId.Invalid)` re-elects. |

## Batches and events

`Apply(changes)` takes `SquadChange.Add / Remove / Transfer / SetLeader` items. Each sees the effect of
the earlier ones. If any is invalid the **whole batch is rejected**: nothing changes, no event is
produced, and `SquadBatchResult.Failures` lists every rejected index with its `SquadFailure`.
Single-operation methods are one-item batches.

Events (`SquadEvent`: `Created`, `Dissolved`, `MemberAdded`, `MemberRemoved`, `LeaderChanged`) are
produced in the order the changes happen and drained with `DrainEvents()`. A transfer reads as
`MemberRemoved(Transferred)`, optional `LeaderChanged` in the old squad, then `MemberAdded` in the new
one. They are C# values; no entry was added to the `GameEvents` catalog.

## Commands

`SquadOrders` expands a squad order into one order per member through an `ISquadOrderSink` (the
command layer or a test double), so each member keeps its own validation and simulation.

- `SquadOrders.Issue` takes a game-supplied per-member callback: the core prescribes no tactics.
- `SquadOrders.Attack` and `SquadOrders.Move` are the two built-ins. `Move` takes slots from the
  C-11 `FormationAssignment`; a member without a slot goes to the anchor.
- Each live member gets at most one order. The sink returns `false` to refuse; non-live members are not
  called. `SquadOrderResult` lists `Accepted` and `Rejected` (with `NotLive` or `Refused`), so a partial
  order is never reported as complete and no order is silently dropped.
- Selecting a squad means selecting its snapshot's member IDs through the normal by-ID selection path,
  so individual selection and command paths are unchanged.

## GDScript and despawn

`SquadRegistryBridge` is the GDScript face over one shared `SquadRegistry`: every squad it creates lives in
the same registry, so the one-squad-per-entity rule, atomic transfer and batches hold across all of them.

- `create_squad(id)` returns a `SquadBridge` handle for one squad: `add`, `remove`, `get_members`,
  `get_leader`, `issue_move` / `issue_attack`, and per-squad signals (`member_added`, `member_removed`,
  `leader_changed`, `order_issued`, one `move_requested` / `attack_requested` per live member).
- The registry face owns what spans squads: `transfer(member, to_squad)`, `apply(changes)` (a batch of
  `{op, squad, member}` Dictionaries with `op` = `add` / `remove` / `transfer` / `set_leader`; it returns
  `{index, reason}` failures and changes nothing unless it is empty), `dissolve`, `squad_of`,
  `get_squads`, `set_alive` and the despawn adapter. Its signals carry every squad: `squad_created`,
  `squad_dissolved`, `member_added`, `member_removed` (with the reason: `left`, `transferred`,
  `despawned`, `dissolved`) and `leader_changed`.
- Squads cross as packed `int`s (`SquadBridge.get_squad()`); `0` is no squad. A dissolved squad's ID
  stays stale, and its handle is empty, accepts no member and issues no order.
- `bind_entity_events(channel)` is the despawn adapter: it subscribes to the `EventChannel` of the
  `EntityRegistry` and removes a member from whichever squad holds it on `entity_despawned`.
- Liveness is the host's (`set_alive`) and is shared by every squad of the registry: a member marked down
  cannot join and is skipped in leader succession and orders.

`SquadBridge.new()` still makes a standalone squad on a private registry, for a host with a single squad;
two standalone squads do not see each other's members.

Tests: `godot/tests/gdscript/test_squad_registry_bridge.gd` and `test_squad_ability_bridge.gd`.

## Demo

`godot/demo/squads/` (2D and 3D, launcher entry "Squads") puts two squads and two individual units on one
`SquadRegistryBridge`: a squad order becomes one move per member to its formation slot, individual units
are ordered directly, and transfer, despawn and dissolve change membership without touching the units.
Tests: `godot/tests/gdscript/test_squads_demo.gd`.

`godot/demo/combat/` (M6-08, launcher entry "Combat and squads") gives two squads one formation order and
one attack order each, and binds an `AbilityBridge` ability to a squad's current leader. Tests:
`godot/tests/gdscript/test_combat_demo.gd`.
