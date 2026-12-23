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
| Created (UTC) | 2026-12-23T13:05:20Z |
| Memory static / peak | 98.62 MiB / 102.0 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 14.108 | 18.334 | 22.684 | 5600 |
| Simulation tick | 13.992 | 18.202 | 22.550 | 5600 |
| System: paths | 1.112 | 1.407 | 9.885 | 5600 |
| System: gather | 3.445 | 4.335 | 4.923 | 5600 |
| System: neighbors | 0.946 | 1.484 | 2.125 | 5600 |
| System: steering | 0.126 | 0.225 | 0.313 | 5600 |
| System: integrate | 0.383 | 0.469 | 0.581 | 5600 |
| System: clamp | 1.191 | 1.580 | 1.834 | 5600 |
| System: apply | 5.167 | 6.612 | 7.195 | 5600 |
