class_name DevConsole
extends RefCounted
## The in-game developer console (#403): a registry of text commands, the line parser, tab completion,
## history, key bindings and the log. DevConsoleOverlay is its UI; this object holds no node and is
## driven from tests the same way.
##
## Modules and games register their own commands with register(); DevConsoleCommands registers the
## framework's (give, pop, spawn, kill, damage, reveal, fog, speed, pause, step, finish, cooldowns) on top
## of the built-ins here (help, team, bind, unbind, binds, clear). A handler calls the same public module
## API gameplay calls (EconomyModule.deposit, PopulationModule.add, DamageableComponent.apply_damage, ...),
## so the module's own signals and events report the change as for any other; the console never writes
## around a module.
##
## Every line run is recorded: appended to the log (get_log(), `output_added`), printed to the output when
## `print_to_output`, and sent as GameEvents.CONSOLE_COMMAND (E-12) on `events`. Running the recorded
## `line`s again through execute() repeats a session, so a replay recorder only has to listen there.
##
## Release builds: is_available() is false in a release export unless the project setting
## `cohors/debug/console_in_release` is on; a console that is not `enabled` refuses every line.

## Project setting that keeps the console in release exports. Off by default: a release export has no console.
const SETTING_IN_RELEASE := "cohors/debug/console_in_release"

## A line was run: what was typed, whether it worked, and what it answered.
signal command_executed(line: String, ok: bool, output: String)
## A line was added to the log (a typed line or an answer).
signal output_added(text: String)
## The local player's team changed (the `team` command); the game moves its input and view to it.
signal local_team_changed(team: int)

## Refuses every line when false. Starts as is_available().
var enabled := DevConsole.is_available()
## Where every line run goes as CONSOLE_COMMAND (E-12); optional.
var events: EventChannel
## The team commands act for when they are given none; set it with the `team` command.
var local_team := 0
## Also print every log line to the Godot output.
var print_to_output := true
## Most lines kept in history and in the log.
var history_size := 64
var log_size := 200

var _commands := {} # name -> {"handler": Callable, "usage": String, "help": String, "args": Array}
var _history := PackedStringArray()
var _history_cursor := -1 # -1: not browsing; otherwise an index into _history
var _bindings := {} # Key -> line
var _log := PackedStringArray()


func _init() -> void:
	register(&"help", _help, "help [command]", "Lists the commands, or shows how to use one.", [_command_names])
	register(&"team", _team, "team <id>", "Switches the local player to team <id>.")
	register(&"bind", _bind, "bind <key> <command...>", "Runs <command> each time <key> is pressed while the console is closed.",
		[func() -> PackedStringArray: return PackedStringArray(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"])])
	register(&"unbind", _unbind, "unbind <key>", "Removes the binding of <key>.", [_bound_keys])
	register(&"binds", _binds, "binds", "Lists the key bindings.")
	register(&"clear", _clear, "clear", "Clears the log.")


## True when the console may run in this build: always in a debug build (the editor, a debug export), and
## in a release export only with the `cohors/debug/console_in_release` project setting on.
static func is_available() -> bool:
	return is_available_for(OS.is_debug_build())


## is_available() for a build that is (`debug_build`) or is not a debug build.
static func is_available_for(debug_build: bool) -> bool:
	return debug_build or bool(ProjectSettings.get_setting(SETTING_IN_RELEASE, false))


## A failed answer for a handler to return: execute() reports it with ok = false.
static func fail(message: String) -> Dictionary:
	return {"ok": false, "output": message}


## Adds the command `command_name`. `handler` takes the arguments (PackedStringArray) and returns the
## answer: a String (ok) or DevConsole.fail(message). `arg_options[i]` completes argument i: a
## PackedStringArray, or a Callable returning one. Returns false (and warns) when the name is taken or empty.
func register(command_name: StringName, handler: Callable, usage: String = "", help_text: String = "", arg_options: Array = []) -> bool:
	if command_name.is_empty() or String(command_name).contains(" "):
		push_warning("DevConsole: a command name must be one non-empty word, got '%s'" % command_name)
		return false
	if _commands.has(command_name):
		push_warning("DevConsole: the command '%s' is already registered" % command_name)
		return false
	if not handler.is_valid():
		push_warning("DevConsole: the handler of '%s' is not valid" % command_name)
		return false
	_commands[command_name] = {"handler": handler, "usage": usage if not usage.is_empty() else String(command_name),
		"help": help_text, "args": arg_options}
	return true


## Drops every command, binding and signal connection. Handlers usually capture the console itself (for
## `local_team`), a reference cycle that would keep it and the modules it reaches alive; call this when the
## console is done (DevConsoleOverlay does when it is deleted). The console takes no line afterwards.
func release() -> void:
	_commands.clear()
	_bindings.clear()
	enabled = false
	for signal_info in get_signal_list():
		for connection in get_signal_connection_list(signal_info["name"]):
			disconnect(signal_info["name"], connection["callable"])


## Removes a command. False when there was none.
func unregister(command_name: StringName) -> bool:
	return _commands.erase(command_name)


func has_command(command_name: StringName) -> bool:
	return _commands.has(command_name)


## The registered command names, sorted.
func command_names() -> PackedStringArray:
	return _command_names()


## Runs one line and returns {"ok": bool, "output": String}. The line goes to history and the log, and
## CONSOLE_COMMAND reaches `events`, also when it fails.
func execute(line: String) -> Dictionary:
	var text := line.strip_edges()
	if text.is_empty():
		return {"ok": true, "output": ""}
	_remember(text)
	_append("> " + text)
	var tokens := tokenize(text)
	var command_name := StringName(tokens[0]) if not tokens.is_empty() else &""
	var args := tokens.slice(1)
	var result: Dictionary
	if not enabled:
		result = fail("the console is disabled in this build (%s)" % SETTING_IN_RELEASE)
	elif not _commands.has(command_name):
		result = fail("unknown command '%s' (try help)" % command_name)
	else:
		result = _run(command_name, args)
	var output: String = result["output"]
	if not output.is_empty():
		_append(output if result["ok"] else "error: " + output)
	if events != null:
		var arg_list: Array = []
		arg_list.assign(args)
		events.emit(GameEvent.create(GameEvents.CONSOLE_COMMAND, EntityId.INVALID, EntityId.INVALID, null, {
			"line": text, "command": String(command_name), "args": arg_list, "ok": result["ok"], "output": output}))
	command_executed.emit(text, result["ok"], output)
	return result


## Splits a line into words; double quotes keep spaces inside one word.
static func tokenize(line: String) -> PackedStringArray:
	var tokens := PackedStringArray()
	var current := ""
	var quoted := false
	var has_token := false
	for c in line:
		if c == "\"":
			quoted = not quoted
			has_token = true
		elif c in [" ", "\t"] and not quoted:
			if has_token:
				tokens.append(current)
			current = ""
			has_token = false
		else:
			current += c
			has_token = true
	if has_token:
		tokens.append(current)
	return tokens


## The candidates for the last word of `line`: command names for the first word, then the command's
## arg_options for its arguments. Sorted, filtered by what is typed.
func completions(line: String) -> PackedStringArray:
	var tokens := tokenize(line)
	if line.is_empty() or line.ends_with(" "):
		tokens.append("")
	if tokens.size() <= 1:
		return _filter(_command_names(), tokens[0] if not tokens.is_empty() else "")
	var command: Dictionary = _commands.get(StringName(tokens[0]), {})
	var options: Array = command.get("args", [])
	var index := tokens.size() - 2
	if index >= options.size():
		return PackedStringArray()
	var source: Variant = options[index]
	var values := PackedStringArray()
	if source is Callable and (source as Callable).is_valid():
		values = PackedStringArray((source as Callable).call())
	elif source is PackedStringArray or source is Array:
		values = PackedStringArray(source)
	return _filter(values, tokens[-1])


## Tab: completes the last word of `line`. One candidate is filled in with a trailing space; several
## extend the word to their common prefix (and are listed in the log when nothing more can be filled in).
func complete(line: String) -> String:
	var candidates := completions(line)
	if candidates.is_empty():
		return line
	var word := "" if line.is_empty() or line.ends_with(" ") else tokenize(line)[-1]
	var head := line.substr(0, line.length() - word.length())
	if candidates.size() == 1:
		return head + candidates[0] + " "
	var prefix := candidates[0]
	for candidate in candidates:
		while not candidate.begins_with(prefix):
			prefix = prefix.substr(0, prefix.length() - 1)
	if prefix.length() <= word.length():
		_append("  ".join(candidates))
	return head + prefix


## The lines run, oldest first.
func history() -> PackedStringArray:
	return _history.duplicate()


## Up: the line before the one shown (the newest first); "" when there is no history.
func history_previous() -> String:
	if _history.is_empty():
		return ""
	_history_cursor = _history.size() - 1 if _history_cursor < 0 else maxi(_history_cursor - 1, 0)
	return _history[_history_cursor]


## Down: the line after the one shown; "" past the newest.
func history_next() -> String:
	if _history_cursor < 0:
		return ""
	_history_cursor += 1
	if _history_cursor >= _history.size():
		_history_cursor = -1
		return ""
	return _history[_history_cursor]


## Binds `key` to `line`: run_binding(key) runs it. Replaces an earlier binding of the key.
func bind(key: Key, line: String) -> bool:
	if key == KEY_NONE or line.strip_edges().is_empty():
		return false
	_bindings[key] = line.strip_edges()
	return true


func unbind(key: Key) -> bool:
	return _bindings.erase(key)


func binding_of(key: Key) -> String:
	return _bindings.get(key, "")


## Runs the line bound to `key`; false when nothing is bound.
func run_binding(key: Key) -> bool:
	if not _bindings.has(key):
		return false
	execute(_bindings[key])
	return true


## The log, oldest line first: each typed line ("> ...") and its answer.
func get_log() -> PackedStringArray:
	return _log.duplicate()


## Adds a line to the log, for a command that reports more than its answer.
func write(text: String) -> void:
	_append(text)


## For a handler's optional [team] argument: args[index] as a team id, `local_team` when there is no such
## argument, and null when it is not a team id (an int >= 0).
func team_arg(args: PackedStringArray, index: int) -> Variant:
	if index >= args.size():
		return local_team
	return int(args[index]) if args[index].is_valid_int() and int(args[index]) >= 0 else null


func _run(command_name: StringName, args: PackedStringArray) -> Dictionary:
	var answer: Variant = (_commands[command_name]["handler"] as Callable).call(args)
	if answer is Dictionary and answer.has("ok"):
		return {"ok": bool(answer["ok"]), "output": str(answer.get("output", ""))}
	return {"ok": true, "output": "" if answer == null else str(answer)}


func _remember(line: String) -> void:
	_history_cursor = -1
	if not _history.is_empty() and _history[-1] == line:
		return
	_history.append(line)
	if _history.size() > history_size:
		_history = _history.slice(_history.size() - history_size)


func _append(text: String) -> void:
	for part in text.split("\n"):
		_log.append(part)
		if print_to_output:
			print("[console] ", part)
		output_added.emit(part)
	if _log.size() > log_size:
		_log = _log.slice(_log.size() - log_size)


func _command_names() -> PackedStringArray:
	var names := PackedStringArray()
	for command_name: StringName in _commands:
		names.append(String(command_name))
	names.sort()
	return names


func _bound_keys() -> PackedStringArray:
	var keys := PackedStringArray()
	for key: Key in _bindings:
		keys.append(OS.get_keycode_string(key))
	keys.sort()
	return keys


static func _filter(values: PackedStringArray, prefix: String) -> PackedStringArray:
	var found := PackedStringArray()
	for value in values:
		if value.begins_with(prefix):
			found.append(value)
	found.sort()
	return found


static func _key_of(token: String) -> Key:
	return OS.find_keycode_from_string(token) as Key


func _help(args: PackedStringArray) -> Variant:
	if not args.is_empty():
		var command: Dictionary = _commands.get(StringName(args[0]), {})
		if command.is_empty():
			return fail("unknown command '%s'" % args[0])
		return "%s  %s" % [command["usage"], command["help"]]
	var lines := PackedStringArray()
	for command_name in _command_names():
		lines.append("%s  %s" % [_commands[StringName(command_name)]["usage"], _commands[StringName(command_name)]["help"]])
	return "\n".join(lines)


func _team(args: PackedStringArray) -> Variant:
	if args.is_empty():
		return "local team %d" % local_team
	var team: Variant = team_arg(args, 0)
	if team == null:
		return fail("team needs a team id >= 0, got '%s'" % args[0])
	local_team = team
	local_team_changed.emit(local_team)
	return "local team %d" % local_team


func _bind(args: PackedStringArray) -> Variant:
	if args.size() < 2:
		return fail("usage: bind <key> <command...>")
	var key := _key_of(args[0])
	if key == KEY_NONE:
		return fail("unknown key '%s'" % args[0])
	var line := " ".join(args.slice(1))
	bind(key, line)
	return "%s runs '%s'" % [OS.get_keycode_string(key), line]


func _unbind(args: PackedStringArray) -> Variant:
	if args.is_empty():
		return fail("usage: unbind <key>")
	var key := _key_of(args[0])
	if not unbind(key):
		return fail("'%s' is not bound" % args[0])
	return "%s unbound" % OS.get_keycode_string(key)


func _binds(_args: PackedStringArray) -> Variant:
	if _bindings.is_empty():
		return "no bindings"
	var lines := PackedStringArray()
	for key: Key in _bindings:
		lines.append("%s  %s" % [OS.get_keycode_string(key), _bindings[key]])
	lines.sort()
	return "\n".join(lines)


func _clear(_args: PackedStringArray) -> Variant:
	_log.clear()
	return null
