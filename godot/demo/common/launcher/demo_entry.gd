class_name DemoEntry
extends Resource
## One row of the demo launcher (M0-11): a technical feature scene with its 2D and 3D variants.
## Each demo folder holds its own entry as `demo/<feature>/demo_entry.tres`; the launcher discovers
## it (DemoCatalog.discover), so adding a demo touches only files inside its own folder.

@export var title := ""
@export_multiline var description := ""
## Launcher position: entries sort by order, then title. Existing demos use steps of 10.
@export var order := 0
@export_file("*.tscn") var scene_2d := ""
@export_file("*.tscn") var scene_3d := ""


func scenes() -> PackedStringArray:
	var result: PackedStringArray = []
	for path in [scene_2d, scene_3d]:
		if not path.is_empty():
			result.append(path)
	return result
