class_name DevConsoleCommands
extends RefCounted
## The framework's developer console commands (#403), one register_* per module so a game registers
## those of the modules it has. Each handler calls the module's public API, the path gameplay takes, so
## the module's own signals and events (STOCK_CHANGED, POPULATION_CHANGED, DAMAGE_APPLIED,
## PRODUCTION_COMPLETED, ...) report the change; the console only adds its CONSOLE_COMMAND record.
## An optional [team] argument defaults to the console's `local_team`.
##
##   register_economy      give <resource> <amount> [team]    EconomyModule.deposit / withdraw on the team stock
##   register_population   pop <capacity> [team]               PopulationModule: a console provider sets the capacity
##   register_spawn        spawn <entry> [team] [count]        the game's spawner, at the cursor
##   register_combat       kill, damage <amount>               DamageableComponent.apply_damage on the selection
##   register_vision       reveal [team], fog on|off [team]    VisionManager.reveal_fog for the observing team
##   register_time         speed <factor>, pause, step [n]     a clock: the SimulationDriver or the game's own tick
##   register_finish       finish                              ProductionComponent.finish, construction work
##   register_cooldowns    cooldowns on|off                    the game's cooldown switch
##
## `team <id>` is a console built-in (DevConsole.local_team_changed).

## Index of the population entry the console provides for team 0; team t uses this index + t.
const POPULATION_INDEX := 0xFFFF0000
## The builder that `finish` contributes construction work as.
const CONSOLE_BUILDER := 0x1FFFF0000 # EntityId.pack(0xFFFF0000, 1)


## `give <resource> <amount> [team]`: deposits into the team's stock (EconomyModule.create_team_stock); a
## negative amount withdraws. `resource_types` completes the first argument.
static func register_economy(console: DevConsole, economy: EconomyModule, resource_types := PackedStringArray()) -> bool:
	var give := func(args: PackedStringArray) -> Variant:
		if args.size() < 2 or not args[1].is_valid_int():
			return DevConsole.fail("usage: give <resource> <amount> [team]")
		var team: Variant = console.team_arg(args, 2)
		if team == null:
			return DevConsole.fail("'%s' is not a team id" % args[2])
		var stock := economy.stock_of_team(team)
		if stock < 0:
			return DevConsole.fail("team %d has no stock" % team)
		var amount := int(args[1])
		var moved := economy.deposit(stock, args[0], amount) if amount >= 0 else -economy.withdraw(stock, args[0], -amount)
		return "team %d %s %+d (now %d)" % [team, args[0], moved, economy.stock_amount(stock, args[0])]
	return console.register(&"give", give, "give <resource> <amount> [team]", "Adds <amount> of <resource> to the team's stock (negative takes).",
		[resource_types])


## `pop <capacity> [team]`: sets the team's population capacity. The console provides what the team's own
## providers lack through one PopulationModule entry per team (POPULATION_INDEX + team); `pop` below what the
## providers give is refused. The module's hard maximum still applies.
static func register_population(console: DevConsole, population: PopulationModule) -> bool:
	var provided := {} # team -> capacity the console entry provides
	var pop := func(args: PackedStringArray) -> Variant:
		if args.is_empty() or not args[0].is_valid_int() or int(args[0]) < 0:
			return DevConsole.fail("usage: pop <capacity> [team]")
		var team: Variant = console.team_arg(args, 1)
		if team == null:
			return DevConsole.fail("'%s' is not a team id" % args[1])
		var id := EntityId.pack(POPULATION_INDEX + team, 1)
		var others: int = population.capacity(team) - int(provided.get(team, 0))
		var extra := int(args[0]) - others
		if extra < 0:
			return DevConsole.fail("team %d's providers already give %d" % [team, others])
		if population.has(id):
			population.remove(id)
		provided.erase(team)
		if extra > 0 and population.add(id, team, extra, 0):
			provided[team] = extra
		return "team %d population %d/%d" % [team, population.used(team), population.capacity(team)]
	return console.register(&"pop", pop, "pop <capacity> [team]", "Sets the team's population capacity.")


## `spawn <entry> [team] [count]`: asks the game to spawn `count` (default 1) of the catalog entry for
## `team` at the cursor. `spawner(entry: CatalogEntry, team: int, ground: Vector2) -> Object` makes one
## (the game owns spawning, as it does for PRODUCTION_COMPLETED) and returns it, null when it could not;
## `cursor() -> Vector2` is the ground point under the mouse (Vector2.INF: off the ground).
static func register_spawn(console: DevConsole, catalog: Catalog, spawner: Callable, cursor: Callable) -> bool:
	var entry_ids := func() -> PackedStringArray:
		var ids := PackedStringArray()
		for entry in catalog.entries:
			if entry != null:
				ids.append(String(entry.id))
		return ids
	var spawn := func(args: PackedStringArray) -> Variant:
		if args.is_empty():
			return DevConsole.fail("usage: spawn <entry> [team] [count]")
		var entry := catalog.get_entry(StringName(args[0]))
		if entry == null:
			return DevConsole.fail("no catalog entry '%s'" % args[0])
		var team: Variant = console.team_arg(args, 1)
		if team == null:
			return DevConsole.fail("'%s' is not a team id" % args[1])
		var count := 1
		if args.size() > 2:
			if not args[2].is_valid_int() or int(args[2]) < 1:
				return DevConsole.fail("count must be an int >= 1, got '%s'" % args[2])
			count = int(args[2])
		var at: Vector2 = cursor.call()
		if not at.is_finite():
			return DevConsole.fail("the cursor is not over the ground")
		var made := 0
		for i in count:
			if spawner.call(entry, team, at) != null:
				made += 1
		if made == 0:
			return DevConsole.fail("could not spawn '%s'" % args[0])
		return "spawned %d %s for team %d at %s" % [made, entry.id, team, at]
	return console.register(&"spawn", spawn, "spawn <entry> [team] [count]", "Spawns catalog entries at the cursor.",
		[entry_ids])


## `kill` and `damage <amount>`: DamageableComponent.apply_damage on each selected entity that has one
## (`kill` deals its current health), so DAMAGE_APPLIED and ENTITY_DESTROYED follow as for any hit.
## `selection() -> Array[int]` gives the selected EntityIds (SelectionManager.get_selected_ids), `resolve(id)
## -> Object` the entity (EntityRegistry.resolve).
static func register_combat(console: DevConsole, selection: Callable, resolve: Callable) -> bool:
	var hit := func(amount: int) -> Variant:
		var damaged := 0
		var removed := 0
		for id: int in selection.call():
			var entity: Variant = resolve.call(id)
			if not entity is Node:
				continue
			var damageable := BaseComponent.find_on(entity, DamageableComponent) as DamageableComponent
			if damageable == null or not damageable.is_alive():
				continue
			removed += damageable.apply_damage(damageable.current_health if amount < 0 else amount)
			damaged += 1
		if damaged == 0:
			return DevConsole.fail("nothing damageable is selected")
		return "%d health removed from %d entities" % [removed, damaged]
	var damage := func(args: PackedStringArray) -> Variant:
		if args.is_empty() or not args[0].is_valid_int() or int(args[0]) <= 0:
			return DevConsole.fail("usage: damage <amount>")
		return hit.call(int(args[0]))
	var ok := console.register(&"kill", func(_args: PackedStringArray) -> Variant: return hit.call(-1),
		"kill", "Destroys the selected entities.")
	return console.register(&"damage", damage, "damage <amount>", "Damages the selected entities.") and ok


## `reveal [team]` and `fog on|off [team]`: the fog of the observing team; a [team] switches the
## manager's observing_team to it first. The manager also follows the console's `team` command.
static func register_vision(console: DevConsole, vision: VisionManager) -> bool:
	console.local_team_changed.connect(func(team: int) -> void: vision.observing_team = team)
	var show := func(args: PackedStringArray, index: int, revealed: bool) -> Variant:
		if index < args.size():
			var team: Variant = console.team_arg(args, index)
			if team == null:
				return DevConsole.fail("'%s' is not a team id" % args[index])
			vision.observing_team = team
		vision.reveal_fog = revealed
		return "fog %s for team %d" % ["revealed" if revealed else "on", vision.observing_team]
	var ok := console.register(&"reveal", func(args: PackedStringArray) -> Variant: return show.call(args, 0, true),
		"reveal [team]", "Reveals the whole map for the team.")
	var fog := func(args: PackedStringArray) -> Variant:
		if args.is_empty() or not args[0] in ["on", "off"]:
			return DevConsole.fail("usage: fog on|off [team]")
		return show.call(args, 1, args[0] == "off")
	return console.register(&"fog", fog, "fog on|off [team]", "Turns the fog of war on or off for the team.",
		[PackedStringArray(["on", "off"])]) and ok


## `speed <factor>`, `pause` (toggles) and `step [n]` (n ticks, default 1) for a clock: an object with
## set_time_scale(float), get_time_scale(), set_paused(bool), is_paused() and advance_ticks(count: int)
## (SimulationDriver has them; a game with its own fixed tick implements them).
static func register_time(console: DevConsole, clock: Object) -> bool:
	for method in ["set_time_scale", "get_time_scale", "set_paused", "is_paused", "advance_ticks"]:
		if clock == null or not clock.has_method(method):
			push_error("DevConsoleCommands.register_time: the clock needs %s()" % method)
			return false
	var speed := func(args: PackedStringArray) -> Variant:
		if args.is_empty():
			return "speed %.2f" % clock.get_time_scale()
		if not args[0].is_valid_float() or float(args[0]) <= 0.0:
			return DevConsole.fail("speed needs a factor > 0, got '%s'" % args[0])
		clock.set_time_scale(float(args[0]))
		return "speed %.2f" % clock.get_time_scale()
	var pause := func(_args: PackedStringArray) -> Variant:
		clock.set_paused(not clock.is_paused())
		return "paused" if clock.is_paused() else "running"
	var step := func(args: PackedStringArray) -> Variant:
		var count := 1
		if not args.is_empty():
			if not args[0].is_valid_int() or int(args[0]) < 1:
				return DevConsole.fail("step needs a count >= 1, got '%s'" % args[0])
			count = int(args[0])
		clock.advance_ticks(count)
		return "stepped %d" % count
	var ok := console.register(&"speed", speed, "speed <factor>", "Runs the simulation tick <factor> times as fast.")
	ok = console.register(&"pause", pause, "pause", "Pauses or resumes the simulation tick.") and ok
	return console.register(&"step", step, "step [n]", "Runs n simulation ticks (while paused).") and ok


## `finish`: completes the item in progress of each producer (ProductionComponent.finish: the queue's own
## advance, so PRODUCTION_COMPLETED and the spawn follow) and the remaining work of each construction site
## (ConstructionBridge.contribute_batch as CONSOLE_BUILDER at the bridge's tick). `producers() -> Array` gives
## the selected ProductionComponents, `sites() -> Array` the selected site ids; pass Callable() for none.
static func register_finish(console: DevConsole, producers: Callable, construction: ConstructionBridge = null,
		sites: Callable = Callable()) -> bool:
	var finish := func(_args: PackedStringArray) -> Variant:
		var finished := 0
		if producers.is_valid():
			for producer: Variant in producers.call():
				if producer is ProductionComponent and (producer as ProductionComponent).finish() > 0:
					finished += 1
		if construction != null and sites.is_valid():
			for site: int in sites.call():
				var info: Dictionary = construction.get_site(site)
				if info.is_empty():
					continue
				var left: int = int(info["required_work"]) - int(info["completed_work"])
				if left > 0 and construction.contribute_batch(PackedInt64Array([site]), PackedInt64Array([CONSOLE_BUILDER]),
						PackedInt64Array([left]), construction.get_tick()) == PackedInt32Array([0]):
					finished += 1
		if finished == 0:
			return DevConsole.fail("nothing selected is in production or construction")
		return "finished %d" % finished
	return console.register(&"finish", finish, "finish", "Completes the selected production or construction.")


## `cooldowns on|off`: calls `set_enabled(enabled: bool)`. Cooldowns live in several systems (attack rules,
## abilities), so the game decides what turning them off means and wires it here.
static func register_cooldowns(console: DevConsole, set_enabled: Callable) -> bool:
	var cooldowns := func(args: PackedStringArray) -> Variant:
		if args.is_empty() or not args[0] in ["on", "off"]:
			return DevConsole.fail("usage: cooldowns on|off")
		set_enabled.call(args[0] == "on")
		return "cooldowns %s" % args[0]
	return console.register(&"cooldowns", cooldowns, "cooldowns on|off", "Turns ability and attack cooldowns on or off.",
		[PackedStringArray(["on", "off"])])
