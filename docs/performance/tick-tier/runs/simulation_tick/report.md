# Benchmark: simulation_tick

| Field | Value |
|---|---|
| Status | ok |
| Dimension | none |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 10 / 120 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `a66beb0f1400e52f46b18a4e2d221b0f51a4eabd` |
| Created (UTC) | 2026-12-17T00:03:30Z |
| Memory static / peak | 76.91 MiB / 78.76 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 1477.122 | 1649.302 | 1704.416 | 240 |
| Simulation tick | 1476.955 | 1649.124 | 1704.213 | 240 |
| System: commands_n01000 | 0.003 | 0.004 | 0.006 | 240 |
| System: navigation_intent_n01000 | 39.725 | 78.648 | 92.275 | 240 |
| System: steering_n01000 | 38.395 | 42.446 | 44.288 | 240 |
| System: movement_n01000 | 0.541 | 0.610 | 0.649 | 240 |
| System: post_step_n01000 | 0.169 | 0.203 | 0.222 | 240 |
| System: snapshot_n01000 | 0.153 | 0.172 | 0.177 | 240 |
| System: total_n01000 | 79.491 | 120.359 | 135.391 | 240 |
| System: commands_n02000 | 0.004 | 0.005 | 0.007 | 240 |
| System: navigation_intent_n02000 | 83.912 | 129.628 | 144.713 | 240 |
| System: steering_n02000 | 154.026 | 171.164 | 179.229 | 240 |
| System: movement_n02000 | 1.082 | 1.241 | 1.281 | 240 |
| System: post_step_n02000 | 0.365 | 0.422 | 0.710 | 240 |
| System: snapshot_n02000 | 0.304 | 0.341 | 0.392 | 240 |
| System: total_n02000 | 241.338 | 291.126 | 313.830 | 240 |
| System: commands_n05000 | 0.008 | 0.010 | 0.014 | 240 |
| System: navigation_intent_n05000 | 189.391 | 232.160 | 242.361 | 240 |
| System: steering_n05000 | 963.335 | 1067.463 | 1092.119 | 240 |
| System: movement_n05000 | 2.688 | 3.117 | 3.268 | 240 |
| System: post_step_n05000 | 0.977 | 1.114 | 1.504 | 240 |
| System: snapshot_n05000 | 0.750 | 0.828 | 0.930 | 240 |
| System: total_n05000 | 1160.140 | 1286.978 | 1323.755 | 240 |
