class_name GenreDemoView
extends RefCounted
## Dimension glue for the genre demos (M6-07). The gameplay scripts work on ground-plane Vector2
## positions in world units; this helper turns them into Node2D or Node3D visuals and sets up the
## camera. It holds no gameplay state, so the 2D and 3D scenes share every gameplay line.

## Pixels per world unit in 2D; 3D uses world units directly.
const SCALE_2D := 24.0
const ORIGIN_2D := Vector2(576, 324)


## A coloured square (2D) or box (3D) of `size` world units, added under `parent`.
static func marker(dimension: int, parent: Node, color: Color, size: float) -> Node:
	var node: Node
	if dimension == 3:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size, size, size)
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		box.material = material
		mesh.mesh = box
		node = mesh
	else:
		var poly := Polygon2D.new()
		var half := size * SCALE_2D * 0.5
		poly.polygon = PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
		poly.color = color
		node = poly
	parent.add_child(node)
	return node


## Moves a marker to a ground-plane position.
static func place(dimension: int, node: Node, ground: Vector2) -> void:
	if dimension == 3:
		(node as Node3D).position = Vector3(ground.x, 0.0, ground.y)
	else:
		(node as Node2D).position = ORIGIN_2D + ground * SCALE_2D


## A camera that sees the ground plane around the origin.
static func camera(dimension: int, parent: Node) -> void:
	if dimension == 3:
		var cam := Camera3D.new()
		parent.add_child(cam)
		cam.position = Vector3(0, 22, 16)
		cam.rotation_degrees = Vector3(-55, 0, 0)
		var light := DirectionalLight3D.new()
		parent.add_child(light)
		light.rotation_degrees = Vector3(-60, 30, 0)
	else:
		parent.add_child(Camera2D.new())
		(parent.get_child(parent.get_child_count() - 1) as Camera2D).position = ORIGIN_2D
