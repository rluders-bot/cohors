# Simulation demo report: 5,000 units from snapshots, 2D and 3D (M4-09)

5,000 units run in the `SimulationWorld` (C-12), are written to a double-buffered snapshot once per tick
(C-13), and are drawn by one MultiMesh (C-14) in 2D and 3D, with selection by `EntityId` through the spatial
index and orders as batches (M4-06). This page records the measured result against the approved budgets
([plan/10](../../planning/plan/10-performance-budgets.md)) and the M0.5 baseline, says what the numbers are and
are not, and lists the runs the owner still has to do.

**Result in one paragraph.** On the shared build VM, headless, with the native kernels: **tick p95 is 30.5 ms
in 2D and 30.0 ms in 3D against the 33.3 ms 5k budget (pass, with a 9–10 % margin)**, p95/p50 is 1.29 and
p99/p50 is 1.32 (both within 1.5× and 2×), and memory peaks at 228 MiB (RSS) against 2 GB. The frame p95 is 31.0 /
30.7 ms against 33.3 ms, **but headless frames exclude drawing, so that is not a verdict**. Two things miss:
the **steering stage is 26 ms of p95 against its 6.7 ms share** (a per-stage miss even though the aggregate
passes), and **the first step takes about 3 s** because every unit asks for its first path at once. Next
actions are under [Misses and next actions](#misses-and-next-actions). Nothing here is a reference-hardware
result: see [Runs the owner has to do](#runs-the-owner-has-to-do).

## What this run is and is not

- **Machine: the shared 6-vCPU build VM** (Intel Skylake-class, Fedora container), **headless** (the dummy
  renderer). It is **not** the [reference hardware](../reference-hardware.md): no number here is a budget
  verdict on that machine.
- The C# assembly is the **Debug** build that `dotnet build` and the headless runner use. A Release build is
  faster by an unknown factor.
- The C++ kernels (steering and A*) are the **debug-template** extension library, copied from another
  checkout of upstream `main` into this worktree (it is git-ignored). That checkout's exact revision was not
  recorded; the native sources are those of upstream `main` at `52dc762` (M4-08 follow-up, #192), the base of
  this branch, which changes nothing under `godot/addons/cohors/native/`. Build: `scons target=template_debug`
  (see [docs/native/README.md](../../native/README.md)). The world reported `kernels: native` in every manifest.
  A rerun should rebuild the kernels from the commit under test. A run with the extension missing uses the C# code and is much slower (see
  [tick-tier](../tick-tier/README.md)).
- Headless, `presentation_update` is the CPU side only (the C# pack and the buffer assignment); **GPU upload
  and draw are not measured**, and the frame series excludes them. The frame verdict needs a windowed run.
- Code: commit `1bff7f1` (`git_commit` of the 5,000-unit reports in [`runs/`](runs/)); the first-step reports
  are from `f093d29`, which only adds the `first_step_ms` manifest field. Engine Godot 4.8-stable .NET
  (`6b1d9928d`). Seed 1.

## The workload

Defined in `godot/demo/simulation/simulation_demo_world.gd` (`SimulationDemoWorld`, `WORKLOAD_VERSION` 1). It
is fixed: a change to it invalidates earlier reports and must bump the version. It was not tuned to pass.

| Part | Value |
|---|---|
| Map | 256 × 128 grid of 1-unit cells; a 2-cell wall at x = 128–129 with one 17-cell gap (cells 56–72); the map edge is the only other wall |
| Units | 5,000 (the map holds at most 6,720: 84 rows of 80), simulated in the `SimulationWorld` (SoA storage); **no Node per unit**; two team colours |
| Spawn | a block of 80 columns × 63 rows on the left, 1.5 apart, with a seeded ±0.2 jitter (`--seed`) |
| Orders | one batched group order per leg (`submit_move_orders`, one row per unit): unit k goes to slot k of the mirrored block on the right (odd legs) or back to its start (even legs) |
| Leg end | 90 % of the units within 3 of their slot, or 240 simulated seconds (the leg is then recorded as timed out) |
| Movement | `max_speed` 4, `max_acceleration` 20, `agent_radius` 0.4, `separation_radius` 1.0, `arrival_radius` 2.0; fixed 30 Hz tick |
| Presentation | one `MultiMeshInstance2D` (a triangle) or `MultiMeshInstance3D` (a low-poly sphere); instance scale is the unit radius 0.45; facing from the velocity |
| Camera | fixed: a `Camera2D` framing the map; a `Camera3D` at (128, 170, 169) looking at (128, 0, 64), fov 45 |

Sending 5,000 units through a 17-cell gap jams it. That is the point of a choke point, and it is the
measurement's worst case: in a probe run the crowd takes about 4,000 ticks (133 simulated seconds) to clear
the gap, and the tick cost peaks at about 29 ms around tick 800.

## Method

- Scenarios `simulation_demo_2d` and `simulation_demo_3d` (`godot/benchmarks/scenarios/`), through the M0.5
  harness and the C-20 report schema. One scenario tick is one fixed 30 Hz world tick: the simulation step,
  the snapshot write, then one presentation update, **each timed on its own**.
- **Tick** is the simulation step plus the snapshot write (`drain_tick_samples`), so it compares with the tick
  budget and never includes rendering. **Frame** is the interval between engine frames: the only series that
  can include drawing. Frame and tick are never summed.
- **Run count: this does not meet plan/10's rule of three measured runs.** The headline reports use 2 runs
  (3,000 samples per series), because of the time on the shared VM; treat them as preliminary. The reference
  hardware run (below) must use `--runs 3`.
- 30 warm-up frames (the 3 s first step is in them) and 1,500 measured frames, 2 runs in one process
  (3,000 samples per series). The measured window is ticks 30 to 1,530 of a leg: it covers the choke at its
  worst, not a whole leg and not the return leg.
- The CI smoke variant is the same scenario at 200 units (`--units 200`, 120 frames), and the test suite
  `test_simulation_demo.gd` runs the demo at 200 units in 2D and 3D in about 2 s.

Reproduce (from the repository root; `godot` is the pinned 4.8 .NET editor, and the extension must be built
for the `native` result, see [docs/native/README.md](../../native/README.md)):

```sh
godot --headless --path godot --script res://benchmarks/benchmark_runner.gd -- \
    --scenario simulation_demo_2d --seed 1 --warmup 30 --frames 1500 --runs 2 \
    --out "$PWD/out/2d_5000"                      # simulation_demo_3d for 3D
```

Use an **absolute** `--out`: a relative path is resolved against `godot/`. Check out the commit and keep
the seed, and the route repeats: both reports show 2,157 of 5,000 units at their slots at tick 1,530 in 2D
and in 3D, and an earlier run of the same code gave the same figure. Timings vary by a few percent from run to run.

## Results

All runs: 5,000 units, seed 1, native kernels. Raw reports: [`runs/`](runs/).

### Tick and frame (ms)

| Run | Tick p50 | Tick p95 | Tick p99 | Frame p50 | Frame p95 | Frame p99 |
|---|---:|---:|---:|---:|---:|---:|
| 2D | 23.53 | **30.46** | 31.02 | 24.20 | 31.04 | 31.63 |
| 3D | 23.56 | **30.04** | 31.67 | 24.21 | 30.71 | 32.27 |

Headless, the frame is the tick plus the engine's own overhead (about 0.7 ms); a windowed run adds the draw.

### Cost by part, p95 (ms per tick)

| Part | 2D | 3D | What it is |
|---|---:|---:|---|
| **Simulation** (`sim_step`) | 29.45 | 29.05 | the `SimulationWorld` step, below |
| Commands | 0.001 | 0.001 | applying the queued orders |
| Navigation intent | 0.04 | 0.04 | path queries (native A*); the burst is in the first step |
| Steering | **26.25** | **25.87** | neighbours from the spatial index, then the native kernel |
| Movement | 2.44 | 2.47 | integration |
| Post-step | 0.82 | 0.85 | bookkeeping |
| **Snapshot copy** | 1.09 | 1.11 | `MultiMeshFeed.publish_world`: the whole world into the `SnapshotBuffer`, in one call |
| **Presentation update** | 0.40 | 0.46 | `MultiMeshPresentation{2D,3D}.update`: pack and assign the buffer (CPU side; **GPU unmeasured**) |

Simulation, snapshot and rendering are reported separately: `sim_step` never includes the snapshot write,
and the presentation update is in neither the tick nor `sim_step`.

### Instances, nodes and memory

| | 2D | 3D |
|---|---:|---:|
| Instances drawn (one MultiMesh) | 5,000 | 5,000 |
| MultiMesh capacity | 8,192 | 8,192 |
| Presentation buffers (MultiMesh + staging + engine copy, capacity 8,192) | 1.1 MiB | 1.5 MiB |
| Nodes in the whole tree | 6 | 6 |
| RSS peak | 228 MiB | 223 MiB |
| Static memory peak | 87 MiB | 87 MiB |
| Load (setup to first step) | 11 ms | 11 ms |
| First step | 3,019 ms | 2,853 ms |

The node count is the tree around the units (world, simulation facade and driver, MultiMesh, the root);
it is the same at 20 and at 5,000 units (asserted by `test_simulation_demo.gd`).

## Against the budgets

Budgets for 5k (plan/10): frame p95 33.3 ms, tick p95 33.3 ms, memory 2 GB; p95 ≤ 1.5 × p50 and
p99 ≤ 2 × p50.

| Metric | Budget | 2D | 3D | Verdict |
|---|---|---:|---:|---|
| Tick p95 | 33.3 ms | 30.46 | 30.04 | **pass on this VM**, margin 2.8 / 3.3 ms; not a reference-hardware verdict |
| Tick p95 / p50 | ≤ 1.5 | 1.29 | 1.28 | pass |
| Tick p99 / p50 | ≤ 2 | 1.32 | 1.34 | pass |
| Frame p95 | 33.3 ms | 31.04 | 30.71 | **no verdict**: headless, excludes drawing |
| Frame p95 / p50 | ≤ 1.5 | 1.28 | 1.27 | headless only |
| Memory high-water (RSS peak) | 2 GB | 228 MiB | 223 MiB | pass |
| Presentation memory (MultiMesh + staging + engine copy) | 25 % of 2 GB | 1.1 MiB | 1.5 MiB | pass |

Per-stage shares of the tick p95 (plan/10 "per-system budgets", shares of 33.3 ms):

| Stage | Share | Budget | 2D | 3D | Verdict |
|---|---:|---:|---:|---:|---|
| Commands, selection, queues | 5 % | 1.67 ms | 0.001 | 0.001 | pass |
| Navigation intent | 35 % | 11.66 ms | 0.04 | 0.04 | pass (in the measured window) |
| Steering and movement | 20 % | 6.66 ms | 28.69 | 28.34 | **miss, 4.3×** |
| Snapshot copy | 10 % | 3.33 ms | 1.09 | 1.11 | pass |
| Other tick work (post-step) | 10 % | 3.33 ms | 0.82 | 0.85 | pass |
| Presentation update | 15 % of frame p95 | 5.0 ms | 0.40 | 0.46 | pass, CPU side only |

Steering and movement take 96 % of the tick; the aggregate passes because the budget shares assume
navigation takes 35 % and here it takes none in the measured window.

## Against the M0.5 baseline and M4-08

- The [M0.5 baseline](../baseline/README.md) measured 100 to 2,000 units on the reference hardware, with the
  legacy per-unit-node addon: 2k tick p95 is 20.8 ms (2D) and 44.0 ms (3D) against 16.6 ms, and **5k was not
  measured**. So this report has no 5k baseline to beat; it is the first 5k figure. At 2.5× the 2k unit count
  the new path is at 30 ms on a slower machine, but the workloads differ (the baseline is the reference
  scene with per-unit nodes and physics), so this is context, not a ratio.
- [tick-tier](../tick-tier/README.md) (M4-08 follow-up, `simulation_tick`, 5k, native): tick p95 35.3 ms
  with a rotating 1/60 re-order per tick. This demo's p95 is 30 ms with a single mass order. The two
  workloads stress different stages (that one navigation, this one steering in a jam), which is why the
  stage that dominates differs.

## Misses and next actions

1. **Steering is 26 ms of p95 against a 6.7 ms share (4× over, per-stage miss).** The aggregate passes on
   this VM with 3 ms of margin, so a slower run (a loaded VM, a Release-less build, another CPU) fails it.
   The cost is the neighbour lists in a jam: every unit has many neighbours inside the separation radius.
   The follow-ups named in M4-08 apply: the **native spatial index for neighbours** (the world queries the C#
   `SpatialHash` today), buffer reuse across the boundary, and a Release C# build. Owner: M4-08 follow-up
   work (ADR-028), then re-run this scenario.
2. **The first step takes about 3 s.** Ordering 5,000 units at once makes the first step answer 5,000 path
   queries. It is in the warm-up and not in the percentiles, but a player would see a 3 s hitch when a
   whole map is ordered. Next action: bound the path queries per tick (the world has a `PathBudget`), or
   spread a group order over ticks; record it as a follow-up of M4-08 or M5.
3. **The route does not finish in the measured window**: 2,157 of 5,000 units are at their slot at tick
   1,530. The jam takes about 4,000 ticks to clear; the measured window is the expensive part of it.
4. **The frame budget has no verdict** until a windowed run on the reference hardware (below).

## Runs the owner has to do

Nothing in this report is measured on the reference hardware or with a real renderer. These runs are open:

1. **Frame p50/p95/p99 and the presentation update with a real renderer, 2D and 3D**, windowed 1280×720,
   vsync off, on the [reference hardware](../reference-hardware.md), keeping the window visible:

   ```sh
   godot --path godot --resolution 1280x720 --windowed --script res://benchmarks/benchmark_runner.gd -- \
     --scenario simulation_demo_3d --seed 1 --warmup 120 --frames 1500 --warmup-ms 5000 --measure-ms 20000 \
     --out "$PWD/out/simulation_demo_3d_5000"       # and simulation_demo_2d
   ```
   This gives the frame verdict against 33.3 ms and the GPU-inclusive frame p95/p50.
2. **The same two scenarios on the reference hardware, headless**, with a Release C# build and the extension
   built as the repository builds it, to settle the tick p95 verdict and the steering share (miss 1).
3. **The full route**: run `--frames 9000` (about 5 minutes simulated) to see the first leg finish and the
   return leg, if a full-leg figure is wanted.
4. A look at the windowed demo (`demo/simulation/simulation_2d.tscn` and `simulation_3d.tscn`) for the
   visual check (the camera framing, the 3D colours, selection by drag at 5,000 units): nothing here was
   looked at on a screen.

## Reading a report

`report.md` and `report.json` follow the C-20 schema ([docs/benchmarks.md](../../benchmarks.md#report--benchmarkreport-c-20-schema_version-1)).
For this scenario:

- **Simulation tick** is the budgeted series; **Frame** is the one that includes drawing (windowed only).
- **System** rows are in ms: `sim_step` is the world step (its five `stage_*` rows sum to it),
  `snapshot_copy` is the write into the `SnapshotBuffer`, `presentation_update` is the MultiMesh update.
- The `manifest` records the workload (`version`, map, orders), the kernels (`native` or `managed`), the legs,
  `instances`, `capacity`, `buffer_bytes`, `node_count` (does not grow with the units), `moved_units` (the
  share of units away from their spawn slot when the run ended: a unit that came back counts as not moved,
  so it checks the first leg, not the whole route), `first_step_ms`, and whether the run was headless.
- A report whose manifest says `managed` was run without the extension: do not compare it with the budgets.
