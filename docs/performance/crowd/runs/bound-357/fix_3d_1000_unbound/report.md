# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 1000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `c4dc98c43548a9a827fafe330c5ac5b4e8b0cd31` |
| Created (UTC) | 2026-12-23T13:19:46Z |
| Memory static / peak | 98.15 MiB / 101.6 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 14.622 | 18.528 | 23.146 | 5600 |
| Simulation tick | 14.509 | 18.396 | 23.016 | 5600 |
| System: paths | 1.083 | 1.389 | 9.721 | 5600 |
| System: gather | 3.157 | 3.903 | 4.656 | 5600 |
| System: neighbors | 0.891 | 1.315 | 1.988 | 5600 |
| System: steering | 0.120 | 0.199 | 0.249 | 5600 |
| System: integrate | 0.334 | 0.396 | 0.519 | 5600 |
| System: clamp | 2.195 | 2.796 | 3.322 | 5600 |
| System: apply | 5.207 | 6.526 | 7.397 | 5600 |
