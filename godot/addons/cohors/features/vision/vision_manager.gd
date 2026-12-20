@tool
extends BaseManager
class_name VisionManager

const DEFAULT_SIZE : Vector2i = Vector2i(100, 100)

const VISION_GRID_SCRIPT := "res://addons/cohors/dotnet/Vision/VisionGrid.cs"

## E-07 (M5-03): one batch per tick and team, never one per cell or viewer. `batch` is the entry
## VisionGrid.compute() returned: team, revealed, hidden (cell indices y * width + x), newly_explored.
signal vision_changed(batch: Dictionary)
## E-07: tracked entities (EntityIds) that entered `team`'s sight this tick.
signal entity_revealed(team: int, ids: PackedInt64Array)
## E-07: tracked entities (EntityIds) that left `team`'s sight this tick.
signal entity_hidden(team: int, ids: PackedInt64Array)

## Color of area the units saw and not seeing currently. Can see in Debug Texture View
@export var fog_circle_color : Color = Color(1.0, 1.0, 1.0)
## Color of area the units see around them. Can see in Debug Texture View
@export var shroud_circle_color : Color = Color(0.25, 0.25, 0.25)
@export_category("Fog Values")

## The size of a single pixel in the 3D world
@export_range(1, 10000, 1,"suffix:px/length") var texture_units_per_world_unit : int : # px/length
		set(value):
			_texture_units_per_world_unit = value
		get:
			return _texture_units_per_world_unit
# private backing store
var _texture_units_per_world_unit: int = 2

## AAA
@export var map_mesh_node : MeshInstance3D:
	set(value):
		map_mesh_node = value
		if map_mesh_node:
			if map_mesh_node.mesh:
				fog_size = value.mesh.size
## Size of the generated fog
@export var fog_size : Vector2i = DEFAULT_SIZE:
	set(value):
		var map_effective_size = value * texture_units_per_world_unit
		find_child("CombinedViewport").size = map_effective_size
		fog_size = value
	get:
		if map_mesh_node:
			if map_mesh_node.mesh:
				return map_mesh_node.mesh.size
		return fog_size

@export_category("Vision Backend")
## The team whose sight the fog shows and whose enemies are hidden. Units of this team are always shown.
@export var observing_team : int = 0:
	set(value):
		observing_team = value
		if _grid != null:
			_resync_observer()
## How many teams the backend tracks; entity teams outside 0..team_count-1 neither see nor are seen.
@export_range(1, 64, 1) var team_count : int = 2
## Side of one visibility cell in world units. The fog texture keeps texture_units_per_world_unit, so a
## cell covers cell_size * texture_units_per_world_unit pixels.
@export_range(0.25, 16.0, 0.25, "suffix:m") var grid_cell_size : float = 1.0
## Opt-in 2.5D height-aware line of sight (M8-07). Off: elevation never affects visibility (the flat
## 2D rule, unchanged). On: terrain elevation and occluder tops fed through `set_cell_elevations` /
## `set_occluder_tops` can block or permit sight. See docs/vision.md "Height-aware line of sight".
@export var height_aware : bool = false:
	set(value):
		height_aware = value
		if _grid != null:
			_apply_height_policy()
## Height above its ground at which a blocked cell with no explicit occluder top occludes (world units).
## Finite on purpose: missing height data is never an infinite wall.
@export_range(0.0, 1000.0, 0.1, "suffix:m") var default_blocker_height : float = 2.0:
	set(value):
		default_blocker_height = value
		if _grid != null and height_aware:
			_apply_height_policy()
## Height above ground at which an ordinary cell is looked at (world units).
@export_range(-100.0, 100.0, 0.1, "suffix:m") var cell_sample_height : float = 0.0:
	set(value):
		cell_sample_height = value
		if _grid != null and height_aware:
			_apply_height_policy()
## Eye height above the ground of every viewer's cell (world units); read only when `height_aware`.
@export_range(0.0, 100.0, 0.1, "suffix:m") var viewer_eye_height : float = 1.6
## Where E-07 events go as GameEvents (vision_changed, entity_revealed, entity_hidden); optional.
@export var events : EventChannel
## Optional simulation (C-12): its units are viewers of `simulation_team` with `simulation_sight_range`.
var simulation : SimulationFacade
var simulation_team : int = 0
var simulation_sight_range : float = 2.0

@export_category("Debug Values")
## Reveals the whole fog.
@export var reveal_fog : bool = false:
	set(value):
		find_child("Revealer").set_visible(value)
	get:
		return find_child("Revealer").is_visible()

# Backend state. No per-unit nodes: two layer textures and one VisionGrid for any unit count.
var _grid : RefCounted
var _registry : EntityRegistry
var _tick : int = 0
var _fog_dirty : bool = true
var _own_ids : Dictionary = {}      # id -> true, tracked entities of observing_team last tick
var _blocked : Dictionary = {}      # Vector2i -> true, wall cells kept across a reconfigure
var _elevations : Dictionary = {}   # Vector2i -> float, ground elevations kept across a reconfigure
var _occluder_tops : Dictionary = {} # Vector2i -> float, occluder tops kept across a reconfigure
var _viewer_ids : Dictionary = {}   # id -> true, viewers pushed last tick
var _target_ids : Dictionary = {}   # id -> true, targets pushed last tick
# Viewers pushed last tick as packed arrays; get_viewers() builds dictionaries only when asked.
var _info_ids := PackedInt64Array()
var _info_teams := PackedInt32Array()
var _info_pos := PackedVector2Array()
var _info_radii := PackedFloat32Array()
var _info_facings := PackedVector2Array()
var _info_cones := PackedFloat32Array()
var _visible_ids : Dictionary = {}  # id -> true, tracked entities visible to observing_team
var _explored_layer : TextureRect
var _visible_layer : TextureRect
var _explored_image : Image
var _visible_image : Image

@onready var _revealer : ColorRect = find_child("Revealer")
@onready var _fog_viewport : SubViewport = find_child("FogViewport")
@onready var _fog_viewport_container : SubViewportContainer = find_child("FogViewportContainer")
@onready var _combined_viewport : SubViewport = find_child("CombinedViewport")

# No set function, to prevent setting from outside
var combined_viewport  : SubViewport :
	get:
		return _combined_viewport as SubViewport

func _ready() -> void:
	if not Engine.is_editor_hint():
		_revealer.hide()
		if not _setup_backend():
			push_warning("VisionManager: the C# vision backend is not available (no .NET build); vision is off")


func _physics_process(_delta : float) -> void:
	if not Engine.is_editor_hint():
		_step_backend()
	else:
		update_configuration_warnings()
		if map_mesh_node: # If there is a map mesh, then update in editor the size
			if map_mesh_node.mesh:
				fog_size = map_mesh_node.mesh.size


func reveal() -> void:
	_revealer.show()


func resize(map_size: Vector2) -> void:
	var map_effective_size = map_size * texture_units_per_world_unit
	find_child("FogViewport").size = map_effective_size
	find_child("CombinedViewport").size = map_effective_size
	if _grid != null:
		fog_size = Vector2i(map_size)
		_configure_grid()


func get_visible_units() -> Array[Node3D]:
	var seen : Array[Node3D] = []
	if _grid == null:
		return seen
	for id in _target_ids:
		if not _visible_ids.has(id) and not _is_own(id):
			continue
		var node := _resolve(id) as UnitEntity
		if node != null:
			seen.append(node)
	return seen


func get_fog_texture() -> ViewportTexture:
	var viewport = combined_viewport if combined_viewport else $CombinedViewport
	var texture = viewport.get_texture() if viewport else null
	return texture

func _get_configuration_warnings() -> PackedStringArray:
	var warnings : Array[String] = []
	if fog_size == DEFAULT_SIZE:
		warnings.append("Fog of war size is default size")
	return PackedStringArray(warnings)


# ---------------------------------------------------------------------------------------------
# Backend (M5-03)
# ---------------------------------------------------------------------------------------------

## The VisionGrid behind the fog (C-15), or null when the C# backend could not load.
func get_vision_grid() -> RefCounted:
	return _grid


## True when `id` is tracked and currently visible to observing_team (the team's own units always are).
func is_entity_visible(id : int) -> bool:
	if _grid == null:
		return false
	if _target_ids.has(id) and _is_own(id):
		return true # the observing team's own units are always shown
	return _grid.is_entity_visible(observing_team, id)


## Marks cells (Vector2i) as sight blockers, or clears them. Walls are not read from navigation data;
## the demo or game passes its blocked cells here.
func set_blocked_cells(cells : Array[Vector2i], blocked : bool = true) -> int:
	if _grid == null:
		return 0
	var points := PackedVector2Array()
	for cell in cells:
		points.append(Vector2(cell))
	_fog_dirty = true
	for cell in cells:
		if blocked:
			_blocked[cell] = true
		else:
			_blocked.erase(cell)
	return _grid.set_blocked(points, blocked)


## Sets ground elevations (world Y of the terrain) for cells (Vector2i); parallel arrays. Only read when
## `height_aware`. Returns how many cells changed.
func set_cell_elevations(cells : Array[Vector2i], elevations : PackedFloat32Array) -> int:
	if _grid == null or cells.size() != elevations.size():
		return 0
	var points := PackedVector2Array()
	for i in cells.size():
		points.append(Vector2(cells[i]))
		if is_finite(elevations[i]): # the grid rejects the rest; keep them out of the retained map too
			_elevations[cells[i]] = elevations[i]
	_fog_dirty = true
	return _grid.set_elevations(points, elevations)


## Sets absolute occluder tops (world Y) for cells, e.g. a wall's top; NAN clears one. Staged: visibility
## changes at the next backend step. Only read when `height_aware`.
func set_occluder_tops(cells : Array[Vector2i], tops : PackedFloat32Array) -> int:
	if _grid == null or cells.size() != tops.size():
		return 0
	var points := PackedVector2Array()
	for i in cells.size():
		points.append(Vector2(cells[i]))
		if is_nan(tops[i]):
			_occluder_tops.erase(cells[i])
		elif is_finite(tops[i]): # infinite tops are rejected by the grid; keep the previous cached value
			_occluder_tops[cells[i]] = tops[i]
	_fog_dirty = true
	return _grid.set_occluder_tops(points, tops)


## Debug: why can (or can't) a viewer in `viewer_cell` at `eye_height` see `target_cell`? Returns the
## VisionGrid.trace_ray() Dictionary (samples, first_blocker). Empty without the backend.
func trace_ray(viewer_cell : Vector2i, eye_height : float, target_cell : Vector2i) -> Dictionary:
	if _grid == null:
		return {}
	return _grid.trace_ray(viewer_cell, eye_height, target_cell)


func _apply_height_policy() -> void:
	if height_aware:
		_grid.enable_height_aware(default_blocker_height, cell_sample_height)
	else:
		_grid.disable_height_aware()
	_fog_dirty = true


## The explored layer of the fog as an image (one pixel per cell): shroud color where the observing
## team has seen the cell. Null without the backend.
func get_explored_image() -> Image:
	return _explored_image


## The visible layer: fog color where the observing team sees the cell now. Null without the backend.
func get_visible_image() -> Image:
	return _visible_image


## The viewers pushed on the last update (id, team, plane position, radius in world units, facing,
## cone_angle), for the vision overlay. Empty without the backend.
func get_viewers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in _info_ids.size():
		out.append({"id": _info_ids[i], "team": _info_teams[i], "position": _info_pos[i],
			"radius": _info_radii[i], "facing": _info_facings[i], "cone_angle": _info_cones[i]})
	return out


## The number of backend updates so far; the overlay redraws when it changes.
func get_tick() -> int:
	return _tick


## Runs one backend update now (the manager does this every physics frame). Tests and tools.
func step_backend() -> void:
	_step_backend()


func _setup_backend() -> bool:
	var script : Script = load(VISION_GRID_SCRIPT) if ResourceLoader.exists(VISION_GRID_SCRIPT) else null
	if script == null or not script.can_instantiate():
		return false
	_grid = script.new()
	_explored_layer = _make_layer(_fog_viewport)
	_visible_layer = _make_layer(null)
	_fog_viewport_container.add_sibling(_visible_layer)
	if _configure_grid():
		return true
	# Roll back so no stale backend state is left.
	_explored_layer.free()
	_visible_layer.free()
	_explored_layer = null
	_visible_layer = null
	_explored_image = null
	_visible_image = null
	_grid = null
	return false


func _make_layer(parent : Node) -> TextureRect:
	var layer := TextureRect.new()
	layer.name = "FogLayer"
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_SCALE
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(layer)
	return layer


func _grid_size() -> Vector2i:
	var size := Vector2(fog_size) / grid_cell_size
	return Vector2i(maxi(1, ceili(size.x)), maxi(1, ceili(size.y)))


func _configure_grid() -> bool:
	var size := _grid_size()
	if not _grid.configure(size.x, size.y, grid_cell_size, Vector2.ZERO, team_count):
		return false
	_viewer_ids.clear()
	_target_ids.clear()
	_visible_ids.clear()
	_own_ids.clear()
	var pixels := Vector2(size) * grid_cell_size * texture_units_per_world_unit
	for layer in [_explored_layer, _visible_layer]:
		layer.position = Vector2.ZERO
		layer.size = pixels
	_explored_image = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	_visible_image = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	_explored_layer.texture = ImageTexture.create_from_image(_explored_image)
	_visible_layer.texture = ImageTexture.create_from_image(_visible_image)
	if not _blocked.is_empty():
		var walls := PackedVector2Array()
		for cell in _blocked:
			walls.append(Vector2(cell))
		_grid.set_blocked(walls, true)
	if not _elevations.is_empty():
		var cells := PackedVector2Array()
		var heights := PackedFloat32Array()
		for cell in _elevations:
			cells.append(Vector2(cell))
			heights.append(_elevations[cell])
		_grid.set_elevations(cells, heights)
	if not _occluder_tops.is_empty():
		var top_cells := PackedVector2Array()
		var tops := PackedFloat32Array()
		for cell in _occluder_tops:
			top_cells.append(Vector2(cell))
			tops.append(_occluder_tops[cell])
		_grid.set_occluder_tops(top_cells, tops)
	if height_aware:
		_apply_height_policy()
	_fog_dirty = true
	return true


func _resolve(id : int) -> Object:
	if _registry == null or not is_instance_valid(_registry):
		_registry = EntityRegistry.find_for(self)
	return _registry.resolve(id) if _registry != null else null


func _step_backend() -> void:
	if _grid == null:
		return
	_tick += 1
	_feed_backend()
	var batch : Dictionary = _grid.compute(_tick)
	_apply_batch(batch)
	if _fog_dirty:
		_paint_fog()


# Pushes every live entity to the backend in two batches: viewers (units with a sight range that are
# revealing) and targets (every entity, so enemies can be hidden and revealed). Entities come from the
# registry, simulation units from the facade.
func _feed_backend() -> void:
	if _registry == null or not is_instance_valid(_registry):
		_registry = EntityRegistry.find_for(self)
	var v_ids := PackedInt64Array()
	var v_teams := PackedInt32Array()
	var v_pos := PackedVector2Array()
	var v_radii := PackedFloat32Array()
	var v_facings := PackedVector2Array()
	var v_cones := PackedFloat32Array()
	var t_ids := PackedInt64Array()
	var t_pos := PackedVector2Array()
	var own_now := {}
	if _registry != null:
		for id in _registry.live_ids():
			var entity := _registry.resolve(id) as Node
			if entity == null or not entity.is_inside_tree():
				continue
			var team = entity.get("team")
			if team != null and (int(team) < 0 or int(team) >= team_count):
				continue # outside 0..team_count-1: neither sees nor is seen
			var pos := _plane_position(entity)
			t_ids.append(id)
			t_pos.append(pos)
			if team != null and int(team) == observing_team:
				own_now[id] = true
				if not _own_ids.has(id):
					_set_node_visible(id, true) # became ours (viewer or not): shown without a visibility event
			var sight = entity.get("sight_range")
			if sight == null or entity.get("is_active") == false:
				continue
			if entity.has_method("is_revealing") and not entity.is_revealing():
				continue
			v_ids.append(id)
			v_teams.append(int(team))
			v_pos.append(pos)
			v_radii.append(float(sight))
			# Optional facing cone: entities may expose `vision_facing` (plane Vector2) and
			# `vision_cone_angle` (full angle, radians); without them the viewer sees all around.
			var facing = entity.get("vision_facing")
			var cone = entity.get("vision_cone_angle")
			v_facings.append(facing if facing is Vector2 else Vector2.ZERO)
			v_cones.append(float(cone) if cone != null else 0.0)
	if simulation != null and simulation_team >= 0 and simulation_team < team_count:
		var snapshot := simulation.get_snapshot()
		var ids : PackedInt64Array = snapshot.get_ids()
		var positions : PackedVector2Array = snapshot.get_positions()
		for i in ids.size():
			t_ids.append(ids[i])
			t_pos.append(positions[i])
			v_ids.append(ids[i])
			v_teams.append(simulation_team)
			v_pos.append(positions[i])
			v_radii.append(simulation_sight_range)
			v_facings.append(Vector2.ZERO)
			v_cones.append(0.0)
	for id in _own_ids:
		if not own_now.has(id) and t_ids.has(id):
			_set_node_visible(id, _visible_ids.has(id)) # no longer ours: back to what the backend says
	_own_ids = own_now
	_drop_vanished(_viewer_ids, v_ids, false)
	_drop_vanished(_target_ids, t_ids, true)
	if height_aware:
		var eyes := PackedFloat32Array()
		eyes.resize(v_ids.size())
		eyes.fill(viewer_eye_height)
		_grid.update_viewers_3d(v_ids, v_teams, v_pos, v_radii, v_facings, v_cones, eyes)
	else:
		_grid.update_viewers_cone(v_ids, v_teams, v_pos, v_radii, v_facings, v_cones)
	_info_ids = v_ids
	_info_teams = v_teams
	_info_pos = v_pos
	_info_radii = v_radii
	_info_facings = v_facings
	_info_cones = v_cones
	_grid.update_targets(t_ids, t_pos)


# Removes what was pushed last tick and is gone now.
func _drop_vanished(previous : Dictionary, current : PackedInt64Array, targets : bool) -> void:
	var now := {}
	for id in current:
		now[id] = true
	var gone := PackedInt64Array()
	for id in previous:
		if not now.has(id):
			gone.append(id)
	if not gone.is_empty():
		if targets:
			_grid.remove_targets(gone)
			for id in gone:
				_visible_ids.erase(id)
		else:
			_grid.remove_viewers(gone)
	if targets:
		# A new enemy starts hidden; the backend reveals it in this tick's batch if it is in sight.
		for id in current:
			if not previous.has(id):
				_set_node_visible(id, false)
	previous.clear()
	previous.merge(now)


func _is_own(id : int) -> bool:
	var node := _resolve(id)
	return node != null and node.get("team") != null and int(node.get("team")) == observing_team


func _plane_position(node : Node) -> Vector2:
	if node is Node3D:
		var p : Vector3 = node.global_position
		return Vector2(p.x, p.z)
	if node is Node2D:
		return node.global_position
	return Vector2.INF


func _set_node_visible(id : int, shown : bool) -> void:
	var node := _resolve(id) as Node
	if node != null and (node is Node3D or node is Node2D):
		node.visible = shown or _is_own(id) # own units are always shown


func _apply_batch(batch : Dictionary) -> void:
	for change in batch["vision_changed"]:
		vision_changed.emit(change)
		_emit_event(GameEvents.VISION_CHANGED, {
			"tick": _tick, "team": change["team"], "revealed": change["revealed"],
			"hidden": change["hidden"], "newly_explored": change["newly_explored"]})
		if int(change["team"]) == observing_team:
			_fog_dirty = true
	for row in batch["entity_revealed"]:
		var ids : PackedInt64Array = row["ids"]
		entity_revealed.emit(row["team"], ids)
		_emit_event(GameEvents.ENTITY_REVEALED, {"tick": _tick, "team": row["team"], "entities": Array(ids)})
		if int(row["team"]) == observing_team:
			for id in ids:
				_visible_ids[id] = true
				_set_node_visible(id, true)
	for row in batch["entity_hidden"]:
		var ids : PackedInt64Array = row["ids"]
		entity_hidden.emit(row["team"], ids)
		_emit_event(GameEvents.ENTITY_HIDDEN, {"tick": _tick, "team": row["team"], "entities": Array(ids)})
		if int(row["team"]) == observing_team:
			for id in ids:
				_visible_ids.erase(id)
				_set_node_visible(id, false)


# observing_team changed: rebuild what depends on it from the new team's backend state (explored
# cells and walls stay in the backend).
func _resync_observer() -> void:
	_visible_ids.clear()
	_own_ids.clear()
	for id in _target_ids:
		var seen : bool = _grid.is_entity_visible(observing_team, id)
		if seen:
			_visible_ids[id] = true
		_set_node_visible(id, seen)
	_fog_dirty = true


func _emit_event(event_name : StringName, payload : Dictionary) -> void:
	if events != null:
		events.emit(GameEvent.create(event_name, EntityId.INVALID, EntityId.INVALID, null, payload))


# Repaints the two layers from the backend state: explored cells in the shroud color (the fog viewport
# never clears, so they persist) and currently visible cells in the fog color on top.
func _paint_fog() -> void:
	_fog_dirty = false
	var size := _grid_size()
	_explored_image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8,
		_grid.get_layer_pixels(observing_team, 1, shroud_circle_color))
	_visible_image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8,
		_grid.get_layer_pixels(observing_team, 2, fog_circle_color))
	_explored_layer.texture.update(_explored_image)
	_visible_layer.texture.update(_visible_image)
