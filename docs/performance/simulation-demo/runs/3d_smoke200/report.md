# Benchmark: simulation_demo_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 200 |
| Seed | 1 |
| Warm-up / measured frames × runs | 10 / 120 × 1 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `1bff7f151f0c7c0f605413c067c8103586b700bb` |
| Created (UTC) | 2026-12-17T01:10:52Z |
| Memory static / peak | 80.44 MiB / 84.55 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 0.409 | 0.528 | 2.109 | 120 |
| Simulation tick | 0.340 | 0.422 | 0.892 | 120 |
| System: sim_step | 0.283 | 0.359 | 0.832 | 120 |
| System: snapshot_copy | 0.057 | 0.068 | 0.072 | 120 |
| System: presentation_update | 0.019 | 0.024 | 0.032 | 120 |
| System: stage_commands | 0.000 | 0.000 | 0.001 | 120 |
| System: stage_navigation_intent | 0.002 | 0.002 | 0.002 | 120 |
| System: stage_steering | 0.161 | 0.203 | 0.708 | 120 |
| System: stage_movement | 0.090 | 0.102 | 0.105 | 120 |
| System: stage_post_step | 0.024 | 0.033 | 0.038 | 120 |
