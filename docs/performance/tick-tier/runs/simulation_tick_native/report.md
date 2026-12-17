# Benchmark: simulation_tick

| Field | Value |
|---|---|
| Status | ok |
| Dimension | none |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 10 / 120 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `ffcba35144c386fa5acfb7de7c26f34118352560` |
| Created (UTC) | 2026-12-17T00:36:48Z |
| Memory static / peak | 77.73 MiB / 81.35 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 50.463 | 58.570 | 63.887 | 240 |
| Simulation tick | 50.293 | 58.120 | 63.733 | 240 |
| System: commands_n01000 | 0.003 | 0.004 | 0.004 | 240 |
| System: navigation_intent_n01000 | 3.983 | 8.307 | 9.296 | 240 |
| System: steering_n01000 | 1.652 | 1.764 | 2.443 | 240 |
| System: movement_n01000 | 0.518 | 0.545 | 0.564 | 240 |
| System: post_step_n01000 | 0.134 | 0.154 | 0.165 | 240 |
| System: snapshot_n01000 | 0.143 | 0.158 | 0.164 | 240 |
| System: total_n01000 | 6.372 | 10.800 | 11.674 | 240 |
| System: commands_n02000 | 0.003 | 0.004 | 0.006 | 240 |
| System: navigation_intent_n02000 | 8.646 | 13.266 | 14.693 | 240 |
| System: steering_n02000 | 3.130 | 3.357 | 4.189 | 240 |
| System: movement_n02000 | 1.042 | 1.125 | 1.159 | 240 |
| System: post_step_n02000 | 0.274 | 0.320 | 0.341 | 240 |
| System: snapshot_n02000 | 0.283 | 0.302 | 0.311 | 240 |
| System: total_n02000 | 13.289 | 17.773 | 18.608 | 240 |
| System: commands_n05000 | 0.007 | 0.008 | 0.011 | 240 |
| System: navigation_intent_n05000 | 18.359 | 22.823 | 24.677 | 240 |
| System: steering_n05000 | 8.041 | 9.270 | 10.014 | 240 |
| System: movement_n05000 | 2.591 | 2.694 | 2.807 | 240 |
| System: post_step_n05000 | 0.829 | 0.932 | 1.002 | 240 |
| System: snapshot_n05000 | 0.719 | 0.753 | 0.778 | 240 |
| System: total_n05000 | 30.203 | 35.261 | 37.543 | 240 |
