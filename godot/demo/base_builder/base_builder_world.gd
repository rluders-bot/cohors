extends RefCounted
## The base builder's placement adapter (#344): unit cells on the ground plane in world units, a cell
## covered when its centre lies inside the outline. ProductionComponent asks it for free exit cells with
## query(); the demo blocks the building's footprint and a few rocks. In 2D the component works in node
## pixels, so outlines are turned back into ground units first (GenreDemoView.to_ground).

const FREE := 0
const OUT_OF_BOUNDS := 1
const BLOCKED := 2

var dimension := 2
var bounds := Rect2i(-12, -8, 24, 16)
var blocked := {} # Vector2i -> true


func _init(demo_dimension: int) -> void:
	dimension = demo_dimension


## Blocks every cell whose centre lies in the ground-plane rectangle `rect`.
func block(rect: Rect2) -> void:
	for x in range(floori(rect.position.x), ceili(rect.end.x)):
		for y in range(floori(rect.position.y), ceili(rect.end.y)):
			if rect.has_point(Vector2(x + 0.5, y + 0.5)):
				blocked[Vector2i(x, y)] = true


func is_blocked(ground: Vector2) -> bool:
	return blocked.has(Vector2i(floori(ground.x), floori(ground.y)))


func query(outline: PackedVector2Array) -> int:
	var ground := PackedVector2Array()
	for p in outline:
		ground.append(GenreDemoView.to_ground(dimension, p))
	var lo := ground[0]
	var hi := ground[0]
	for p in ground:
		lo = lo.min(p)
		hi = hi.max(p)
	for x in range(floori(lo.x), ceili(hi.x)):
		for y in range(floori(lo.y), ceili(hi.y)):
			if not Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), ground):
				continue
			if not bounds.has_point(Vector2i(x, y)):
				return OUT_OF_BOUNDS
			if blocked.has(Vector2i(x, y)):
				return BLOCKED
	return FREE
