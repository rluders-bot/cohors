class_name ProjectileAdapter2D
extends PresentationAdapter2D
## Follows one projectile in 2D. Ground-plane (x, z) maps to screen (x, y); the simulated height (the arc,
## or the climb to an aircraft) lifts the visual up the screen by `height_scale` pixels per unit. Visual only:
## no damage here, and no arc of its own.

var height_scale := 1.0


## A factory for PresentationBindings. `visual_scene` may be null for a plain placeholder dot.
static func factory(visual_scene: PackedScene = null) -> Callable:
	return func() -> IPresentationAdapter:
		var node := Node2D.new()
		if visual_scene != null:
			node.add_child(visual_scene.instantiate())
		else:
			var dot := Polygon2D.new()
			dot.polygon = PackedVector2Array([Vector2(0, -4), Vector2(3, 4), Vector2(-3, 4)])
			node.add_child(dot)
		return ProjectileAdapter2D.new(node)


func _apply(snapshot: PresentationSnapshot) -> void:
	super._apply(snapshot)
	var id := bound_id()
	var height := lerpf(snapshot.previous_position_of(id).y, snapshot.position_of(id).y, _alpha)
	(visual() as Node2D).position.y -= height * height_scale
