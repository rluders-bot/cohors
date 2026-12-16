# Presentation adapters demo (M4-04)

| Scene | What it shows |
| --- | --- |
| `presentation_2d.tscn` | one `Node2D` visual bound to an `EntityId`, driven by a fake snapshot |
| `presentation_3d.tscn` | the same with a `Node3D`; same script, same adapter contract |

The fake world ticks at 10 Hz and the visual is interpolated with an explicit alpha, never frame time.
