# Construction

Technical feature scenes for building placement and construction sites (M8-04). They are not a game.

| Scene | Shows |
|---|---|
| `construction_2d.tscn` | a 12x8 cell world on the (x, y) plane with a river column; placement previews, commits, a batch, builder work, a cancellation and the completion handoff |
| `construction_3d.tscn` | the same on the (x, z) plane with box meshes; same script, same bridge. Rocks, vegetation and crates from the demo model kit (`demo/common/assets/models/`, `DemoDressing3D`) stand outside the 12x8 world, so no placement can touch them |

The scenario runs by itself at 10 ticks per second (`construction_demo.gd`):

1. A barracks preview on the river is rejected by the demo's own `dry_ground` rule (a constraint method); one on
   dry land is accepted. Previews change nothing.
2. The dry-land barracks is committed pinned to the revision its preview saw (`expected_revision`).
3. Two towers are committed in one batch; the one overlapping the barracks has the higher request id and is
   rejected as `Occupied`.
4. A second barracks is committed and cancelled at tick 15: the log shows the reservation was released.
5. Two builders add work to the first barracks in one `contribute_batch` per tick; the tower builds itself from
   its `PassiveWorkPerTick`. Sites grow with progress (taller in 3D, more opaque in 2D).
6. On `site_completed` the demo script, not Cohors, spawns the building and keys it by the reservation token.

The sidebar (top right, `ConstructionSidebar`, #14) is the player's side: click a building to queue it; when it says
READY, click it again and move the ghost (green: valid, red: rejected by the bridge's preview); left click places it
already built, right click or Escape returns it to ready, E rotates; right click on a button cancels. A placed
building goes through the same `site_completed` handoff.

**Controls:** R restarts; the mouse and E / Escape for the sidebar.

The placement adapter (`demo_placement_world.gd`) and the terrain rule belong to the demo: Cohors assumes no
grid. Building data is in `barracks.tres` and `tower.tres` (`BuildingDefinition`). The ghost and the cursor mapping are
the demo's too; builder AI is out of scope. See `docs/construction.md`.
