class_name ProjectileAdapter3D
extends PresentationAdapter3D
## Follows one projectile in 3D (the simulated position, height and arc included, and yaw). Visual only: no
## damage here, and no arc of its own.


## A factory for PresentationBindings. `visual_scene` may be null for a plain placeholder sphere.
static func factory(visual_scene: PackedScene = null) -> Callable:
	return func() -> IPresentationAdapter:
		var node := Node3D.new()
		if visual_scene != null:
			node.add_child(visual_scene.instantiate())
		else:
			var mesh := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.15
			sphere.height = 0.3
			mesh.mesh = sphere
			node.add_child(mesh)
		return ProjectileAdapter3D.new(node)
