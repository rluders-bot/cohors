# Spatial index (C-10)

Neighbour queries ("which units are within r of here?") go through a spatial index, never through
physics bodies or a scan over every unit. The index is a simulation structure: it stores packed
`EntityId`s (C-01) at simulation-plane positions — the `Vector2` that the spatial adapter
([spatial.md](spatial.md)) returns, (x, y) in 2D and (x, z) in 3D.

M3-03 adds the C# interim backend, a uniform spatial hash (ADR-007). The C++ port (M3-04) must give
the same IDs in the same order. Steering does not use it yet; that comes in M3-05.

| File | What |
|---|---|
| [`dotnet/Spatial/ISpatialIndex.cs`](../godot/addons/cohors/dotnet/Spatial/ISpatialIndex.cs) | the contract, plus `SpatialBatchResult` |
| [`dotnet/Spatial/SpatialHash.cs`](../godot/addons/cohors/dotnet/Spatial/SpatialHash.cs) | the uniform hash (pure C#, no Godot types) |
| [`dotnet/Spatial/SpatialHashIndex.cs`](../godot/addons/cohors/dotnet/Spatial/SpatialHashIndex.cs) | `SpatialHashIndex`, the GDScript facade (`RefCounted`) over packed arrays |

## Contract

- **Storage.** An ID is stored at most once. `insert` fails for a stored ID, `update` fails for a
  missing one, and the batch `set_positions` inserts or moves. Invalid IDs (generation 0, the invalid
  index) and non-finite positions are rejected. `remove` and `clear` leave no stale entries.
- **Radius query.** Every stored ID at distance ≤ radius (inclusive) from the centre is returned, and
  no other ID. A negative or NaN radius, or a non-finite centre, gives an empty result. The batch
  forms take an optional exclude ID per query, normally the querying unit itself.
- **Order.** Results are sorted by squared distance, then by packed ID as an unsigned 64-bit value.
  The order does not depend on insertion order, cell size, or hashing, so replays see the same
  neighbours.
- **Batch.** `query_radius_batch` and `query_neighbors` resolve many queries in one call, and query
  *i* gives exactly what the single `query_radius` gives for the same arguments.
- **Backend.** The facade `SpatialHashIndex` holds an `ISpatialIndex`, never the concrete hash; a
  C# caller can pass another backend (the C++ port in M3-04) to its constructor, and `Index` returns
  it. `QueryNeighbors`, `SetCellSize`, `CellCount`, and `EstimatedBytes` are on the interface, so the
  facade needs nothing else.

### Normative rules

Every backend applies these four rules exactly; the M3-04 equivalence tests compare backends
bit for bit on them. `x`, `y`, and `r` are the stored `float` values widened to `double`.

1. **Distances in double.** `dx = px - x` and `dy = py - y` are computed in `double` (exact for
   float inputs), and the test is `dx * dx + dy * dy <= r * r`, also in `double`. Results are
   sorted by that `double` squared distance, then by unsigned packed ID.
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
interface also has buffer forms that write into caller-owned `ids`, `offsets`, and `totals` spans and
allocate nothing per call; an `ids` buffer of query count × `MaxResults` always fits, and a smaller one
that runs out throws `ArgumentException`.

```gdscript
var index: RefCounted = load("res://addons/cohors/dotnet/Spatial/SpatialHashIndex.cs").new()
index.set("CellSize", 4.0)
index.set("MaxResults", 16)
index.set_positions(ids, positions)              # PackedInt64Array, PackedVector2Array
var rows: Dictionary = index.query_neighbors(ids, 3.0)  # one call for every unit
```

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

`get_memory_bytes()` (and `memory_bytes` in `get_stats()`) estimates the managed bytes held by the
index: slot arrays (28 bytes per slot), the ID and cell maps, the cell lists, and the query scratch
buffer. It is about 78 bytes per unit at 2,000 units (155 KB).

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
| 100 | 0.019 / 0.026 | 0.191 / 0.212 | 9 KB |
| 500 | 0.051 / 0.065 | 0.958 / 1.005 | 40 KB |
| 1,000 | 0.099 / 0.112 | 2.026 / 2.100 | 78 KB |
| 2,000 | 0.197 / 0.211 | 4.280 / 4.413 | 155 KB |
| 2,000 clustered (8 clusters) | — | 45.9 / 47.5 | 125 KB |

On its own, the 2,000-unit neighbour batch is above the movement share of the 2k tick budget (20 % of
16.6 ms, about 3.3 ms; [plan/10](planning/plan/10-performance-budgets.md)). This is the C# interim
tier; the C++ port (M3-04) is the planned answer. The clustered case shows the hash's weak spot (ADR-007): many units share a few
cells. The comparison with a loose quadtree stays open for M3-04.
