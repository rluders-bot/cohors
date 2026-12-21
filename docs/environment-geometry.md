# Environment geometry snapshot (M8-10)

The shared, immutable, revisioned geometry data that elevation-aware vision (#220), line of fire
(#221) and cover/terrain facts (#222) read. Decision record: #219. This page covers the data
foundation only; no LOS, line-of-fire, cover or Fog of War logic lives here.

## Ownership

| Data | Owner |
|---|---|
| Grid layout (size, origin, cell size, chunks), ground elevation, walkability, revisions | `NavigationWorld` (C-08). Read only; never written here and **not duplicated**: a snapshot asks the source world for layout. |
| Per-cell occlusion (state + top height) and terrain tag | The companion layer (`EnvironmentGeometryData`, serialized as `EnvironmentGeometryResource`). |
| Per-team visible/explored state | Vision (C-15). Untouched. |

CNWG v1 is unchanged. The companion has its own magic and version (below).

## Cell contract (`EnvironmentCell`)

- `Occlusion`: `Unknown` (no data, **not** a wall and **not** open), `Open`, or `Occluder`.
- `OccluderTopHeight`: world units above the world plane. `NaN` means *unknown height*. `0` is a real
  zero-height occluder. Read it through `HasTopHeight`.
- `Source`: `None`, `Authored`, or `NavigationBlocked`. A cell the navigation grid blocks, with no
  authored data, is an occluder with unknown height and source `NavigationBlocked`. **No blocker
  `EntityId` is invented**; this layer stores none.
- `TerrainTag`: opaque stable `ushort`, `0` = none. Independent of the navigation cost multiplier.
- `GroundElevation`: the grid's elevation as of the snapshot's source revision.
- `InBounds`: `false` for every read outside the grid, which returns `EnvironmentCell.OutOfBounds`
  (Unknown, no tag, elevation 0). Reads never throw.

Authored `Open`/`Occluder` wins over the navigation-derived value, so a baked low wall keeps its height
when a runtime obstacle also blocks the cell.

## Coordinates

C-08 semantics, reused: `cell = floor((plane - origin) / cellSize)`. Negative coordinates work; a point
exactly on a cell boundary belongs to the cell on its positive side. 2D uses world (x, y); 3D uses
world (x, z) with y as height (`WorldToCellXY` / `WorldToCellXZ`, both the same plane mapping).

## Publishing (`EnvironmentGeometryPublisher`)

1. Built from a `NavigationWorld` and optional companion data (layout must match, else
   `EnvironmentGeometryFormatException`). The first snapshot is generation 1.
2. Changes to the world (tracked through chunk revisions) and staged edits (`StageOcclusion`,
   `StageTerrainTag`) are **invisible** until `Commit()`, called by the host at the simulation-tick
   boundary.
3. `Commit()` rebuilds only chunks whose source chunk revision or authored data changed, shares the
   rest with the previous snapshot, and publishes everything as one new `Generation`. With nothing
   changed it returns the same snapshot and the generation does not move.
4. `Generation` is a local token: compare for equality, infer no order from navigation revisions.
   `SourceRevision` and `ChunkSourceRevision(chunk)` report the navigation revisions behind it.

Batches: read `publisher.Current` **once** and use that reference for the whole batch. Snapshots are
immutable, so a commit during the batch cannot mix revisions. Batch reads preserve input order and
return one result per input: `ReadCells`, `ReadPlanePoints`, `ReadRect` (row-major).

## GDScript wiring

- `EnvironmentGeometryResource`: `set_cells(width, height, chunk_size, occlusion, top_height, terrain_tag)`
  with row-major arrays (occlusion 0/1/2, `NAN` = unknown height), `Data` (the saved bytes), and
  read helpers.
- `EnvironmentGeometryRuntime` (Node): export `Navigation` (a `NavigationGridRuntime`) and optional
  `Geometry`; call `commit()` once per tick boundary. Scalar getters (`occlusion_at`, `top_height_at`,
  `terrain_tag_at`, `ground_elevation_at`, `get_generation`) are for configuration, tests and debug;
  consumers query in C# batches, never per entity across the language boundary. If the navigation
  runtime is reset (a new world instance), the next `commit()` rebinds from the companion resource, keeps
  the generation increasing and drops staged and previously committed runtime edits (the host replays
  them). A rebind that fails (no grid, incompatible companion) returns 0 and withdraws the old geometry:
  `has_snapshot()` is false and staging is refused until a commit succeeds. Snapshots a reader already
  holds stay valid.

## Companion format `CEGM` v1

Little-endian: magic `CEGM`, `u16` version (1), `i32` width, `i32` height, `i32` chunk size, then per
chunk, row-major, `chunkSize²` entries each: `u8[]` occlusion state, `f32[]` top height, `u16[]` tag.
Layouts above 2^24 chunk-padded cells are rejected (constructor and Deserialize). Deserialize rejects: wrong magic, other version, non-positive header values, a length that does not
match the header (truncated or trailing bytes), an occlusion state above 2, an occluder with a negative
or infinite height, a non-occluder with a height, and data in padding cells outside the grid.

## Not in this change

LOS, line of fire, cover, Fog of War state, combat modifiers, physics queries, destructible terrain,
stacked/overhanging geometry, an authoring suite, a native port. No native promotion is proposed
(ADR-026); synchronization and read costs are in
[performance/environment-geometry/report.md](performance/environment-geometry/report.md).

Tests: `tests/csharp/EnvironmentGeometryTest.cs`, `tests/gdscript/test_environment_geometry.gd`.
