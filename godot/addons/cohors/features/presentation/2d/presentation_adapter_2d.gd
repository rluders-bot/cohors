class_name PresentationAdapter2D
extends IPresentationAdapter
## Drives a Node2D from a snapshot: simulation (x, z) maps to 2D (x, y); facing is the 2D rotation.

var _node: Node2D


func _init(node: Node2D = null) -> void:
	_node = node if node != null else Node2D.new()
	_node.visible = false


func visual() -> Node:
	return _node


func _on_bind() -> void:
	_node.visible = true


func _on_unbind() -> void:
	_node.visible = false


func _apply(snapshot: PresentationSnapshot) -> void:
	var id := bound_id()
	var p := snapshot.previous_position_of(id).lerp(snapshot.position_of(id), _alpha)
	_node.position = Vector2(p.x, p.z)
	_node.rotation = lerp_angle(snapshot.previous_facing_of(id), snapshot.facing_of(id), _alpha)
