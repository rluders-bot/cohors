# Benchmark: crowd_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 1000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:00:27Z |
| Memory static / peak | 98.55 MiB / 102.2 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 14.529 | 25.609 | 33.668 | 5600 |
| Simulation tick | 14.405 | 25.422 | 33.405 | 5600 |
| System: paths | 1.152 | 2.580 | 10.137 | 5600 |
| System: gather | 3.365 | 6.309 | 8.463 | 5600 |
| System: neighbors | 1.049 | 1.990 | 2.560 | 5600 |
| System: steering | 0.144 | 0.256 | 0.358 | 5600 |
| System: integrate | 0.346 | 0.644 | 0.948 | 5600 |
| System: clamp | 1.241 | 2.280 | 3.104 | 5600 |
| System: apply | 5.401 | 8.370 | 10.276 | 5600 |
