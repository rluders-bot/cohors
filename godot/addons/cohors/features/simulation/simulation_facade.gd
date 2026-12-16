class_name SimulationFacade
extends Node
## GDScript facade over the C# SimulationDriver (C-12, M4-01). It owns one driver node, steps the
## world at a fixed 30 Hz (capped catch-up, see FixedStepAccumulator), and talks to it in packed
## arrays only: one call per batch, never per entity. 3D callers pass (x, z) as Vector2.
##
## Commands submitted now are applied by the next step, never mid-step.

const DRIVER_SCRIPT := "res://addons/cohors/dotnet/Simulation/Hosting/SimulationDriver.cs"

## The driver node (a SimulationDriver); created in _init.
var driver: Node


func _init() -> void:
	driver = load(DRIVER_SCRIPT).new()
	driver.name = "SimulationDriver"
	add_child(driver)


## Binds a MovementProfile as the steering configuration; call before create_units.
func prepare(profile: Resource) -> bool:
	return driver.prepare(profile)


## Creates one unit per position; returns their packed EntityIds in the same order.
func create_units(positions: PackedVector2Array) -> PackedInt64Array:
	return driver.create_units(positions)


## One move order per id; ids and targets must have the same size.
func submit_moves(ids: PackedInt64Array, targets: PackedVector2Array) -> bool:
	return driver.submit_moves(ids, targets)


func submit_stops(ids: PackedInt64Array) -> void:
	driver.submit_stops(ids)


## Runs one fixed step now (tests and tools); in a scene the driver steps itself from frame time.
func step_once() -> void:
	driver.step_once()


## A SimulationSnapshotHandle: get_tick, get_count, get_ids, get_positions, get_velocities.
func get_snapshot() -> RefCounted:
	return driver.get_snapshot()


func get_tick() -> int:
	return driver.get_tick()


## Steps dropped by the catch-up cap since start; non-zero means the simulation fell behind real time.
func get_total_dropped_steps() -> int:
	return driver.get_total_dropped_steps()
