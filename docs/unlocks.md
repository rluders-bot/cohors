# Owner-scoped unlock state (M10-06)

`UnlockState` (`godot/addons/cohors/dotnet/Unlocks/`) records which `UnlockId`s each `TeamId` has unlocked. It stores
state only: no prerequisites (#218), no costs or effects (#237), no ability execution (#228), no tech tree, factions,
research timers or UI. Plain C#: no Node, scene, clock or RNG.

## Owner key and definitions

- `TeamId(int)` is the owner scope, matching the integer team combat and commands already use. It is a separate value
  type so a host can later introduce a player key without reinterpreting team numbers.
- `UnlockId(string)` is game-authored and stable. The game passes its set of IDs to the constructor; the set is copied
  and never changes. Any `TeamId` is accepted: teams need no registration.

## Requests and outcomes

`Submit`/`SubmitBatch` stage `UnlockRequest`s; `Step(tick)` applies them in order at the tick boundary and returns one
`UnlockResult` per request, same order. Queries see committed state only. Each request is atomic and independent; a
failure never stops later requests.

| Status | Meaning | Changes state |
|---|---|---|
| `Unlocked` / `Revoked` | Transition committed, revision +1 | yes |
| `AlreadyUnlocked` / `AlreadyLocked` | Duplicate; revision unchanged | no |
| `UnknownUnlock` | ID is not a definition | no |
| `StaleRevision` | `ExpectedRevision` differs from the pair's current revision; the result carries the current one | no |

Check order: unknown ID, stale revision, duplicate. The revision is per (team, unlock), starts at 0 and counts committed
transitions. `ExpectedRevision = null` skips the check and makes the request idempotent.

## Events

One `UnlockEvent` per committed transition (never for duplicates or failures), delivered to the sink after the whole
step committed, in request order, with a sequence counting from 1.

## Reset and elimination

The framework has no implicit cleanup. A host that wants a team reset submits revokes (`GetUnlocked(team)` lists them).

## Determinism

`StateHash()` hashes the committed state in sorted order. The same requests and ticks give the same results, events and
hash; `UnlockStateTest` replays a script twice and compares all three.
