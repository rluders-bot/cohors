class_name PresentationAdapter3D
extends IPresentationAdapter
## Drives a Node3D from a snapshot: position and yaw, interpolated by the provided alpha.

var _node: Node3D


func _init(node: Node3D = null) -> void:
	_node = node if node != null else Node3D.new()
	_node.visible = false


func visual() -> Node:
	return _node


func _on_bind() -> void:
	_node.visible = true


func _on_unbind() -> void:
	_node.visible = false


func _apply(snapshot: PresentationSnapshot) -> void:
	var id := bound_id()
	_node.position = snapshot.previous_position_of(id).lerp(snapshot.position_of(id), _alpha)
	_node.rotation.y = lerp_angle(snapshot.previous_facing_of(id), snapshot.facing_of(id), _alpha)
