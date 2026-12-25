extends SceneTree
## Headless Cohors validation (C-21, M7-01): the same CohorsValidation the editor shows. Loads the
## built-in module specs and every supported Resource (ModuleSpec, NavigationProfile, FormationLayout,
## MovementProfile, Catalog) under res:// (or the res:// paths given after `--`), prints the module graph and
## every problem, and exits 1 when any is an error. Never instantiates a scene.
##
##   godot --headless --path godot --script res://addons/cohors/editor/validate_project.gd -- [res://a.tres ...]


func _initialize() -> void:
	var paths := PackedStringArray(OS.get_cmdline_user_args())
	if paths.is_empty():
		paths = CohorsValidation.find_resource_paths()
	var specs: Array = BuiltinModules.specs()
	var results := CohorsValidation.validate_paths(paths, specs)
	for path in paths:
		var spec := load(path) as ModuleSpec
		if spec != null:
			specs.append(spec)
	print(ModuleGraphModel.to_text(specs, false))
	for result in results:
		print(CohorsValidation.format(result))
	var failed := CohorsValidation.has_errors(results)
	print("validate_project: %d resources, %d problems -> %s" % [paths.size(), results.size(), "FAILED" if failed else "ok"])
	quit(1 if failed else 0)

