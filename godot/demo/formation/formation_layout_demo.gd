extends Node
## FormationLayout demo (M3-06): the four built-in layouts side by side, drawn from their preview
## descriptions (FormationLayout.get_preview_2d / get_preview_3d) with no unit in the scene. Up/Down
## change the unit count; Left/Right rotate every layout; A cycles the anchor policy.

const KINDS := [FormationLayout.Kind.LINE, FormationLayout.Kind.GRID, FormationLayout.Kind.WEDGE, FormationLayout.Kind.CIRCLE]
const SPACING := 2.0
const COLUMN_WIDTH := 16.0
const RING_SEGMENTS := 16

@export_enum("2D:2", "3D:3") var dimension := 2
@export_range(1, 64) var unit_count := 9

var _layouts: Array[FormationLayout] = []
var _canvas: Node2D
var _mesh: ImmediateMesh
var _label: Label


func _ready() -> void:
	for kind in KINDS:
		var layout := FormationLayout.new()
		layout.kind = kind
		layout.spacing = SPACING
		layout.ranks = 3
		_layouts.append(layout)
	var center := Vector2(COLUMN_WIDTH * (KINDS.size() - 1) * 0.5, 0.0)
	if dimension == 2:
		var camera := Camera2D.new()
		camera.position = center
		camera.zoom = Vector2(16, 16)
		add_child(camera)
		_canvas = Node2D.new()
		_canvas.draw.connect(_draw_2d)
		add_child(_canvas)
	else:
		var camera := Camera3D.new()
		add_child(camera)
		camera.look_at_from_position(Vector3(center.x, 40, 22), Vector3(center.x, 0, 0))
		var light := DirectionalLight3D.new()
		add_child(light)
		_mesh = ImmediateMesh.new()
		var instance := MeshInstance3D.new()
		instance.mesh = _mesh
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		instance.material_override = material
		add_child(instance)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(12, 12)
	layer.add_child(_label)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	match event.keycode:
		KEY_UP:
			unit_count = mini(unit_count + 1, 64)
		KEY_DOWN:
			unit_count = maxi(unit_count - 1, 1)
		KEY_LEFT, KEY_RIGHT:
			for layout in _layouts:
				layout.orientation_degrees = wrapf(layout.orientation_degrees + (15.0 if event.keycode == KEY_RIGHT else -15.0), -180.0, 180.0)
		KEY_A:
			for layout in _layouts:
				layout.anchor = (layout.anchor + 1) % FormationLayout.Anchor.size()
		_:
			return
	_refresh()


func _refresh() -> void:
	var layout := _layouts[0]
	_label.text = "units %d  orientation %.0f°  anchor %s   (Up/Down, Left/Right, A)" % [
		unit_count, layout.orientation_degrees, FormationLayout.Anchor.keys()[layout.anchor]]
	if _canvas != null:
		_canvas.queue_redraw()
	else:
		_draw_3d()


func _column_origin(index: int) -> Vector2:
	return Vector2(COLUMN_WIDTH * index, 0.0)


func _draw_2d() -> void:
	for index in _layouts.size():
		var origin := _column_origin(index)
		var preview := _layouts[index].get_preview_2d(unit_count)
		var slots: PackedVector2Array = preview.slots
		var radius: float = preview.slot_radius
		_canvas.draw_rect(Rect2(preview.bounds.position + origin, preview.bounds.size), Color(1, 1, 1, 0.15), false, 0.05)
		for i in slots.size():
			var color := Color.ORANGE if i == 0 else Color.SKY_BLUE
			_canvas.draw_circle(slots[i] + origin, radius * 0.8, color)
		var facing: PackedVector2Array = preview.facing
		_canvas.draw_line(facing[0] + origin, facing[1] + origin, Color.WHITE, 0.1)
		_canvas.draw_circle(origin, 0.2, Color.RED)


func _draw_3d() -> void:
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for index in _layouts.size():
		var origin2 := _column_origin(index)
		var origin := Vector3(origin2.x, 0.0, origin2.y)
		var preview := _layouts[index].get_preview_3d(unit_count)
		var slots: PackedVector3Array = preview.slots
		var radius: float = preview.slot_radius * 0.8
		for i in slots.size():
			_mesh.surface_set_color(Color.ORANGE if i == 0 else Color.SKY_BLUE)
			for s in RING_SEGMENTS:
				var a := TAU * s / RING_SEGMENTS
				var b := TAU * (s + 1) / RING_SEGMENTS
				_mesh.surface_add_vertex(origin + slots[i] + Vector3(cos(a), 0.0, sin(a)) * radius)
				_mesh.surface_add_vertex(origin + slots[i] + Vector3(cos(b), 0.0, sin(b)) * radius)
		var facing: PackedVector3Array = preview.facing
		_mesh.surface_set_color(Color.WHITE)
		_mesh.surface_add_vertex(origin + facing[0])
		_mesh.surface_add_vertex(origin + facing[1])
	_mesh.surface_end()
