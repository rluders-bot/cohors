extends RefCounted
## Fog presentation benchmark (#313): what the fog of war costs to draw, not to compute. A VisionManager
## on a MAP_SIZE x MAP_SIZE map with VIEWERS viewers and the 3D FogOfWar overlay under a top-down
## camera. The viewers move one cell every CHANGE_EVERY ticks, so most frames have no vision change.
##
## Per tick: vision_step (usec) is one VisionManager.step_backend() (feed, compute, fog repaint when the
## observing team's vision changed); vision_step_change and vision_step_idle split it by whether the
## viewers moved that tick. gpu_render (usec) is the measured GPU time of the root viewport plus every
## SubViewport under the scenario, the fog's own render passes included; it reads 0 headless (no GPU).
## The manifest counts the SubViewports that render every frame and, when the manager has one, the fog
## texture uploads. Local only; CI runs no benchmarks.

const MANAGER_SCENE := "res://addons/cohors/features/vision/vision_manager.tscn"
const FOG_SCENE := "res://addons/cohors/features/vision/fog_of_war.tscn"
const MAP_SIZE := 256
const VIEWERS := 64
const SIGHT := 8
const CHANGE_EVERY := 10


class Viewer extends BaseEntity:
	pass


var _root: Node
var _manager: VisionManager
var _viewers: Array[Viewer] = []
var _steps: Array[Vector3] = []
var _tick := 0
var _timings := {}
var _viewports: Array[RID] = []
var _manifest := {}


func get_id() -> String:
	return "fog_presentation"


func get_dimension() -> String:
	return "3d"


func get_unit_count() -> int:
	return VIEWERS


func setup(root: Node, seed: int) -> String:
	_root = root
	_tick = 0
	_manifest = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	root.add_child(EntityRegistry.new())
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.look_at_from_position(Vector3(MAP_SIZE * 0.5, MAP_SIZE * 0.9, MAP_SIZE * 0.5 + 0.01),
		Vector3(MAP_SIZE * 0.5, 0, MAP_SIZE * 0.5))
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(MAP_SIZE, MAP_SIZE)
	ground.mesh = plane
	ground.position = Vector3(MAP_SIZE * 0.5, 0, MAP_SIZE * 0.5)
	root.add_child(ground)
	_manager = load(MANAGER_SCENE).instantiate()
	_manager.fog_size = Vector2i(MAP_SIZE, MAP_SIZE)
	root.add_child(_manager)
	if _manager.get_vision_grid() == null:
		return "the C# vision backend is not available"
	# The scenario drives the backend from tick() so each step is timed and the change cadence is exact.
	_manager.set_physics_process(false)
	var fog: Node = load(FOG_SCENE).instantiate()
	fog.vision_manager = _manager
	root.add_child(fog)
	_viewers.clear()
	_steps.clear()
	for i in VIEWERS:
		var viewer := Viewer.new()
		viewer.team = 0
		viewer.sight_range = SIGHT
		viewer.position = Vector3(rng.randf_range(SIGHT, MAP_SIZE - SIGHT) + 0.5, 0, rng.randf_range(SIGHT, MAP_SIZE - SIGHT) + 0.5)
		root.add_child(viewer)
		_viewers.append(viewer)
		_steps.append(Vector3(rng.randi_range(-1, 1) | 1, 0, rng.randi_range(-1, 1) | 1))
	_viewports.clear()
	_viewports.append(root.get_viewport().get_viewport_rid())
	for node in root.find_children("*", "SubViewport", true, false):
		_viewports.append((node as SubViewport).get_viewport_rid())
	for rid in _viewports:
		RenderingServer.viewport_set_measure_render_time(rid, true)
	return ""


func tick() -> String:
	_tick += 1
	var moved := _tick % CHANGE_EVERY == 0
	if moved:
		for i in _viewers.size():
			var viewer := _viewers[i]
			var next := viewer.position + _steps[i]
			if next.x < SIGHT or next.x > MAP_SIZE - SIGHT:
				_steps[i].x = -_steps[i].x
			if next.z < SIGHT or next.z > MAP_SIZE - SIGHT:
				_steps[i].z = -_steps[i].z
			viewer.position += _steps[i]
	var started := Time.get_ticks_usec()
	_manager.step_backend()
	var spent := Time.get_ticks_usec() - started
	var gpu_ms := 0.0
	for rid in _viewports:
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	_timings = {"vision_step": spent, "gpu_render": gpu_ms * 1000.0}
	_timings["vision_step_change" if moved else "vision_step_idle"] = spent
	return ""


func get_system_timings() -> Dictionary:
	return _timings


## The harness reads the manifest after teardown, so teardown captures it.
func get_manifest() -> Dictionary:
	return _manifest if not _manifest.is_empty() else _build_manifest()


func _build_manifest() -> Dictionary:
	var always := 0
	if _root != null and is_instance_valid(_root):
		for node in _root.find_children("*", "SubViewport", true, false):
			if (node as SubViewport).render_target_update_mode == SubViewport.UPDATE_ALWAYS:
				always += 1
	var manifest := {"map_size": MAP_SIZE, "viewers": VIEWERS, "sight_range": SIGHT,
		"change_every_ticks": CHANGE_EVERY, "ticks": _tick, "always_updating_subviewports": always,
		"note": "gpu_render reads 0 headless; run windowed on a GPU for GPU time"}
	if _manager != null and is_instance_valid(_manager) and _manager.has_method("get_fog_upload_count"):
		manifest["fog_uploads"] = _manager.get_fog_upload_count()
	return manifest


func teardown() -> void:
	_manifest = _build_manifest()
	for rid in _viewports:
		RenderingServer.viewport_set_measure_render_time(rid, false)
	_viewports.clear()
	_viewers.clear()
	_manager = null
	_root = null
