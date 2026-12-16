extends Node
## Presentation adapter demo (M4-04): one node-based unit follows a fake snapshot by EntityId. The
## "simulation" is a circle stepped at a fixed 10 Hz; the visual is interpolated with an alpha derived
## from the accumulated frame remainder, passed in explicitly. The 2D and 3D scenes differ only in
## `dimension`. The visual never writes back to the fake world.

const TICK := 0.1
const RADIUS := 6.0

@export_enum("2D:2", "3D:3") var dimension := 2

var bindings: PresentationBindings

var _snapshot := _Snapshot.new()
var _id := EntityId.pack(0, 1)
var _acc := 0.0
var _t := 0.0
var _root: Node


class _Snapshot:
	extends PresentationSnapshot
	var live := false
	var prev := Vector3.ZERO
	var cur := Vector3.ZERO

	func has_entity(_id: int) -> bool:
		return live

	func position_of(_id: int) -> Vector3:
		return cur

	func previous_position_of(_id: int) -> Vector3:
		return prev

	func facing_of(_id: int) -> float:
		return atan2(cur.x - prev.x, cur.z - prev.z)

	func previous_facing_of(id: int) -> float:
		return facing_of(id)


func _ready() -> void:
	_root = Node3D.new() if dimension == 3 else Node2D.new()
	add_child(_root)
	if dimension == 3:
		var cam := Camera3D.new()
		add_child(cam)
		cam.position = Vector3(0, 14, 10)
		cam.rotation_degrees = Vector3(-55, 0, 0)
	var factory := _make_3d if dimension == 3 else _make_2d
	bindings = PresentationBindings.new(factory, _root)
	_snapshot.live = true
	_step()
	bindings.bind(_id)


func _process(delta: float) -> void:
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		_step()
	bindings.update_all(_snapshot, _acc / TICK)


func _exit_tree() -> void:
	if bindings != null:
		bindings.release()


func _step() -> void:
	_t += TICK
	_snapshot.prev = _snapshot.cur
	var a := _t * 0.8
	_snapshot.cur = Vector3(cos(a), 0.0, sin(a)) * RADIUS
	if dimension == 2:
		_snapshot.cur *= 20.0
		_snapshot.cur += Vector3(576, 0, 324)


func _make_3d() -> IPresentationAdapter:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	var node := Node3D.new()
	node.add_child(mesh)
	return PresentationAdapter3D.new(node)


func _make_2d() -> IPresentationAdapter:
	var node := Polygon2D.new()
	node.polygon = PackedVector2Array([Vector2(0, -14), Vector2(10, 10), Vector2(-10, 10)])
	var holder := Node2D.new()
	holder.add_child(node)
	return PresentationAdapter2D.new(holder)
