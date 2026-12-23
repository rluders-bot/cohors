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
| Created (UTC) | 2026-12-23T13:16:57Z |
| Memory static / peak | 107.4 MiB / 112.7 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 31.241 | 37.651 | 43.137 | 5600 |
| Simulation tick | 31.108 | 37.466 | 42.955 | 5600 |
| System: paths | 2.694 | 3.342 | 15.469 | 5600 |
| System: gather | 7.701 | 9.163 | 10.421 | 5600 |
| System: neighbors | 1.823 | 2.798 | 4.470 | 5600 |
| System: steering | 0.217 | 0.399 | 1.010 | 5600 |
| System: integrate | 0.714 | 0.837 | 1.519 | 5600 |
| System: clamp | 2.662 | 3.269 | 3.740 | 5600 |
| System: apply | 11.422 | 13.255 | 14.512 | 5600 |
