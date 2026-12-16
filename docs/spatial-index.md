# Spatial index (C-10)

Neighbour queries ("which units are within r of here?") go through a spatial index, never through
physics bodies or a scan over every unit. The index is a simulation structure: it stores packed
`EntityId`s (C-01) at simulation-plane positions — the `Vector2` that the spatial adapter
([spatial.md](spatial.md)) returns, (x, y) in 2D and (x, z) in 3D.

The index is a uniform spatial hash (ADR-007) with two backends: the C# reference added in M3-03
and its C++ port (M3-04), which gives the same IDs in the same order. Steering does not use it yet;
that comes in M3-05.

| File | What |
|---|---|
| [`dotnet/Spatial/ISpatialIndex.cs`](../godot/addons/cohors/dotnet/Spatial/ISpatialIndex.cs) | the contract, plus `SpatialBatchResult` |
| [`dotnet/Spatial/SpatialHash.cs`](../godot/addons/cohors/dotnet/Spatial/SpatialHash.cs) | the C# uniform hash (pure C#, no Godot types): the reference and the fallback |
| [`native/rts_core/…/spatial_hash.hpp`](../native/rts_core/include/rts_core/spatial_hash.hpp) | `rts_core::SpatialHash`, the C++ port (no Godot types) |
| [`native/godot_extension/src/cohors_spatial_hash.hpp`](../native/godot_extension/src/cohors_spatial_hash.hpp) | `CohorsSpatialHash`, the extension class over it (packed arrays in and out) |
| [`dotnet/Spatial/NativeSpatialIndex.cs`](../godot/addons/cohors/dotnet/Spatial/NativeSpatialIndex.cs) | `NativeSpatialIndex`, the `ISpatialIndex` over `CohorsSpatialHash`, and the `SpatialIndexImplementation` enum |
| [`dotnet/Spatial/SpatialHashIndex.cs`](../godot/addons/cohors/dotnet/Spatial/SpatialHashIndex.cs) | `SpatialHashIndex`, the GDScript facade (`RefCounted`) over packed arrays; selects the backend |

## Contract

- **Storage.** An ID is stored at most once. `insert` fails for a stored ID, `update` fails for a
  missing one, and the batch `set_positions` inserts or moves. Invalid IDs (generation 0, the invalid
  index) and non-finite positions are rejected. `remove` and `clear` leave no stale entries.
- **Radius query.** Every stored ID at distance ≤ radius (inclusive) from the centre is returned, and
  no other ID. A negative or NaN radius, or a non-finite centre, gives an empty result. The batch
  forms take an optional exclude ID per query, normally the querying unit itself.
- **Order (the deterministic ordering rule).** Results are sorted by squared distance (rule 1, in
  `double`), then by packed ID as an unsigned 64-bit value. IDs are unique, so this is a total order:
  it does not depend on insertion order, cell size, hashing, map iteration, or the backend, so replays
  see the same neighbours. A capped query keeps the first `MaxResults` of that order.
- **Batch.** `query_radius_batch` and `query_neighbors` resolve many queries in one call, and query
  *i* gives exactly what the single `query_radius` gives for the same arguments.
- **Backend.** The facade `SpatialHashIndex` holds an `ISpatialIndex`, never the concrete hash; it
  picks one with `Implementation` (below), a C# caller can pass any backend to its constructor, and
  `Index` returns it. `QueryNeighbors`, `SetPositions`, `RemoveMany`, `SetCellSize`, `CellCount`, and
  `EstimatedBytes` are on the interface, so the facade needs nothing else.

### Normative rules

Every backend applies these four rules exactly; the M3-04 equivalence tests compare backends
bit for bit on them. `x`, `y`, and `r` are the stored `float` values widened to `double`.

1. **Distances in double.** `dx = px - x` and `dy = py - y` are computed in `double` (exact for
   float inputs), and the test is `dx * dx + dy * dy <= r * r`, also in `double`. Results are
   sorted by that `double` squared distance, then by unsigned packed ID. Each multiply and the add
   round separately: a fused multiply-add would round mirrored points differently and break ties,
   so `rts_core` is built with `-ffp-contract=off` (`/fp:precise` on MSVC), and a core test of
   mirrored points fails if contraction comes back.
2. **Cell index in double.** A coordinate `v` falls in cell `floor(v / CellSize)`, with the division
   and `floor` in `double` (`CellSize` widened from `float`). A query visits the cells from
   `floor(lo / CellSize)` to `floor(hi / CellSize)`, and the same in `y`, where, in `double`,
   `reach = next_up(r)`, `lo = next_down(x - reach)` and `hi = next_up(x + reach)` (`next_up` and
   `next_down` are C# `Math.BitIncrement`/`BitDecrement`, C++ `std::nextafter` towards ±infinity).
   The rounded `dx` of rule 1 is not exact when `px` and `x` are far apart in magnitude: it can be
   `<= r` while the exact distance is up to `r * (1 + 2^-53)`. The widened range covers every point
   that rule 1 accepts, so the result never depends on the cell size. It may visit one extra cell
   row or column, which changes only the cost.
3. **Clamp to the int range.** Every cell index from rule 2 is clamped to
   `[int.MinValue, int.MaxValue]` (32-bit signed) before use, so coordinates far from the origin
   (around ±1e10 with cell size 1) share the edge cells instead of overflowing. A query applies the
   same clamp to its cell range, so it still visits the cell those points are in.
4. **Prefilter before the distance test.** A point is a match only if `|dx| <= r && |dy| <= r` and
   then the rule 1 test passes. The prefilter never rejects a point inside the radius; it is part of
   the contract so that the boundary cases (an infinite radius, rounding near `r`) give the same
   answer in every backend.

A negative or NaN radius, or a non-finite centre, gives an empty result before these rules apply.

### Result cap

`MaxResults` (default 32) caps each query. When more IDs match, the query keeps the **nearest**
`MaxResults` in the order above (ties go to the lower ID), and it always reports the total number of
matches: `totals[i]` in a batch, `get_last_total()` after `query_radius`. A query was capped when its
total is larger than its row. Dropping neighbours changes crowd behaviour, so pick a cap above the
neighbour count that a stage really uses, and treat capped rows as a diagnostic in dense scenes.
Rows are never filled by a partial cell scan: the kept IDs are always the nearest ones.

### Batch output

A batch returns compressed rows in a Dictionary:

| Key | Type | Meaning |
|---|---|---|
| `ids` | `PackedInt64Array` | every row's IDs, one row after another |
| `offsets` | `PackedInt32Array` | query count + 1 entries; row *i* is `ids[offsets[i] .. offsets[i + 1])` |
| `totals` | `PackedInt32Array` | matches per query before the cap |

A malformed batch (radii not one value or one per centre, excludes not empty or one per centre)
returns `{"error": message}` and pushes an error. `set_positions` returns -1 when the lengths differ.

The GDScript facade and the C# `QueryBatch`/`QueryNeighbors` forms that return a
`SpatialBatchResult` allocate their rows on each call. For per-tick callers (M3-05 steering), the
interface also has buffer forms that write into caller-owned `ids`, `offsets`, and `totals` spans
kept between ticks; an `ids` buffer of query count × `MaxResults` always fits, and a smaller one that
runs out throws `ArgumentException`. An `ids` output that overlaps the input IDs (`excludeIds`, or the
queried `ids` of `QueryNeighbors`) also throws `ArgumentException`, before anything is written. The
C++ core instead copies an input that views its output buffer, so a reused `SpatialBatch` is safe.

Caller buffers save the result arrays, not every allocation. The managed backend allocates nothing
in steady state but grows its match scratch buffer the first time a query finds more matches than it
holds; the native backend allocates the packed arrays that carry each call across the boundary.

Offsets are 32-bit: a native batch whose kept IDs would pass `int32` max returns `{"error": ...}`
(an `InvalidOperationException` from `NativeSpatialIndex`) instead of a negative offset.

```gdscript
var index: RefCounted = load("res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs").new()
index.set("CellSize", 4.0)
index.set("MaxResults", 16)
index.set_positions(ids, positions)              # PackedInt64Array, PackedVector2Array
var rows: Dictionary = index.query_neighbors(ids, 3.0)  # one call for every unit
```

## Backends (M3-04)

`SpatialHashIndex.Implementation` selects the backend, as `GridNavigationBackend.Implementation` does
for path search (M2-09):

| Value | Backend |
|---|---|
| `Auto` (0, default) | native when the `cohors_native` extension is loaded, else managed |
| `Managed` (1) | the C# `SpatialHash`, always available |
| `Native` (2) | the C++ `rts_core::SpatialHash` through `CohorsSpatialHash`; an error when the extension is not loaded |

```gdscript
var index: RefCounted = load("res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs").new()
index.set("Implementation", 1)        # managed; set it before the first insert
print(index.get_implementation())     # "managed" or "native"
```

- Switch while the index is empty: the facade keeps `CellSize` and `MaxResults` and creates the
  other backend. With stored IDs, or `Native` without the extension, it pushes an error and changes
  nothing. `get_stats()` reports `implementation`; `get_boundary_calls()` counts the native
  backend's crossings (0 for managed).
- Both backends apply the same contract and normative rules, so results do not depend on the choice;
  only cost and `get_memory_bytes()` (each backend's own estimate) differ. The internal layouts
  differ: the C++ side keeps its cells in a vector indexed through a key map and reuses emptied
  cell lists.
- **One boundary call per batch.** With the native backend, `set_positions`, `remove_many`,
  `query_radius_batch`, and `query_neighbors` each cross the C#/C++ boundary once, with packed arrays,
  whatever the batch size (ADR-009); `query_radius` and the single-ID calls cross once per call, so
  per-tick code uses the batch forms. C# callers reach the same through `NativeSpatialIndex`
  (`BoundaryCalls` counts the crossings).
- **Equivalence.** `tests/gdscript/test_native_spatial_hash.gd` compares the two backends on 120
  generated cases (uniform, lattice-snapped boundary points and ties, clustered, and far coordinates
  that hit the clamped edge cells; moves, removals, re-insertions; radius 0, an infinite radius, and
  excludes) with different cell sizes per backend, and requires identical `ids`, `offsets`, and
  `totals`. It also checks a 1,000-agent neighbour batch for identity, repeatability, and one boundary
  call. The Catch2 tests (`native/rts_core/tests/test_spatial_hash.cpp`) check the C++ core against
  a brute-force reference on 150 random sets. The native cases skip when the extension is not built,
  unless `COHORS_REQUIRE_NATIVE=1`.

## Cell size

Each point lives in exactly one cell, `floor(x / CellSize), floor(y / CellSize)`; a point on a cell
boundary belongs to the cell on its positive side, so it is never lost or stored twice. A query
visits every cell that its bounding square overlaps.

- **Too small** (much less than the query radius): a query visits many cells, mostly empty, and each
  move crosses cells more often.
- **Too large** (several times the radius): each visited cell holds many points that fail the
  distance test.
- **Rule of thumb:** a cell size about equal to the most common query radius, so a query visits 2×2
  to 3×3 cells. Changing `CellSize` rehashes every point and does not change results, only cost. The
  cell size is fixed between changes; there is no automatic resizing.

Very dense clusters cost more whatever the cell size, because many points share a few cells (see
`clustered_query_n2000` below). If the index visits more cells than are occupied (a huge radius), it
scans the occupied cells instead.

## Memory

`get_memory_bytes()` (and `memory_bytes` in `get_stats()`) estimates the bytes held by the backend
in use; each backend counts its own buffers.

- **Managed:** slot arrays (28 bytes per slot), the ID and cell maps by retained capacity (28 bytes
  per slot; a cleared map keeps its arrays), the live and pooled cell lists, the free stacks, and the
  query scratch buffer. About 114 bytes per unit at 2,000 units (222 KB).
- **Native:** the capacities of the slot arrays, the two open-addressing maps (16 bytes per entry,
  kept at most half full), the cell lists (12 bytes per point, positions inline), and the scratch
  buffer. About 113 bytes per unit at 2,000 units (220 KB); a new index holds nothing.

Both are far inside the budget: the simulation-storage allowance is 25 % of the memory high-water
budget (128 MB at 1k, 256 MB at 2k; [plan/10](planning/plan/10-performance-budgets.md)), and the
index takes about 0.1 % of it. The memory columns below were re-measured after the managed estimate
moved to retained capacity; the times did not change.

## Benchmark

`spatial_hash` (local only; see [benchmarks.md](benchmarks.md)) runs 100, 500, 1,000, and 2,000
units at a constant density (one unit per 4 square units, cell size 4, radius 3, cap 32, about 7
neighbours per unit). Every tick each unit moves, then one `set_positions` batch and one
`query_neighbors` batch over every unit are timed. The manifest records the index memory and occupied
cells per unit count.

Measured on the shared build VM (6 vCPUs, not the
[reference hardware](performance/reference-hardware.md)), seed 1, 3 runs × 300 frames, Godot 4.8
.NET with the Debug C# assembly the editor loads, p50 / p95 in ms:

| Units | update batch | neighbour batch | index memory |
|---:|---:|---:|---:|
| 100 | 0.019 / 0.026 | 0.191 / 0.212 | 12 KB |
| 500 | 0.051 / 0.065 | 0.958 / 1.005 | 53 KB |
| 1,000 | 0.099 / 0.112 | 2.026 / 2.100 | 108 KB |
| 2,000 | 0.197 / 0.211 | 4.280 / 4.413 | 222 KB |
| 2,000 clustered (8 clusters) | — | 45.9 / 47.5 | 186 KB |

On its own, the 2,000-unit neighbour batch is above the movement share of the 2k tick budget (20 % of
16.6 ms, about 3.3 ms; [plan/10](planning/plan/10-performance-budgets.md)). This is the C# interim
tier; the C++ backend below is the answer. The clustered case shows the hash's weak spot (ADR-007):
many units share a few cells. The comparison with a loose quadtree is still open; M3-04 ports the hash
as it is.

### Managed versus native (M3-04)

`spatial_hash_backends` (local only; needs the extension) runs the same workload at 1,000 and 2,000
units through both backends of `SpatialHashIndex`, on the same positions, and times three costs
separately per backend: **build** (`clear`, then one `set_positions` batch that inserts every unit),
**update** (every unit moves, then one `set_positions` batch), and **query** (one `query_neighbors`
batch over every unit). Setup checks that both backends return identical rows (`identical` in the
manifest). The times include the GDScript → C# → C++ calls and the packed-array copies, one boundary
call per batch.

Same VM and settings as above (seed 1, 3 runs × 300 frames after 120 warm-up frames), extension built
with `tools/ci/build-native.sh` (CMake Release), p50 / p95 in ms:

| Units | Backend | build | update | query | index memory |
|---:|---|---:|---:|---:|---:|
| 1,000 | managed | 0.190 / 0.213 | 0.088 / 0.101 | 1.674 / 1.769 | 109 KB |
| 1,000 | native | 0.097 / 0.112 | 0.053 / 0.066 | 0.457 / 0.492 | 94 KB |
| 2,000 | managed | 0.377 / 0.411 | 0.176 / 0.194 | 3.597 / 4.442 | 224 KB |
| 2,000 | native | 0.184 / 0.215 | 0.098 / 0.126 | 0.935 / 0.999 | 220 KB |

The native query batch is about 3.7× faster at both sizes, and the 2,000-unit batch (p95 1.0 ms) now
fits the movement share of the 2k tick budget (about 3.3 ms) with room left for steering (M3-05).
Build is about 2× and update about 1.7× faster.
