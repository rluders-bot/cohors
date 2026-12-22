extends SceneTree
## Runs inside an exported pack (#300): the launcher's demo discovery must find every entry and scene
## even though the export converts demo_entry.tres to remapped binary resources.
## Usage: godot --headless --main-pack <game.pck> -s check-exported-demos.gd -- <expected_entry_count>


func _init() -> void:
	var expected := int(OS.get_cmdline_user_args()[0]) if not OS.get_cmdline_user_args().is_empty() else -1
	var entries := DemoCatalog.discover()
	var failures := 0
	if entries.size() != expected:
		printerr("expected %d demo entries in the pack, found %d" % [expected, entries.size()])
		failures += 1
	for entry in entries:
		print("%d %s" % [entry.order, entry.title])
		for path in entry.scenes():
			if not ResourceLoader.exists(path):
				printerr("%s: scene %s is not in the pack" % [entry.title, path])
				failures += 1
	quit(1 if failures > 0 else 0)
