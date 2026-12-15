# Formation layouts (C-11)

A `FormationLayout` is an authorable Resource that turns a unit count into a deterministic list of
**local** slot offsets, for 2D and 3D. It holds no world positions: the slot assignment step (M3-07)
rotates and translates the offsets around the clicked anchor and assigns units to them.

| Piece | Where | Role |
|---|---|---|
| `FormationLayout` | `godot/addons/cohors/features/formation/formation_layout.gd` | GDScript Resource facade: exported values, `get_slots_2d/3d`, `get_warnings`, previews |
| `FormationSlotGenerator` | `godot/addons/cohors/dotnet/Formation/FormationSlotGenerator.cs` | Godot face of the generator; reads the layout once and returns every slot in one call |
| `FormationSlots` | `godot/addons/cohors/dotnet/Formation/FormationSlots.cs` | pure C# slot generation and validation, no engine types |

## Local frame and units

- Offsets live on the movement plane: **x is right, forward is -y**. In 2D that is up on screen; in 3D
  plane `(x, y)` maps to `(x, 0, y)`, so forward is -Z (Godot's forward) and slots have **no height**.
- `spacing` is the **centre-to-centre** distance between neighbouring slots, in world units (pixels
  in 2D, metres in 3D). No two slots of a built-in layout are closer than `spacing`.
- `orientation_degrees` rotates the whole layout clockwise seen from above (`Vector2.rotated`).

## Values

| Export | Meaning |
|---|---|
| `kind` | `LINE`, `GRID`, `WEDGE`, `CIRCLE`, or `CUSTOM` |
| `spacing` | centre-to-centre distance, > 0 (unused by `CUSTOM`) |
| `ranks` | rows of a `GRID`, >= 1 (ignored by the other kinds) |
| `orientation_degrees` | rotation of the layout |
| `anchor` | `CENTER` (centroid along the forward axis), `FRONT` (front rank on the origin), `BACK` (back rank on the origin); anchoring never moves slots sideways |
| `max_slots` | the most slots produced; larger counts are clamped (1 to `HARD_SLOT_LIMIT` = 1024) |
| `slot_offsets` | built-in kinds: added to slot *i* after anchoring (a hand nudge); `CUSTOM`: the slots themselves |

Generation runs in this order: shape, anchor, per-slot offset, orientation.

## Shapes, slot count, and order

`get_slots_2d(n)` returns `min(n, max_slots)` slots (for `CUSTOM`, also at most `slot_offsets.size()`).
The order is stable: the same values and count always give the same list, and assignment and replay
rely on it.

| Kind | Shape | Slot order |
|---|---|---|
| `LINE` | one rank centred on x = 0 | left to right |
| `GRID` | `min(ranks, n)` rows; units spread evenly (`n / rows` each, the front `n % rows` rows take one more), every rank centred | front rank first, each rank left to right |
| `WEDGE` | a chevron: the tip, then per rank one slot left and one right, each one `spacing` step (at 45°) behind and outside the previous | tip, then left, right per rank; an even count leaves the last rank with only its left slot |
| `CIRCLE` | a ring whose neighbours are `spacing` apart (radius `spacing / (2 sin(π/n))`); one unit stands on the centre | from the front, clockwise |
| `CUSTOM` | the authored `slot_offsets` | authored order |

Only `WEDGE` with the `FRONT` anchor is prefix-stable: the first *k* slots for *n* units equal the
slots for *k* units, because the tip stays at the front edge whatever the count. A `CUSTOM` layout
keeps its prefix only while the slot its anchor measures from (the front-most slot for `FRONT`, the
rear-most for `BACK`) is among the first *k*; with `CENTER` it does not. For every other layout,
adding or removing a unit can move all the slots: `LINE` and every `GRID` rank are centred on the
count, `CIRCLE` changes its radius, `GRID` changes how many units sit in each rank, and the `CENTER`
and `BACK` anchors shift every slot by an amount that depends on the count. Slot assignment must
therefore regenerate the slots for the current count instead of reusing an older list.

## Validation

`get_warnings()` returns readable messages and never throws. It reports a non-positive or non-finite
spacing, fewer than one grid rank, an unknown kind or anchor, a non-finite orientation or offset,
`max_slots` outside 1..1024, more `slot_offsets` than `max_slots`, a `CUSTOM` layout without offsets,
and slots that overlap. A layout with a fatal problem (spacing, ranks, kind, anchor, non-finite values)
returns no slots; limit and overlap problems still return slots. The overlap check runs at the
layout's capacity (`max_slots` units, or every custom offset), so `slot_offsets` that only collide at
a smaller unit count are not reported.

## Previews

`get_preview_2d(n)` and `get_preview_3d(n)` return a gizmo-friendly description that needs no scene:
`slots`, `slot_radius` (half the spacing), `bounds` (`Rect2` / flat `AABB`), `facing` (an arrow along
local forward), and `warnings`. The slots and warnings come from one C# call (`describe`). `godot/demo/formation/` draws them with `_draw` in 2D and one
`ImmediateMesh` in 3D. Inspector integration is M7-01.

## Adding a layout

- **Without code:** set `kind = CUSTOM` and author `slot_offsets` in the order units should take
  them. Anchor and orientation still apply.
- **A new built-in kind:** add the value to `FormationKind` in `FormationSlots.cs` and to `Kind` in
  `formation_layout.gd` with the same number, write a private shape function in `FormationSlots`
  that returns slots in a documented stable order with `spacing` centre-to-centre, add it to the
  `Generate` switch, and extend `FormationSlotsTest` with count, spacing, symmetry, and order tests.

Tests: `godot/tests/csharp/FormationSlotsTest.cs` (generation and validation) and
`godot/tests/gdscript/test_formation_layout.gd` (facade, 2D/3D, previews, save and load).
