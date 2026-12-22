# Line-of-fire demo (M8-08)

| Scene | What it shows |
| --- | --- |
| `line_of_fire_2d.tscn` / `line_of_fire_3d.tscn` | a shooter and two visible enemies: one behind a wall (blocked), one in the open (clear). Space destroys the wall; the shot opens at the next tick commit. Queries run as one batch (`LineOfFireBridge`); nothing applies damage |

The demo moved here from `demo/combat/` when that folder's launcher entry went to the combat and squads
demo (M6-08): the launcher reads one `demo_entry.tres` per folder.
