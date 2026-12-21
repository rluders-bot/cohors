# Cover

Technical feature scenes for the cover and terrain combat queries (M8-09). They are not a game.

| Scene | Shows |
|---|---|
| `cover_2d.tscn` | a light wall, a heavy wall and tagged terrain on the (x, y) plane, with three targets and a movable attacker |
| `cover_3d.tscn` | the same on the (x, z) plane with box meshes |

**Controls:** left click moves the attacker; the label shows exposure, cover class, the demo's own
accuracy multiplier and the terrain tag per target. The demo stages walls and tags, then calls `CoverBridge.Commit()` once.

The multiplier table lives in `cover_demo.gd`: Cohors reports facts, the game maps them. See
`docs/combat.md`.
