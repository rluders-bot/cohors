# Simulation snapshot (C-13, E-09)

`SnapshotBuffer` ([`dotnet/Simulation/SnapshotBuffer.cs`](../godot/addons/cohors/dotnet/Simulation/SnapshotBuffer.cs))
lets presentation read one consistent tick while the simulation writes the next, and reports only the
IDs that changed. It is pure C# (no Godot types, no scene tree). It is keyed by `EntityId` (C-01) and does
not depend on the SoA storage (M4-02): the world calls `Set`/`Remove` for what presentation needs.

## Tick protocol

1. `BeginTick()` — the *next* buffer becomes a copy of the *current* one (the snapshot copy cost).
2. `Set(id, entity)` / `Remove(id)` — write into *next* only. Readers still see the previous tick.
3. `Commit()` — classify dirty IDs, swap the current/next index, then raise `SimulationTicked(tick)` and
   `SnapshotReady(buffer)` **once each**. Nothing is raised per entity.

A `SnapshotView` (from `Current`) is valid until the `BeginTick` after the next one; take a new view per
`SnapshotReady`. The dirty lists belong to the last commit. The simulation is the single writer.
Bridging these C# events to the GDScript event bus is M4-04's job.

## Dirty IDs

Dirty is by value (stored state differs from the last snapshot), with duplicates collapsed:
`SpawnedIds`, `ChangedIds`, `DespawnedIds` (packed `EntityId` as `ulong`). A slot reused within a tick gives
the old ID as despawned and the new as spawned; spawn+despawn in one tick reports nothing. When touched IDs
exceed `FullThreshold` (default 0.5) of live entities, the lists are empty and `IsFull` is set: resync from
the whole snapshot.

## Buffer layout (schema version 2, for the native port)

Per buffer, arrays are indexed by `EntityId.Index` (slot); ID `0` marks an empty slot. Append fields only
and bump `SnapshotSchema.Version`; never reorder. Version 2 (#350) appended `height` and `prev_height`; no
version 1 reader is kept (nothing was released with it).

| Array | Type | Meaning |
|---|---|---|
| `id` | u64 | packed `EntityId`; 0 = empty |
| `x`, `y` | f32 | simulation-plane position (x,y in 2D; x,z in 3D) |
| `prev_x`, `prev_y` | f32 | position at the previous tick, for interpolation |
| `facing` | f32 | radians |
| `team` | u16 | team ID |
| `radius` | f32 | |
| `visual_state` | u8 | visual state flag |
| `height` | f32 | elevation above the simulation plane (3D y; ignored in 2D), world units |
| `prev_height` | f32 | height at the previous tick, for interpolation |

Per slot: 8 + 8×4 + 2 + 1 = 43 bytes, ×2 buffers. Interpolate with `SnapshotBuffer.Alpha(secondsSinceTick,
tickSeconds)` and `SnapshotView.Interpolate(slot, alpha)`, which returns the plane position and the height.
A height-only change marks the entity changed; a spawn interpolates its height in place like its position.
`SimulationWorld` writes the height of each unit (see [simulation.md](simulation.md#height-350)); the 3D
presenters place units at it (MultiMesh origin y; `SnapshotBufferPresentation` for Node adapters).

## Benchmark

`SnapshotBenchmark.Run(units, ticks)` is simulation-only; `SnapshotBufferTest.CopyCostIsMeasuredAt1000And5000Units`
runs it and prints the numbers. One run on the shared build VM (Debug build, 10% of units moving per tick):

| Units | Tick ms | Begin-of-tick copy ms | Commit ms | Buffers | Allocated per tick |
|---|---|---|---|---|---|
| 1,000 | 0.085 | 0.003 | 0.005 | 70 KB | 0 |
| 5,000 | 0.096 | 0.009 | 0.013 | 350 KB | 0 |

Schema v2 at 2,000 units (#350), local only (shared build VM, Release build, median of 5 runs of 2,000 ticks,
v1 and v2 built from the same tree; every unit written each tick, so every tick is a full write):

| Schema | Write tick ms (all units) | Write tick ms (10 %) | Begin-of-tick copy ms | Read (interpolate all) ms | Buffers | Allocated per tick |
|---|---|---|---|---|---|---|
| v1 | 0.048 | 0.0066 | 0.0020 | 0.0081 | 140 KB | 0 |
| v2 | 0.047 | 0.0069 | 0.0023 | 0.0096 | 172 KB | 0 |

Against the frozen snapshot-write budget at 2,000 units (1.66 ms, `docs/performance/tick-tier/`), the
height adds about 0.0003 ms to the copy and 0.0015 ms to a full read: both well inside it.

The tier decision (C# vs C++) stays with M4-08.
