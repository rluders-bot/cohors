# Grid vision backend (C-15, M5-01)

`IVisionBackend` computes, per team, which grid cells are visible now and which were ever seen
(explored), and reports changes in batches (E-07). The C# `GridVisionBackend` is the interim tier;
M5-02 ports it to C++ and must match the rules below exactly.

| File | Role |
|---|---|
| [`dotnet/Vision/IVisionBackend.cs`](../godot/addons/cohors/dotnet/Vision/IVisionBackend.cs) | the contract, viewer/target types, and the E-07 event records |
| [`dotnet/Vision/GridVisionBackend.cs`](../godot/addons/cohors/dotnet/Vision/GridVisionBackend.cs) | the C# implementation (no Godot types) |
| [`dotnet/Vision/VisionBenchmark.cs`](../godot/addons/cohors/dotnet/Vision/VisionBenchmark.cs) | GDScript handle for the benchmark only |

## Geometry and state

`Configure(world, teamCount)` copies the `NavigationWorld` (C-08) size, origin, and cell size, and
its blocked cells as sight blockers. The backend keeps its own visibility state and never writes to
the world, so navigation revisions are untouched. `SyncBlockers(world)` re-reads only chunks whose
revision changed; a blocker change recomputes visibility on the next `Compute`.

The grid is 2D in both modes (the plane is (x, z) in 3D). **Height rule:** elevation never affects
visibility; only blocked cells occlude. Per-unit Area3D shapes are not used.

## Rules (the parity contract)

- A viewer acts from the centre of its own cell. A cell is in range when its centre is within
  `Radius`: `dx² + dy² ≤ (Radius / CellSize)²` in cell units. The viewer's own cell is always seen;
  a viewer outside the grid sees nothing.
- **Line of sight.** The cells strictly between viewer cell and target cell on an integer Bresenham
  line must not be blockers. The line uses `err = dx + dy` (`dy` negated) and, per step, advances x
  when `2·err ≥ dy` and y when `2·err ≤ dx`; on a diagonal tie both advance. A blocker cell itself is
  visible: you see the wall, not behind it. **No corner cutting:** a diagonal step is blocked when
  both orthogonal neighbours of the step are blockers (the same rule as pathfinding's
  `NoCornerCutting`), so two diagonally touching walls are opaque; one blocker alone does not block.
- **Facing cone.** `ConeAngle` is the full angle in radians; 0 (or ≥ 2π, or a zero facing vector)
  means no cone. A cell is inside when `dot(d, facing) ≥ |d|·cos(ConeAngle/2) − 1e-9` (edge
  inclusive), with `d` the cell offset from the viewer cell and `facing` normalised.
- **Teams** never share visible or explored state. Teams outside `0..TeamCount-1` are rejected.
- **Explored** is set when a cell first becomes visible and never cleared.

## Events (E-07)

`Compute(tick)` returns one `VisionBatch` containing at most one `VisionChanged`,
`EntityRevealed`, and `EntityHidden` per team: revealed and hidden cell indices (`y * width + x`,
ascending) and the count of newly explored cells; entity IDs in ascending packed order. Entities are
tracked with `UpdateTargets` and are revealed when their cell is visible to a team. If nothing was
pushed since the last call the batch is empty and no work is done. Events are returned, not raised;
the GDScript signals arrive with M5-03.

## Tests and benchmark

`tests/csharp/GridVisionBackendTest.cs` covers radius, wall occlusion, team separation, explored vs
visible, batching, entities, the cone, and blocker sync. The `vision_grid` scenario
([benchmarks.md](benchmarks.md)) measures 100, 500, and 1,000 viewers on a 256 × 256 grid.

Local run on the shared 6-vCPU build VM (Godot 4.8 .NET, 60 measured frames, radius 8 cells, ~4 %
walls): p50 step time 1.7 ms at 100 viewers, 6.2 ms at 500, and 11.7 ms at 1,000 (p95 13.1 ms), all
within a 30 Hz tick. Indicative only; M5-02 compares the C++ port against these.
