# Control-point demo (M11-02)

| Scene | What it shows |
| --- | --- |
| `control_points_2d.tscn` / `control_points_3d.tscn` | a sample objective mode on three control points (A, B, C). Blue and red squads walk a scripted route; points are captured, contested at B and neutralized. Space locks or unlocks B |

Each point is anchored to a neutral flag entity. Every 30 Hz tick the demo gathers presence by distance
(the host's presence adapter) and passes it to `ControlPointsBridge.Evaluate` in one batch; a capture or
neutralization is committed to the flag's owner through `OwnershipService.commit_request`, so the flag's
`team` is the only owner. The scoring ("one point per owned point per second") and the event log are demo
code: score, income and victory rules are consumers, not part of the framework.
