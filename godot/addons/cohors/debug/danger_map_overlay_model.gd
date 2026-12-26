class_name DangerMapOverlayModel
extends RefCounted
## What the danger map overlays (#454) draw, independent of 2D or 3D: one team's danger cells, shaded by how
## dangerous they are, and its "last seen here" sightings. It reads a VisionManager's `team_memory` (a
## TeamMemoryBridge) and never writes to it. Coordinates are on the grid plane: (x, y) in 2D, (x, z) in 3D.

const MARK_SIZE := 0.35

var manager: VisionManager
## The team to show; below 0, the manager's observing team.
var team := -1
## The danger drawn fully opaque; 0 or below scales to the highest danger on the grid.
var full_danger := 0.0


func memory() -> RefCounted:
	if manager == null or not is_instance_valid(manager):
		return null
	return manager.team_memory


func has_memory() -> bool:
	var m := memory()
	return m != null and int(m.team_count) > 0


func shown_team() -> int:
	if team >= 0:
		return team
	return manager.observing_team if manager != null else 0


func cell_rect(cell: Vector2i) -> Rect2:
	var m := memory()
	var size: float = m.danger_cell_size
	return Rect2(Vector2(m.danger_origin) + Vector2(cell) * size, Vector2(size, size))


## Every cell with danger above zero: dictionaries with `cell` (Vector2i), `value` and `color`.
func danger_cells() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not has_memory():
		return out
	var m := memory()
	var values: PackedFloat32Array = m.get_danger_cells(shown_team())
	var scale := full_danger if full_danger > 0.0 else float(m.get_max_danger(shown_team()))
	var width: int = m.danger_width
	for i in values.size():
		if values[i] > 0.0:
			out.append({"cell": Vector2i(i % width, i / width), "value": values[i], "color": danger_color(values[i], scale)})
	return out


## Last known enemy positions of the shown team.
func sightings() -> PackedVector2Array:
	return memory().get_sighting_positions(shown_team()) if has_memory() else PackedVector2Array()


## The two segments of a "last seen here" cross around `point`, as four plane points.
func mark(point: Vector2, cell_size: float) -> PackedVector2Array:
	var r := maxf(cell_size, 0.01) * MARK_SIZE
	return PackedVector2Array([point + Vector2(-r, -r), point + Vector2(r, r), point + Vector2(-r, r), point + Vector2(r, -r)])


static func danger_color(value: float, scale: float) -> Color:
	var t := clampf(value / scale, 0.0, 1.0) if scale > 0.0 else 1.0
	return Color(1.0, 0.85 * (1.0 - t), 0.1, 0.15 + 0.55 * t)
