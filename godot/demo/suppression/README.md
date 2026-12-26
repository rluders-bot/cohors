# Suppression

Technical feature scenes for suppression from incoming fire (#453). They are not a game.

| Scene | Shows |
|---|---|
| `suppression_2d.tscn` | four blue riflemen fire at four red units advancing on the (x, y) plane |
| `suppression_3d.tscn` | the same on the (x, z) plane with box meshes |

Blue's `ProjectileData` has no damage but a `suppression` amount and a `suppression_radius`: every shot raises
its target, and every near miss the red units around it. `SuppressionBridge` holds two thresholds,
`suppressed` (orange, half speed) and `pinned` (yellow, no movement), each with a status effect the demo
defines; the speed comes from an `AttributeBridge`. The rightmost red unit is in cover: the demo's hit
multiplier halves what reaches it.

**Controls:** space ceases fire (and opens it again). After the recovery delay the red units recover, leave
their thresholds and advance; the label shows each unit's suppression and state.

See `docs/combat.md` (Suppression).
