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
| Created (UTC) | 2026-12-17T00:36:35Z |
| Memory static / peak | 76.99 MiB / 78.83 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 342.594 | 456.789 | 498.792 | 240 |
| Simulation tick | 342.459 | 452.349 | 498.635 | 240 |
| System: commands_n01000 | 0.003 | 0.004 | 0.010 | 240 |
| System: navigation_intent_n01000 | 40.221 | 83.221 | 93.056 | 240 |
| System: steering_n01000 | 2.310 | 2.465 | 3.538 | 240 |
| System: movement_n01000 | 0.531 | 0.569 | 0.678 | 240 |
| System: post_step_n01000 | 0.142 | 0.168 | 0.210 | 240 |
| System: snapshot_n01000 | 0.147 | 0.184 | 0.204 | 240 |
| System: total_n01000 | 43.428 | 85.921 | 96.095 | 240 |
| System: commands_n02000 | 0.004 | 0.005 | 0.006 | 240 |
| System: navigation_intent_n02000 | 86.125 | 135.720 | 153.854 | 240 |
| System: steering_n02000 | 4.389 | 4.723 | 8.552 | 240 |
| System: movement_n02000 | 1.057 | 1.126 | 1.319 | 240 |
| System: post_step_n02000 | 0.296 | 0.349 | 0.435 | 240 |
| System: snapshot_n02000 | 0.294 | 0.343 | 0.391 | 240 |
| System: total_n02000 | 91.833 | 141.265 | 159.336 | 240 |
| System: commands_n05000 | 0.008 | 0.010 | 0.012 | 240 |
| System: navigation_intent_n05000 | 188.794 | 252.305 | 274.509 | 240 |
| System: steering_n05000 | 11.011 | 13.170 | 16.240 | 240 |
| System: movement_n05000 | 2.598 | 2.853 | 4.245 | 240 |
| System: post_step_n05000 | 0.831 | 1.016 | 1.529 | 240 |
| System: snapshot_n05000 | 0.733 | 0.860 | 1.231 | 240 |
| System: total_n05000 | 203.667 | 266.471 | 288.414 | 240 |
