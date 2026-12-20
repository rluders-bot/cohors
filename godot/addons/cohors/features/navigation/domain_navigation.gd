class_name DomainNavigation
extends RefCounted
## DomainNavigation (M11-01): domain-aware path queries over the existing navigation backend contract
## (C-07). It owns no search of its own and adds no backend type: each registered MovementDomain is bound
## to a backend (several domains may share one when their spatial model really is the same), and a query
## runs on the backend of the domain the unit's NavigationProfile selects. Consequences:
##
##   - a path stays inside one domain: a ground query never sees water or air-only space, because the
##     ground backend does not contain it;
##   - a route changes domain only through a DomainConnector (ramp, shore access, landing pad, portal),
##     as legs: one backend path per domain, joined at the connector;
##   - every query is deterministic: domains and connectors are visited in sorted id order and ties on
##     cost break on the connector ids;
##   - a profile on the default ground domain with only a ground backend bound answers exactly what the
##     backend answers on its own.
##
## A route is an Array of legs, empty when there is none. A leg is
##   {"domain": StringName, "path": PackedVector2/3Array, "connector": StringName}
## where "connector" is the connector crossed after this leg ("" on the last leg).

const EMPTY_CONNECTOR := &""

var registry: MovementDomainRegistry

var _backends: Dictionary = {}
var _connectors: Dictionary = {}
var _connector_revision := 0
var _route_cache: Dictionary = {}
var _cache_hits := 0
var _cache_misses := 0


func _init(domains: MovementDomainRegistry = null) -> void:
	registry = domains if domains != null else MovementDomainRegistry.new()


# --- Binding ---------------------------------------------------------------------------------

## Serves `domain_id` with `backend` (a prepared backend implementing NavigationBackendContract). False
## when the domain is not registered, the backend is incomplete, or its dimension does not suit the domain.
func bind_backend(domain_id: StringName, backend: Object) -> bool:
	var domain := registry.get_domain(domain_id)
	if domain == null:
		push_warning("DomainNavigation: domain '%s' is not registered" % domain_id)
		return false
	var missing := NavigationBackendContract.missing_methods(backend)
	if not missing.is_empty():
		push_warning("DomainNavigation: backend for '%s' lacks %s" % [domain_id, ", ".join(missing)])
		return false
	if not domain.accepts_dimension(backend.get_dimension()):
		push_warning("DomainNavigation: backend dimension %d does not suit domain '%s'" % [backend.get_dimension(), domain_id])
		return false
	_backends[domain_id] = backend
	_route_cache.clear()
	return true


func get_backend(domain_id: StringName) -> Object:
	return _backends.get(domain_id)


## Adds a connector between two bound domains. False when it is invalid, its id is taken, a side is not
## bound, or the sides are not compatible (a 2D domain cannot connect to a 3D one).
func add_connector(connector: DomainConnector) -> bool:
	if connector == null or not connector.is_valid():
		push_warning("DomainNavigation: invalid DomainConnector (%s)" % (", ".join(connector.get_warnings()) if connector != null else "null"))
		return false
	if _connectors.has(connector.id):
		push_warning("DomainNavigation: connector '%s' already exists" % connector.id)
		return false
	for side: StringName in [connector.from_domain, connector.to_domain]:
		if not _backends.has(side):
			push_warning("DomainNavigation: connector '%s' joins '%s', which has no backend" % [connector.id, side])
			return false
	var dimension: int = _backends[connector.from_domain].get_dimension()
	if _backends[connector.to_domain].get_dimension() != dimension \
			or (connector.from_position is Vector2) != (dimension == SpatialDimension.DIM_2D):
		push_warning("DomainNavigation: connector '%s' does not match the dimension of its domains" % connector.id)
		return false
	_connectors[connector.id] = connector
	_connector_revision += 1
	return true


func remove_connector(id: StringName) -> bool:
	if not _connectors.erase(id):
		return false
	_connector_revision += 1
	return true


## Connector ids, sorted.
func connector_ids() -> Array[StringName]:
	var list: Array[StringName] = []
	for id: StringName in _connectors:
		list.append(id)
	list.sort_custom(MovementDomainRegistry.sort_ids)
	return list


# --- Validation ------------------------------------------------------------------------------

## Why a query on `domain_id` cannot run; empty when it can.
func validate_domain(domain_id: StringName) -> String:
	if not registry.has(domain_id):
		return "domain '%s' is not registered" % domain_id
	if not _backends.has(domain_id):
		return "domain '%s' has no navigation backend" % domain_id
	return ""


## The domain a unit's NavigationProfile selects.
static func domain_of(profile: NavigationProfile) -> StringName:
	return profile.domain if profile != null else &""


# --- Same-domain queries ---------------------------------------------------------------------

## The path inside the profile's domain only; empty when the domain is not usable or there is no path.
func find_path(profile: NavigationProfile, from: Variant, to: Variant) -> Variant:
	return _domain_path(domain_of(profile), from, to)


## Batch form of find_path: queries are [from, to] pairs, results keep the order. One backend call.
func find_paths(profile: NavigationProfile, queries: Array) -> Array:
	var domain_id := domain_of(profile)
	if validate_domain(domain_id) != "":
		return _empty_results(queries.size(), null)
	return _backends[domain_id].find_paths(queries)


func is_reachable(profile: NavigationProfile, from: Variant, to: Variant) -> bool:
	return not find_path(profile, from, to).is_empty()


# --- Cross-domain routes ---------------------------------------------------------------------

## The cheapest route from `from` in `from_domain` to `to` in `to_domain`, crossing domains only through
## connectors. A same-domain route is a single leg and never uses a connector. Empty when unreachable.
func find_route(from_domain: StringName, from: Variant, to_domain: StringName, to: Variant) -> Array:
	if validate_domain(from_domain) != "" or validate_domain(to_domain) != "":
		return []
	if from_domain == to_domain:
		return _single_leg(from_domain, _domain_path(from_domain, from, to))
	var key := "%s|%s|%s|%s" % [from_domain, var_to_str(from), to_domain, var_to_str(to)]
	var revision := get_revision()
	var cached: Variant = _route_cache.get(key)
	if cached != null and cached.revision == revision:
		_cache_hits += 1
		return cached.route.duplicate(true)
	_cache_misses += 1
	var route := _search_route(from_domain, from, to_domain, to)
	_route_cache[key] = {"revision": revision, "route": route.duplicate(true)}
	return route


## Batch form: queries are [from_domain, from, to_domain, to]; results keep the order and are routes
## (empty for a malformed or unreachable query). Same-domain queries are answered with one backend
## find_paths call per domain.
func find_routes(queries: Array) -> Array:
	var results := _empty_results(queries.size(), [])
	var direct: Dictionary = {}
	for i in queries.size():
		var query: Variant = queries[i]
		if not (query is Array and query.size() == 4 and query[0] is StringName and query[2] is StringName):
			continue
		if query[0] == query[2]:
			if validate_domain(query[0]) == "":
				if not direct.has(query[0]):
					direct[query[0]] = {"index": [], "pairs": []}
				direct[query[0]].index.append(i)
				direct[query[0]].pairs.append([query[1], query[3]])
		else:
			results[i] = find_route(query[0], query[1], query[2], query[3])
	var domains: Array = direct.keys()
	domains.sort_custom(MovementDomainRegistry.sort_ids)
	for domain_id: StringName in domains:
		var paths: Array = _backends[domain_id].find_paths(direct[domain_id].pairs)
		for k in paths.size():
			results[direct[domain_id].index[k]] = _single_leg(domain_id, paths[k])
	return results


## Every position of the route's legs joined in order (a connector's two ends are separate points);
## empty for an empty route.
static func flatten(route: Array) -> Variant:
	if route.is_empty():
		return PackedVector3Array()
	var joined: Variant = route[0].path.duplicate()
	for i in range(1, route.size()):
		joined.append_array(route[i].path)
	return joined


# --- Revision and cache ----------------------------------------------------------------------

## Opaque revision of everything a route depends on: each bound domain's backend revision plus the
## connector set. Compare with == only; cached routes are dropped when it changes.
func get_revision() -> String:
	var parts := PackedStringArray()
	var domains: Array = _backends.keys()
	domains.sort_custom(MovementDomainRegistry.sort_ids)
	for domain_id: StringName in domains:
		parts.append("%s=%s" % [domain_id, _backends[domain_id].get_revision()])
	parts.append("connectors=%d" % _connector_revision)
	return ";".join(parts)


## {"entries", "hits", "misses"} of the cross-domain route cache. Entries from an older revision are
## replaced on their next query.
func get_route_cache_stats() -> Dictionary:
	return {"entries": _route_cache.size(), "hits": _cache_hits, "misses": _cache_misses}


# --- Internals -------------------------------------------------------------------------------

func _domain_path(domain_id: StringName, from: Variant, to: Variant) -> Variant:
	if validate_domain(domain_id) != "":
		return PackedVector3Array() if from is Vector3 else PackedVector2Array()
	return _backends[domain_id].find_path(from, to)


func _single_leg(domain_id: StringName, path: Variant) -> Array:
	return [] if path == null or path.is_empty() else [{"domain": domain_id, "path": path, "connector": EMPTY_CONNECTOR}]


func _empty_results(count: int, value: Variant) -> Array:
	var results: Array = []
	for i in count:
		results.append(value.duplicate() if value is Array else value)
	return results


func _search_route(from_domain: StringName, from: Variant, to_domain: StringName, to: Variant) -> Array:
	var state := {"best": [], "cost": INF, "key": "", "paths": {}}
	_extend(state, from_domain, from, to_domain, to, [from_domain], [], 0.0)
	return state.best


## Depth-first over connector sequences that never revisit a domain; keeps the cheapest complete route,
## ties broken by the connector id sequence (so the result never depends on dictionary order).
func _extend(state: Dictionary, domain_id: StringName, position: Variant, target_domain: StringName, target: Variant,
		visited: Array, legs: Array, cost: float) -> void:
	for id in connector_ids():
		var connector: DomainConnector = _connectors[id]
		if not connector.leaves(domain_id):
			continue
		var next_domain := connector.other_side(domain_id)
		if visited.has(next_domain):
			continue
		var leg_path: Variant = _cached_path(state, domain_id, position, connector.entry_position(domain_id))
		if leg_path.is_empty():
			continue
		var leg := {"domain": domain_id, "path": leg_path, "connector": connector.id}
		var spent := cost + _length(leg_path) + connector.cost
		var next_legs := legs.duplicate()
		next_legs.append(leg)
		var exit: Variant = connector.exit_position(domain_id)
		if next_domain == target_domain:
			var last: Variant = _cached_path(state, next_domain, exit, target)
			if not last.is_empty():
				_offer(state, next_legs + [{"domain": next_domain, "path": last, "connector": EMPTY_CONNECTOR}], spent + _length(last))
		else:
			_extend(state, next_domain, exit, target_domain, target, visited + [next_domain], next_legs, spent)


func _offer(state: Dictionary, route: Array, cost: float) -> void:
	var key := ",".join(route.map(func(leg: Dictionary) -> String: return String(leg.connector)))
	if cost < state.cost or (is_equal_approx(cost, state.cost) and key < state.key):
		state.best = route
		state.cost = cost
		state.key = key


func _cached_path(state: Dictionary, domain_id: StringName, from: Variant, to: Variant) -> Variant:
	var key := "%s|%s|%s" % [domain_id, var_to_str(from), var_to_str(to)]
	if not state.paths.has(key):
		state.paths[key] = _backends[domain_id].find_path(from, to)
	return state.paths[key]


static func _length(path: Variant) -> float:
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	return total
