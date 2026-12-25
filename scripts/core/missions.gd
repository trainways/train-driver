## missions.gd — delivery contracts, offered in pairs to choose between.
##
## A contract is a micro-goal: deliver N passengers (or crates) to a given
## station. When none is active, two candidates are offered and the player
## picks — an easy one or a richer one. Completing pays coins + points and
## offers the next pair. Pure logic, headless-testable.
extends RefCounted
class_name MissionTracker


var active: Dictionary = {}
var offered: Array = []

var _stations: Array = []      # [{id, name, kind}]
var _params: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func setup(stations: Array, params: Dictionary, rng: RandomNumberGenerator) -> void:
	_stations = stations
	_params = params
	_rng = rng
	offer_pair()


func station_name(id: String) -> String:
	for st in _stations:
		if String(st.get("id", "")) == id:
			return String(st.get("name", id))
	return id


func offer_text(i: int) -> String:
	if i >= offered.size():
		return ""
	var c: Dictionary = offered[i]
	if String(c.get("kind", "")) == "cargo":
		return "%d crates to %s · %dc" % [int(c.count), station_name(String(c.station)), int(c.coins)]
	return "%d people to %s · %dc" % [int(c.count), station_name(String(c.station)), int(c.coins)]


func choose(i: int) -> void:
	if i < 0 or i >= offered.size():
		return
	active = offered[i]
	offered = []


func progress_text() -> String:
	if active.is_empty():
		return ""
	var kind := String(active.get("kind", ""))
	var what := "crates" if kind == "cargo" else "people"
	return "%d/%d %s to %s" % [
		int(active.get("progress", 0)), int(active.get("count", 0)),
		what, station_name(String(active.get("station", ""))),
	]


## Feed a stop's deliveries; returns a completion dict or null.
func on_delivery(station_id: String, pax: int, cargo: int) -> Variant:
	if active.is_empty():
		return null
	var kind := String(active.get("kind", ""))
	if String(active.get("station", "")) != station_id:
		return null
	if kind == "cargo":
		active["progress"] = int(active.get("progress", 0)) + cargo
	else:
		active["progress"] = int(active.get("progress", 0)) + pax
	if int(active.get("progress", 0)) >= int(active.get("count", 0)):
		var result := {
			"type": "complete",
			"coins": int(active.get("coins", 0)),
			"points": int(active.get("points", 0)),
			"text": "Contract done: %s!" % station_name(String(active.get("station", ""))),
		}
		active = {}
		offer_pair()
		return result
	return null


func offer_pair() -> void:
	offered = [_make_contract(), _make_contract()]
	# Make the pair genuinely different (target or kind).
	var a: Dictionary = offered[0]
	var b: Dictionary = offered[1]
	var guard := 0
	while String(b.get("station", "")) == String(a.get("station", "")) \
			and String(b.get("kind", "")) == String(a.get("kind", "")) and guard < 8:
		b = _make_contract()
		guard += 1
	offered[1] = b


func _make_contract() -> Dictionary:
	var kinds: Array = _params.get("kinds", ["passengers", "cargo"])
	var kind := String(kinds[_rng.randi_range(0, kinds.size() - 1)])
	if kind != "passengers" and kind != "cargo":
		kind = "passengers"
	# Only offer runs that can actually be completed: cargo must go to a stop
	# that accepts deliveries (network sinks), people to a stop where they
	# can alight (passenger stops). Main passes both flags per station; the
	# Places fallbacks keep older callers/tests working.
	var pool: Array = []
	for st in _stations:
		var st_kind := String(st.get("kind", ""))
		var fits := false
		if kind == "cargo":
			fits = bool(st.get("cargo_sink", Places.receives_cargo(st_kind)))
		else:
			fits = bool(st.get("takes_pax", Places.takes_passengers(st_kind)))
		if fits:
			pool.append(st)
	if pool.is_empty():
		pool = _stations
	var target: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
	var lo := int(_params.get("target_lo", 2))
	var hi := int(_params.get("target_hi", 4))
	var count := _rng.randi_range(lo, maxi(hi, lo))
	var per := int(_params.get("reward_per_unit", 6))
	var bonus := int(_params.get("completion_bonus", 15))
	return {
		"kind": kind,
		"station": String(target.get("id", "")),
		"count": count,
		"progress": 0,
		"coins": count * per + bonus,
		"points": 15 + count * 5,
	}