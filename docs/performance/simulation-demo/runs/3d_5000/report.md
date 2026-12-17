# Benchmark: simulation_demo_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 1500 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `1bff7f151f0c7c0f605413c067c8103586b700bb` |
| Created (UTC) | 2026-12-17T01:10:51Z |
| Memory static / peak | 81.71 MiB / 87.11 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 24.208 | 30.710 | 32.274 | 3000 |
| Simulation tick | 23.564 | 30.040 | 31.666 | 3000 |
| System: sim_step | 22.526 | 29.053 | 30.656 | 3000 |
| System: snapshot_copy | 0.993 | 1.110 | 1.347 | 3000 |
| System: presentation_update | 0.407 | 0.456 | 0.481 | 3000 |
| System: stage_commands | 0.001 | 0.001 | 0.001 | 3000 |
| System: stage_navigation_intent | 0.034 | 0.043 | 0.050 | 3000 |
| System: stage_steering | 19.531 | 25.867 | 27.284 | 3000 |
| System: stage_movement | 2.343 | 2.465 | 2.670 | 3000 |
| System: stage_post_step | 0.716 | 0.849 | 0.930 | 3000 |
