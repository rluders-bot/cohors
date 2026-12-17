# Benchmark: simulation_demo_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 1500 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `1bff7f151f0c7c0f605413c067c8103586b700bb` |
| Created (UTC) | 2026-12-17T01:09:36Z |
| Memory static / peak | 80.71 MiB / 86.67 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 24.198 | 31.044 | 31.634 | 3000 |
| Simulation tick | 23.534 | 30.459 | 31.015 | 3000 |
| System: sim_step | 22.479 | 29.447 | 29.976 | 3000 |
| System: snapshot_copy | 1.010 | 1.093 | 1.302 | 3000 |
| System: presentation_update | 0.366 | 0.395 | 0.431 | 3000 |
| System: stage_commands | 0.001 | 0.001 | 0.001 | 3000 |
| System: stage_navigation_intent | 0.032 | 0.040 | 0.047 | 3000 |
| System: stage_steering | 19.509 | 26.245 | 26.824 | 3000 |
| System: stage_movement | 2.340 | 2.442 | 2.551 | 3000 |
| System: stage_post_step | 0.705 | 0.820 | 1.101 | 3000 |
