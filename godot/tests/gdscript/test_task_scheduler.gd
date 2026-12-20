extends GdUnitTestSuite
## M8-01: the GDScript face of the task scheduler (C-19). Lifecycle, ordering and exclusivity are covered
## in C# (TaskSchedulerTest); here a game-defined task kind and provider run through the facade.

const MODEL_SCRIPT := "res://addons/cohors/dotnet/Tasks/TaskSchedulerModel.cs"
const STEP := 1.0 / 30.0

var model: RefCounted
var events: Array[String] = []
var tick := 0


## A custom task kind: runs for `payload` ticks, then completes.
class Countdown extends RefCounted:
	var allowed: Array[int] = []
	var ended: Array[String] = []

	func is_eligible(owner: int, _task: int, _payload: int, _subject: int) -> bool:
		return allowed.is_empty() or allowed.has(owner)

	func update(_task: int, _owner: int, payload: int, _tick: int, ticks_running: int, _resumed: bool) -> Variant:
		if payload < 0:
			return "negative_duration"
		return 1 if ticks_running + 1 >= payload else 0

	func on_ended(task: int, _owner: int, state: String, reason: String) -> void:
		ended.append("%d:%s:%s" % [task, state, reason])


class Board extends RefCounted:
	var work: Array = []

	func publish(_tick: int) -> Array:
		return work


func before_test() -> void:
	events.clear()
	tick = 0
	model = load(MODEL_SCRIPT).new()
	model.task_event.connect(func(_seq: int, kind: String, _task: int, _tk: String, _o: int, _s: int, _st: String, _t: int, _r: String) -> void: events.append(kind))


func _submit(kind: String, payload: int) -> int:
	return model.submit(kind, payload, 0, -1, -1, false)


func _step(n: int = 1) -> void:
	for i in n:
		tick += 1
		model.step(tick, STEP)


func test_custom_task_runs_over_ticks_and_reports_its_result() -> void:
	var handler := Countdown.new()
	assert_bool(model.register_handler("count", handler)).is_true()
	var worker := EntityId.pack(1, 1)
	model.add_owner(worker)
	var task: int = _submit("count", 3)
	assert_str(model.get_state(task)).is_equal("")
	_step()
	assert_str(model.get_state(task)).is_equal("running")
	assert_int(model.active_task_of(worker)).is_equal(task)
	_step(2)
	assert_str(model.get_state(task)).is_equal("completed")
	var result: Dictionary = model.get_result(task)
	assert_str(result["state"]).is_equal("completed")
	assert_int(result["owner"]).is_equal(worker)
	assert_array(events).is_equal(["created", "assigned", "started", "completed"])
	assert_array(handler.ended).is_equal(["%d:completed:completed" % task])


func test_handler_failure_reason_and_unknown_kind() -> void:
	model.register_handler("count", Countdown.new())
	model.add_owner(EntityId.pack(1, 1))
	var bad: int = _submit("count", -1)
	var unknown: int = _submit("nothing", 0)
	_step()
	assert_str(model.get_result(bad)["reason"]).is_equal("negative_duration")
	assert_str(model.get_result(bad)["state"]).is_equal("failed")
	assert_str(model.get_result(unknown)["reason"]).is_equal("unknown_kind")


func test_two_workers_cannot_claim_the_same_task_and_eligibility_applies() -> void:
	var handler := Countdown.new()
	var a := EntityId.pack(1, 1)
	var b := EntityId.pack(2, 1)
	handler.allowed = [b]
	model.register_handler("count", handler)
	model.add_owners(PackedInt64Array([a, b]))
	var task: int = _submit("count", 5)
	_step()
	assert_int(model.active_task_of(b)).is_equal(task)
	assert_int(model.active_task_of(a)).is_equal(0)


func test_provider_publishes_work_and_cancel_is_terminal() -> void:
	model.register_handler("count", Countdown.new())
	var board := Board.new()
	board.work = [{"key": 1, "kind": "count", "payload": 50, "priority": 2}]
	model.add_provider(board)
	var worker := EntityId.pack(1, 1)
	model.add_owner(worker)
	_step(2)
	var task: int = model.active_task_of(worker)
	assert_int(task).is_not_equal(0)
	model.cancel(task, "player_cancel")
	_step()
	assert_str(model.get_result(task)["state"]).is_equal("cancelled")
	assert_str(model.get_result(task)["reason"]).is_equal("player_cancel")


func test_suspend_and_resume() -> void:
	model.register_handler("count", Countdown.new())
	model.add_owner(EntityId.pack(1, 1))
	var task: int = _submit("count", 50)
	_step(2)
	model.suspend(task, "urgent")
	_step()
	assert_str(model.get_state(task)).is_equal("suspended")
	model.resume(task)
	_step()
	assert_str(model.get_state(task)).is_equal("running")
