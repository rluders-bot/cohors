# Benchmark: crowd_3d

| Field | Value |
|---|---|
| Status | ok |
| Dimension | 3d |
| Units | 2000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 2800 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `unknown` |
| Created (UTC) | 2026-12-23T13:25:59Z |
| Memory static / peak | 105.9 MiB / 111.1 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 32.327 | 37.942 | 44.377 | 5600 |
| Simulation tick | 32.199 | 37.797 | 44.251 | 5600 |
| System: paths | 2.569 | 3.340 | 16.065 | 5600 |
| System: gather | 7.104 | 8.272 | 9.011 | 5600 |
| System: neighbors | 1.783 | 2.571 | 3.566 | 5600 |
| System: steering | 0.209 | 0.360 | 0.973 | 5600 |
| System: integrate | 0.653 | 0.755 | 1.367 | 5600 |
| System: clamp | 4.844 | 5.555 | 6.142 | 5600 |
| System: apply | 11.371 | 13.334 | 14.392 | 5600 |
