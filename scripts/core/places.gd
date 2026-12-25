## places.gd — shared vocabulary for the kinds of places on the line.
##
## Keeps station behaviour, mission targets and task definitions agreeing
## on what each kind means, in one testable place. Network `cargo_roles`
## override the defaults below, so anything deciding "can this stop accept
## a delivery?" should go through these helpers with the live role lists.
extends RefCounted
class_name Places


## Legacy vocabulary: kinds that touch cargo when no role lists are given.
const CARGO_KINDS := ["freight", "market"]
## Kinds that load crates by default.
const DEFAULT_CARGO_SOURCES := ["freight", "quarry"]
## Kinds where people board and alight.
const PAX_KINDS := ["passenger"]
## Every kind the line may contain.
const ALL_KINDS := ["passenger", "quarry", "market", "vista", "depot", "freight"]


## Legacy helper for callers that have no network roles to hand.
static func receives_cargo(kind: String) -> bool:
	return kind in CARGO_KINDS


static func takes_passengers(kind: String) -> bool:
	return kind in PAX_KINDS


## A stop accepts crate deliveries: freight yards always do, plus every kind
## listed in the network's `cargo_roles.sinks`.
static func is_cargo_sink(kind: String, sinks: Array) -> bool:
	return kind == "freight" or kind in sinks


## A stop loads crates: every kind listed in the network's
## `cargo_roles.sources`.
static func is_cargo_source(kind: String, sources: Array) -> bool:
	return kind in sources


## Passenger destinations for each stop: the other passenger stops on the
## same route. Keeping the pool to real alighting stops means nobody boards
## for a quarry or a viewpoint they could never leave the train at.
## stops: [{id, kind, route}] -> {stop_id: [other stop ids]}
static func pax_destinations(stops: Array) -> Dictionary:
	var by_route: Dictionary = {}
	for st in stops:
		if not takes_passengers(String(st.get("kind", ""))):
			continue
		var rid := String(st.get("route", ""))
		if not by_route.has(rid):
			by_route[rid] = []
		(by_route[rid] as Array).append(String(st.get("id", "")))
	var out: Dictionary = {}
	for st in stops:
		if not takes_passengers(String(st.get("kind", ""))):
			continue
		var pool: Array = (by_route.get(String(st.get("route", "")), []) as Array).duplicate()
		pool.erase(String(st.get("id", "")))
		out[String(st.get("id", ""))] = pool
	return out
