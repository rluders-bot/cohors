# Tick and storage tier decision (M4-08)

Decision: **ADR-028** in [plan/08](../../planning/plan/08-architecture-decisions.md#adr-028--tick-and-storage-tier-keep-c-wire-the-existing-c-kernels-accepted-2026-12-17).
This page is the evidence. Read the [caveats](#what-this-run-is-and-is-not) before using any absolute number.

## What this run is and is not

- **Machine: the shared 6-vCPU build VM** (Intel Skylake-class, 12 GB, Fedora 45 container), **headless**.
  It is **not** the [reference hardware](../reference-hardware.md). Nothing here is a budget verdict.
- The C# assembly is the **Debug** build that `dotnet build` and the headless runner use, as in the
  [crowd report](../crowd/README.md). A Release build is faster by an unknown factor.
- Code: upstream `main` at **`a66beb0`** (`git_commit` of every report) plus the `simulation_tick` scenario
  added by this change (`SimulationTickBenchmark.cs`, `simulation_tick.gd`). Nothing else differs.
- Samples: `simulation_tick` is 2 runs × 120 measured frames (10 warm-up) = 240 samples per series, seed 1.
  The 5k tick is over a second, so more frames were not affordable here. `entity_storage` and
  `multimesh_update`: 2 runs × 300 frames.
- Headless uses the dummy renderer. `multimesh_update_*` therefore measures the C# staging and the packed
  copy handed to the engine, **not** the GPU upload or draw. Presentation cost on a real renderer is not
  measured.
- Raw reports: [`runs/simulation_tick`](runs/simulation_tick/report.md),
  [`runs/entity_storage`](runs/entity_storage/report.md), [`runs/multimesh_update`](runs/multimesh_update/report.md).

## Workload (`simulation_tick`)

One `SimulationWorld` with grid navigation: a 256 × 128 grid, a two-cell wall at x = 128–129 with one
17-cell gap. Units start on a 1.5-unit grid in the left half. Every tick a rotating 1/60 of the units gets a
new move order (every unit is re-ordered every 2 s at 30 Hz), alternating between the two halves so paths
cross the gap. Each tick then writes the whole world into a `SnapshotBuffer`. No unit is killed or created.
Steering is the C# `SteeringPipeline` with separation on, which is what `SimulationWorld` uses today.

## Where the time goes (p95, ms per tick)

| Stage | 1,000 | 2,000 | 5,000 | Share of tick budget | 1k / 2k / 5k share budget |
|---|---|---|---|---|---|
| Commands | 0.00 | 0.01 | 0.01 | 5 % | 0.40 / 0.83 / 1.67 ms: pass |
| Navigation intent (A*) | **78.65** | **129.63** | **232.16** | 35 % | 2.80 / 5.81 / 11.66 ms: **miss** |
| Steering (neighbours + desired velocity) | **42.45** | **171.16** | **1067.46** | 20 % (with movement) | 1.60 / 3.32 / 6.66 ms: **miss** |
| Movement (integration) | 0.61 | 1.24 | 3.12 | 20 % (with steering) | pass |
| Post-step | 0.20 | 0.42 | 1.11 | 10 % (other) | 0.80 / 1.66 / 3.33 ms: pass |
| Snapshot write (`SnapshotBuffer`) | 0.17 | 0.34 | 0.83 | 10 % | 0.80 / 1.66 / 3.33 ms: pass |
| **Total simulation tick** | **120.36** | **291.13** | **1286.98** | 100 % | **8 / 16.6 / 33.3 ms: miss** |

Total tick p50 is 79.5 / 241.3 / 1,160.1 ms, so p95/p50 is 1.51 / 1.21 / 1.11. The 1k p95/p50 of 1.51
misses the 1.5 ratio by a hair, and it is the navigation stage: its p50 is 39.7 ms and its p95 78.7 ms,
because orders arrive in bursts of path queries that cross the gap. Do not read the p50 alone.

### Against the approved budgets (plan/10)

| Scale | Tick p95 | Budget | Margin |
|---|---|---|---|
| 1,000 | 120.36 ms | 8 ms | **−112 ms (15×)** |
| 2,000 | 291.13 ms | 16.6 ms | **−275 ms (17.5×)** |
| 5,000 | 1286.98 ms | 33.3 ms | **−1254 ms (38.6×)** |

A Debug build on a VM does not explain a 15–39× miss. The shape does: steering grows 25× from 1k to 5k for
a 5× unit count, which is O(n²). `SimulationWorld.Steer` finds neighbours with a loop over every unit
(`SimulationWorld.cs`, "brute-force neighbours" in the class comment); the spatial index the world already
builds each step is used only for selection queries.

### Everything else the tier question covers

| Cost | 1,000 | 5,000 | Budget share | Result |
|---|---|---|---|---|
| Commands | 0.00 ms | 0.01 ms | 0.40 / 1.67 ms | pass, three orders of magnitude of margin |
| Integration, SoA `EntityStorage` batch (`entity_storage`) | 0.045 ms | 0.200 ms | 1.6 / 6.7 ms | pass; 0.395 ms at 10k |
| Integration, `SimulationWorld` movement stage | 0.61 ms | 3.12 ms | 1.6 / 6.7 ms | pass |
| Snapshot write | 0.17 ms | 0.83 ms | 0.8 / 3.3 ms | pass |
| Snapshot copy only (M4-03 `SnapshotBenchmark`, from `docs/simulation-snapshot.md`) | 0.003 ms | 0.009 ms | — | pass; zero allocations per tick |
| Presentation copy, 3D MultiMesh (`multimesh_update`, **CPU side, dummy renderer**) | 0.085 ms | 0.831 ms | 15 % of frame p95: 2.5 / 5.0 ms | pass, GPU cost unmeasured |
| Presentation copy, 2D MultiMesh (same) | 0.076 ms | 0.717 ms | same | pass, GPU cost unmeasured |
| Storage memory (`entity_storage`) | 60 KB | 480 KB | simulation storage 25 %: 128 MB / 512 MB | pass; 960 KB at 10k |

Simulation and presentation are reported separately, as plan/10 requires: the simulation tick above never
includes a presentation cost, and the MultiMesh rows never include a simulation cost
(`snapshot_write_*` in that scenario is only the feed of the benchmark).

## Reading

1. The pieces the tier question names (the tick orchestration, command handling, SoA storage, integration,
   snapshots, and the presentation copy) cost **0.2–4 ms at 5,000 units combined**, between 1 % and 12 % of
   their budgets. C# is fast enough for all of them, with room to spare even in a Debug build.
2. The miss is two stages, **both already on the ADR-026 required-C++ kernel list**: steering/avoidance
   neighbour search and path planning. Both kernels exist and are tested
   (spatial hash M3-04, steering M3-05, A* M2-09) but `SimulationWorld` did not call them when this was measured: it ran the C# interim
   brute-force loop and the C# A*. That is a wiring gap, not a language-tier question. It is closed by the
   [follow-up](#after-the-follow-up-neighbours-from-the-index-native-steering-and-a-191) below.
3. Navigation intent alone also misses its share at every scale (78.7 / 129.6 / 232.2 ms against
   2.8 / 5.8 / 11.7 ms). The native A* has not been measured inside the world; its standalone result is in
   `grid_pathfinding_backends`, and whether it is enough is for the follow-up to measure.

## After the follow-up: neighbours from the index, native steering and A* (#191)

`SimulationWorld` no longer has an all-pairs neighbour loop. `Steer` asks the world's own spatial index for every
unit's neighbours in one `QueryNeighbors` batch (cap lifted for the call, so a dense crowd is never truncated).
Desired velocities then come from an injected `ISteeringKernel` and move orders from an injected `IPathKernel`.
`NativeSimulationKernels.Apply` fills both with the C++ kernels (M3-05 steering, M2-09 A*) when the extension is
loaded; without it the world runs the C# `SteeringPipeline` and `GridPathfinder`. The world stays Godot-free.
`SimulationDriver` and the benchmark call `Apply`; `COHORS_TICK_BACKEND=managed` forces the C# code.

Same machine, same scenario and parameters as above (2 runs × 120 frames, 10 warm-up, seed 1, headless, Debug C#,
shared 6-vCPU VM, **not** the reference hardware). Runs: [`before`](runs/simulation_tick/report.md) (the table above,
`a66beb0`), [`managed + index`](runs/simulation_tick_managed_index/report.md) and
[`native`](runs/simulation_tick_native/report.md) (both at the follow-up change). The native extension is built with CMake Release.

Total simulation tick p95 (ms):

| Units | Before | Managed, index neighbours | Native kernels | Budget | Native vs budget |
|---|---|---|---|---|---|
| 1,000 | 120.36 | 85.92 | **10.80** | 8 | **miss, 1.35×** |
| 2,000 | 291.13 | 141.27 | **17.77** | 16.6 | **miss, 1.07×** |
| 5,000 | 1286.98 | 266.47 | **35.26** | 33.3 | **miss, 1.06×** |

By stage, p95 (ms), before → managed + index → native:

| Stage | 1,000 | 2,000 | 5,000 | Share (1k / 2k / 5k) |
|---|---|---|---|---|
| Navigation intent (A*) | 78.65 → 83.22 → **8.31** | 129.63 → 135.72 → **13.27** | 232.16 → 252.31 → **22.82** | 2.80 / 5.81 / 11.66: **miss** |
| Steering | 42.45 → 2.47 → **1.76** | 171.16 → 4.72 → **3.36** | 1067.46 → 13.17 → **9.27** | 1.60 / 3.32 / 6.66: **miss** at every scale (native 1.10× / 1.01× / 1.39×) |
| Movement, post-step, snapshot, commands | unchanged, each under 1 ms at 1k and under 3.2 ms at 5k | | | pass |

What this says:

1. The O(n²) is gone. Steering grew 25× for 5× units before; it grows 5.3× now, in both the managed and the native case, so linearly.
   The index alone takes steering from 1,067 ms to 13 ms at 5k, with the C# pipeline.
2. Navigation intent is the remaining cost. The C# A* did not change; the native A* is 10× faster
   (232 → 23 ms at 5k), and it is now the largest stage. It still misses its own share at every scale.
3. **Remaining miss.** With both kernels the tick p95 is 10.8 / 17.8 / 35.3 ms against 8 / 16.6 / 33.3 ms: 1.35×, 1.07× and
   1.06× over. These are Debug-C# numbers on a shared VM; the C# part (neighbour query, array copies across the
   boundary, integration) is the part a Release build speeds up. They are not a budget verdict. The reference-hardware
   run below decides whether any stage needs more work. Candidates, if it still misses: the native index for
   neighbours (this change queries the C# `SpatialHash`), buffer reuse across the boundary, and fewer path queries per tick.
4. p95/p50 of the native tick is 1.7 / 1.3 / 1.2, so the 1k tail is again the order burst in navigation (p50 4.0 ms, p95 8.3 ms).

Equivalence: `SimulationKernelsTest` checks that the neighbour rows equal a brute-force reference (also past the index
cap), that a kernel plumbed through the interface reproduces the built-in run hash for hash, that native and C# paths
cost the same on grid queries, and that a 120-unit run with native kernels ends within 0.5 units of the C# run.

## What the owner has to run

None of the numbers above can be a verdict. On the [reference hardware](../reference-hardware.md), with a
Release C# build and the native extension built as the repository builds it:

1. `simulation_tick` at 1,000, 2,000, and 5,000 units, windowless is fine: three measured runs after a
   warm-up run, `--warmup 30 --frames 600`. Record the same table as above. The follow-up issue repeats
   this run before and after its change.
2. `multimesh_update` **windowed** (not headless) at 1,000 and 5,000, with `--warmup-ms 5000 --measure-ms 10000`,
   to get the real renderer. Add the frame time of a 5k reference scene to see the presentation share
   against the 15 % of frame p95.
3. If, in Release on the reference hardware, any storage, command, snapshot, or integration stage exceeds its
   share, reopen ADR-028 for that stage. Otherwise nothing more is needed for M4-08.

Commands:

```sh
GODOT=/path/to/Godot_v4.8-stable_mono
$GODOT --path godot --script res://benchmarks/benchmark_runner.gd -- --scenario simulation_tick \
    --seed 1 --warmup 30 --frames 600 --runs 3 --out docs/performance/tick-tier/reference/simulation_tick
$GODOT --path godot --resolution 1280x720 --windowed --script res://benchmarks/benchmark_runner.gd -- \
    --scenario multimesh_update --seed 1 --warmup 120 --frames 300 --warmup-ms 5000 --measure-ms 10000 \
    --out docs/performance/tick-tier/reference/multimesh_update
```

## Reproduce here

```sh
GODOT=/usr/local/bin/godot bash tools/ci/godot-import.sh
godot --headless --path godot --script res://benchmarks/benchmark_runner.gd -- --scenario simulation_tick \
    --seed 1 --warmup 10 --frames 120 --runs 2 --out /tmp/simulation_tick
```

At 5,000 units one tick takes over a second here; the run takes about 6 minutes.
