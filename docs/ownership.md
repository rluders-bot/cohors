# Ownership and capture transactions (M9-03)

Ownership changes are a simulation operation, not a property write: a request is queued, validated,
and committed at a tick boundary, and each success produces one result and one event. The framework
knows nothing about capture rules; games supply them through an `OwnershipPolicy`.

Code: `godot/addons/cohors/core/ownership/`. Tests: `godot/tests/gdscript/test_ownership.gd`.

## Audit: how ownership is represented today

| Where | Representation | Reads it |
| --- | --- | --- |
| `BaseEntity.team` (Node entities: buildings, special units, resources) | `int`, `>= 0`, default 0 | selection (`_selectable`), command validation and dispatch (`recipient_problem`), attack rules, vision (`entity.get("team")` each update), minimap |
| `RTSController`, `SelectionManager`, `CommandManager`, `Command`, `CommandQueue` `.team` | `int`, setters reject negatives | the same team compared with `entity.team` |
| Simulation `EntityStorage` team column | `ushort` | vision viewers, presentation (`SnapshotBuffer`), attack rules |

Every consumer compares plain ints and reads `entity.team` when it runs. None caches a team per entity,
so one write is enough for them to see the new owner; the commit makes that write atomic.
Production (C-18) and economy (C-17) key on entity IDs, not teams.

## Canonical identity

An owner is the existing team id (`int`). `Ownership.NEUTRAL` (`-1`) is the explicit unowned owner; it
is the only negative value, so no controller or manager can equal it and neutral entities are never
friendly to any team. Whether neutral is hostile is game policy. No Node or faction class is involved,
so no migration of existing fields is needed; `Ownership.is_valid_owner()` is the one check.

## API

- `OwnershipRequest.create(target, new_owner, actor = INVALID, payload = null, expected_owner = ANY_OWNER)`.
  `payload` is opaque. `expected_owner` rejects a request whose owner is no longer the one the requester saw;
  `expected_revision` (default `ANY_REVISION`) is the target's `OwnershipService.revision_of()` when the
  requester looked, and also catches an owner that changed and changed back. `revision_of()` counts
  accepted changes per target, so unrelated transfers do not invalidate it.
- `OwnershipService.new(registry, channel, policy)`: `submit(request)` queues; `commit()` is called by the
  world once per tick, after setting `tick`; `commit_atomic()` is the all-or-nothing form.
  `commit_request(request)` validates and applies one request now, outside the queue, and returns its
  result; it is for a system that decides a transfer inside its own tick-boundary step and needs the
  outcome at once (control points, M11-02).
- `OwnershipResult`: `accepted`, `reason`, `detail`, `previous_owner`, `new_owner`, `tick`.
- `OwnershipPolicy.check(request, current_owner, world) -> String`: `""` allows; any other code rejects
  with `reason = policy_rejected` and the code in `detail`. Eligibility, duration, actors, immunity and
  costs belong here.

Reason codes (`Ownership.REASON_*`): `null_request`, `invalid_owner`, `target_missing`, `not_ownable`,
`actor_missing`, `unchanged`, `owner_mismatch`, `revision_mismatch`, `conflict`, `batch_aborted`, `policy_rejected`.

## Semantics

- **Atomic.** Validation finishes before the single write of `team`. A rejected request writes nothing,
  emits nothing and does not move `revision`.
- **Ordering.** Requests run in submission order; the first request for a target in a commit wins and
  later ones are rejected as `conflict`.
- **Batches.** `commit()` has declared per-request semantics: a rejected request does not stop the others.
  `commit_atomic()` applies the whole queue or nothing; on failure every result is rejected, the
  offenders with their own reason and the rest as `batch_aborted`.
- **No torn reads.** All writes of a commit happen before any `ownership_changed` signal or
  `OWNERSHIP_CHANGED` event, so a listener never sees a half-applied batch.
- **Immediate requests.** `commit_request()` has the same validation, policy, revision and event as
  `commit()` and leaves the queue alone. A target it changed counts as already changed for a `commit()` at
  the same `tick`, so the first change of a tick still wins (a later queued request is `conflict`); that
  commit then forgets them. A target already changed by `commit()` is validated against its new owner.
- **One event per success**, with `payload.revision` the service revision and `payload.target_revision` the
  target's revision after the commit.

## Effects on team-indexed systems

| System | Effect |
| --- | --- |
| Selection | `SelectionManager.ownership_events` (optional): a selected entity that leaves the manager's team is dropped, with the usual `ENTITY_DESELECTED` / `SELECTION_CHANGED`. |
| Commands | Validation and dispatch re-check `entity.team`, so a queued order for a transferred entity is skipped. |
| Vision | The next vision update reads the entity's new team: it stops viewing for the old owner and starts for the new one. |
| Resources, production | Keyed by entity ID; unaffected. A game that gates them by owner reads `owner_of()` or reacts to the event. |
| Control points (M11-02) | A point's owner is its anchor entity's owner: `AnchorOwnership` reads `owner_of(anchor)` and commits a capture or neutralization with `commit_request()`; a change made elsewhere resets the point's progress on its next evaluation. |
| Containment | Not in the framework yet; it should subscribe to `OWNERSHIP_CHANGED` or compare `revision`. |

## Limits

Node entities with a `team` property and simulated units are ownable (`not_ownable` otherwise). For
simulated units, pass the `SimulationFacade` as the fourth argument of `OwnershipService.new()`: the
service reads and writes the unit's team through `SimulationFacade.get_team()` / `set_team()`
(`SimulationWorld.TryGetTeam` / `SetTeam`, which refuse a stale ID and any write while a step runs), so
the same validation, ordering, revision and `OWNERSHIP_CHANGED` event apply. Simulated units start in
team 0, and the owner is not part of the simulation state hash. Without a `simulation`, their IDs are
`target_missing`. Call `set_team()` directly only in tests: it skips validation. The standalone
`EntityStorage` team column is not wired to the world. Capture progress, rates, AI and diplomacy are game code.
