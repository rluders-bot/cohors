# Genre demos: base builder and squad skirmish (M6-07)

Two small examples that show the M6 modules working together. They live in `godot/demo/base_builder/`
and `godot/demo/skirmish/`, run in 2D and 3D from one script each (`dimension` is the only difference
between a pair of scenes), and are **examples built on the public API, not framework internals**.
`demo/common/genre/demo_view.gd` holds the only dimension-specific code (markers, camera).

## Mapping to genre references

| Genre reference | Demo | Public modules used |
|---|---|---|
| Base builder (place, harvest, produce) | `base_builder` | `CollectableComponent` + `EconomyModule` stock (C-17, E-05), `ProductionComponent` (C-18, E-06) |
| Squad skirmish (form up, attack, destroy) | `skirmish` | `FormationLayout` (C-11), `AttackBridge` and `DamageModelBridge` (C-16), E-03/E-04 on `EventChannel` |

## Rules the demos keep

- No access to a framework member that starts with an underscore; `tests/gdscript/test_genre_demos.gd`
  scans the demo scripts for it.
- Time advances through a fixed `step()`, so a run repeats and the smoke tests run headless.
- Nothing was added to the addon for the demos.

## Smoke tests

`tests/gdscript/test_genre_demos.gd` runs both loops in 2D and 3D: place, harvest, pay, queue, produce
(and deplete, cancel with refund); form up, order attack, take damage, destroy the target.

## Extension points added by #211

The three gaps found while building the demos are closed; the demos still use their private code until
a later task moves them over (they predate the new surface).

1. **Squads and abilities from GDScript.** `SquadRegistryBridge` / `SquadBridge`, `AbilityLibraryBridge` and
   `AbilityBridge` wrap `SquadRegistry`, `Ability` and `AbilityLibrary` and turn the `Squad*`/`Ability*` events
   into signals. `demo/squads/` (M9-01) uses the squad surface; the skirmish has not moved over yet.
2. **2D combat.** `DamageableComponent` accepts any owner that meets the minimal entity contract, so a
   `Node2D` entity works; `AttackComponent` already measured 2D ground distance.
3. **Entity contract.** `entity_id`, `team` and a `Components` node, documented in
   `docs/components.md` and checked by `BaseComponent.is_entity()`.

## Scope: M6-07 and M6-08

The issue text of #116 (base builder plus squad skirmish) is wider than the execution plan, which splits
the work into M6-07 (economy and production demo) and M6-08 (combat and squads demo). Decision: the
execution plan is authoritative (docs/planning/README.md precedence). PR #210 delivered both demos
under M6-07; the skirmish counts as the first cut of M6-08, which still needs the squad and ability
surface above, projectiles and abilities in `demo/combat/`.
