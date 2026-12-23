# Benchmark: crowd_2d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 2d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:14:01Z |
| Memory static / peak | 107.3 MiB / 112.0 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 32.867 | 39.846 | 45.670 | 5600 |
| Simulation tick | 32.734 | 39.688 | 45.511 | 5600 |
| System: paths | 2.594 | 3.339 | 15.375 | 5600 |
| System: gather | 10.287 | 12.173 | 13.908 | 5600 |
| System: neighbors | 1.777 | 2.697 | 4.259 | 5600 |
| System: steering | 0.212 | 0.379 | 0.578 | 5600 |
| System: integrate | 0.696 | 0.794 | 1.429 | 5600 |
| System: clamp | 2.603 | 3.172 | 3.742 | 5600 |
| System: apply | 11.065 | 12.768 | 14.230 | 5600 |
