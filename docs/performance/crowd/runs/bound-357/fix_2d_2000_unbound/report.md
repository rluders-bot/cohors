# Benchmark: crowd_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `c4dc98c43548a9a827fafe330c5ac5b4e8b0cd31` |
| Created (UTC) | 2026-12-23T13:10:55Z |
| Memory static / peak | 107.1 MiB / 112.4 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 28.403 | 35.479 | 41.501 | 5600 |
| Simulation tick | 28.279 | 35.306 | 41.361 | 5600 |
| System: paths | 2.510 | 3.147 | 15.848 | 5600 |
| System: gather | 6.869 | 8.423 | 9.249 | 5600 |
| System: neighbors | 1.807 | 2.726 | 3.524 | 5600 |
| System: steering | 0.208 | 0.376 | 1.002 | 5600 |
| System: integrate | 0.652 | 0.794 | 1.399 | 5600 |
| System: clamp | 2.552 | 3.187 | 3.546 | 5600 |
| System: apply | 10.389 | 12.915 | 13.617 | 5600 |
