## rail_network.gd — the pure graph layer over the whole railway.
##
## Parses data/network.json into Routes (a LineCurve plus its stops), Links
## (physical interchanges between routes) and turntables, then answers the
## questions gameplay asks: what is reachable from here, and by which path.
## Pure logic (RefCounted, no scene tree) so it is fully headless-testable.
extends RefCounted
class_name RailNetwork


## One runnable line: a curve, its stops ordered along it, and optional
## turning facility at the open end.
class Route:
	extends RefCounted
	var id := ""
	var closed := true
	var curve: LineCurve = null
	## Stops sorted by s_stop: {id, name, kind, side, s_stop, pos}.
	var stops: Array = []
	var stop_by_id := {}
	var turntable_at_end := false
	var turntable_s := 0.0


## A physical interchange joining two routes at one place in the world.
class Link:
	extends RefCounted
	var from_route := ""
	var to_route := ""
	var from_s := 0.0     # arc length on the from-route curve
	var to_s := 0.0       # arc length on the to-route curve
	var pos := Vector3.ZERO


var routes := {}          # id -> Route
var links: Array = []     # Link
var cargo_sources: Array = []   # kinds that load crates
var cargo_sinks: Array = []     # kinds that accept deliveries
var _adj: Dictionary = {}       # lazy adjacency for path finding


static func build(json: Dictionary) -> RailNetwork:
	var net := RailNetwork.new()
	for r in json.get("routes", []):
		net.routes[String(r.get("id", ""))] = _build_route(r)
	for lk in json.get("links", []):
		net.links.append(_build_link(net, lk))
	var roles: Dictionary = json.get("cargo_roles", {})
	net.cargo_sources = roles.get("sources", ["freight"])
	net.cargo_sinks = roles.get("sinks", ["freight"])
	return net


static func _build_route(r: Dictionary) -> Route:
	var route := Route.new()
	route.id = String(r.get("id", ""))
	route.closed = bool(r.get("closed", true))
	route.curve = LineCurve.build(r.get("points", []), route.closed, 0.5)
	route.turntable_at_end = bool(r.get("turntable_at_end", false))
	route.turntable_s = maxf(route.curve.length - 3.0, 0.0)
	for sd in r.get("stops", []):
		var sid := String(sd.get("id", ""))
		var s_stop := float(sd.get("t", 0.5)) * route.curve.length
		s_stop = fposmod(s_stop, route.curve.length) if route.closed else clampf(s_stop, 0.0, route.curve.length)
		var entry := {
			"id": sid,
			"name": String(sd.get("name", sid)),
			"kind": String(sd.get("kind", "passenger")),
			"side": int(sd.get("side", 1)),
			"s_stop": s_stop,
			"pos": route.curve.point_at(s_stop),
		}
		route.stops.append(entry)
		route.stop_by_id[sid] = entry
	route.stops.sort_custom(func(a, b) -> bool: return float(a.s_stop) < float(b.s_stop))
	return route


static func _build_link(net: RailNetwork, lk: Dictionary) -> Link:
	var link := Link.new()
	link.from_route = String(lk.get("from_route", ""))
	link.to_route = String(lk.get("to_route", ""))
	var from_r: Route = net.routes.get(link.from_route)
	var to_r: Route = net.routes.get(link.to_route)
	if from_r != null:
		var anchor := _vec3(lk.get("near", []))
		link.from_s = from_r.curve.nearest_s(anchor)
		link.pos = from_r.curve.point_at(link.from_s)
	if to_r != null:
		link.to_s = to_r.curve.nearest_s(link.pos) if bool(lk.get("to_start", false)) == false else 0.0
		if bool(lk.get("to_start", false)):
			link.to_s = 0.0
	return link


static func _vec3(a: Variant) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


func route(id: String) -> Route:
	return routes.get(id)


## Every stop id on the network.
func stop_ids() -> Array:
	var out: Array = []
	for rid in routes:
		for st in routes[rid].stops:
			out.append(String(st.id))
	return out


func route_of_stop(stop_id: String) -> Route:
	for rid in routes:
		var r: Route = routes[rid]
		if r.stop_by_id.has(stop_id):
			return r
	return null


## Shortest path of stop ids (inclusive) between two stops, or [] when
## unreachable. Interchange points are transparent: the path lists only stops.
func path_between(from_id: String, to_id: String) -> Array:
	if from_id == to_id:
		return [from_id]
	var adj := _get_adjacency()
	if not adj.has("stop:" + from_id) or not adj.has("stop:" + to_id):
		return []
	# Breadth-first search; junction pseudo-nodes are skipped in the output.
	var frontier: Array = ["stop:" + from_id]
	var came := {"stop:" + from_id: ""}
	while not frontier.is_empty():
		var wave: Array = []
		for node in frontier:
			for nxt in adj.get(node, []):
				if came.has(nxt):
					continue
				came[nxt] = node
				wave.append(nxt)
				if nxt == "stop:" + to_id:
					return _reconstruct(came, from_id, to_id)
		frontier = wave
	return []


## True when every stop on the network can reach `from_id`.
func all_reachable(from_id: String) -> bool:
	for sid in stop_ids():
		if path_between(from_id, sid).is_empty():
			return false
	return true


func _get_adjacency() -> Dictionary:
	if not _adj.is_empty():
		return _adj
	var adj := {}
	# Consecutive stops along each route form the spine edges.
	for rid in routes:
		var r: Route = routes[rid]
		var n := r.stops.size()
		for i in range(n):
			var a := "stop:" + String(r.stops[i].id)
			var b := "stop:" + String(r.stops[(i + 1) % n].id)
			_add_edge(adj, a, b)
			if not r.closed and i + 1 >= n:
				break  # open ends have no wrap edge
	# Interchanges link the two routes at their shared physical point.
	for lk in links:
		var ja := "junc:" + String(lk.from_route)
		var jb := "junc:" + String(lk.to_route)
		_add_edge(adj, ja, jb)
		_add_edge(adj, ja, _nearest_stop_node(routes.get(lk.from_route), lk.from_s))
		_add_edge(adj, jb, _nearest_stop_node(routes.get(lk.to_route), lk.to_s))
	_adj = adj
	return adj


static func _add_edge(adj: Dictionary, a: String, b: String) -> void:
	if a.is_empty() or b.is_empty():
		return
	if not adj.has(a):
		adj[a] = []
	if not adj.has(b):
		adj[b] = []
	if not (adj[a] as Array).has(b):
		(adj[a] as Array).append(b)
	if not (adj[b] as Array).has(a):
		(adj[b] as Array).append(a)


static func _nearest_stop_node(r: Route, s: float) -> String:
	if r == null or r.stops.is_empty():
		return ""
	var best := ""
	var best_d := INF
	for st in r.stops:
		var d := absf(float(st.s_stop) - s)
		if d < best_d:
			best_d = d
			best = "stop:" + String(st.id)
	return best


static func _reconstruct(came: Dictionary, from_id: String, to_id: String) -> Array:
	var out: Array = ["stop:" + to_id]
	var cur := "stop:" + to_id
	while String(came.get(cur, "")) != "":
		cur = String(came[cur])
		if cur.begins_with("stop:"):
			out.append(cur)
	out.reverse()
	# Strip the pseudo start node, keep real stops only.
	var ids: Array = []
	for node in out:
		if String(node).begins_with("stop:"):
			ids.append(String(node).trim_prefix("stop:"))
	return ids if not ids.is_empty() and String(ids[0]) == from_id else []