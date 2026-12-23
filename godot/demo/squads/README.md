# Squad coexistence demo (M9-01)

| Scene | What it shows |
| --- | --- |
| `squads_2d.tscn` | two squads (blue Alpha, orange Bravo) and two individual units (grey) on one shared `SquadRegistryBridge`, with `Node2D` visuals; the leader of each squad is drawn larger |
| `squads_3d.tscn` | the same with `Node3D` visuals: the infantry model from the demo model kit (`demo/common/assets/models/`) on a disc in the squad colour; same script, same registry |

A squad order fans out into one `move_requested` per live member, each to its `FormationLayout` slot
(C-11); individual units take their order directly. Every member stays an independent unit that moves on
its own. Membership lives in one registry, so an entity is in at most one squad: a transfer is one atomic
change, a despawn reaches the registry through the `ENTITY_DESPAWNED` event (the despawn adapter), and a
dissolved squad's members become individual units again.

Keys: `1` / `2` move Alpha / Bravo, `3` moves the individual units, `T` transfers Alpha's leader to Bravo,
`K` despawns Bravo's leader, `D` dissolves Bravo.
