# Movement and steering (C-09)

Navigation answers *where to go* ([navigation.md](navigation.md)). Movement answers *how to get
there*: a fixed pipeline of desired-velocity **stages**, then one separate **integration** step. The
stages are pure functions that you can test without a scene tree. The entity that owns movement
(M3-02) calls the integration step once per tick, and nothing else moves the unit.

## Layout

| Path | What |
|---|---|
| `addons/cohors/dotnet/Movement/SteeringTypes.cs` | `Vec2`, `TargetMode`, `SteeringNeighbor`, `SteeringObstacle`, `SteeringConfig` |
| `addons/cohors/dotnet/Movement/SteeringStages.cs` | the stages: `Seek`, `Arrive`, `Separation`, `Avoidance` (+ `HasArrived`) |
| `addons/cohors/dotnet/Movement/SteeringPipeline.cs` | `SteeringPipeline` (stage order), `MovementIntegrator`, `PathCursor` |
| `addons/cohors/dotnet/Movement/MovementBackend.cs` | the GDScript-facing node: packed batches in, packed results out |
| `addons/cohors/features/movement/movement_profile.gd` | `MovementProfile`, the configuration as an authorable `Resource` |
| `tests/csharp/SteeringStagesTest.cs`, `tests/gdscript/test_movement_backend.gd` | stage tests and wrapper tests |

The stages use no Godot types (no `Node`, `SceneTree`, physics, or `Vector2`). They take their own
`Vec2` on the ground plane: (x, y) in 2D and (x, z) in 3D. Because of this, the C++ port (M3-05) can
share the formulas. Lengths are world units (pixels in 2D, metres in 3D), speeds are units per
second, and acceleration is units per second squared.

## Stage order

`SteeringPipeline.DesiredVelocity` applies the same order to every agent:

1. **Target.** `Seek` for `TargetMode.Seek`, `Arrive` for `TargetMode.Arrive`, and nothing for
   `None`. The weight is 1.
2. **Separation** over the neighbours, in the order the caller gives them, times
   `separation_weight`.
3. **Avoidance** along the direction of the target stage, or along the current velocity when that
   stage gives zero, times `avoidance_weight`.
4. **Sum** in that order, then cap the length at `max_speed`.

Floating-point sums depend on order, so the order is part of the contract. A port must keep both the
stage order and the neighbour order. No stage relies on hash-map iteration.

## Stages

| Stage | Result |
|---|---|
| Seek | `normalize(target - position) * max_speed`. It is zero on the target and is never NaN. |
| Arrive | Like seek, but inside `arrival_radius` the speed scales by `distance / arrival_radius`. Within `arrival_tolerance` the result is zero. |
| Separation | The sum, over neighbours closer than `separation_radius`, of `away_unit * (1 - distance / radius)`, times `max_speed`. Two coincident agents push along ±x: the smaller key goes to -x and the larger to +x, so the pair stays symmetric. An agent that appears in its own neighbour list is ignored. |
| Avoidance | It finds the nearest circle obstacle in the corridor ahead. The corridor runs `avoidance_lookahead` plus the combined radius along the heading. Its half-width is `agent_radius + obstacle radius`. The stage returns a perpendicular side-step away from the side that the obstacle centre is on. For an obstacle dead ahead, the side-step is the counter-clockwise perpendicular `(-h.y, h.x)`. The magnitude is `max_speed * (1 - ahead / reach)`. When two obstacles are at the same distance, the first in input order wins. **Overlap comes first:** if the agent already overlaps an obstacle (centre distance below the combined radius), the result is a push-out at `max_speed` along `position - centre`, from the deepest overlap. This holds even when the centre is behind the agent or the agent has no heading. An agent exactly on a centre is pushed along `(-h.y, h.x)`, or along +x when it has no heading. |

Vectors at or below `Vec2.Epsilon` (1e-6) count as zero length. Normalizing them gives zero, so no
stage divides by zero.

## Integration

`MovementIntegrator.Step(position, velocity, facing, desired, config, delta)` limits the velocity
change to `max_acceleration * delta`, caps the speed at `max_speed`, and then advances the position
by `velocity * delta`. The facing is the unit velocity. While the agent is stopped, the facing keeps
its previous value. A `delta` at or below zero changes nothing. This is the integration step that
C-09 defines. M3-02 decides where the step runs.

`PathCursor.Advance` moves a cursor past the intermediate path points that are within
`waypoint_tolerance`. It goes through the points in order and never moves past the last point.
`PathCursor.ModeAt` gives `Seek` before the last point and `Arrive` on the last point.

## `MovementProfile`

Use `max_speed`, `max_acceleration`, `arrival_radius`, `arrival_tolerance`, `waypoint_tolerance`,
`agent_radius`, `separation_radius`, `separation_weight`, `avoidance_lookahead`, and
`avoidance_weight`. The defaults are at 3D scale, so scale them for a 2D profile. `get_warnings()`
lists impossible values, and `is_valid()` is true when there are none. A NaN or infinite value is
reported as not finite, and `prepare()` rejects it, so it never reaches the stages.

## `MovementBackend` (GDScript)

Load the backend by path, as with navigation backends. Then bind a profile:

```gdscript
var movement: Node = load("res://addons/cohors/dotnet/Movement/MovementBackend.cs").new()
movement.prepare(profile)  # false for a null or invalid profile; call again after editing it
```

| Method | Returns |
|---|---|
| `compute_desired_velocities_2d(positions, velocities, targets, modes, neighbor_offsets, neighbor_indices, obstacles)` | `PackedVector2Array`, one desired velocity per agent |
| `compute_desired_velocities_3d(...)` | the same with `PackedVector3Array` on (x, z); the output y is 0 |
| `integrate_2d(positions, velocities, desired, facings, delta)` / `integrate_3d(...)` | `[positions, velocities, facings]`; in 3D the positions keep their y |

The packed layout has one entry per agent in every per-agent array:

- `modes` (`PackedByteArray`): 0 none, 1 seek, 2 arrive.
- `neighbor_offsets` (`PackedInt32Array`, agents + 1 entries) and `neighbor_indices` hold the
  neighbours in compressed-row form. Agent `i` has the neighbours
  `neighbor_indices[offsets[i] .. offsets[i + 1]]`, and these are indices into the same batch. When
  both arrays are empty, no agent has neighbours. The agent index is the separation tie-break key.
  M3-03 supplies these lists from the spatial hash. Until then, the caller builds them.
- `obstacles` (`PackedFloat32Array`) holds circles that the whole batch shares, as `x, y, radius`
  triples (`x, z, radius` in 3D).

An unprepared backend returns an empty array. Malformed input also returns an empty array, and it
pushes an error. Malformed input means mismatched sizes, bad offsets, an index outside the batch, or
an obstacle array whose size is not a multiple of 3. The backend never computes part of a batch. One
call handles the whole batch, in agent index order, so the results are deterministic for identical
input.

## Not here yet

- Entity integration, stuck recovery, and rotation smoothing (M3-02).
- Spatial queries (M3-03). Separation takes the neighbour lists that the caller gives it.
- Native separation and avoidance kernels (M3-05). They must match these stages within a stated
  tolerance.
- Formation offsets (M3-06, M3-07). ORCA and other full local avoidance are out of scope for M3.
