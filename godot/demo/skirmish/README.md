# Squad skirmish (M6-07)

| Scene | What it shows |
| --- | --- |
| `skirmish_2d.tscn` | a squad forms up, attacks, takes damage and destroys a target (`Node2D` visuals) |
| `skirmish_3d.tscn` | the same with `Node3D` visuals; same script, same modules |

An example built **only from public modules**: `FormationLayout` (C-11) places the squad, and
`AttackBridge` / `DamageModelBridge` (C-16) decide every attack, cooldown and health change; E-03/E-04
are emitted on `EventChannel` resources. The scene plays itself: form up, order the attack, two guards
fight back, the target falls.

Two extension points are missing and are listed in
[docs/tutorials/genre-demos.md](../../../docs/tutorials/genre-demos.md): C-19 squads and abilities have no
GDScript surface, and `DamageableComponent` cannot be used by 2D entities.
