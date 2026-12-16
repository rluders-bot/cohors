# Presentation adapters (M4-04)

`IPresentationAdapter` (C-14) binds one `EntityId` to a visual node and updates it from a
`PresentationSnapshot` (the read side of C-13; the M4-03 `SnapshotBuffer` supplies the real one).

| File | Role |
| --- | --- |
| `addons/cohors/features/presentation/presentation_snapshot.gd` | read-only snapshot surface |
| `addons/cohors/features/presentation/presentation_adapter.gd` | `IPresentationAdapter` contract |
| `addons/cohors/features/presentation/2d/`, `3d/` | `Node2D` / `Node3D` adapters; 2D maps simulation (x, z) to (x, y) |
| `addons/cohors/features/presentation/presentation_bindings.gd` | one binding per ID, adapter pool |

Rules: the adapter reads, never writes, simulation data; interpolation uses only the alpha passed
in; a duplicate bind returns the existing binding; updating an unbound ID is ignored with one warning
per ID; a despawn (ID missing from the snapshot) unbinds and pools the visual. Tests:
`tests/gdscript/test_presentation_adapters.gd`; demo: `demo/presentation/`.
