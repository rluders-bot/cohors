class_name DemoCatalog
extends RefCounted
## Discovers the demo feature scenes shown by the launcher (M0-11): one `demo_entry.tres` per
## `demo/<feature>/` folder, no shared list.

const ROOT := "res://demo/"
const ENTRY_FILE := "demo_entry.tres"


## Every `<root><folder>/demo_entry.tres`, sorted by order, then title.
## ResourceLoader.list_directory and ResourceLoader.exists also see exported (remapped) resources.
static func discover(root := ROOT) -> Array[DemoEntry]:
	var entries: Array[DemoEntry] = []
	for name in ResourceLoader.list_directory(root):
		if not name.ends_with("/"):
			continue
		var path := root.path_join(name).path_join(ENTRY_FILE)
		if not ResourceLoader.exists(path):
			continue
		var entry := load(path) as DemoEntry
		if entry == null:
			push_error("DemoCatalog: %s is not a DemoEntry" % path)
			continue
		entries.append(entry)
	entries.sort_custom(_before)
	return entries


## Every scene path of the entries, 2D before 3D, in entry order.
static func all_scenes(entries: Array[DemoEntry]) -> PackedStringArray:
	var result: PackedStringArray = []
	for entry in entries:
		result.append_array(entry.scenes())
	return result


static func _before(a: DemoEntry, b: DemoEntry) -> bool:
	if a.order != b.order:
		return a.order < b.order
	return a.title.naturalnocasecmp_to(b.title) < 0
