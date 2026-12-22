# Path scatter

Technical feature scene for the `PathScatter3D` map-authoring node (#46). It is not a game. Open it
from the launcher (`demo/launcher.tscn`) or directly.

| Scene | Shows |
|---|---|
| `path_scatter_3d.tscn` | Two `PathScatter3D` nodes. One places a fence post every 1.5 m along an open `Path3D`, turned to the path; the other places seeded, randomly turned and scaled trees around a closed `Path3D` and snaps them down onto the ground and a hill. |

The posts and trees are `path_scatter_post.tscn` and `path_scatter_tree.tscn`. Open the scene in the
editor and move a path point: the copies regenerate. Select a `PathScatter3D` and press **Bake** to
keep the copies as plain nodes (undoable).

Run it headless:

```sh
godot --headless --path godot res://demo/path_scatter/path_scatter_3d.tscn --quit-after 60
```

Checks: `tests/gdscript/test_path_scatter_3d.gd` (placement and the demo scene) and
`tests/gdscript/test_demo_launcher.gd` (boots every discovered demo scene).
