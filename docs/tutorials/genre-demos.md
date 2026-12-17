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

## Missing extension points (follow-up issues)

Recorded instead of worked around privately:

1. **C-19 squads and abilities have no GDScript surface.** `Squad`, `Ability` and `AbilityLibrary` are
   plain C# classes; `AbilityDefinition` is the only Godot type. The skirmish keeps its squad as an array of
   IDs and fans orders out itself. Needed: a Godot-facing squad/ability bridge with signals for the
   `Squad*`/`Ability*` events.
2. **`DamageableComponent` and `AttackComponent` need a Node3D `BaseEntity`.** `DamageableComponent` asserts
   its owner is a `BaseEntity` (a `Node3D`), so a 2D entity cannot use it. The skirmish drives the same C#
   bridges directly and publishes E-04 itself. Needed: a dimension-neutral entity owner, or a
   `DamageableComponent` that accepts any entity node.
3. **`ProductionComponent` and `CollectableComponent` need an entity ID from their owner.** Plain nodes
   work if they expose `entity_id` and `team`; there is no documented minimal "entity" contract for
   non-`BaseEntity` hosts.
