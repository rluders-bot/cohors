# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 1000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:21:30Z |
| Memory static / peak | 98.12 MiB / 100.6 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 18.232 | 21.944 | 29.622 | 5600 |
| Simulation tick | 18.107 | 21.806 | 29.415 | 5600 |
| System: paths | 1.150 | 1.535 | 11.191 | 5600 |
| System: gather | 5.073 | 6.084 | 6.989 | 5600 |
| System: neighbors | 0.946 | 1.371 | 2.129 | 5600 |
| System: steering | 0.130 | 0.211 | 0.255 | 5600 |
| System: integrate | 0.378 | 0.427 | 0.629 | 5600 |
| System: clamp | 2.456 | 2.976 | 3.468 | 5600 |
| System: apply | 6.083 | 7.089 | 7.783 | 5600 |
