@icon("res://addons/cohors/icons/dev_console.svg")
class_name DevConsoleOverlay
extends CanvasLayer
## The developer console's in-game UI (#403): a log and an input line over the game, opened and closed
## with `toggle_key`. Enter runs the line on `console` (a DevConsole), Tab completes, Up and Down walk the
## history, Escape closes. While it is closed, a key bound with `bind` runs its line.
##
## Add it to the running scene and register commands on `console` (DevConsoleCommands for the framework's
## modules, DevConsole.register for the game's own). When DevConsole.is_available() is false (a release
## export without the `cohors/debug/console_in_release` project setting) the overlay builds no UI, takes no
## input and its console refuses every line, so registering commands costs nothing there.

## Emitted when the console opens or closes.
signal toggled(open: bool)

## Opens and closes the console. Backquote (the key left of 1) by default.
@export var toggle_key: Key = KEY_QUOTELEFT
## Where every line run goes as CONSOLE_COMMAND (E-12); handed to `console`. Optional.
@export var events: EventChannel
## Log lines shown above the input line.
@export_range(1, 100, 1) var visible_lines := 14

var console := DevConsole.new()
## Whether this build may run the console; set it before the overlay enters the tree (tests do).
var available := DevConsole.is_available()

var _panel: PanelContainer
var _output: Label
var _line: LineEdit


func _ready() -> void:
	layer = 100
	console.enabled = available
	if not available:
		set_process_input(false)
		return
	if events != null:
		console.events = events
	_build()
	console.output_added.connect(_on_output_added)
	console.command_executed.connect(_on_command_executed) # `clear` empties the log without a new line
	_panel.visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		console.release()


## True when the UI exists and is shown.
func is_open() -> bool:
	return _panel != null and _panel.visible


func open() -> void:
	_set_open(true)


func close() -> void:
	_set_open(false)


func toggle() -> void:
	_set_open(not is_open())


## The text of the input line ("" without a UI).
func get_input_text() -> String:
	return _line.text if _line != null else ""


func set_input_text(text: String) -> void:
	if _line != null:
		_line.text = text
		_line.caret_column = text.length()


## Runs what the input line holds and clears it.
func submit() -> void:
	if _line == null:
		return
	var line := _line.text
	_line.clear()
	console.execute(line)


## The log lines on screen.
func get_shown_text() -> String:
	return _output.text if _output != null else ""


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == toggle_key:
		toggle()
		get_viewport().set_input_as_handled()
		return
	if is_open():
		match key.keycode:
			KEY_TAB:
				set_input_text(console.complete(_line.text))
			KEY_UP:
				set_input_text(console.history_previous())
			KEY_DOWN:
				set_input_text(console.history_next())
			KEY_ESCAPE:
				close()
			_:
				return
		get_viewport().set_input_as_handled()
	elif console.run_binding(key.keycode):
		get_viewport().set_input_as_handled()


func _set_open(open_it: bool) -> void:
	if _panel == null or _panel.visible == open_it:
		return
	_panel.visible = open_it
	if open_it:
		_line.grab_focus()
	else:
		_line.release_focus()
	toggled.emit(open_it)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "DevConsole"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	_output = Label.new()
	_output.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_output.custom_minimum_size = Vector2(0, visible_lines * 18)
	_output.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_output.clip_text = true
	_line = LineEdit.new()
	_line.placeholder_text = "help, Tab completes, Up/Down history"
	_line.keep_editing_on_text_submit = true
	_line.text_submitted.connect(func(_text: String) -> void: submit())
	box.add_child(_output)
	box.add_child(_line)
	_panel.add_child(box)
	add_child(_panel)
	_refresh_output()


func _on_output_added(_text: String) -> void:
	_refresh_output()


func _on_command_executed(_text: String, _ok: bool, _output_text: String) -> void:
	_refresh_output()


func _refresh_output() -> void:
	var lines := console.get_log()
	_output.text = "\n".join(lines.slice(maxi(lines.size() - visible_lines, 0)))
