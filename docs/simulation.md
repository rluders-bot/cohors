# Simulation world (C-12, M4-01)

`SimulationWorld` (`addons/cohors/dotnet/Simulation/World/`) is the facade of the simulation: it creates
units, accepts batched commands, advances one fixed tick per `Step()`, and exposes a snapshot. It is
plain C#: no Godot types, no SceneTree, no clock (a test checks the type signatures and sources).

## Time

The world only sees the fixed step (`StepSeconds`, 1/30 s). Frame time lives outside it:
`FixedStepAccumulator` turns frame deltas into whole steps, and the `SimulationDriver` Node
(`Simulation/Hosting/`) is the only code that reads `_Process(delta)`.

Spiral-of-death guard: at most `MaxCatchUpSteps` (default 5) steps run per frame. When more are owed,
the excess time is dropped, not carried over, so a slow step cannot make the next frame owe more. The
drop is reported: `LastDroppedSteps`, `TotalDroppedSteps`, and the driver's `stepped(tick, steps_run,
dropped_steps)` signal. The simulation then runs slower than real time instead of freezing the frame.

## Pipeline

One `Step()` runs five stages in order, each timed (`LastTimings`, `TotalTimings`):

1. **Commands**: batches submitted since the last step are applied in submission order. A command
   submitted at any other time waits for the next step, so latency is at most one tick and nothing
   changes mid-step. Unknown, stale, or non-finite commands are counted in `RejectedCommands`.
2. **Navigation intent**: each new move order becomes a path. With a `NavigationWorld` injected through
   `SimulationConfig.Navigation` (C-06), the C# grid pathfinder is used; otherwise the path is a straight line. A move order with no path is counted in `UnroutableCommands`.
3. **Steering**: path cursor and desired velocity per unit through `SteeringPipeline` (C-09).
4. **Movement**: `MovementIntegrator` advances velocity and position. With navigation injected, each step is clamped to walkable ground
   with the `clamp_moves` rule (straight step, else slide along x, else along y, else stay), so
   separation cannot push a unit into a blocked cell.
5. **Post-step**: arrival clean-up, the snapshot arrays, the tick counter.

Units are processed in creation order. Combat and vision stages plug in after steering later.

## Interim choices

Storage is plain arrays and neighbours are found by brute force; M4-02 replaces both with SoA storage and a
spatial index. `GetSnapshot()` returns a temporary read-only view of the world arrays, valid until the
next step; M4-03 replaces it with the double-buffered snapshot.

## GDScript

`SimulationFacade` (`addons/cohors/features/simulation/simulation_facade.gd`) wraps a `SimulationDriver`:
`create_units(PackedVector2Array) -> PackedInt64Array`, `submit_moves(ids, targets)`, `submit_stops(ids)`,
`get_snapshot()` (a handle with `get_ids/get_positions/get_velocities/get_tick`, copied packed arrays).
3D callers pass (x, z) as `Vector2`.
