# Teams

Technical feature scenes for team modifiers and strategic capabilities (M10-04). They are not a game.

| Scene | Shows |
|---|---|
| `team_modifiers_2d.tscn` | two teams of three units on the (x, y) plane; each unit's size is its build speed read through the team adapter |
| `team_modifiers_3d.tscn` | the same on the (x, z) plane; the box height is the build speed |

Each team holds one doctrine, granted as data on its `TeamId` through `TeamContextBridge`: there is no
commander or general entity. Red gets build speed x1.5 and the `strategic.barrage` capability; blue gets
build speed +0.25 and `strategic.recon`. Activations go through `AbilityRuntimeBridge`, which owns the
cooldowns and runs the demo's handlers. The doctrines, values and effects are the demo's own.

**Controls:** left click: red barrage at the point (the yellow marker moves there); right click: blue recon;
R: revoke or re-grant the red doctrine (red units shrink back and the capability goes); E: eliminate blue
(its doctrine is removed and its later changes are refused). Changes apply at the next tick; the label shows
team values, capabilities, cooldowns, the revision and refusals. See `docs/teams.md`.
