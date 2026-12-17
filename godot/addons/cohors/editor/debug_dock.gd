@tool
class_name DebugDock
extends VBoxContainer
## The Cohors debug dock (M7-02): one read-only view of navigation, movement, vision, simulation tick,
## snapshot, and entity state, plus overlay toggles and a rolling frame/tick graph. Editor-only: the
## plugin adds it, and the export presets exclude addons/cohors/editor.
##
## It samples every frame (a ring write) but refreshes the panels and graph at refresh_interval seconds
## and only while visible. It reads nodes through DebugDockModel getters; it never steps, commands, or
## edits the simulation. The only thing it writes is the overlay enable flags.

const GraphScript := preload("res://addons/cohors/editor/debug_graph.gd")

## Seconds between panel and graph refreshes.
@export var refresh_interval := 0.25
## Returns the node to inspect; the plugin points it at the edited scene root. Empty: no source.
var root_provider := Callable()

var model := DebugDockModel.new()
var graph: DebugGraph
var refresh_count := 0
var overlay_toggle: CheckButton
var _panels := {}
var _summary: Label
var _elapsed := 0.0
var _sources := {}


func _init() -> void:
	name = "Cohors Debug"
	_summary = Label.new()
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
	overlay_toggle = CheckButton.new()
	overlay_toggle.text = "Debug overlays"
	overlay_toggle.tooltip_text = "Turns the navigation and vision overlays found in the scene on or off."
	overlay_toggle.toggled.connect(_on_overlay_toggled)
	add_child(overlay_toggle)
	graph = GraphScript.new()
	add_child(graph)
	for id in DebugDockModel.PANEL_ORDER:
		var title := Label.new()
		title.text = DebugDockModel.PANEL_TITLES[id]
		title.add_theme_font_size_override("font_size", 14)
		var body := Label.new()
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(title)
		add_child(body)
		_panels[id] = body


func _exit_tree() -> void:
	if overlay_toggle and overlay_toggle.toggled.is_connected(_on_overlay_toggled):
		overlay_toggle.toggled.disconnect(_on_overlay_toggled)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_elapsed += delta
	_record(delta * 1000.0)
	if _elapsed >= refresh_interval:
		_elapsed = 0.0
		refresh()


func _inspected_root() -> Node:
	return root_provider.call() if root_provider.is_valid() else null


func _record(frame_time_ms: float) -> void:
	var driver: Node = _sources.get("driver")
	if driver and is_instance_valid(driver) and driver.has_method("get_tick"):
		var total := 0.0
		for ms in driver.get_stage_milliseconds():
			total += ms
		model.record(frame_time_ms, driver.get_tick(), total)
	else:
		model.record(frame_time_ms)


## Rediscovers the sources, rebuilds every panel's text, and redraws the graph once.
func refresh() -> void:
	refresh_count += 1
	var root := _inspected_root()
	_sources = DebugDockModel.discover(root)
	if root == null:
		_summary.text = "No scene to inspect: open a scene that contains the Cohors nodes."
	var units := DebugDockModel.unit_count(_sources) if root else 0
	var panels := model.collect(_sources)
	for id in DebugDockModel.PANEL_ORDER:
		(_panels[id] as Label).text = _panel_text(panels[id])
	var frame := model.stats("frame", units)
	var tick := model.stats("tick", units)
	if root:
		_summary.text = "Budget scale %s | %s | %s" % [DebugDockModel.budget_for(units)["scale"],
			_series_text("Frame", frame), _series_text("Tick", tick)]
	graph.set_series(model.frame_ms.ordered(), model.tick_ms.ordered(), tick["budget"])
	overlay_toggle.disabled = _sources["nav_overlays"].is_empty() and _sources["vision_overlays"].is_empty()


static func _series_text(label: String, stats: Dictionary) -> String:
	if not stats["has_data"]:
		return "%s: no data" % label
	return "%s p50 %.2f / p95 %.2f ms (last %.2f, budget %.1f: %s)" % [label, stats["p50"], stats["p95"],
		stats["last"], stats["budget"], "within" if stats["within_budget"] else "over"]


static func _panel_text(panel: Dictionary) -> String:
	if not panel["has_data"]:
		return panel["message"]
	var lines := PackedStringArray()
	for row in panel["rows"]:
		lines.append("%s: %s" % [row[0], row[1]])
	return "\n".join(lines)


func panel_text(id: String) -> String:
	return (_panels[id] as Label).text


func _on_overlay_toggled(enabled: bool) -> void:
	DebugDockModel.set_overlays_enabled(DebugDockModel.discover(_inspected_root()), enabled)
