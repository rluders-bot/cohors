# Logistics network (M11-05)

An optional, explicit, directed graph that answers "is supply connected" and "can this much flow fit". It is separate from
`NavigationWorld` (where movers travel), `ResourceEconomy` (quantities), control points (objectives) and the ownership
service (who owns what). Code: `godot/addons/cohors/dotnet/Logistics/`. Tests: `godot/tests/csharp/LogisticsGraphTest.cs`,
`LogisticsBenchmarkTest.cs`. Cost: [performance/logistics](performance/logistics/report.md).

## Model

- `LogisticsGraph` holds nodes and edges with stable IDs (`NodeId`, `EdgeId`: counters from 1, never reused, 0 invalid).
  A node has an `Anchor` (`EntityId` of the host's building or control point; the graph only stores it), an owner, an
  `AccessPolicy` and an enabled flag. An edge is directed, with owner, policy, enabled flag, optional `Capacity`
  (null = unlimited) and `Cost` (non-negative). Parallel edges and cycles are allowed; add a second edge for the reverse direction.
- Owner and requester are `TeamId` (the integer team of the ownership service, M9-03). `null` is the neutral owner / an
  anonymous requester. `AccessPolicy` is `Public`, `OwnerOnly` or `AllowList(teams)`. Hosts that react to
  `OWNERSHIP_CHANGED` call `SetNodeOwner` / `SetEdgeOwner`; the graph never reads entities or the SceneTree.
- No resource balances live here. Consumers that move resources transact through `ResourceEconomy` themselves.

## Revisions and commit

Mutations are staged and applied by `Commit(tick)` at the tick boundary, in staging order. Readers use
`graph.Current` (a `LogisticsSnapshot`) which never changes underneath them. A commit that changed anything publishes a
new snapshot and advances `Revision` by one; a commit that changed nothing (including setting a value to what it is) does
not. `CommitReport` lists each mutation's outcome (`Applied`, `StaleId`, `UnknownEndpoint`, `InvalidValue`) and the
changed node and edge IDs. Removing a node removes its edges.

## Queries

`snapshot.ConnectivityBatch` and `FlowBatch` are pure and return results in input order.

- Connectivity: `Connected` (lowest total cost, then fewest hops, then lowest IDs) or `Unreachable` with
  `SourceBlocked`, `TargetBlocked` or `NoRoute`, or `UnknownNode` for a stale ID.
- Flow (units per tick, summed over all usable routes): `Feasible`, `InsufficientCapacity` (route exists; `MaxFlow` and the
  minimum-cut `Bottleneck` edge IDs are returned), `Unreachable`, `UnknownNode`, `InvalidDemand`.
- A disabled node or edge, or one whose policy denies the requester, is skipped. Every result carries the revision it was
  computed at; `graph.IsCurrent(rev)`, or `LogisticsQueryCache` (drops every entry on the first query after a revision
  change), tell a caller whether it must ask again. Invalidation is per revision, not per query.

No runtime cost when unused: nothing is registered globally or ticked; the module exists only when a host creates a graph.

## Out of scope

Transport units, pathfinding, traffic, road construction, terrain wear, automatic supply rules, resource accounting, UI.
