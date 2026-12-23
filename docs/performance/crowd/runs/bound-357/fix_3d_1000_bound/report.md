# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 1000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `3de1159de7ba7edc64eb72506de238cb852b28e6` |
| Created (UTC) | 2026-12-23T13:22:57Z |
| Memory static / peak | 98.19 MiB / 101.3 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 14.920 | 18.159 | 23.712 | 5600 |
| Simulation tick | 14.800 | 18.034 | 23.593 | 5600 |
| System: paths | 1.045 | 1.290 | 10.248 | 5600 |
| System: gather | 3.432 | 3.996 | 4.375 | 5600 |
| System: neighbors | 0.898 | 1.311 | 1.992 | 5600 |
| System: steering | 0.121 | 0.200 | 0.240 | 5600 |
| System: integrate | 0.364 | 0.397 | 0.472 | 5600 |
| System: clamp | 2.171 | 2.681 | 2.901 | 5600 |
| System: apply | 5.220 | 6.468 | 6.828 | 5600 |
