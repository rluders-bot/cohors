# Harvesting

Technical feature scenes for the harvesting workflow run as tasks (M8-03). They are not a game.

| Scene | Shows |
|---|---|
| `harvesting_2d.tscn` | three collectors, two gold mines, a wood grove, a town stock and a wood-only shed on the (x, y) plane |
| `harvesting_3d.tscn` | the same on the (x, z) plane. Resource nodes are crystal deposits from the demo model kit (`demo/common/assets/models/`): large, medium or small by the share left, debris when depleted. Collectors and drop-offs are boxes. Rocks, vegetation and crates (`DemoDressing3D`) dress the edges, clear of the play area |

Each collector runs one `harvest` task on a `TaskSchedulerModel`; the handler is a `HarvestModel` over an
`EconomyModule`. The demo script is the game: its host moves markers in straight lines and its policy picks
nodes and drop-offs, sizes loads per collector and lets the 20-unit shed accept only wood (when it is full, the
rest of a load goes to the town). Mines run out, and each task then fails with `no_node_available` after its
last load is delivered.

**Controls:** `1` cancels the first gold collector's task (it keeps its load) or starts a new one (which
delivers that load first); `2` reassigns the second gold collector to the other gold mine. The label shows
node amounts, stocks, each collector's task state, phase and load, and the last deliveries.

See the "Harvesting workflow" section of `website/content/docs/systems/gameplay.mdx`.
