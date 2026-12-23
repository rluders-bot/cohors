# Benchmark: crowd_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:08:10Z |
| Memory static / peak | 107.1 MiB / 112.4 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 30.085 | 35.415 | 41.336 | 5600 |
| Simulation tick | 29.952 | 35.273 | 41.173 | 5600 |
| System: paths | 2.612 | 3.348 | 15.190 | 5600 |
| System: gather | 7.178 | 8.314 | 9.173 | 5600 |
| System: neighbors | 1.848 | 2.744 | 3.706 | 5600 |
| System: steering | 0.213 | 0.381 | 1.018 | 5600 |
| System: integrate | 0.676 | 0.777 | 1.475 | 5600 |
| System: clamp | 2.607 | 3.108 | 3.537 | 5600 |
| System: apply | 10.898 | 12.919 | 13.563 | 5600 |
