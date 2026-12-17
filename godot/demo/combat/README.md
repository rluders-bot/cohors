# Projectile demo (M6-03)

| Scene | What it shows |
| --- | --- |
| `projectile_2d.tscn` | instant, travelling, and arcing projectiles resolved by the simulation, drawn as `Node2D` visuals |
| `projectile_3d.tscn` | the same with `Node3D` visuals; same script, same simulation |

Every 1.5 s a shooter fires one projectile of each kind at a moving target. Hits resolve in
`ProjectileSimulationBridge` at 30 Hz and reach the target's health through one damage callable; the
visuals only follow the simulation state.
