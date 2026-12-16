# Formation layouts and slot assignment (C-11)

A `FormationLayout` is an authorable Resource that turns a unit count into a deterministic list of
**local** slot offsets, for 2D and 3D. It holds no world positions: the slot assignment step (M3-07,
[below](#slot-assignment-m3-07)) rotates and translates the offsets around the clicked anchor and
assigns units to them.

| Piece | Where | Role |
|---|---|---|
| `FormationLayout` | `godot/addons/cohors/features/formation/formation_layout.gd` | GDScript Resource facade: exported values, `get_slots_2d/3d`, `get_warnings`, previews |
| `FormationSlotGenerator` | `godot/addons/cohors/dotnet/Formation/FormationSlotGenerator.cs` | Godot face of the generator; reads the layout once and returns every slot in one call |
| `FormationSlots` | `godot/addons/cohors/dotnet/Formation/FormationSlots.cs` | pure C# slot generation and validation, no engine types |
| `FormationAssignment` (C#) | `godot/addons/cohors/dotnet/Formation/FormationAssignment.cs` | pure C# slot placement around an anchor and unit-to-slot assignment |
| `FormationAssignment` (GDScript) | `godot/addons/cohors/features/formation/formation_assignment.gd` | resolves IDs to positions, skips dead ones, one C# call per group |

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

## Slot assignment (M3-07)

A group order is a planning step, not a movement loop: it turns the selected IDs into one world
target per unit once, when the order is given, and the command queue carries the rest.

```text
selected IDs ─► FormationAssignment.plan(layout, ids, view, anchor, facing)
                 ├─ resolve IDs; skip dead, stale, duplicate, and wrong-dimension ones (warning)
                 ├─ C#: Generate(live count) ─► PlaceSlots(anchor, facing) ─► Assign(ids, positions)
                 └─ { id: world target } in slot order
             ─► CommandManager.build_formation_commands: one MOVE per slot, one recipient each
             ─► CommandQueue (one batch entry) ─► CommandValidator (per order) ─► dispatch to that one unit
```

- **Placement.** Local forward (-y) is turned to `facing` and right is the facing turned 90° clockwise
  seen from above, so facing `(0, -1)` (or -Z in 3D) keeps the layout as authored. A zero or missing
  facing faces from the group's centroid towards the anchor; if that is zero too, the layout's own
  forward. The layout's `orientation_degrees` applies first, on top of it the facing.
- **2D and 3D.** In 3D the anchor, facing, and unit positions are read on `(x, z)` and every target
  takes the anchor's height, so 2D and 3D give the same relative layout. Keep the anchor on the
  navigation surface (the picked point is); movement resolves the final approach.
- **Assignment.** Greedy by distance: repeatedly take the closest free unit/slot pair. No slot gets
  two units. A unit already standing on a slot keeps it: on the greedy path because its pair is the
  closest, on the sweep (above 64 units) because units within `OccupiedTolerance` (0.05) of a slot
  are reserved before the sweep runs.
- **Determinism.** Units are ordered by ID after duplicates are dropped (also when the default
  facing sums their positions), so the result depends on the set of units and their positions, never
  on selection order. Distance ties go to the lower slot,
  then the lower ID.
- **Counts.** Slots are generated for the number of live units, so every live unit gets a slot. Only
  when the layout has fewer slots (`max_slots`, or a short `CUSTOM` list) are the farthest units left
  out; `plan()` lists them in `unassigned` and warns.
- **Dead and stale IDs** are skipped with a warning before assignment (`plan().skipped`), and the
  queue revalidates every order at dispatch, so a unit that dies in between only loses its own order.

### Cost and the greedy cutoff

Greedy assignment sorts every unit/slot pair, O(n² log n). Groups above
`FormationAssignment.GreedyLimit` (**64** units) use a sweep instead, O(n log n): units and slots are
sorted front to back along the facing, cut into bands of about √n, each band sorted left to right,
and paired in that order. It keeps the front units at the front, but it does not minimise travel.
Before it, units standing on a slot keep it (a hash of slot cells, O(n)), and when units outnumber the
free slots the ones nearest to those slots' centre are kept, so the farthest units are left out on
both paths. These two steps roughly double the sweep's cost: at 1,024 units it measured 0.6–0.8 ms
against 0.4 ms before (Release, warmed up, median of 101 runs on the same VM). That is still well
under a millisecond, paid once per order.

Measured on the 6-vCPU build VM, Debug build, random positions, grid layout, median of 9 runs:

| Units | Greedy | Sweep |
|---|---|---|
| 16 | 0.02 ms | 0.01 ms |
| 64 | 0.34 ms | 0.03 ms |
| 128 | 1.5 ms | 0.07 ms |
| 256 | 6.4 ms | 0.15 ms |
| 1,024 | 108 ms | 0.73 ms |

The cutoff keeps a group order inside the 5 % "commands, selection, and queues" share of a 60 Hz tick
(about 0.8 ms; see `docs/planning/plan/10-performance-budgets.md`). Raise it only with a new
measurement.

## Formation orders through the command queue

Set `formation` on the `CommandManager` (the 3D sandbox uses a front-anchored wedge). A MOVE for two
or more selected units then becomes one MOVE per slot, each with exactly one recipient and
`payload.formation_slot`; a five-unit wedge queues five commands, never a broadcast. Every command is
validated on its own (a stale or foreign recipient only fails its own order) and emits its own
`ORDER_ISSUED` or `ORDER_FAILED` (E-03). The recipient's `context` carries `formation_slot`. The slot
orders enter the queue as one batch, so a group order takes one of the `queue_capacity` places
whatever its size; a full queue refuses the whole batch and reports each order as `queue_full`. Code
that builds orders itself calls `build_formation_commands(ids, layout, anchor, facing)` and passes the
result to `enqueue_batch`.
If the layout yields no slot, nothing is queued and nobody moves: the manager emits one
`ORDER_FAILED` for the group, with the validator's reason (for example `recipient_missing` when no
selected unit is alive) or `no_formation_slots` for an invalid layout. Selected units of another
team take no part in the planning, so they cannot take a slot or turn the formation; each gets its
own slot-less order, which the validator refuses (`recipient_not_owned`).

Out of scope here: turning the formation while it moves, collision-aware slot displacement (M3-05),
and squads (M6).

Tests: `godot/tests/csharp/FormationSlotsTest.cs` (generation and validation),
`godot/tests/csharp/FormationAssignmentTest.cs` (placement, rotation, greedy and sweep assignment,
occupied slots, duplicates, count mismatch, determinism, cost), `godot/tests/gdscript/test_formation_layout.gd`
(facade, 2D/3D, previews, save and load), and `godot/tests/gdscript/test_formation_assignment.gd`
(2D and 3D group orders through the queue, a group larger than the queue capacity, dead IDs, the 3D
sandbox wedge).
