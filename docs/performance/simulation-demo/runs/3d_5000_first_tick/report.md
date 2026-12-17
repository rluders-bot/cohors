# Benchmark: simulation_demo_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 5 / 60 × 1 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `f093d29a46816531f3998e5185c242a82445193e` |
| Created (UTC) | 2026-12-17T01:11:18Z |
| Memory static / peak | 84.40 MiB / 87.12 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 9.607 | 14.246 | 15.943 | 60 |
| Simulation tick | 9.035 | 13.313 | 14.499 | 60 |
| System: sim_step | 7.725 | 12.045 | 13.221 | 60 |
| System: snapshot_copy | 1.304 | 1.337 | 1.431 | 60 |
| System: presentation_update | 0.402 | 0.580 | 0.715 | 60 |
| System: stage_commands | 0.001 | 0.002 | 0.003 | 60 |
| System: stage_navigation_intent | 0.034 | 0.043 | 0.045 | 60 |
| System: stage_steering | 4.522 | 8.472 | 9.315 | 60 |
| System: stage_movement | 2.254 | 2.359 | 2.878 | 60 |
| System: stage_post_step | 0.775 | 1.299 | 1.582 | 60 |
