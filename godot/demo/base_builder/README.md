# Base builder (M6-07)

| Scene | What it shows |
| --- | --- |
| `base_builder_2d.tscn` | place a building, harvest gold, queue a unit, and see it produced (`Node2D` visuals) |
| `base_builder_3d.tscn` | the same with `Node3D` visuals; same script, same modules |

An example built **only from public modules**, not framework internals: `CollectableComponent` and an
`EconomyModule` stock (C-17, E-05), `ProductionComponent` (C-18, E-06) and `EventChannel` resources.
The scene plays itself (build, then keep one unit queued while gold lasts). Keys: **B** place the
building, **Q** queue a unit. A worker moves 10 gold every 0.5 s from the mine into the stockpile; a
unit costs 40 and takes 2 s. Cancelling a queued unit refunds its cost.

See [docs/tutorials/genre-demos.md](../../../docs/tutorials/genre-demos.md).
