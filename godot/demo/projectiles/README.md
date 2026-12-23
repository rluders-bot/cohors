# Projectile demo (M6-03)

| Scene | What it shows |
| --- | --- |
| `projectile_2d.tscn` | instant, travelling, and arcing projectiles resolved by the simulation; travelling and arcing ones are drawn as `Node2D` visuals, instant ones resolve in the same tick and are not drawn in flight |
| `projectile_3d.tscn` | the same with `Node3D` visuals (instant projectiles likewise not drawn); same script, same simulation |

Every 1.5 s a shooter fires one projectile of each kind at a moving ground target (red), and a
travelling and an arcing one at an aircraft (blue) circling 4 units up. Hits resolve in 3D in
`ProjectileSimulationBridge` at 30 Hz (#353): travelling shots climb to the aircraft, arcing shells come
down at its height, and both reach each target's health through one damage callable. The visuals only
follow the simulated position, height and arc included; in 2D, height lifts a visual up the screen.
The launcher lists it as "Projectiles".

The demo moved here from `demo/combat/` so it gets its own launcher entry: the launcher reads one
`demo_entry.tres` per folder, and `demo/combat/`'s entry is the combat and squads demo (M6-08).
