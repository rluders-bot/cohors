# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:32:11Z |
| Memory static / peak | 106.5 MiB / 110.7 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 32.954 | 43.009 | 48.263 | 5600 |
| Simulation tick | 32.835 | 42.844 | 48.106 | 5600 |
| System: paths | 2.414 | 3.055 | 15.690 | 5600 |
| System: gather | 9.534 | 12.088 | 13.110 | 5600 |
| System: neighbors | 1.662 | 2.610 | 3.948 | 5600 |
| System: steering | 0.202 | 0.367 | 0.837 | 5600 |
| System: integrate | 0.637 | 0.813 | 1.367 | 5600 |
| System: clamp | 4.564 | 5.905 | 6.285 | 5600 |
| System: apply | 10.988 | 14.186 | 15.029 | 5600 |
