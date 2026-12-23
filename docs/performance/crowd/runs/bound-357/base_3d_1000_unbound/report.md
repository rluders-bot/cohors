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
| Created (UTC) | 2026-12-23T13:18:21Z |
| Memory static / peak | 98.12 MiB / 101.6 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 14.729 | 18.082 | 23.559 | 5600 |
| Simulation tick | 14.614 | 17.952 | 23.434 | 5600 |
| System: paths | 1.013 | 1.384 | 10.078 | 5600 |
| System: gather | 3.166 | 3.829 | 4.525 | 5600 |
| System: neighbors | 0.873 | 1.279 | 2.034 | 5600 |
| System: steering | 0.119 | 0.195 | 0.271 | 5600 |
| System: integrate | 0.324 | 0.375 | 0.499 | 5600 |
| System: clamp | 2.185 | 2.679 | 3.117 | 5600 |
| System: apply | 5.313 | 6.380 | 7.241 | 5600 |
