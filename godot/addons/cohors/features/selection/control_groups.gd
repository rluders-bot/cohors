class_name ControlGroups
extends RefCounted
## Control groups (#310): ten saved selections, keyed by digit 0–9, each an ordered list of EntityIds.
## `SelectionManager` owns one and binds the keys to it; it can also be used on its own.
##
## Membership is decided by `member_filter` (`func(ids: Array[int]) -> Array[int]`, called once per
## use with the whole list): the owner returns the IDs that are live entities of its team (units and
## buildings alike). Saving keeps only members, without duplicates.
## Groups are pruned on use: every read (`members`, `recall`, `digits`) first drops the IDs that are
## no longer members, so a despawned or converted entity leaves its groups without any event wiring,
## for Node entities and simulated units alike. A group left empty is erased. An owner that learns of a
## death or a conversion can also call `remove(id)` at once, so `group_changed` fires without a read.

## Emitted when the stored group for `digit` changes: saved, cleared, pruned, or a member removed.
signal group_changed(digit: int)

const DIGIT_COUNT := 10

## `func(ids: Array[int]) -> Array[int]`: the IDs among `ids` that may be (and stay) in a group, in
## any order. Unset keeps every ID.
var member_filter: Callable

## digit -> Array[int], insertion-ordered.
var _groups := {}


func _init(filter: Callable = Callable()) -> void:
	member_filter = filter


static func is_valid_digit(digit: int) -> bool:
	return digit >= 0 and digit < DIGIT_COUNT


## Saves `ids` as group `digit`, keeping members only, in order, without duplicates. An empty `ids`
## clears the group. Returns false, leaving the group unchanged, for an invalid digit or when `ids`
## is not empty but holds no member (for example only enemy units).
func save(digit: int, ids: Array[int]) -> bool:
	if not is_valid_digit(digit):
		return false
	var kept := _filter(ids)
	if kept.is_empty():
		if not ids.is_empty():
			return false
		clear(digit)
		return true
	if _groups.get(digit, [] as Array[int]) == kept:
		return true
	_groups[digit] = kept
	group_changed.emit(digit)
	return true


## The group's live members, in saved order, for selecting them. Prunes the stored group first.
func recall(digit: int) -> Array[int]:
	return members(digit)


## The group's live members, in saved order (a copy). Prunes the stored group first.
func members(digit: int) -> Array[int]:
	if not is_valid_digit(digit):
		return [] as Array[int]
	_prune(digit)
	var ids: Array[int] = []
	ids.assign(_groups.get(digit, []))
	return ids


## The number of the group's live members. Prunes the stored group first.
func count(digit: int) -> int:
	return members(digit).size()


## The group as stored, without pruning (a copy): for an owner that watches its members.
func stored(digit: int) -> Array[int]:
	var ids: Array[int] = []
	ids.assign(_groups.get(digit, []))
	return ids


## Removes `id` from every group that holds it, emitting `group_changed` once per group changed; a group
## left empty is erased. Returns true when any group changed.
func remove(id: int) -> bool:
	var changed: Array[int] = []
	for digit in DIGIT_COUNT:
		if not _groups.has(digit):
			continue
		var stored_ids: Array[int] = _groups[digit]
		if not stored_ids.has(id):
			continue
		var kept: Array[int] = stored_ids.duplicate()
		kept.erase(id)
		if kept.is_empty():
			_groups.erase(digit)
		else:
			_groups[digit] = kept
		changed.append(digit)
	for digit in changed:
		group_changed.emit(digit)
	return not changed.is_empty()


## Erases group `digit`.
func clear(digit: int) -> void:
	if _groups.erase(digit):
		group_changed.emit(digit)


## The digits that hold a non-empty group, ascending.
func digits() -> Array[int]:
	var result: Array[int] = []
	for digit in DIGIT_COUNT:
		_prune(digit)
		if _groups.has(digit):
			result.append(digit)
	return result


func _prune(digit: int) -> void:
	if not _groups.has(digit):
		return
	var stored: Array[int] = _groups[digit]
	var kept := _filter(stored)
	if kept == stored:
		return
	if kept.is_empty():
		_groups.erase(digit)
	else:
		_groups[digit] = kept
	group_changed.emit(digit)


func _filter(ids: Array[int]) -> Array[int]:
	var kept: Array[int] = []
	if ids.is_empty():
		return kept
	# id -> true while it may still be added; erased once added, which drops duplicates.
	var allowed := {}
	var passed: Array = member_filter.call(ids) if member_filter.is_valid() else ids
	for id in passed:
		allowed[id] = true
	for id in ids:
		if allowed.erase(id):
			kept.append(id)
	return kept
