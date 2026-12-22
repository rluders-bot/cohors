extends Node
## Harvesting demo (M8-03): three collectors gather from several resource nodes and deliver to two
## drop-offs, each run as a "harvest" task on the task scheduler (C-23). One script for 2D and 3D; the
## scenes differ only in `dimension`.
##
## Cohors owns the loop (HarvestModel over a HarvestTaskHandler), the amounts (EconomyModule) and the task
## lifecycle (TaskSchedulerModel). This script is the game: DemoHost moves markers in a straight line and
## DemoPolicy decides who takes what, how much, and where it may go. Resource names, capacities and the
## "the lumber shed takes only wood" rule are the demo's own, not framework balance.
##
## 1: cancel or restart the first gold collector (its load is kept). 2: reassign the second gold collector
## to the other gold mine. Time advances in step(), a fixed step, so tests call it directly.

const STEP := 1.0 / 30.0
const KIND := "harvest"
## Scale of the crystal deposits in 3D: the large deposit is about 1.6 m wide, the medium 1 m.
const CRYSTAL_SCALE := 0.35

@export_enum("2D:2", "3D:3") var dimension := 2
## Steps itself from _process when true; tests turn it off and call step().
@export var autoplay := true

var economy: RefCounted
var tasks: TaskSchedulerModel
var harvest: HarvestModel
var host: DemoHost
var policy: DemoPolicy
## Packed IDs, by role.
var collectors: Array[int] = []
var mines: Array[int] = []
var depots: Array[int] = []
## Collector -> its current task ID (0 when idle).
var task_of := {}
## Collector -> the last terminal task reason.
var outcome_of := {}
var harvest_log: Array[String] = []
var tick := 0

var _acc := 0.0
var _label := Label.new()
var _markers := {}
## Resource node -> its starting amount, and the crystal model its 3D visual shows.
var _initial := {}
var _crystals := {}


## The game's movement: straight lines at a per-collector speed. Cohors only asks for it.
class DemoHost extends RefCounted:
	var positions := {}
	var speeds := {}
	var targets := {}
	var blocked := {}

	func is_alive(entity: int) -> bool:
		return positions.has(entity)

	func move_to(collector: int, target: int) -> bool:
		if not positions.has(target) or blocked.has(target):
			return false
		targets[collector] = target
		return true

	func in_range(collector: int, target: int, interaction_range: float) -> bool:
		return positions.has(collector) and positions.has(target) \
			and (positions[collector] as Vector2).distance_to(positions[target]) <= interaction_range

	func advance(seconds: float) -> void:
		for collector in targets:
			var target: int = targets[collector]
			if not positions.has(target):
				continue
			var at: Vector2 = positions[collector]
			positions[collector] = at.move_toward(positions[target], speeds.get(collector, 4.0) * seconds)


## The game's harvest decisions. Every rule here is the demo's own.
class DemoPolicy extends RefCounted:
	var economy: RefCounted
	var host: DemoHost
	## Collector -> {type, capacity, chunk}.
	var profiles := {}
	var nodes: Array[int] = []
	## Drop-off -> {type -> EconomyModule stock handle}. A missing type is not accepted there.
	var accepts := {}

	func select_node(collector: int, carried_type: String, excluded: PackedInt64Array) -> int:
		var wanted: String = carried_type if carried_type != "" else profiles[collector]["type"]
		return _nearest(collector, nodes.filter(func(n: int) -> bool:
			return not excluded.has(n) and economy.remaining_of(n, wanted) > 0))

	func resource_type(collector: int, node: int) -> String:
		var wanted: String = profiles[collector]["type"]
		return wanted if economy.remaining_of(node, wanted) > 0 else ""

	func capacity(collector: int) -> int:
		return profiles[collector]["capacity"] if profiles.has(collector) else 0

	func collect_amount(collector: int, _node: int) -> int:
		return profiles[collector]["chunk"]

	func interaction_range(_collector: int, _target: int) -> float:
		return 0.6

	func select_drop_off(collector: int, type: String, excluded: PackedInt64Array) -> int:
		return _nearest(collector, accepts.keys().filter(func(d: int) -> bool:
			return not excluded.has(d) and (accepts[d] as Dictionary).has(type)))

	func drop_off_stock(drop_off: int, type: String) -> int:
		return accepts.get(drop_off, {}).get(type, -1)

	func should_continue(_collector: int, _deliveries: int) -> bool:
		return true

	func _nearest(collector: int, candidates: Array) -> int:
		var best := -1
		var best_distance := INF
		for candidate: int in candidates:
			var d: float = (host.positions[collector] as Vector2).distance_to(host.positions[candidate])
			if d < best_distance:
				best_distance = d
				best = candidate
		return best


func _ready() -> void:
	GenreDemoView.camera(dimension, self)
	economy = load("res://addons/cohors/dotnet/Economy/EconomyModule.cs").new()
	host = DemoHost.new()
	policy = DemoPolicy.new()
	policy.economy = economy
	policy.host = host
	# Resource nodes: two gold mines and a wood grove.
	_add_node(1, "gold", 60, Vector2(-8, -5), Color(0.95, 0.8, 0.2))
	_add_node(2, "gold", 40, Vector2(8, -5), Color(0.95, 0.8, 0.2))
	_add_node(3, "wood", 50, Vector2(0, -7), Color(0.2, 0.6, 0.25))
	# Drop-offs: a town stock for everything, and a small lumber shed that takes only wood.
	var town: int = economy.create_stock(-1)
	var shed: int = economy.create_stock(20)
	_add_depot(20, {"gold": town, "wood": town}, Vector2(-3, 5), Color(0.55, 0.4, 0.25))
	_add_depot(21, {"wood": shed}, Vector2(4, 4), Color(0.4, 0.3, 0.2))
	# Collectors with different profiles.
	_add_collector(10, {"type": "gold", "capacity": 10, "chunk": 5}, 5.0, Vector2(-2, 3), Color(0.3, 0.8, 1.0))
	_add_collector(11, {"type": "gold", "capacity": 6, "chunk": 2}, 4.0, Vector2(0, 3), Color(0.5, 0.6, 1.0))
	_add_collector(12, {"type": "wood", "capacity": 8, "chunk": 4}, 3.0, Vector2(2, 3), Color(0.6, 1.0, 0.6))
	harvest = HarvestModel.new()
	harvest.configure(economy, host, policy)
	harvest.harvest_event.connect(_on_harvest_event)
	tasks = TaskSchedulerModel.new()
	tasks.register_handler(KIND, harvest)
	tasks.task_event.connect(_on_task_event)
	tasks.add_owners(PackedInt64Array(collectors))
	# The first gold collector is sent to a mine; the others let the policy choose.
	start(collectors[0], mines[0])
	start(collectors[1], -1)
	start(collectors[2], -1)
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_refresh()


func _process(delta: float) -> void:
	if not autoplay:
		return
	_acc += delta
	while _acc >= STEP:
		_acc -= STEP
		step()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and event is InputEventKey:
		match (event as InputEventKey).keycode:
			KEY_1:
				if task_of.get(collectors[0], 0) != 0:
					stop(collectors[0])
				else:
					start(collectors[0], -1)
			KEY_2:
				reassign(collectors[1], mines[1])


## One fixed step: the game's movement, then the scheduler (which runs every harvest task once).
func step() -> void:
	tick += 1
	host.advance(STEP)
	tasks.step(tick, STEP)
	_refresh()


## Gives the collector a harvest task on `node` (-1: the policy chooses). Returns the task ID.
func start(collector: int, node: int) -> int:
	var task: int = tasks.submit(KIND, node, 0, node, collector, false)
	task_of[collector] = task
	return task


## Cancels the collector's task. Its load stays with it; the next task delivers it first.
func stop(collector: int) -> void:
	if task_of.get(collector, 0) != 0:
		tasks.cancel(task_of[collector], "player_order")


## Reassignment: cancel the current task and start one on `node`, keeping the load.
func reassign(collector: int, node: int) -> int:
	stop(collector)
	return start(collector, node)


func stock_amount(depot: int, type: String) -> int:
	var handle: int = policy.drop_off_stock(depot, type)
	return economy.stock_amount(handle, type) if handle >= 0 else 0


func _add_node(index: int, type: String, amount: int, ground: Vector2, color: Color) -> void:
	var id := EntityId.pack(index, 1)
	economy.add_node(id, type, amount)
	mines.append(id)
	policy.nodes.append(id)
	host.positions[id] = ground
	_initial[id] = amount
	if dimension == 3:
		_markers[id] = Node3D.new() # holds the crystal model, swapped by _show_crystals
		add_child(_markers[id])
	else:
		_markers[id] = GenreDemoView.marker(dimension, self, color, 1.4)
	GenreDemoView.place(dimension, _markers[id], ground)


func _add_depot(index: int, accepts: Dictionary, ground: Vector2, color: Color) -> void:
	var id := EntityId.pack(index, 1)
	depots.append(id)
	policy.accepts[id] = accepts
	host.positions[id] = ground
	_markers[id] = GenreDemoView.marker(dimension, self, color, 2.0)
	GenreDemoView.place(dimension, _markers[id], ground)


func _add_collector(index: int, profile: Dictionary, speed: float, ground: Vector2, color: Color) -> void:
	var id := EntityId.pack(index, 1)
	collectors.append(id)
	policy.profiles[id] = profile
	host.positions[id] = ground
	host.speeds[id] = speed
	_markers[id] = GenreDemoView.marker(dimension, self, color, 0.6)


func _on_task_event(_seq: int, kind: String, task: int, _task_kind: String, owner: int, _subject: int, _state: String, _tick: int, reason: String) -> void:
	if kind in ["completed", "failed", "cancelled"] and task_of.get(owner, 0) == task:
		task_of[owner] = 0
		outcome_of[owner] = reason


func _on_harvest_event(kind: String, collector: int, _node: int, _drop_off: int, type: String, amount: int, result: String) -> void:
	if kind in ["delivered", "finished"]:
		harvest_log.append("%s %d %s %d %s" % [kind, EntityId.index_of(collector), type, amount, result])
		if harvest_log.size() > 6:
			harvest_log.pop_front()


## The crystal model a resource node shows in 3D (DemoModels.crystal_for its remaining amount); "" in 2D.
func crystal_of(node: int) -> String:
	return _crystals.get(node, "")


## 3D only: shows each resource node as a crystal deposit sized by what is left, debris when depleted.
func _show_crystals() -> void:
	for node in mines:
		var path := DemoModels.crystal_for(economy.remaining(node), _initial[node])
		if _crystals.get(node, "") == path:
			continue
		var holder: Node3D = _markers[node]
		for child in holder.get_children():
			holder.remove_child(child)
			child.queue_free()
		var model: Node3D = (load(path) as PackedScene).instantiate()
		model.scale = Vector3.ONE * CRYSTAL_SCALE
		holder.add_child(model)
		_crystals[node] = path


func _refresh() -> void:
	for collector in collectors:
		GenreDemoView.place(dimension, _markers[collector], host.positions[collector])
	if dimension == 3:
		_show_crystals()
	var lines: Array[String] = ["1: cancel/restart collector 10   2: reassign collector 11 to mine 2"]
	for node in mines:
		lines.append("node %d: %d left" % [EntityId.index_of(node), economy.remaining(node)])
	lines.append("town: gold %d wood %d   shed: wood %d/20" % [
		stock_amount(depots[0], "gold"), stock_amount(depots[0], "wood"), stock_amount(depots[1], "wood")])
	for collector in collectors:
		var state: String = tasks.get_state(task_of[collector]) if task_of.get(collector, 0) != 0 else "idle (%s)" % outcome_of.get(collector, "")
		lines.append("collector %d: %s %s carries %d %s" % [EntityId.index_of(collector), state,
			harvest.get_phase(collector), harvest.get_carried(collector), harvest.get_carried_type(collector)])
	lines.append_array(harvest_log)
	_label.text = "\n".join(lines)
