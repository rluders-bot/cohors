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
| Created (UTC) | 2026-12-23T13:03:57Z |
| Memory static / peak | 98.55 MiB / 101.4 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 20.738 | 29.289 | 38.755 | 5600 |
| Simulation tick | 20.586 | 29.107 | 38.499 | 5600 |
| System: paths | 1.570 | 2.480 | 11.233 | 5600 |
| System: gather | 6.533 | 9.308 | 12.109 | 5600 |
| System: neighbors | 1.202 | 1.986 | 2.824 | 5600 |
| System: steering | 0.157 | 0.296 | 0.453 | 5600 |
| System: integrate | 0.465 | 0.696 | 0.942 | 5600 |
| System: clamp | 1.613 | 2.480 | 3.386 | 5600 |
| System: apply | 6.581 | 9.277 | 12.705 | 5600 |
