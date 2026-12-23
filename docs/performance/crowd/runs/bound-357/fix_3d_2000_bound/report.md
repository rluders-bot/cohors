# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `3de1159de7ba7edc64eb72506de238cb852b28e6` |
| Created (UTC) | 2026-12-23T13:35:10Z |
| Memory static / peak | 106.4 MiB / 111.4 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 31.450 | 38.105 | 45.125 | 5600 |
| Simulation tick | 31.331 | 37.961 | 44.996 | 5600 |
| System: paths | 2.484 | 3.033 | 16.076 | 5600 |
| System: gather | 7.072 | 8.462 | 9.404 | 5600 |
| System: neighbors | 1.694 | 2.511 | 4.055 | 5600 |
| System: steering | 0.205 | 0.357 | 0.910 | 5600 |
| System: integrate | 0.661 | 0.766 | 1.423 | 5600 |
| System: clamp | 4.745 | 5.594 | 6.028 | 5600 |
| System: apply | 11.269 | 13.477 | 14.431 | 5600 |
