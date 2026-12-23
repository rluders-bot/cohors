# Sandbox

Technical boot proof for the 2D and 3D paths (M0-09, M0-11). It is not a game. Open it from the
launcher (`demo/launcher.tscn`, the project's main scene) or directly.

| Scene | Shows |
|---|---|
| `sandbox_2d.tscn` | A `Node2D` world: grid ground, one selectable unit, a `CameraController2D`, and the shared `SelectionManager`. The unit's position and facing are set through `SpatialAdapter2D` (C-03), the same calling code a 3D unit uses. |
| `sandbox_3d.tscn` | The prototype 3D scene, moved here in M0-11; later tasks reduce it to the sandbox purpose. Shared units, scripts, materials, and textures live in `demo/common/`. |

Controls (shared input actions from `project.godot`):

- Pan: arrow keys (`ui_left/right/up/down`) or move the mouse to a screen edge.
- Zoom: mouse wheel (`zoom_in`, `zoom_out`).
- Select: left click or drag a box (`select`), in both sandboxes. Command: right click (`command`), 3D only.
  With two or more units selected, a move order places them in a wedge (`FormationLayout`, M3-07)
  with its tip on the clicked point, facing away from the group: one move order per unit.
- Control groups, in both sandboxes: Ctrl+0–9 saves the selection (`control_group_save_<digit>`), 0–9
  recalls it (`control_group_<digit>`), and pressing the same digit again within 0.3 s centres the
  camera on the group.

Models: the 3D soldiers (`demo/common/scenes/entities/units/infantry_soldier.tscn`) show the infantry model
from the demo model kit (`demo/common/assets/models/`), scaled to their capsule collider (which is
unchanged), on a disc in the team colour. `soldier.tscn` itself keeps its capsule mesh: the 3D benchmark
reference map spawns it, and a benchmark must not change what it measures. Rocks, vegetation and
wrecks (`DemoDressing3D`) and a fence line (`PathScatter3D`) stand outside the navigation mesh, with no
collision, so they change no path.

The camera stops at the ground's edges (camera limits = ground bounds), so edge scrolling is easy to
test on a small map.

Fog of war (3D): the fog texture's texel (0, 0) sits at the world origin, so the 3D sandbox's ground
starts there. It is 148 × 148 m: the 100 × 100 m navigable play area (x and z 24..124) inside a 24 m
band where the dressing and the fence stand. `VisionManager.map_mesh_node` is that ground, so the fog
is 148 × 148 cells of 1 m and covers the scenery too. The soldiers see 10 m (`sight_range` on
`infantry_soldier.tscn`, not `soldier.tscn`); ground they leave stays dimmed (`explored_alpha`).
The camera opens with its view centre on the soldiers, inside their revealed ground.
Checks: `tests/gdscript/test_sandbox_3d_fog.gd`.

Run it from the editor (open `sandbox_2d.tscn`, press F6), or headless:

```sh
godot --headless --path godot res://demo/sandbox/sandbox_2d.tscn --quit-after 60
```

Checks: `tests/gdscript/test_sandbox_boot.gd` (2D scene) and `tests/gdscript/test_demo_launcher.gd`
(boots every scene in the launcher catalog).
