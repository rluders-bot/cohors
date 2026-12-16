class_name CommandQueue
extends RefCounted
## A per-team, ordered command queue (C-06, M1-09). Commands leave in enqueue order. A full queue
## refuses new commands (enqueue returns false) so the caller can report it; nothing is dropped
## silently.
##
## A batch (enqueue_batch) is several commands from one player order, such as the per-slot MOVEs of a
## formation order (M3-07). It takes one place of `capacity` whatever its size, so a large group order
## never fills the queue; each command in it keeps its own sequence and is validated on its own.

var team: int
## The number of entries (single commands or batches) the queue holds.
var capacity: int

## Entries in order; each one is an Array[Command] (a single command is a batch of one).
var _entries: Array[Array] = []
var _next_sequence := 0


func _init(queue_team: int = 0, queue_capacity: int = 64) -> void:
	team = queue_team
	capacity = queue_capacity


## Appends `command` and stamps its sequence. Returns false when the queue is full.
func enqueue(command: Command) -> bool:
	return enqueue_batch([command] as Array[Command])


## Appends `commands` as one entry and stamps each with its own sequence, in order. Returns false
## (and queues none of them) when the queue is full or `commands` is empty.
func enqueue_batch(commands: Array[Command]) -> bool:
	if commands.is_empty() or _entries.size() >= capacity:
		return false
	for command in commands:
		command.sequence = _next_sequence
		_next_sequence += 1
	_entries.append(commands.duplicate())
	return true


## The first queued command, or null.
func peek() -> Command:
	return _entries[0][0] if not _entries.is_empty() else null


## The number of entries, which is what `capacity` limits.
func size() -> int:
	return _entries.size()


## The number of queued commands, counting each command of a batch.
func command_count() -> int:
	var count := 0
	for entry in _entries:
		count += entry.size()
	return count


func is_empty() -> bool:
	return _entries.is_empty()


func clear() -> void:
	_entries.clear()


## Every recipient ID of the queued commands, in queue order (duplicates kept), so a caller can
## prefetch them from the simulation in one call before drain_valid().
func pending_recipients() -> Array[int]:
	var ids: Array[int] = []
	for entry in _entries:
		for command: Command in entry:
			ids.append_array(command.recipients)
	return ids


## Removes every queued command in order and returns those the validator accepts. Each rejected
## command is passed to `on_rejected(command, reason)` when given. A batch is validated per command.
func drain_valid(validator: CommandValidator, world: EntityRegistryView, on_rejected := Callable()) -> Array[Command]:
	var accepted: Array[Command] = []
	var pending := _entries
	_entries = []
	for entry in pending:
		for command: Command in entry:
			var reason := validator.validate(command, world)
			if reason.is_empty():
				accepted.append(command)
			elif on_rejected.is_valid():
				on_rejected.call(command, reason)
	return accepted
