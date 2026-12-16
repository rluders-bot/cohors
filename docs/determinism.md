# Determinism

The simulation is reproducible from **a seed and a command log** on the same build. This is a debugging and
replay aid (ADR-020), not a multiplayer promise.

## What is guaranteed

Same build, same platform, same `SimulationConfig` (including `Seed`), same initial units, same command log:

- the same state hash after every tick;
- randomness comes only from `SimulationWorld.Random` (`SimRandom`, SplitMix64), drawn in a fixed order
  (command order, then nothing else today). No simulation code calls `GD.Randf`, `System.Random`, clocks or
  GUIDs; a test scans `Simulation/` for them;
- commands apply in submission order: batches in the order submitted, commands in order within a batch; units
  are processed and snapshots written in creation (index) order;
- the world only sees a fixed `dt`; frame time never reaches it.

## State hash

`SimulationWorld.ComputeStateHash()` is FNV-1a 64 over the tick, the unit count, and per unit in index order:
packed `EntityId` (live ids), position, and facing (float bit patterns; `-0` folded into `+0`). It excludes
velocity, paths, presentation and timings.

## Command log

`CommandLog` records every `SubmitCommands` batch with the tick it was submitted at (applied by the next
step), preserving batch boundaries. `Serialize()`/`Parse()` use a text format with float bit patterns in hex.
`SimulationReplay.Run(config, units, log, ticks)` rebuilds a world and returns the hash after each tick. Unit
creation is not logged: replay supplies the same initial units.

## Limits (not guaranteed)

- Floating point: results use IEEE-754 `float`, but compilers, JIT versions, CPUs (FMA, SIMD) and `MathF`
  sin/cos/sqrt implementations may differ. A different OS, CPU or .NET runtime may diverge.
- Different builds (code changes, debug vs release) may differ.
- No fixed-point math, lockstep, rollback or cross-platform bitwise equality. Replay UI is out of scope.
- Units created at different points than during recording, or a changed `TickRate`/steering config, diverge.
