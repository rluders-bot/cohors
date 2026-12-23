# Base builder (M6-07)

| Scene | What it shows |
| --- | --- |
| `base_builder_2d.tscn` | place a building, harvest gold, queue a unit, see it produced and the population counter (`Node2D` visuals) |
| `base_builder_3d.tscn` | the same with `Node3D` visuals; same script, same modules |

An example built **only from public modules**, not framework internals: `CollectableComponent` and an
`EconomyModule` stock (C-17, E-05), a `PopulationModule` (#343), `ProductionComponent` (C-18, E-06) and
`EventChannel` resources. The scene plays itself (build, then keep one unit queued while gold lasts). Keys:
**B** place the building, **Q** queue a unit, **K** remove a unit. A worker moves 10 gold every 0.5 s from
the mine into the stockpile; a unit costs 40 and takes 2 s. Cancelling a queued unit refunds its cost.

The label shows **population used/capacity**. The building provides 2 and each unit costs 1, so the third
unit waits as **population blocked** (queued, not refused) until **K** removes a unit; then it is produced.

See [docs/tutorials/genre-demos.md](../../../docs/tutorials/genre-demos.md).
