@tool
class_name DemoDressing3D
extends Node3D
## Scatters set dressing (rocks, vegetation, wrecks) for a 3D demo scene: `count` copies of `props`,
## picked and placed from `random_seed` inside `region`, and kept out of the keep-clear rects and
## circles (spawn points, paths, build sites, play areas). Demo content only, not part of the addon.
##
## Every placement is decided on the ground plane (this node's local X/Z): a prop's footprint is the
## horizontal radius of its meshes, times its random scale, plus `spacing`. A footprint never overlaps a
## keep-clear shape or another prop. Props that do not fit are skipped, so a crowded region places fewer.
##
## The props are plain visuals: they have no collision unless `collision` is on, and they never touch
## navigation. Keep them off navigable ground (or add blockers to the navigation data on purpose).
## The copies are generated in _ready and whenever a setting changes in the editor; they have no owner,
## so they are never saved into the scene.

## Metadata key on every generated child; regeneration removes only children that carry it.
const GENERATED_META := &"_demo_dressing_generated"
## The most props one node places (#316: a demo stays at about 40 prop instances).
const MAX_PROPS := 40
## Random positions tried per prop before it is skipped.
const ATTEMPTS := 40

@export_tool_button("Regenerate", "Reload") var regenerate_action := regenerate

## The scenes to scatter; each prop picks one at random. Null entries are ignored.
@export var props: Array[PackedScene] = []:
	set(value):
		props = value
		_radii.clear()
		_settings_changed()
## Props to place, at most MAX_PROPS.
@export_range(0, MAX_PROPS, 1) var count := 20:
	set(value):
		count = clampi(value, 0, MAX_PROPS)
		_settings_changed()
## Ground-plane area the props may cover, as (x, z) position and size in metres.
@export var region := Rect2(-20, -20, 40, 40):
	set(value):
		region = value
		_settings_changed()
## Ground-plane rects, (x, z) position and size, that no prop footprint may touch.
@export var keep_clear_rects: Array[Rect2] = []:
	set(value):
		keep_clear_rects = value
		_settings_changed()
## Ground-plane circles as (x, z, radius) that no prop footprint may touch.
@export var keep_clear_circles := PackedVector3Array():
	set(value):
		keep_clear_circles = value
		_settings_changed()
## Metres kept free between a prop and any keep-clear shape or other prop.
@export_range(0.0, 10.0, 0.1, "or_greater", "suffix:m") var spacing := 0.5:
	set(value):
		spacing = value
		_settings_changed()
## Seed of every random choice; the same seed and settings always give the same props.
@export var random_seed := 0:
	set(value):
		random_seed = value
		_settings_changed()
## Each prop is scaled uniformly by a random factor in [x, y].
@export var random_scale := Vector2(0.8, 1.2):
	set(value):
		random_scale = value
		_settings_changed()
## Give each prop a static box collider from its meshes. Off by default: dressing is visual only.
@export var collision := false:
	set(value):
		collision = value
		_settings_changed()

@export_group("Ground")
## Also draw a flat plane under `region`, for demos that have no ground of their own.
@export var ground := false:
	set(value):
		ground = value
		_settings_changed()
@export var ground_color := Color(0.33, 0.31, 0.27):
	set(value):
		ground_color = value
		_settings_changed()
## Height of the ground plane, a little under the demo's own markers.
@export var ground_height := -0.03:
	set(value):
		ground_height = value
		_settings_changed()

# Scene -> horizontal radius of its meshes at scale 1.
var _radii := {}
var _pending := false


func _ready() -> void:
	regenerate()


func _exit_tree() -> void:
	_pending = false


## Every placement, without building anything: an array of {scene: PackedScene, position: Vector2
## (ground x, z), radius: float (footprint, spacing excluded), scale: float, yaw: float (radians)}.
func placements() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var choices := props.filter(func(scene: PackedScene) -> bool: return scene != null)
	if choices.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var low := minf(random_scale.x, random_scale.y)
	var high := maxf(random_scale.x, random_scale.y)
	for i in mini(count, MAX_PROPS):
		var scene: PackedScene = choices[rng.randi_range(0, choices.size() - 1)]
		var scale_factor := rng.randf_range(low, high)
		var yaw := rng.randf_range(-PI, PI)
		var radius := footprint_radius(scene) * scale_factor
		for attempt in ATTEMPTS:
			var point := Vector2(
				rng.randf_range(region.position.x + radius, region.end.x - radius),
				rng.randf_range(region.position.y + radius, region.end.y - radius))
			if is_clear(point, radius) and not _overlaps(point, radius, out):
				out.append({"scene": scene, "position": point, "radius": radius, "scale": scale_factor, "yaw": yaw})
				break
	return out


## True when a footprint of `radius` at ground `point` keeps `spacing` from every keep-clear shape.
func is_clear(point: Vector2, radius: float) -> bool:
	var reach := radius + spacing
	for rect in keep_clear_rects:
		var nearest := point.clamp(rect.position, rect.end)
		if nearest.distance_to(point) < reach:
			return false
	for circle in keep_clear_circles:
		if Vector2(circle.x, circle.y).distance_to(point) < circle.z + reach:
			return false
	return true


## Horizontal radius of a scene's meshes at scale 1, measured once per scene.
func footprint_radius(scene: PackedScene) -> float:
	if not _radii.has(scene):
		var probe: Node = scene.instantiate()
		var box := _mesh_bounds(probe, Transform3D.IDENTITY)
		probe.free()
		_radii[scene] = maxf(box.size.x, box.size.z) * 0.5
	return _radii[scene]


## The props this node generated.
func prop_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child in get_children():
		if child.get_meta(GENERATED_META, "") == "prop":
			out.append(child)
	return out


## Removes the generated children and builds them again from the settings.
func regenerate() -> void:
	_pending = false
	for child in get_children():
		if child.has_meta(GENERATED_META):
			remove_child(child)
			child.queue_free()
	if ground:
		add_child(_ground_plane())
	for placement in placements():
		add_child(_build(placement))


func _overlaps(point: Vector2, radius: float, placed: Array[Dictionary]) -> bool:
	for other in placed:
		if (other.position as Vector2).distance_to(point) < radius + float(other.radius) + spacing:
			return true
	return false


func _build(placement: Dictionary) -> Node3D:
	var model: Node3D = (placement.scene as PackedScene).instantiate()
	var root: Node3D = model
	if collision:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var bounds := _mesh_bounds(model, Transform3D.IDENTITY)
		box.size = bounds.size
		shape.shape = box
		shape.position = bounds.get_center()
		body.add_child(model)
		body.add_child(shape)
		root = body
	var ground_point: Vector2 = placement.position
	root.position = Vector3(ground_point.x, 0.0, ground_point.y)
	root.rotation.y = placement.yaw
	root.scale = Vector3.ONE * float(placement.scale)
	root.set_meta(GENERATED_META, "prop")
	return root


func _ground_plane() -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = region.size
	var material := StandardMaterial3D.new()
	material.albedo_color = ground_color
	material.roughness = 1.0
	plane.material = material
	var mesh := MeshInstance3D.new()
	mesh.name = "Ground"
	mesh.mesh = plane
	mesh.position = Vector3(region.get_center().x, ground_height, region.get_center().y)
	mesh.set_meta(GENERATED_META, "ground")
	return mesh


# Bounds of every MeshInstance3D under `node`, in the space `node` sits in via `xform`.
func _mesh_bounds(node: Node, xform: Transform3D) -> AABB:
	var bounds := AABB()
	var found := false
	if node is Node3D:
		xform = xform * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		bounds = xform * (node as MeshInstance3D).mesh.get_aabb()
		found = true
	for child in node.get_children():
		var child_bounds := _mesh_bounds(child, xform)
		if child_bounds.size == Vector3.ZERO:
			continue
		bounds = child_bounds if not found else bounds.merge(child_bounds)
		found = true
	return bounds


func _settings_changed() -> void:
	if not is_inside_tree() or _pending:
		return
	_pending = true
	_regenerate_deferred.call_deferred()


func _regenerate_deferred() -> void:
	if _pending and is_inside_tree():
		regenerate()
