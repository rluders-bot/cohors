@tool
class_name MovementProfile
extends Resource
## MovementProfile (C-09, M3-01): the steering configuration as data. Save it as a .tres and bind it to
## a movement backend (addons/cohors/dotnet/Movement/MovementBackend.cs) with prepare(). Lengths are
## world units (metres in 3D, pixels in 2D), speeds units per second, acceleration units per second
## squared. The defaults are 3D scale; a 2D profile scales them to pixels. get_warnings() lists
## impossible settings; nothing here crashes.

## Every configuration property, in SteeringConfig order; the last six must not be negative.
const FIELDS: Array[String] = [
	"max_speed", "max_acceleration", "arrival_radius", "arrival_tolerance", "waypoint_tolerance", "agent_radius",
	"separation_radius", "separation_weight", "avoidance_lookahead", "avoidance_weight",
]

## Speed cap for the desired velocity and the integrated velocity.
@export var max_speed := 5.0:
	set(value):
		max_speed = value
		emit_changed()
## Largest velocity change per second in the integration step.
@export var max_acceleration := 20.0:
	set(value):
		max_acceleration = value
		emit_changed()
## Arrive slows down linearly inside this distance of the final point.
@export var arrival_radius := 2.0:
	set(value):
		arrival_radius = value
		emit_changed()
## Arrive stops (desired velocity zero) within this distance of the final point.
@export var arrival_tolerance := 0.1:
	set(value):
		arrival_tolerance = value
		emit_changed()
## A path cursor moves past an intermediate point within this distance.
@export var waypoint_tolerance := 0.5:
	set(value):
		waypoint_tolerance = value
		emit_changed()
## The agent's own radius, added to obstacle radii by avoidance.
@export var agent_radius := 0.5:
	set(value):
		agent_radius = value
		emit_changed()
## Neighbours closer than this push the agent away; 0 disables separation.
@export var separation_radius := 1.5:
	set(value):
		separation_radius = value
		emit_changed()
@export var separation_weight := 1.0:
	set(value):
		separation_weight = value
		emit_changed()
## How far ahead avoidance looks for a blocking obstacle (beyond the combined radius).
@export var avoidance_lookahead := 3.0:
	set(value):
		avoidance_lookahead = value
		emit_changed()
@export var avoidance_weight := 1.0:
	set(value):
		avoidance_weight = value
		emit_changed()


## Every impossible or contradictory setting, as readable messages; empty when the profile is usable.
## A NaN or infinite value is reported once as not finite (as SteeringConfig.Validate() does in C#).
func get_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	for property: String in FIELDS:
		var value: float = get(property)
		if not is_finite(value):
			warnings.append("%s must be a finite number (is %s)" % [property, value])
	if is_finite(max_speed) and max_speed <= 0.0:
		warnings.append("max_speed must be greater than 0 (is %s)" % max_speed)
	if is_finite(max_acceleration) and max_acceleration <= 0.0:
		warnings.append("max_acceleration must be greater than 0 (is %s)" % max_acceleration)
	if is_finite(arrival_tolerance) and arrival_tolerance < 0.0:
		warnings.append("arrival_tolerance must not be negative (is %s)" % arrival_tolerance)
	if is_finite(arrival_radius) and is_finite(arrival_tolerance) and arrival_radius < arrival_tolerance:
		warnings.append("arrival_radius (%s) must be at least arrival_tolerance (%s)" % [arrival_radius, arrival_tolerance])
	for property: String in FIELDS.slice(4):
		var value: float = get(property)
		if is_finite(value) and value < 0.0:
			warnings.append("%s must not be negative (is %s)" % [property, value])
	return warnings


func is_valid() -> bool:
	return get_warnings().is_empty()
