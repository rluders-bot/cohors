# Benchmark: crowd_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 1000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `c4dc98c43548a9a827fafe330c5ac5b4e8b0cd31` |
| Created (UTC) | 2026-12-23T13:01:58Z |
| Memory static / peak | 98.57 MiB / 102.2 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 15.264 | 21.579 | 29.512 | 5600 |
| Simulation tick | 15.136 | 21.401 | 29.324 | 5600 |
| System: paths | 1.189 | 1.880 | 11.779 | 5600 |
| System: gather | 3.645 | 5.109 | 6.600 | 5600 |
| System: neighbors | 1.045 | 1.589 | 2.365 | 5600 |
| System: steering | 0.139 | 0.229 | 0.367 | 5600 |
| System: integrate | 0.381 | 0.496 | 0.735 | 5600 |
| System: clamp | 1.319 | 1.920 | 2.683 | 5600 |
| System: apply | 5.434 | 7.392 | 9.450 | 5600 |
