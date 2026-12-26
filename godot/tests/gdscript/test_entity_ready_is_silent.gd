extends GdUnitTestSuite
## #443: adding an entity to the tree prints nothing. A Logger installed with OS.add_logger sees every
## print, print_debug and print_rich the engine emits while the entities enter the tree.

class PrintCollector extends Logger:
	var messages: PackedStringArray = []

	func _log_message(message: String, error: bool) -> void:
		if not error:
			messages.append(message)


var world: Node3D
var collector: PrintCollector


func before_test() -> void:
	world = Node3D.new()
	world.add_child(EntityRegistry.new())
	add_child(world)
	collector = PrintCollector.new()


func after_test() -> void:
	OS.remove_logger(collector)
	if world.is_inside_tree():
		remove_child(world)
	world.free()


func test_adding_a_unit_and_a_building_prints_nothing() -> void:
	var unit := UnitEntity.new()
	var building := BuildingEntity.new()
	OS.add_logger(collector)
	world.add_child(unit)
	world.add_child(building)
	OS.remove_logger(collector)
	assert_bool(unit.is_node_ready() and building.is_node_ready()).is_true()
	assert_array(collector.messages).override_failure_message(
		"entities printed on ready: %s" % " | ".join(collector.messages)).is_empty()


func test_the_collector_sees_prints() -> void:
	OS.add_logger(collector)
	print("collector probe")
	OS.remove_logger(collector)
	assert_bool("collector probe" in "".join(collector.messages)).is_true()
