extends GdUnitTestSuite
## M8-03: GDScript runs harvesting as tasks through HarvestModel registered on a TaskSchedulerModel,
## and the harvesting demo completes its loop in 2D and 3D.

const DEMO := {2: "res://demo/harvesting/harvesting_2d.tscn", 3: "res://demo/harvesting/harvesting_3d.tscn"}
const MAX_STEPS := 3000

var worker_id := EntityId.pack(10, 1)
var mine_id := EntityId.pack(1, 1)
var depot_id := EntityId.pack(20, 1)


## Arrives on the step after an order; a target in `blocked` is unreachable.
class Host extends RefCounted:
	var at := {}
	var blocked := {}

	func is_alive(_entity: int) -> bool:
		return true

	func move_to(collector: int, target: int) -> bool:
		if blocked.has(target):
			return false
		at[collector] = target
		return true

	func in_range(collector: int, target: int, _range: float) -> bool:
		return at.get(collector, -1) == target


class Policy extends RefCounted:
	var economy: RefCounted
	var mine: int
	var depot: int
	var stock := -1
	var deliveries := 2

	func select_node(_collector: int, _carried_type: String, excluded: PackedInt64Array) -> int:
		return mine if not excluded.has(mine) and economy.remaining(mine) > 0 else -1

	func resource_type(_collector: int, _node: int) -> String:
		return "gold"

	func capacity(_collector: int) -> int:
		return 10

	func collect_amount(_collector: int, _node: int) -> int:
		return 5

	func interaction_range(_collector: int, _target: int) -> float:
		return 1.0

	func select_drop_off(_collector: int, _type: String, excluded: PackedInt64Array) -> int:
		return depot if not excluded.has(depot) else -1

	func drop_off_stock(drop_off: int, _type: String) -> int:
		return stock if drop_off == depot else -1

	func should_continue(_collector: int, done: int) -> bool:
		return done < deliveries


var economy: RefCounted
var host: Host
var policy: Policy
var harvest: HarvestModel
var tasks: TaskSchedulerModel
var tick := 0


func before_test() -> void:
	economy = load("res://addons/cohors/dotnet/Economy/EconomyModule.cs").new()
	economy.add_node(mine_id, "gold", 100)
	host = Host.new()
	policy = Policy.new()
	policy.economy = economy
	policy.mine = mine_id
	policy.depot = depot_id
	policy.stock = economy.create_stock(-1)
	harvest = HarvestModel.new()
	assert_bool(harvest.configure(economy, host, policy)).is_true()
	tasks = TaskSchedulerModel.new()
	assert_bool(tasks.register_handler("harvest", harvest)).is_true()
	tasks.add_owner(worker_id)
	tick = 0


func _run(task: int) -> void:
	for i in 500:
		if not tasks.get_result(task).is_empty():
			return
		tick += 1
		tasks.step(tick, 1.0 / 30.0)


func test_task_completes_the_gather_and_deliver_loop() -> void:
	var events: Array[String] = []
	harvest.harvest_event.connect(func(kind: String, _c: int, _n: int, _d: int, _t: String, amount: int, result: String) -> void:
		events.append("%s:%d:%s" % [kind, amount, result]))
	var task := tasks.submit("harvest", mine_id, 0, mine_id, -1, false)
	_run(task)
	var result: Dictionary = tasks.get_result(task)
	assert_str(result["state"]).is_equal("completed")
	assert_int(result["owner"]).is_equal(worker_id)
	assert_int(economy.stock_amount(policy.stock, "gold")).is_equal(20)
	assert_int(economy.remaining(mine_id)).is_equal(80)
	assert_int(harvest.get_carried(worker_id)).is_equal(0)
	assert_int(harvest.get_deliveries(worker_id)).is_equal(2)
	assert_str(harvest.get_phase(worker_id)).is_equal("done")
	assert_array(events).contains(["delivered:10:", "finished:0:completed"])


func test_failure_reason_and_kept_load() -> void:
	policy.depot = -1  # no drop-off at all
	var task := tasks.submit("harvest", -1, 0, -1, -1, false)
	_run(task)
	var result: Dictionary = tasks.get_result(task)
	assert_str(result["state"]).is_equal("failed")
	assert_str(result["reason"]).is_equal("no_drop_off_available")
	assert_int(harvest.get_carried(worker_id)).is_equal(10)
	assert_str(harvest.get_carried_type(worker_id)).is_equal("gold")
	# Destroying the collector is the game's call: forget() hands the load over, nothing is refunded.
	var handed: Dictionary = harvest.forget(worker_id)
	assert_str(handed["type"]).is_equal("gold")
	assert_int(handed["amount"]).is_equal(10)
	assert_int(economy.remaining(mine_id)).is_equal(90)
	assert_int(harvest.get_carried(worker_id)).is_equal(0)


func test_unreachable_node_fails_the_task() -> void:
	host.blocked[mine_id] = true
	var task := tasks.submit("harvest", mine_id, 0, mine_id, -1, false)
	_run(task)
	assert_str(tasks.get_result(task)["reason"]).is_equal("node_unreachable")


func test_configure_rejects_incomplete_objects() -> void:
	var model := HarvestModel.new()
	assert_bool(model.configure(economy, RefCounted.new(), policy)).is_false()
	assert_bool(model.configure(RefCounted.new(), host, policy)).is_false()
	assert_bool(model.is_configured()).is_false()


func test_demo_collectors_fill_the_stocks_and_finish(dimension: int, _name: String, test_parameters := [[2, "2d"], [3, "3d"]]) -> void:
	var demo: Node = (load(DEMO[dimension]) as PackedScene).instantiate()
	demo.autoplay = false
	add_child(demo)
	auto_free(demo)
	var total := 0
	for node in demo.mines:
		total += demo.economy.remaining(node)
	var steps := 0
	while steps < MAX_STEPS and demo.collectors.any(func(c: int) -> bool: return demo.task_of[c] != 0):
		demo.step()
		steps += 1
	for collector in demo.collectors:
		assert_int(demo.task_of[collector]).is_equal(0)
		assert_str(demo.outcome_of[collector]).is_equal("no_node_available")
		assert_int(demo.harvest.get_carried(collector)).is_equal(0)
	# Everything left the nodes and reached a stock; the shed took only wood, up to its capacity.
	var stocked: int = demo.stock_amount(demo.depots[0], "gold") + demo.stock_amount(demo.depots[0], "wood") \
		+ demo.stock_amount(demo.depots[1], "wood")
	assert_int(stocked).is_equal(total)
	assert_int(demo.stock_amount(demo.depots[1], "wood")).is_equal(20)
	assert_int(demo.stock_amount(demo.depots[1], "gold")).is_equal(0)


func test_demo_cancel_and_reassign_keep_the_accounting() -> void:
	var demo: Node = (load(DEMO[2]) as PackedScene).instantiate()
	demo.autoplay = false
	add_child(demo)
	auto_free(demo)
	var first: int = demo.collectors[0]
	var second: int = demo.collectors[1]
	var steps := 0
	while steps < MAX_STEPS and demo.harvest.get_carried(first) == 0:
		demo.step()
		steps += 1
	var held: int = demo.harvest.get_carried(first)
	assert_int(held).is_greater(0)
	demo.stop(first)
	demo.reassign(second, demo.mines[1])
	demo.step()
	assert_int(demo.task_of[first]).is_equal(0)
	assert_str(demo.outcome_of[first]).is_equal("player_order")
	assert_int(demo.harvest.get_carried(first)).is_equal(held)
	demo.start(first, -1)
	while steps < MAX_STEPS and demo.collectors.any(func(c: int) -> bool: return demo.task_of[c] != 0):
		demo.step()
		steps += 1
	var stocked: int = demo.stock_amount(demo.depots[0], "gold") + demo.stock_amount(demo.depots[0], "wood") \
		+ demo.stock_amount(demo.depots[1], "wood")
	assert_int(stocked).is_equal(150)
