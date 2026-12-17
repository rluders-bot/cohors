# Benchmark: simulation_demo_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 5 / 60 × 1 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `f093d29a46816531f3998e5185c242a82445193e` |
| Created (UTC) | 2026-12-17T01:11:14Z |
| Memory static / peak | 84.09 MiB / 86.68 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 9.639 | 13.592 | 15.382 | 60 |
| Simulation tick | 9.020 | 13.016 | 13.121 | 60 |
| System: sim_step | 7.674 | 11.673 | 11.831 | 60 |
| System: snapshot_copy | 1.336 | 1.382 | 1.438 | 60 |
| System: presentation_update | 0.367 | 0.542 | 0.589 | 60 |
| System: stage_commands | 0.001 | 0.002 | 0.004 | 60 |
| System: stage_navigation_intent | 0.033 | 0.043 | 0.052 | 60 |
| System: stage_steering | 4.562 | 8.387 | 8.668 | 60 |
| System: stage_movement | 2.334 | 2.412 | 2.652 | 60 |
| System: stage_post_step | 0.772 | 0.922 | 1.149 | 60 |
