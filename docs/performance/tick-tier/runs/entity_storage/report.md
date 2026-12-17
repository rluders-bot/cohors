# Benchmark: entity_storage

| Field | Value |
|---|---|
| Status | ok |
| Dimension | none |
| Units | 10000 |
| Seed | 1 |
| Warm-up / measured frames × runs | 30 / 300 × 2 |
| Engine | 4.8-stable (official).mono (6b1d9928daae3867beddb1110a99468b4b09cf34) |
| Commit | `a66beb0f1400e52f46b18a4e2d221b0f51a4eabd` |
| Created (UTC) | 2026-12-17T00:03:42Z |
| Memory static / peak | 76.82 MiB / 78.76 MiB |

Frame and simulation tick timings are measured separately and never summed.

| Timing (ms) | p50 | p95 | p99 | samples |
|---|---:|---:|---:|---:|
| Frame | 0.618 | 0.666 | 0.721 | 600 |
| Simulation tick | 0.599 | 0.639 | 0.678 | 600 |
| System: integrate_n01000 | 0.037 | 0.045 | 0.051 | 600 |
| System: integrate_n05000 | 0.185 | 0.200 | 0.221 | 600 |
| System: integrate_n10000 | 0.373 | 0.395 | 0.432 | 600 |
