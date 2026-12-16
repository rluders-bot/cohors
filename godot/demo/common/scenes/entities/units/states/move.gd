extends State
## Demo move state: snaps the ordered point onto the navigation map and hands it to the unit's
## movement (UnitEntity.move, M3-02). Back to idle when the order finishes or fails. Movement itself is
## the unit's; this state only starts and observes it (M3-08 removes the duplication).

@export var speed : float = 20
@export var acceleration : float = 10

var target_position: Vector3
var body: UnitEntity

func _ready() -> void:
	body = get_root_node()
	body.movement_finished.connect(_on_movement_ended)
	body.movement_failed.connect(_on_movement_ended.unbind(1))

# Data is of type MoveData
func enter(data: StateData = null) -> void:
	if data is not MoveData:
		push_error("Expected MoveData but received %s" % data.get_class() if data else "null")
		return

	target_position = data.target_position

	var navmap = body.get_world_3d().get_navigation_map()
	var closest_point = NavigationServer3D.map_get_closest_point(navmap, target_position)
	body.move(closest_point)

	print_debug("Entering %s State to position: " % self.name, closest_point)

func exit(data: StateData = null) -> void:
	print_debug("Exiting %s State" % self.name)

func physics_update(delta: float) -> void:
	# Movement is stepped by the world's MovementSystem.
	pass

func update(delta: float) -> void:
	pass

func _on_movement_ended() -> void:
	if get_state_machine().current_state == self:
		state_transitioned.emit(self, "idle")
