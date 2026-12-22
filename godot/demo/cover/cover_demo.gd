extends Node
## Cover and terrain query demo (M8-09): a small grid with a light wall (low top), a heavy wall (tall
## top) and tagged terrain, queried from a movable attacker to a fixed target through CoverBridge.
## Cohors reports facts (exposure, cover class, terrain tag); the POLICY dictionary below is this demo's
## own interpretation, not framework balance. The same logical scene runs in 2D (x,y) and 3D (x,z).
##
## Left click moves the attacker; the label shows the query result and the policy's modifier.

const WIDTH := 24
const HEIGHT := 16
const LIGHT_WALL := [Vector2i(8, 4), Vector2i(8, 5), Vector2i(8, 6)]
const HEAVY_WALL := [Vector2i(8, 10), Vector2i(8, 11), Vector2i(8, 12)]
## Opaque tag ids; their meaning (forest, rubble) is this demo's own.
const FOREST := 1
const RUBBLE := 2
const TAGGED := {Vector2i(14, 8): FOREST, Vector2i(15, 8): FOREST, Vector2i(14, 9): RUBBLE}
const TAG_NAMES := {0: "-", FOREST: "forest", RUBBLE: "rubble"}
const TARGETS := [Vector2(12.5, 5.5), Vector2(12.5, 11.5), Vector2(12.5, 8.5)]
## Game-owned mapping from cover class to an accuracy multiplier. Lives in the demo on purpose.
const POLICY := {"none": 1.0, "light": 0.8, "heavy": 0.5, "full": 0.2}

@export_enum("2D:2", "3D:3") var dimension := 2

var _bridge := CoverBridge.new()
var _attacker := Vector2(3.5, 8.5)
var _label := Label.new()
var _attacker_node: Node
var _target_nodes: Array[Node] = []


func _ready() -> void:
	_bridge.configure(WIDTH, HEIGHT, 1.0, Vector2.ZERO)
	for cell in LIGHT_WALL:
		_bridge.set_occluder(cell, 0.6)
	for cell in HEAVY_WALL:
		_bridge.set_occluder(cell, 2.0)
	for cell in TAGGED:
		_bridge.set_terrain_tag(cell, TAGGED[cell])
	_bridge.commit()
	_build_view()
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_refresh()


func _build_view() -> void:
	if dimension == 2:
		var camera := Camera2D.new()
		camera.position = Vector2(WIDTH, HEIGHT) * 0.5
		camera.zoom = Vector2(32, 32)
		add_child(camera)
	else:
		var camera := Camera3D.new()
		add_child(camera)
		camera.look_at_from_position(Vector3(WIDTH * 0.5, 22, HEIGHT * 0.5 + 12), Vector3(WIDTH * 0.5, 0, HEIGHT * 0.5))
		var light := DirectionalLight3D.new()
		add_child(light)
		light.rotation_degrees = Vector3(-60, 20, 0)
	for cell in LIGHT_WALL:
		_marker(Vector2(cell) + Vector2(0.5, 0.5), Color(0.9, 0.8, 0.3), 0.6)
	for cell in HEAVY_WALL:
		_marker(Vector2(cell) + Vector2(0.5, 0.5), Color(0.6, 0.3, 0.2), 2.0)
	for cell in TAGGED:
		_marker(Vector2(cell) + Vector2(0.5, 0.5), Color(0.2, 0.6, 0.2) if TAGGED[cell] == FOREST else Color(0.5, 0.5, 0.5), 0.1)
	_attacker_node = _marker(_attacker, Color(0.3, 0.8, 1.0), 1.0)
	for position in TARGETS:
		_target_nodes.append(_marker(position, Color(1.0, 0.3, 0.3), 1.0))


func _marker(plane: Vector2, color: Color, height: float) -> Node:
	var node: Node
	if dimension == 2:
		var rect := ColorRect.new()
		rect.color = color
		rect.size = Vector2.ONE * 0.9
		rect.position = plane - rect.size * 0.5
		node = rect
	else:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.9, maxf(height, 0.1), 0.9)
		mesh.mesh = box
		mesh.position = Vector3(plane.x, box.size.y * 0.5, plane.y)
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		mesh.material_override = material
		node = mesh
	add_child(node)
	return node


func _refresh() -> void:
	var lines: Array[String] = ["Left click: move attacker. Policy is the demo's own."]
	for position in TARGETS:
		var r: Dictionary = _bridge.query(_attacker, 1.0, position, 1.0, 0.3)
		var tag: String = TAG_NAMES.get(_bridge.get_terrain_facts(position)["tag"], "?")
		lines.append("target %s: %s exposure=%.2f cover=%s x%.1f tag=%s" % [
			position, r["status"], r["exposure"], r["cover_class"], POLICY.get(r["cover_class"], 1.0), tag])
	_label.text = "\n".join(lines)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var world: Variant = Picking.for_viewport(get_viewport()).screen_to_world(event.position)
		if world == null:
			return
		var point: Vector2 = Vector2(world.x, world.z) if world is Vector3 else world
		if point.x < 0.0 or point.y < 0.0 or point.x >= WIDTH or point.y >= HEIGHT:
			return
		_attacker = point
		if dimension == 2:
			_attacker_node.position = point - _attacker_node.size * 0.5
		else:
			_attacker_node.position = Vector3(point.x, 0.5, point.y)
		_refresh()
