# Formation

Technical feature scenes for formation layouts (M3). They are not a game. Open them from the
launcher (`demo/launcher.tscn`) or directly.

| Scene | Shows |
|---|---|
| `formation_layout_2d.tscn` | line, grid, wedge, and circle `FormationLayout`s side by side, drawn from `get_preview_2d()`; slot 0 is orange, the white line points forward, the red dot is the local origin |
| `formation_layout_3d.tscn` | the same on the (x, z) ground plane from `get_preview_3d()` |

**Controls:**
- Up / Down change the unit count (1–64).
- Left / Right rotate every layout by 15° (`orientation_degrees`).
- A cycles the anchor policy (center, front, back).

No units are placed: assigning units to slots is M3-07. See `docs/formation.md`.
