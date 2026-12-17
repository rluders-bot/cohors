@tool
class_name ModuleGraphModel
extends RefCounted
## The read-only module graph (M7-01): per module, its inputs, outputs, dependencies, and backends,
## plus the problems from CohorsValidation. No UI here, so tests and the headless command can print it.


## One row per spec, sorted by id: {id, display_name, enabled, inputs, outputs, dependencies, backends,
## backend, missing (dependencies that are not in `specs`)}. Null and id-less specs are skipped
## (validate_module_specs reports them).
static func rows(specs: Array) -> Array[Dictionary]:
	var ids := {}
	for spec: ModuleSpec in specs:
		if spec != null and not spec.id.is_empty():
			ids[spec.id] = true
	var result: Array[Dictionary] = []
	var seen := {}
	for spec: ModuleSpec in specs:
		if spec == null or spec.id.is_empty() or seen.has(spec.id):
			continue
		seen[spec.id] = true
		var missing: Array[StringName] = []
		for dep in spec.dependencies:
			if not ids.has(dep):
				missing.append(dep)
		result.append({
			"id": spec.id, "display_name": spec.display_name, "enabled": spec.enabled,
			"inputs": spec.inputs.duplicate(), "outputs": spec.outputs.duplicate(),
			"dependencies": spec.dependencies.duplicate(), "backends": spec.backends.duplicate(),
			"backend": spec.backend, "missing": missing,
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["id"]) < String(b["id"]))
	return result


## The graph as plain text, one block per module, then the problems when `with_problems`.
static func to_text(specs: Array, with_problems := true) -> String:
	var lines := PackedStringArray()
	for row in rows(specs):
		lines.append("%s%s" % [row["id"], "" if row["enabled"] else " (disabled)"])
		lines.append("  inputs:       %s" % _join(row["inputs"]))
		lines.append("  outputs:      %s" % _join(row["outputs"]))
		lines.append("  dependencies: %s" % _join(row["dependencies"], row["missing"]))
		lines.append("  backends:     %s" % _backends(row))
	if with_problems:
		for result in CohorsValidation.validate_module_specs(specs):
			lines.append(CohorsValidation.format(result))
	return "\n".join(lines)


static func _backends(row: Dictionary) -> String:
	if row["backends"].is_empty():
		return "-"
	return ", ".join(row["backends"].map(func(b: StringName) -> String: return ("[%s]" if b == row["backend"] else "%s") % b))


static func _join(items: Array, missing: Array = []) -> String:
	if items.is_empty():
		return "-"
	return ", ".join(items.map(func(item: StringName) -> String: return "%s (missing)" % item if item in missing else String(item)))
