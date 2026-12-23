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
| Created (UTC) | 2026-12-23T13:28:57Z |
| Memory static / peak | 106.0 MiB / 111.1 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 30.897 | 38.009 | 43.001 | 5600 |
| Simulation tick | 30.773 | 37.873 | 42.830 | 5600 |
| System: paths | 2.485 | 3.008 | 15.775 | 5600 |
| System: gather | 6.901 | 8.114 | 8.637 | 5600 |
| System: neighbors | 1.703 | 2.701 | 3.584 | 5600 |
| System: steering | 0.197 | 0.371 | 0.946 | 5600 |
| System: integrate | 0.631 | 0.723 | 1.346 | 5600 |
| System: clamp | 4.710 | 5.686 | 6.035 | 5600 |
| System: apply | 11.032 | 13.481 | 14.087 | 5600 |
