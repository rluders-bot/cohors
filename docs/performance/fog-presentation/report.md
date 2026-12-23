# Fog presentation cost (#313)

Raw output: [raw.txt](raw.txt). Scenario: `godot/benchmarks/scenarios/fog_presentation.gd`
([benchmarks.md](../../benchmarks.md)). Reproduce, once on the base tree and once on the change:

`godot --headless --path godot --script res://benchmarks/benchmark_runner.gd -- --scenario fog_presentation --warmup 120 --frames 600 --warmup-ms 3000 --measure-ms 10000 --seed 0`

- **Before:** the base tree (`ae20dcf`, exported with `git archive`, built and imported in `/tmp`, so its
  report says `git unknown`) with the scenario file copied in: the fog is composed in two 500×500
  `SubViewport`s with `UPDATE_ALWAYS` from two RGBA layers. **After:** this change: one L8
  `ImageTexture`, uploaded only when the fog changes, sampled directly by the fog shader; no SubViewport.
- Workload: a `VisionManager` on a 256 × 256 map (1 m cells), 64 viewers of sight 8 that move one cell
  every 10 ticks, the 3D `FogOfWar` overlay under a top-down camera. The scenario steps the manager
  itself once per frame.
- Setup: headless Godot 4.8 .NET, Debug C# build, Linux 7.3.7, 6 vCPUs on the shared build VM (no GPU,
  no display). Three runs per side, interleaved before/after. Absolute times are noisy.

| Series (ms, p50 / p95) | Before (3 runs) | After (3 runs) |
|---|---|---|
| `vision_step_change` (a vision change: feed, compute, fog repaint and upload) | 8.82 / 10.20, 9.17 / 10.91, 8.59 / 10.89 | 5.59 / 5.88, 5.38 / 5.88, 5.50 / 5.64 |
| `vision_step_idle` (no vision change) | 1.78 / 1.96, 1.83 / 2.08, 1.77 / 2.04 | 1.92 / 2.10, 1.85 / 2.06, 1.87 / 1.98 |
| frame | 1.83 / 8.94, 1.89 / 9.31, 1.83 / 8.73 | 1.97 / 5.69, 1.90 / 5.50, 1.92 / 5.59 |
| `gpu_render` | 0 (headless) | 0 (headless) |
| SubViewports with `UPDATE_ALWAYS` | 2 | 0 |
| fog uploads / ticks (warm-up included) | 2 RGBA layers per change | 547 / 5,454, 571 / 5,694, 564 / 5,627 |

Findings:

- A vision change costs about 3.3 ms less at p50 (about 38 %) and its p95 falls from about 10–11 ms to under
  6 ms. The repaint now builds one 1-byte-per-cell image in one C# call (`get_fog_pixels`) instead of two
  4-byte-per-cell layers (`get_layer_pixels` twice) and uploads one texture instead of two.
- Idle steps do the same work on both sides (no repaint); the after runs read about 4 % higher, which is
  within the spread seen on this VM and not attributed to the change. Uploads track the change cadence:
  about one per 10 ticks, none on idle ticks (also asserted in `test_vision_manager.gd`).
- **GPU time was not measured.** The VM has no GPU or display, so headless Godot renders nothing and
  `gpu_render` reads 0 on both sides; the two removed `UPDATE_ALWAYS` passes cost nothing here. Their saving
  shows only in a windowed run on a GPU: run the command above without `--headless` on the
  [reference hardware](../reference-hardware.md) and compare `gpu_render` and `frame`.
