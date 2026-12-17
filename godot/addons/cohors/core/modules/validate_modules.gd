extends SceneTree
## Headless module validation (M1-05). Checks the built-in module specs plus any ModuleSpec resources
## passed after `--` through CohorsValidation (the editor's code, M7-01), prints every problem, and
## exits 1 when any is an error. For every supported Resource use editor/validate_project.gd.
##
##   godot --headless --path godot --script res://addons/cohors/core/modules/validate_modules.gd -- [res://my_module.tres ...]


func _initialize() -> void:
	var paths := PackedStringArray(OS.get_cmdline_user_args())
	var specs: Array = BuiltinModules.specs()
	var results := CohorsValidation.validate_paths(paths, specs)
	for result in results:
		print(CohorsValidation.format(result))
	var failed := CohorsValidation.has_errors(results)
	print("validate_modules: %d modules, %d problems -> %s" % [specs.size() + paths.size(), results.size(), "FAILED" if failed else "ok"])
	quit(1 if failed else 0)
