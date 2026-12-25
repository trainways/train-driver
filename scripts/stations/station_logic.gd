## station_logic.gd — stop detection, grading and passenger/cargo transfer.
##
## Pure state machine per station, driven every frame by Main with the
## train's current state. All gameplay-critical maths lives here (no nodes,
## no rendering) so it is fully headless-testable.
##
## Event dictionaries returned from tick():
##   {"type": "resolved", "station": id, "grade": "perfect"|"good"|"ok",
##    "coins": int, "delivered_pax": int, "boarded": int,
##    "delivered_cargo": int, "loaded": int}
##   {"type": "missed", "station": id}
extends RefCounted
class_name StationLogic


var id := ""
var station_name := ""
var kind := "passenger"          # "passenger" | "freight"
var s_stop := 0.0                # arc length of the ideal stopping point
var zone_half := 5.0             # stop zone half-width (metres) — a forgiving band
var dwell_needed := 1.2          # seconds nearly-stopped before it counts
var stop_speed := 0.2            # below this speed counts as stopped
var destinations: Array = []     # other passenger station ids (for boarding)

var waiting_pax := 0
var cargo_demand := 0
## Per-visit micro-task state (reset whenever the train re-approaches).
var task_done := false
var saluted := false

var pax_regen_per := 12.0        # seconds per arriving passenger
var cargo_regen_per := 10.0      # seconds per arriving crate

var _pax_t := 0.0
var _cargo_t := 0.0
var _dwell := 0.0
var _in_zone := false
var _resolved := false
var _passed_no_stop := false


func setup_initial(rng: RandomNumberGenerator) -> void:
	if kind == "passenger":
		waiting_pax = rng.randi_range(3, 6)
	else:
		cargo_demand = rng.randi_range(4, 7)


static func grade_for(err_abs: float) -> String:
	if err_abs <= 2.0:
		return "perfect"
	if err_abs <= 4.0:
		return "good"
	return "ok"


## Advance one frame. Mutates `train` ({pax: {dest_id: n}, cargo: int})
## and returns an event dictionary or null.
## ctx: {"fares": Dictionary, "pax_cap": int, "cargo_cap": int,
##       "rng": RandomNumberGenerator, "loop_length": float,
##       "closed": bool, "cargo_sources": Array, "cargo_sinks": Array}
## True once the current approach has been resolved (cleared when the train
## leaves the stop zone and comes back for another visit).
func is_resolved() -> bool:
	return _resolved


func tick(train_s: float, train_v: float, dt: float, train: Dictionary, ctx: Dictionary) -> Variant:
	_regen(dt, ctx if ctx != null else {})
	# Closed circuits measure distance the short way round; open routes use a
	# plain signed difference (no wrap-around past the ends).
	var delta := train_s - s_stop
	if bool(ctx.get("closed", true)):
		delta = LineCurve.wrapped_delta(train_s, s_stop, _loop_len(ctx))
	var ad := absf(delta)
	var ev: Variant = null
	if ad <= zone_half:
		if not _in_zone:
			_in_zone = true
			_resolved = false
			_passed_no_stop = false
			_dwell = 0.0
			task_done = false
			saluted = false
		if train_v > stop_speed * 2.5:
			_passed_no_stop = true
		elif train_v <= stop_speed:
			_dwell += dt
			if _dwell >= dwell_needed and not _resolved:
				_resolved = true
				ev = _resolve(ad, train, ctx)
	else:
		if _in_zone:
			_in_zone = false
			if _passed_no_stop and not _resolved:
				ev = {"type": "missed", "station": id}
			_passed_no_stop = false
			_dwell = 0.0
	return ev


func _resolve(err_abs: float, train: Dictionary, ctx: Dictionary) -> Dictionary:
	var fares: Dictionary = ctx.get("fares", {})
	var grade := grade_for(err_abs)
	var mult := 1.0
	var bonus := 0
	match grade:
		"perfect":
			mult = float(fares.get("perfect_mult", 2.0))
			bonus = int(fares.get("perfect_bonus", 5))
		"good":
			mult = float(fares.get("good_mult", 1.5))
			bonus = int(fares.get("good_bonus", 2))

	var result := {
		"type": "resolved",
		"station": id,
		"grade": grade,
		"coins": 0,
		"delivered_pax": 0,
		"boarded": 0,
		"delivered_cargo": 0,
		"loaded": 0,
		"fine": 0,
		"accuracy": 100,
	}
	# How squarely the mark was hit: 100% dead centre, 0% at the zone edge.
	result["accuracy"] = clampi(int(round(100.0 * (1.0 - minf(err_abs / maxf(zone_half, 0.1), 1.0)))), 0, 100)
	if grade == "ok":
		result["fine"] = 5
	var coins := 0

	# Cargo follows the network's roles: sources load crates, sinks accept
	# deliveries (freight stations are always both, for legacy lines).
	var sources: Array = ctx.get("cargo_sources", ["freight"])
	var sinks: Array = ctx.get("cargo_sinks", ["freight"])
	var is_source: bool = Places.is_cargo_source(kind, sources)
	var is_sink: bool = Places.is_cargo_sink(kind, sinks)
	if is_source or is_sink:
		if is_sink:
			var delivered := int(train.get("cargo", 0))
			if delivered > 0:
				coins += int(round(float(delivered) * float(fares.get("cargo_base", 5)) * mult))
				train["cargo"] = 0
				result["delivered_cargo"] = delivered
		if is_source:
			var free := int(ctx.get("cargo_cap", 0))
			var load := mini(cargo_demand, maxi(free, 0))
			if load > 0:
				train["cargo"] = int(train.get("cargo", 0)) + load
				cargo_demand -= load
				result["loaded"] = load

	if Places.takes_passengers(kind):
		var onboard: Dictionary = train.get("pax", {})
		var here := int(onboard.get(id, 0))
		if here > 0:
			onboard[id] = here - here
			coins += int(round(float(here) * float(fares.get("passenger_base", 3)) * mult))
			result["delivered_pax"] = here
		var total := 0
		for k in onboard:
			total += int(onboard[k])
		var free_pax := int(ctx.get("pax_cap", 0)) - total
		var board := mini(waiting_pax, maxi(free_pax, 0))
		if board > 0:
			var rng: RandomNumberGenerator = ctx.get("rng", null)
			for _i in range(board):
				var dest: String = _random_dest(rng)
				onboard[dest] = int(onboard.get(dest, 0)) + 1
			waiting_pax -= board
			result["boarded"] = board

	if result["delivered_pax"] > 0 or result["delivered_cargo"] > 0:
		coins += bonus if (grade != "ok") else 0
	result["coins"] = coins
	return result


func _random_dest(rng: RandomNumberGenerator) -> String:
	var options: Array = destinations.duplicate()
	options.erase(id)
	if options.is_empty():
		return id
	if rng == null:
		return options[0]
	return options[rng.randi_range(0, options.size() - 1)]


func _regen(dt: float, ctx: Dictionary = {}) -> void:
	if Places.takes_passengers(kind):
		if waiting_pax < 8:
			_pax_t += dt
			if _pax_t >= pax_regen_per:
				_pax_t = 0.0
				waiting_pax += 1
		return
	# Only loading stops (network `cargo_roles.sources`) grow a crate supply;
	# sinks accept any delivery without needing a stock of their own.
	var sources: Array = ctx.get("cargo_sources", Places.DEFAULT_CARGO_SOURCES)
	if Places.is_cargo_source(kind, sources) and cargo_demand < 8:
		_cargo_t += dt
		if _cargo_t >= cargo_regen_per:
			_cargo_t = 0.0
			cargo_demand += 1


## Loop length is injected via ctx to keep this class dependency-free.
static func _loop_len(ctx: Dictionary) -> float:
	return float(ctx.get("loop_length", 700.0))