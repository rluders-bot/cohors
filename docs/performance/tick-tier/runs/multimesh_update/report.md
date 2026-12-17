# Benchmark: multimesh_update

| Field | Value |
|---|---|
| Status | ok |
| Dimension | none |
| Units | 5000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 300 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `a66beb0f1400e52f46b18a4e2d221b0f51a4eabd` |
| Created (UTC) | 2026-12-17T00:03:43Z |
| Memory static / peak | 79.57 MiB / 80.09 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 1.276 | 1.818 | 1.884 | 600 |
| Simulation tick | 1.221 | 1.744 | 1.800 | 600 |
| System: snapshot_write_n01000 | 0.022 | 0.032 | 0.043 | 600 |
| System: multimesh_update_3d_n01000 | 0.070 | 0.085 | 0.096 | 600 |
| System: multimesh_update_2d_n01000 | 0.062 | 0.076 | 0.087 | 600 |
| System: snapshot_write_n05000 | 0.075 | 0.091 | 0.102 | 600 |
| System: multimesh_update_3d_n05000 | 0.371 | 0.831 | 0.881 | 600 |
| System: multimesh_update_2d_n05000 | 0.334 | 0.717 | 0.744 | 600 |
