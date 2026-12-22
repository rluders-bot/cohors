extends RefCounted
## The demo's placement adapter (the host side of M8-04): unit cells on the ground plane, and a cell is
## covered when its centre lies inside the footprint outline. Cohors assumes no grid; this is one choice a
## game can make. It follows the adapter contract ConstructionBridge documents: query() changes nothing,
## try_reserve() reserves every covered cell or none, release() is true only for a live token, and the
## revision changes whenever occupancy changes.

const FREE := 0
const OUT_OF_BOUNDS := 1
const BLOCKED := 2

var size: Vector2i
var _revision := 0
var _cells := {} # Vector2i -> token
var _next_token := 1


func _init(world_size: Vector2i) -> void:
	size = world_size


func get_revision() -> int:
	return _revision


## The cells a world-space outline covers. Also used by the demo's terrain rule.
func cover(outline: PackedVector2Array) -> Array[Vector2i]:
	var lo := outline[0]
	var hi := outline[0]
	for p in outline:
		lo = lo.min(p)
		hi = hi.max(p)
	var covered: Array[Vector2i] = []
	for x in range(floori(lo.x), ceili(hi.x)):
		for y in range(floori(lo.y), ceili(hi.y)):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), outline):
				covered.append(Vector2i(x, y))
	return covered


func query(outline: PackedVector2Array) -> int:
	var covered := cover(outline)
	for c in covered:
		if c.x < 0 or c.y < 0 or c.x >= size.x or c.y >= size.y:
			return OUT_OF_BOUNDS
	for c in covered:
		if _cells.has(c):
			return BLOCKED
	return FREE


func try_reserve(outline: PackedVector2Array) -> int:
	if query(outline) != FREE:
		return 0
	var token := _next_token
	_next_token += 1
	for c in cover(outline):
		_cells[c] = token
	_revision += 1
	return token


func release(token: int) -> bool:
	var gone := _cells.keys().filter(func(c: Vector2i) -> bool: return _cells[c] == token)
	for c in gone:
		_cells.erase(c)
	if gone.is_empty():
		return false
	_revision += 1
	return true


func is_reserved(token: int) -> bool:
	return _cells.values().has(token)


func occupied_cells() -> int:
	return _cells.size()
