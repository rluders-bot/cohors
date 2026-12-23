class_name TargetLayers
## Target layers (#338), the GDScript side of the C# TargetLayer / TargetLayerMask: which kind of target an
## entity is (a layer id) and which kinds a weapon or ability may engage (a mask of layer bits).
##
## Layer ids are stable: ground 0, water 1, air 2, structure 3; 4-7 are reserved for the framework and
## FIRST_GAME_LAYER (8) to 31 belong to the game. A mask has bit `1 << id` for each layer it accepts;
## ALL is the default of every weapon, so content without a mask keeps hitting everything.
##
## The layer of an entity (`of`): its `get_target_layer()` when it has one, otherwise ground.
## UnitEntity and UnitEntity2D map their NavigationProfile.domain with `from_domain` (ground, water and
## air map to the layer of the same name, no profile is ground, any other domain is ground);
## BuildingEntity is STRUCTURE. A game overrides `get_target_layer()` for anything else.

const GROUND := 0
const WATER := 1
const AIR := 2
const STRUCTURE := 3
## The first layer id a game may use for its own layers (up to 31).
const FIRST_GAME_LAYER := 8

const MASK_GROUND := 1 << GROUND
const MASK_WATER := 1 << WATER
const MASK_AIR := 1 << AIR
const MASK_STRUCTURE := 1 << STRUCTURE
## Every layer (the low 32 bits); the default mask.
const ALL := 0xFFFFFFFF


## The mask bit of layer `id` (0 for an id outside 0-31).
static func mask_of(id: int) -> int:
	return 1 << id if id >= 0 and id < 32 else 0


## True when layer `id` is in `mask`.
static func accepts(mask: int, id: int) -> bool:
	return (mask & mask_of(id)) != 0


## The layer of a movement domain id (MovementDomain.id): ground, water and air map to their layer,
## anything else is ground.
static func from_domain(domain: StringName) -> int:
	match domain:
		&"water":
			return WATER
		&"air":
			return AIR
		_:
			return GROUND


## The layer id of `entity`: its `get_target_layer()`, or ground when it has none.
static func of(entity: Object) -> int:
	if entity != null and is_instance_valid(entity) and entity.has_method(&"get_target_layer"):
		return entity.get_target_layer()
	return GROUND
