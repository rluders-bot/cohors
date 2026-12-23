extends RefCounted
## Height-aware vision benchmark (#352): a VisionManager with the height-aware policy on a MAP_SIZE x MAP_SIZE
## grid with a ridge (an occluder wall of top RIDGE_TOP across the map at x = MAP_SIZE / 4), UNITS node units
## of two teams, every AIR_EVERY-th one an aircraft at ALTITUDE. Each tick times three manager steps (feed,
## compute, fog), one after the other:
## - vision_step_still: no unit moved since the last step;
## - vision_step_in_cell: every unit moved inside its own cell;
## - vision_step_cross: every unit moved one cell along x (wrapping), so everything is recomputed.
## The scenario steps the manager itself. Local only; CI runs no benchmarks.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const GRID_RESOURCE := "res://addons/cohors/dotnet/Navigation/NavigationGridResource.cs"
const NAV_RUNTIME := "res://addons/cohors/dotnet/Navigation/NavigationGridRuntime.cs"
const GEOMETRY_RESOURCE := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryResource.cs"
const GEOMETRY_RUNTIME := "res://addons/cohors/dotnet/Environment/EnvironmentGeometryRuntime.cs"
const MAP_SIZE := 40
const UNITS := 2000
const AIR_EVERY := 5
const ALTITUDE := 10.0
const SIGHT := 6
const RIDGE_TOP := 8.0


class Unit extends BaseEntity:
	pass


var _manager: VisionManager
var _units: Array[Unit] = []
var _rng := RandomNumberGenerator.new()
var _tick := 0
var _timings := {}
var _manifest := {}


func get_id() -> String:
	return "vision_height"


func get_dimension() -> String:
	return "3d"


func get_unit_count() -> int:
	return UNITS


func setup(root: Node, seed: int) -> String:
	_tick = 0
	_manifest = {}
	_rng.seed = seed
	root.add_child(EntityRegistry.new())
	_manager = load(MANAGER_SCENE).instantiate()
	_manager.fog_size = Vector2i(MAP_SIZE, MAP_SIZE)
	root.add_child(_manager)
	if _manager.get_vision_grid() == null:
		return "the C# vision backend is not available"
	_manager.set_physics_process(false) # stepped from tick() so each step is timed
	var environment := _ridge(root)
	if environment == null:
		return "the environment geometry could not be built"
	_manager.height_aware = true
	_manager.environment = environment
	_units.clear()
	for i in UNITS:
		var unit := Unit.new()
		unit.team = i & 1
		unit.sight_range = SIGHT
		var height := ALTITUDE if i % AIR_EVERY == 0 else 0.0
		unit.position = Vector3(_rng.randf_range(0.0, MAP_SIZE), height, _rng.randf_range(0.0, MAP_SIZE))
		root.add_child(unit)
		_units.append(unit)
	_manager.step_backend()
	return ""


# A MAP_SIZE x MAP_SIZE environment (cells of 1 m from the origin), flat ground, a wall of occluders at
# x = MAP_SIZE / 4 with top RIDGE_TOP, committed through the shared EnvironmentGeometryRuntime.
func _ridge(root: Node) -> Node:
	var cells := MAP_SIZE * MAP_SIZE
	var grid: Resource = load(GRID_RESOURCE).new()
	var cost := PackedInt32Array()
	cost.resize(cells)
	cost.fill(100)
	var elevation := PackedFloat32Array()
	elevation.resize(cells)
	var blocked := PackedByteArray()
	blocked.resize(cells)
	if not String(grid.set_cells(MAP_SIZE, MAP_SIZE, 1.0, 8, Vector2.ZERO, cost, elevation, blocked)).is_empty():
		return null
	var nav: Node = load(NAV_RUNTIME).new()
	nav.set("Grid", grid)
	root.add_child(nav)
	var occlusion := PackedInt32Array()
	occlusion.resize(cells)
	var top := PackedFloat32Array()
	top.resize(cells)
	top.fill(NAN)
	var tags := PackedInt32Array()
	tags.resize(cells)
	for y in MAP_SIZE:
		occlusion[y * MAP_SIZE + MAP_SIZE / 4] = 2 # occluder
		top[y * MAP_SIZE + MAP_SIZE / 4] = RIDGE_TOP
	var companion: Resource = load(GEOMETRY_RESOURCE).new()
	if not String(companion.set_cells(MAP_SIZE, MAP_SIZE, 8, occlusion, top, tags)).is_empty():
		return null
	var environment: Node = load(GEOMETRY_RUNTIME).new()
	environment.set("Navigation", nav)
	environment.set("Geometry", companion)
	root.add_child(environment)
	return environment if environment.commit() > 0 else null


func tick() -> String:
	_tick += 1
	_timings = {"vision_step_still": _timed_step()}
	for unit in _units:
		var p := unit.position
		unit.position = Vector3(floorf(p.x) + _rng.randf_range(0.1, 0.9), p.y, floorf(p.z) + _rng.randf_range(0.1, 0.9))
	_timings["vision_step_in_cell"] = _timed_step()
	for unit in _units:
		var p := unit.position
		unit.position = Vector3(fposmod(p.x + 1.0, MAP_SIZE), p.y, p.z)
	_timings["vision_step_cross"] = _timed_step()
	return ""


func _timed_step() -> int:
	var started := Time.get_ticks_usec()
	_manager.step_backend()
	return Time.get_ticks_usec() - started


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	return {"map_size": MAP_SIZE, "units": UNITS, "aircraft_every": AIR_EVERY, "altitude": ALTITUDE,
		"sight_range": SIGHT, "ridge_top": RIDGE_TOP, "teams": 2, "ticks": _tick,
		"note": "vision_step_* is one VisionManager.step_backend() (feed, compute, fog); three per tick"}


func teardown() -> void:
	_manifest = _build_manifest()
	_units.clear()
	_manager = null
