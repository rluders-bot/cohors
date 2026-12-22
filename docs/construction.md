# Building placement and construction sites (M8-04)

Placement is a world transaction: a **preview** is read-only, a **commit** revalidates against the current
world and reserves the footprint atomically, and the accepted placement becomes a **construction site** that
builders (or the simulation tick) advance with integer work. The module reports what happened and never
spawns anything: **the game listens for `Completed`, instantiates the building and binds it to the
reservation token.** It is plain C# (no Godot types, no scenes), like [production queues](production.md),
which it does not replace: a production queue makes items, a site puts one building in the world.

## Pieces

All under `addons/cohors/dotnet/Construction/`.

| Piece | Role |
|---|---|
| `Footprint`, `PlacementShape` | A polygon in local units around the pivot; `ToWorld(position, rotation)` gives the shape the adapter sees. Quarter turns are exact. |
| `IPlacementWorld` | The host adapter: read-only `Query`, atomic `TryReserve`, `Release`, `IsReserved`, `Revision`. |
| `IPlacementConstraint` | Game rules (terrain, slope, proximity, territory, regions). `DelegatePlacementConstraint` wraps a lambda. |
| `PlacementRequest`, `PlacementResult` | The request/result contract: status, first `Reason`, every `Violation`, the world revision. |
| `PlacementValidator` | Read-only validation: request, owner, footprint against the world, then constraints in registration order. |
| `ConstructionSystem` | `Preview`, `Commit`, `CommitBatch`, `Contribute`, `Cancel`, `Fail`, `Step`, and the event sink. |

## The adapter (no grid assumed)

The host implements `IPlacementWorld` over whatever it has: a navigation grid (C-08 can be one adapter), hex
cells, a continuous index. The framework never rasterises a footprint; the adapter decides what the polygon
covers and what counts as overlap. Requirements:

- `Query` changes nothing. `TryReserve` reserves the whole footprint or nothing; two overlapping reservations
  never both succeed. A host that cannot guarantee that must not implement the interface (the commit would
  otherwise be best-effort).
- `Release` returns true only for the call that released a live token.
- `Revision` changes whenever occupancy or terrain changes.

**2D and 3D.** The first slice is ground-plane footprints: 2D maps XY to `(X, Y)`; 3D maps XZ with
`PlacementPoint.FromXZ`. The same request, validator and system run in both. Stacked floors and arbitrary
vertical volumes are out of scope.

## Placement

- `Preview(request)` never mutates the world or any site. It ignores `ExpectedRevision`.
- `Commit(request)` revalidates with the same code, then reserves. A preview never authorises a commit; set
  `ExpectedRevision` to the revision a preview returned to make the commit fail as `StaleRevision` if the world
  moved on.
- Reasons: `InvalidRequest`, `NoWorld` (no adapter), `StaleOwner`, `OutOfBounds`, `Occupied`, `Constraint`
  (the constraint's name is in the violation's `Source`), `StaleRevision`, `DuplicateRequest` (a live site
  already has that `RequestId`), `ReservationFailed` (the adapter refused; nothing is created).
- `CommitBatch` commits in ascending `RequestId` order (ties keep input order), so of two overlapping requests
  the lower ID always wins, on every run.
- Constraints must be pure; exceptions they throw propagate, they are not swallowed.

## Site lifecycle

`Reserved → UnderConstruction → Completed`; `Reserved` and `UnderConstruction` can become `Cancelled` or
`Failed`. A site records its `SiteId` (sequential from 1 in commit order), owner, definition key, reservation
token, integer required/completed work, state and revision. `TryGetSite` returns a read-only copy.

- `Contribute(site, builder, amount, tick)`: zero or negative work and an invalid builder are rejected;
  a repeat of site+builder+tick is `Duplicate`, an older tick is `StaleTick`; work beyond what is left is
  clamped. The first applied work starts the site; reaching the requirement completes it. Who may build, at
  what rate, and which builder goes where is game policy; the system holds none.
- `Step()` is the simulation tick: it adds each site's `PassiveWorkPerTick` (default 0) in site-ID order,
  then advances `Tick`. Call it once per fixed step, after `SimulationWorld.Step`.
- `Cancel` / `Fail` release the reservation exactly once and are rejected for an unknown or final site.
- **Completion** fires once. The `Completed` event carries the final `ConstructionSiteInfo` with the
  reservation token; ownership of the occupancy moves to the host, which spawns the building, binds it to the
  token, and calls `IPlacementWorld.Release` when that building is destroyed. The system does not release it.
- Sinks run synchronously and may call `Cancel`/`Fail`. A site a sink ended during `Started` is not also
  completed, and `Step` walks a snapshot so a removed site never makes another skip its passive work.
- Final sites are forgotten (the host keeps the event's `ConstructionSiteInfo`); a request ID can be reused
  once its site ended.

## Events

Transition-only, no per-frame progress: `Placed`, `Started`, `Completed`, `Cancelled`, `Failed`, each with
the site copy, the tick, a detail string, and `ReservationReleased` (true when a cancel/fail released the
reservation). Progress is read from `TryGetSite` or the `Contribute` result. No catalog ID is assigned yet.

## GDScript facade

Two Godot classes in the same folder put the core within reach of GDScript; the C# core does all the work.

- `BuildingDefinition` (a `Resource`): `DefinitionKey`, `Size` (a rectangle around the pivot) or `Outline` (any
  polygon; wins when non-empty), `RequiredWork`, `PassiveWorkPerTick`. Author one `.tres` per building.
- `ConstructionBridge` (a `RefCounted`): one `ConstructionSystem`.
  - `configure(world)` takes the adapter as any object with `get_revision()`, `query(outline) -> int`
    (0 free, 1 out of bounds, 2 blocked), `try_reserve(outline) -> int` (token, 0 refuses), `release(token)` and
    `is_reserved(token)`, under the same contract as `IPlacementWorld`. `outline` is the footprint in world space
    (`PackedVector2Array`). `configure(null)` makes every placement `NoWorld`; a new adapter is refused while sites
    are live. A freed adapter object refuses everything and reports an error.
  - `add_constraint(name, method)` / `remove_constraint(name)`: `method(request: Dictionary, outline) -> String`,
    `""` when allowed. It must be a **bound method**: GDScript lambdas do not survive being kept on the C# side, so
    they are refused. A return that is not a String rejects (fail closed).
  - `preview(request)`, `commit(request)`, `commit_batch(requests)`: a request is a Dictionary with `definition`,
    `request_id`, optional `owner` (packed `EntityId`), `position` (`Vector2`), `rotation`, `expected_revision`,
    `payload`. Results are Dictionaries: `accepted`, `reason`, `violations` (`reason`, `source`, `detail`),
    `world_revision`, `site`. Reasons and states are the C# enum names.
  - `contribute_batch(sites, builders, amounts, tick)`: packed arrays, one status per element (0 applied, 1 invalid
    amount, 2 unknown site, 3 duplicate, 4 stale tick, 5 invalid builder). Builder work crosses the boundary once
    per tick, never per builder. Uneven arrays or a negative tick apply nothing and report an error.
  - `step()`, `cancel(site, detail)`, `fail(site, detail)`, `get_site(site)` (empty when unknown or final),
    `get_tick()`, `get_active_site_count()`.
  - Signals `site_placed(site)`, `site_started(site)`, `site_completed(site)`, `site_cancelled(site, detail,
    reservation_released)`, `site_failed(...)`, fired synchronously from inside the call that caused them.
- **2D and 3D.** A 2D host passes `Vector2(x, y)` and `Node2D.rotation`; a 3D host passes `Vector2(x, z)` and
  `-rotation.y` (Godot's positive Y rotation turns +X toward -Z, the ground plane's angle turns +X toward +Z).
- **Completion handoff.** `site_completed` carries `reservation`: the host spawns the building, keys it by that token
  and calls its own adapter's `release(token)` when the building is destroyed.

Demo: `demo/construction/` (2D and 3D, same script): previews against a terrain rule, a pinned commit, a batch where
the lower request id wins, builders in one batch per tick, passive work, a cancellation, and the host spawning
buildings on completion. Its adapter (`demo_placement_world.gd`) is one possible host choice, not a framework grid.

Tests: `tests/csharp/ConstructionSystemTest.cs` (grid adapter, gridless box adapter, refusing adapter),
`tests/gdscript/test_construction_bridge.gd` (the facade with a GDScript adapter) and
`tests/gdscript/test_construction_demo.gd` (the demo scenario in 2D and 3D).

Cost: [performance/construction/report.md](performance/construction/report.md) (placement batches and 1,000 sites
taking work; local runs only, not the reference machine).

## Build sidebar (#14)

`addons/cohors/features/construction/ui/construction_sidebar.gd` (`ConstructionSidebar`, a `PanelContainer`) is the
player-facing Command & Conquer flow on top of the facade: build first, then place the finished building.

- **Queue and progress** are a C# `ProductionModel` (C-18) keyed by the sidebar's own handles; a building takes
  `RequiredWork / work_per_second` seconds. `advance(seconds)` is the only clock (`auto_advance` calls it from
  `_physics_process`; a host with a tick turns that off). While any building is ready, `advance` does nothing: the
  next one waits until the ready one is placed or dropped.
- **Placement** is the bridge's: every ghost move is `preview()` (read-only), the click is `commit()` with
  `request_id` counting up from `request_id_base`. On acceptance the sidebar calls `contribute_batch` once with the
  definition's whole `RequiredWork` and the producer as builder, so `site_placed`, `site_started` and
  `site_completed` fire synchronously and the host's usual completion handler spawns the building. Then
  `building_placed(definition, site)` fires with the completed site. If a listener ends the site before it
  completes, the building stays ready and placement goes on.
- **Cancel**: right click or Escape during placement returns the building to ready (nothing lost); right click on a
  button cancels that building's most recently queued item, else drops a ready one. No costs are charged or
  refunded: an economy is the game's.
- **Host side**: the sidebar does not draw the ghost or read the camera. The host sets `screen_to_ground` and draws
  from `placement_updated(definition, position, rotation, result)`. The demo snaps footprints to whole cells and
  tints a ColorRect (2D) or a box (3D).

Tests: `tests/gdscript/test_construction_sidebar.gd` (queue, hold, full queue, cancel, preview, place, rejected and
cancelled placement, a listener ending the site, real input events) and the sidebar case in
`tests/gdscript/test_construction_demo.gd` (2D and 3D).

## Not here

Effects, cursors, costs and refunds in the sidebar, tech trees, worker-built sites in the sidebar flow, builder AI and
assignment, a catalog contract/event ID, and a builder-task adapter (#214 can consume `Contribute` later).
