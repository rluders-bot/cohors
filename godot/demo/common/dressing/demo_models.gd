class_name DemoModels
extends RefCounted
## Paths of the CC0 demo model kit (`demo/common/assets/models/`, see its README) and small helpers
## that turn them into unit and resource visuals for the 3D demos. Demo content only: nothing in
## `addons/cohors` may use it. Scenes are loaded on demand, so referencing this class loads no model.

const ROOT := "res://demo/common/assets/models/"

const INFANTRY := ROOT + "units/infantry.glb"
## Height of `infantry.glb` in metres (README); unit visuals are scaled from it.
const INFANTRY_HEIGHT := 1.8

const BARREL := ROOT + "environment/barrel.glb"
const BARRIER := ROOT + "environment/barrier.glb"
const BOULDER_CLUSTER := ROOT + "environment/boulder_cluster.glb"
const CRATE := ROOT + "environment/crate.glb"
const CRIMSON_SCRUB := ROOT + "environment/crimson_scrub.glb"
const CRYSTAL_DEBRIS := ROOT + "environment/crystal_debris.glb"
const CRYSTAL_LARGE := ROOT + "environment/crystal_large.glb"
const CRYSTAL_MEDIUM := ROOT + "environment/crystal_medium.glb"
const CRYSTAL_SMALL := ROOT + "environment/crystal_small.glb"
const DEAD_TREE := ROOT + "environment/dead_tree.glb"
const DEBRIS := ROOT + "environment/debris.glb"
const DRY_BUSH := ROOT + "environment/dry_bush.glb"
const FALLEN_LOG := ROOT + "environment/fallen_log.glb"
const FENCE := ROOT + "environment/fence.glb"
const GRASS := ROOT + "environment/grass.glb"
const ROCK_FORMATION := ROOT + "environment/rock_formation.glb"
const ROCK_MEDIUM := ROOT + "environment/rock_medium.glb"
const ROCK_SMALL := ROOT + "environment/rock_small.glb"
const WATCHTOWER := ROOT + "environment/watchtower.glb"
const WRECKAGE := ROOT + "environment/wreckage.glb"
const WRECK_VEHICLE := ROOT + "environment/wreck_vehicle.glb"

## Prop sets for DemoDressing3D.
const ROCKS: Array[String] = [ROCK_SMALL, ROCK_MEDIUM, BOULDER_CLUSTER]
const VEGETATION: Array[String] = [GRASS, DRY_BUSH, CRIMSON_SCRUB, DEAD_TREE, FALLEN_LOG]
const WRECKS: Array[String] = [WRECKAGE, WRECK_VEHICLE, DEBRIS, BARREL, CRATE]

## Crystal deposit stages, fullest first; `crystal_for` picks one by remaining amount.
const CRYSTAL_STAGES: Array[String] = [CRYSTAL_LARGE, CRYSTAL_MEDIUM, CRYSTAL_SMALL]

## Meta key on a unit visual built by `unit_visual`.
const UNIT_MODEL := &"demo_unit_model"


## The packed scenes of `paths`, loaded in order.
static func scenes(paths: Array) -> Array[PackedScene]:
	var out: Array[PackedScene] = []
	for path: String in paths:
		out.append(load(path) as PackedScene)
	return out


## `infantry.glb` scaled to `height` metres (the unit's collider or old capsule), feet on the origin,
## facing -Z like the entity it is added to.
static func unit_visual(height: float) -> Node3D:
	var model: Node3D = (load(INFANTRY) as PackedScene).instantiate()
	model.name = "Model"
	model.scale = Vector3.ONE * (height / INFANTRY_HEIGHT)
	model.set_meta(UNIT_MODEL, true)
	return model


## The crystal model for a resource node with `remaining` of `initial`: large above two thirds, medium
## above one third, small while anything is left, debris when depleted.
static func crystal_for(remaining: int, initial: int) -> String:
	if remaining <= 0 or initial <= 0:
		return CRYSTAL_DEBRIS
	var share := float(remaining) / float(initial)
	if share > 2.0 / 3.0:
		return CRYSTAL_STAGES[0]
	if share > 1.0 / 3.0:
		return CRYSTAL_STAGES[1]
	return CRYSTAL_STAGES[2]
