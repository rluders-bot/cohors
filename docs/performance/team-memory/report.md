# Team memory cost (#454)

Raw output: [raw.txt](raw.txt). Reproduce:
`COHORS_MEMORY_BENCH=1 COHORS_MEMORY_BENCH_OUT=docs/performance/team-memory/raw.txt GODOT=/usr/local/bin/godot dotnet test godot/Cohors.csproj --settings godot/.runsettings --filter "FullyQualifiedName~TeamMemoryBenchmarkTest"`
(`godot/tests/csharp/TeamMemoryBenchmarkTest.cs`).

- Setup: .NET 10, Debug build (the test project config), Linux 7.3.7, 6 vCPUs on a shared VM, so absolute times are noisy.
  No baseline or target exists for this system and none is claimed.
- World: 128 × 128 vision cells of 1 unit, about 4% walls, two teams. Every entity is a viewer (radius 6) and a target;
  the teams start in overlapping halves, so part of each is in the other's sight. Every entity moves up to half a cell per
  tick. Fixed seed.
- Memory: a 32 × 32 danger grid of 4-unit cells, sighting expiry 600 ticks, fade 0.01 per tick, one entity in 50 permanent.
  One update per tick (`UpdateInterval` 1, the worst case), plus one `AddDanger` (radius 8) per 10 entities per tick.
- One sample = one `TeamMemory.Update` and the `AddDanger` calls. 300 timed ticks after 30 warm-up. `vision` is the
  `GridVisionBackend.Compute` of the same tick, timed separately, for scale. Allocations are
  `GC.GetAllocatedBytesForCurrentThread` around the memory work, divided by ticks.

| entities | sightings (team 0 / 1) | memory p50 | memory p95 | memory p99 | vision p50 | alloc per update |
|---|---|---|---|---|---|---|
| 100 | 7 / 8 | 0.210 ms | 0.323 ms | 2.580 ms | 3.344 ms | 7 B |
| 1,000 | 213 / 226 | 1.361 ms | 2.350 ms | 3.777 ms | 20.799 ms | 86 B |

Findings:

- At 1,000 entities and two teams one memory update costs about 1.4 ms p50, under 7% of the vision compute it reads, at an
  update every tick. A game that updates memory every 10 ticks (a common AI cadence) pays about a tenth of that per tick.
- The work is one pass over the observations per team (one O(1) entity visibility lookup each), one pass over the team's
  sightings, and the fade over the danger cells; it allocates almost nothing in steady state (dictionary growth only).
- Not measured here: the GDScript side of `VisionManager`'s feed (it appends five packed arrays per tracked entity on due
  ticks only) and `TeamMemoryBridge.find_path`, which is one managed `GridPathfinder` query with one danger read per
  expanded neighbour.
