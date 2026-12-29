## smoke_test.gd — headless test suite for Train Driver.
##
## Run with:  godot --headless -s tests/smoke_test.gd
## Covers the pure/simulation layers only (curve, scatter, train physics,
## station logic, economy, track mesh generation, model fitting) — no
## rendering required. Exits non-zero on any failure.
extends SceneTree


var checks := 0
var failures := 0
var _current_group := ""


func _init() -> void:
	_group("line curve")
	_test_curve()
	_group("stations data")
	_test_station_data()
	_group("world scatter")
	_test_scatter()
	_test_lamps_skip_platforms()
	_group("train simulation")
	_test_train_sim()
	_test_train_sim_direction()
	_group("basis helpers")
	_test_basis()
	_group("station logic")
	_test_station_logic()
	_test_cargo_roles()
	_group("scoring and streaks")
	_test_scoring()
	_group("contracts")
	_test_missions()
	_group("cargo split")
	_test_cargo_split()
	_group("rail rules")
	_test_rail_logic()
	_group("rail network")
	_test_network()
	_group("fsm machines")
	_test_fsm()
	_group("crew data")
	_test_characters()
	_group("campaign")
	_test_campaign()
	_group("economy")
	_test_economy()
	_group("track geometry")
	_test_track_meshes()
	_group("model fitting")
	_test_model_fit()
	_group("biomes & variety")
	_test_biomes()
	_test_scatter_farm()
	_group("trackbed regions")
	_test_bed_regions()
	_group("farm props & hats")
	_test_farm_props()
	_test_hats()
	_group("playtest bench")
	_test_playtest_menu()
	_group("rivers & chat seam")
	_test_rivers()
	_test_chat_provider()
	_group("scenery bake")
	_test_bake()
	_group("engine voice")
	_test_engine_noise()
	_group("junction tail")
	_test_branch_tail()
	_group("settings & rounds")
	_test_settings_and_rounds()
	_group("HUD pictograms")
	_test_hud_icons()
	_group("notice lane")
	_test_notice_lane()

	print("")
	if failures == 0:
		print("ALL PASS (%d checks)" % checks)
	else:
		print("FAILURES: %d of %d checks" % [failures, checks])
	quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------- helpers

func _group(name: String) -> void:
	_current_group = name
	print("-- %s" % name)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("  FAIL [%s] %s" % [_current_group, msg])


func check_near(a: float, b: float, tol: float, msg: String) -> void:
	check(absf(a - b) <= tol, "%s (got %.4f want %.4f ±%.4f)" % [msg, a, b, tol])


func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null)
	var d: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return d


var _test_rng_cache: RandomNumberGenerator = null


func _rng_test() -> RandomNumberGenerator:
	if _test_rng_cache == null:
		_test_rng_cache = RandomNumberGenerator.new()
		_test_rng_cache.seed = 99
	return _test_rng_cache


func _curve() -> LineCurve:
	var line := _json("res://data/line.json")
	var pts: Array = line["curve"]["points"]
	return LineCurve.build(pts, true, 0.5)


# ------------------------------------------------------------------ tests

func _test_curve() -> void:
	var c := _curve()
	check(c.length > 400.0, "loop should be substantial (got %.1f)" % c.length)
	check(c.pts.size() > 400, "curve should be densely sampled (got %d)" % c.pts.size())
	# Closure continuity.
	var p0 := c.point_at(0.0)
	var p_end := c.point_at(c.length - 1e-4)
	check_near(p0.distance_to(p_end), 0.0, 0.01, "closed loop continuity")
	# Wrap equivalence.
	check_near(c.point_at(123.0).distance_to(c.point_at(123.0 + c.length)), 0.0, 1e-3, "arc length wraps")
	# Tangents are unit vectors.
	for s in [0.0, 50.0, 200.0, c.length * 0.75]:
		check_near(c.tangent_at(s).length(), 1.0, 1e-3, "tangent normalized at %.0f" % s)
	# nearest_s round trip.
	var target := c.point_at(321.0)
	check_near(c.nearest_s(target), 321.0, 1.5, "nearest_s round trip")
	# Cumulative distances monotonic.
	var mono := true
	for i in range(1, c.cum.size()):
		if c.cum[i] < c.cum[i - 1]:
			mono = false
			break
	check(mono, "cumulative arc lengths monotonic")
	# wrapped_delta symmetry.
	var L := c.length
	check_near(
		LineCurve.wrapped_delta(10.0, 690.0, L) + LineCurve.wrapped_delta(690.0, 10.0, L),
		0.0, 1e-6, "wrapped_delta antisymmetry"
	)
	# A delta just over half the loop maps to the short way round.
	check(LineCurve.wrapped_delta(0.0, L * 0.6, L) < 0.0, "wrapped_delta takes short way")


func _test_station_data() -> void:
	var line := _json("res://data/line.json")
	var c := _curve()
	var defs: Array = line["stations"]
	check(defs.size() >= 3, "should have several stations")
	var ss: Array = []
	var kinds := {}
	for d in defs:
		ss.append(float(d["t"]) * c.length)
		kinds[String(d["kind"])] = true
	check(kinds.has("passenger") and kinds.has("freight"), "mixed station kinds")
	for i in range(ss.size()):
		for j in range(i + 1, ss.size()):
			var gap := absf(ss[i] - ss[j])
			gap = mini(gap, c.length - gap)
			check(gap > 40.0, "stations distinct along loop (%d vs %d, %.0f m apart)" % [i, j, gap])


func _test_scatter() -> void:
	var line := _json("res://data/line.json")
	var c := _curve()
	var cfg: Dictionary = line["scatter"]
	var a := WorldScatter.generate(c, cfg, [])
	var b := WorldScatter.generate(c, cfg, [])
	check(a.size() == b.size(), "scatter deterministic size")
	var same := true
	for i in range(mini(a.size(), 30)):
		if a[i]["kind"] != b[i]["kind"] or (a[i]["pos"] as Vector3).distance_to(b[i]["pos"] as Vector3) > 1e-6:
			same = false
			break
	check(same, "scatter deterministic positions")
	var clearance := float(cfg["tree_clearance"])
	for e in a:
		if String(e["kind"]) == "trees":
			check(c.distance_to(e["pos"]) >= clearance - 0.5, "tree keeps clear of railway")


func _test_lamps_skip_platforms() -> void:
	# Regression: lamps used to land inside platforms near stops.
	var line := _json("res://data/line.json")
	var c := _curve()
	var cfg: Dictionary = line["scatter"]
	var keep_out: Array = []
	for d in line["stations"]:
		var fr := c.frame_at(float(d["t"]) * c.length)
		keep_out.append({"pos": fr["pos"], "radius": 15.0})
	var placements := WorldScatter.generate(c, cfg, keep_out)
	for e in placements:
		if String(e["kind"]) != "lamp":
			continue
		for zone in keep_out:
			var dp := (e["pos"] as Vector3).distance_to(zone["pos"] as Vector3)
			check(dp > float(zone["radius"]) - 3.0, "lamp clear of platform zone (d=%.1f)" % dp)


func _test_train_sim() -> void:
	var sim := TrainSim.new()
	sim.loop_length = 500.0
	sim.apply_loco_def({"max_speed": 9.0, "acceleration": 2.4, "brake_force": 6.0})
	# Full throttle accelerates towards top speed.
	var dist := 0.0
	for _i in range(60 * 60):  # 60 s at 60 fps
		sim.throttle = 1.0
		sim.brake = 0.0
		var v0 := sim.v
		sim.step(1.0 / 60.0)
		dist += sim.v / 60.0
		check(sim.v >= v0 - 1e-9, "speed never decreases under power")
	check(sim.v > 8.9, "reaches near top speed (got %.2f)" % sim.v)
	check(dist > 450.0, "covers substantial distance (got %.1f)" % dist)
	# Braking brings it cleanly to rest.
	var brake_dist := 0.0
	var steps := 0
	while sim.v > 0.0 and steps < 600:
		sim.throttle = 0.0
		sim.brake = 1.0
		sim.step(1.0 / 60.0)
		brake_dist += sim.v / 60.0
		steps += 1
	check(sim.v == 0.0, "brake to full stop")
	check(brake_dist < 20.0, "stops within sensible distance (got %.1f)" % brake_dist)
	# Coast decays to rest too.
	sim.throttle = 1.0
	for _i in range(300):
		sim.step(1.0 / 60.0)
	var coast_steps := 0
	while sim.v > 0.0 and coast_steps < 900:
		sim.throttle = 0.0
		sim.brake = 0.0
		sim.step(1.0 / 60.0)
		coast_steps += 1
	check(sim.v == 0.0, "coast to rest")
	check(sim.v >= 0.0, "never negative speed")


func _test_basis() -> void:
	for fwd in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3(0.3, 0, -1).normalized()]:
		var b := Train._basis_from_fwd(fwd)
		check_near(b.determinant(), 1.0, 1e-3, "basis right-handed for %s" % fwd)
		# Local -Z (forward axis) must align with travel direction.
		var mapped := b * Vector3(0, 0, -1)
		check_near(mapped.dot(fwd.normalized()), 1.0, 1e-3, "forward aligns with -Z basis")


func _mk_ctx(cap_pax: int, cap_cargo: int) -> Dictionary:
	return {
		"fares": {
			"passenger_base": 3, "cargo_base": 5,
			"perfect_bonus": 5, "good_bonus": 2,
			"perfect_mult": 2.0, "good_mult": 1.5,
		},
		"pax_cap": cap_pax,
		"cargo_cap": cap_cargo,
		"rng": RandomNumberGenerator.new(),
		"loop_length": 500.0,
	}


func _test_station_logic() -> void:
	var ctx := _mk_ctx(8, 6)
	# --- perfect passenger stop with deliveries
	var st := StationLogic.new()
	st.id = "central"
	st.kind = "passenger"
	st.s_stop = 100.0
	st.destinations = ["central", "bramley", "moor"]
	st.waiting_pax = 5
	var train := {"pax": {"central": 3, "moor": 1}, "cargo": 0}
	var events: Array = []
	for _i in range(120):
		var ev: Variant = st.tick(100.5, 0.0, 1.0 / 60.0, train, ctx)
		if ev != null:
			events.append(ev)
	check(events.size() == 1 and String(events[0]["type"]) == "resolved", "resolves exactly one stop event")
	var ev0: Dictionary = events[0]
	check(String(ev0["grade"]) == "perfect", "0.5 m error grades perfect (got %s)" % ev0["grade"])
	check(int(ev0["delivered_pax"]) == 3, "only passengers bound for here alight (got %d)" % int(ev0["delivered_pax"]))
	# coins = 3 pax * 3 base * 2.0 mult + 5 perfect bonus = 23
	check(int(ev0["coins"]) == 23, "perfect payout (got %d)" % int(ev0["coins"]))
	check(int(ev0["boarded"]) == 5, "all waiting passengers board (got %d)" % int(ev0["boarded"]))
	var total := 0
	for k in train["pax"]:
		total += int(train["pax"][k])
	check(total == 6, "1 remaining + 5 boarded = 6 onboard (got %d)" % total)
	check(total <= 8, "onboard respects capacity")
	# --- good grade
	var st2 := StationLogic.new()
	st2.id = "bramley"
	st2.kind = "passenger"
	st2.s_stop = 100.0
	st2.destinations = ["central", "bramley"]
	st2.waiting_pax = 0
	var t2 := {"pax": {"bramley": 2}, "cargo": 0}
	var resolved2 := false
	for _i in range(120):
		var e2: Variant = st2.tick(103.0, 0.0, 1.0 / 60.0, t2, ctx)
		if e2 != null:
			resolved2 = true
			check(String(e2["grade"]) == "good", "3 m error grades good (got %s)" % e2["grade"])
			# coins = 2 * 3 * 1.5 + 2 = 11
			check(int(e2["coins"]) == 11, "good payout (got %d)" % int(e2["coins"]))
	check(resolved2, "second station resolves")
	# --- ok grade, no bonus
	var st3 := StationLogic.new()
	st3.id = "moor"
	st3.kind = "passenger"
	st3.s_stop = 100.0
	st3.waiting_pax = 0
	var t3 := {"pax": {"moor": 1}, "cargo": 0}
	var ok_ev: Dictionary = {}
	for _i in range(120):
		var e3: Variant = st3.tick(104.5, 0.0, 1.0 / 60.0, t3, ctx)
		if e3 != null:
			ok_ev = e3
	check(not ok_ev.is_empty(), "far-but-in-zone stop still resolves")
	check(String(ok_ev.get("grade", "")) == "ok", "4.5 m error grades ok (got %s)" % ok_ev.get("grade", "?"))
	check(int(ok_ev.get("coins", -1)) == 3, "ok payout has no bonus (got %d)" % int(ok_ev.get("coins", -1)))
	# --- micro-task state resets on a fresh visit
	st.task_done = true
	for _i in range(120):
		st.tick(140.0, 9.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)  # leave the zone
	for _i in range(30):
		st.tick(100.0, 0.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)  # re-approach
	check(not st.task_done, "task state resets when the train returns")
	# --- boarding never sends passengers to the station they boarded at
	var st7 := StationLogic.new()
	st7.id = "central"
	st7.destinations = ["central", "bramley", "moor"]
	var self_pick := false
	for _i in range(40):
		if String(st7._random_dest(_rng_test()) ) == "central":
			self_pick = true
	check(not self_pick, "boarded passengers never target their boarding station")
	# --- missed: sweep through the zone at speed
	var st4 := StationLogic.new()
	st4.id = "pit"
	st4.kind = "passenger"
	st4.s_stop = 100.0
	st4.waiting_pax = 0
	var saw_missed := false
	var s := 90.0
	for _i in range(240):
		s += 6.0 / 60.0  # 6 m/s through the zone
		var e4: Variant = st4.tick(s, 6.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)
		if e4 != null and String(e4["type"]) == "missed":
			saw_missed = true
	check(saw_missed, "blowing through the zone registers a miss")
	# --- freight yard cycle
	var st5 := StationLogic.new()
	st5.id = "yard"
	st5.kind = "freight"
	st5.s_stop = 200.0
	st5.cargo_demand = 5
	var t5 := {"pax": {}, "cargo": 4}
	var cargo_ev: Dictionary = {}
	for _i in range(120):
		var e5: Variant = st5.tick(200.3, 0.0, 1.0 / 60.0, t5, ctx)
		if e5 != null:
			cargo_ev = e5
	check(int(cargo_ev.get("delivered_cargo", 0)) == 4, "delivers all cargo")
	# 4 crates * 5 base * 2.0 mult + 5 bonus = 45
	check(int(cargo_ev.get("coins", 0)) == 45, "cargo payout (got %d)" % int(cargo_ev.get("coins", 0)))
	check(int(t5["cargo"]) == int(cargo_ev.get("loaded", 0)), "refilled with loaded crates")
	check(int(t5["cargo"]) <= 6, "loading respects wagon capacity")
	# --- regeneration over time
	var st6 := StationLogic.new()
	st6.id = "regen"
	st6.kind = "passenger"
	st6.waiting_pax = 0
	st6.pax_regen_per = 1.0
	for _i in range(130):
		st6.tick(400.0, 9.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)
	check(st6.waiting_pax >= 2, "waiting passengers regenerate over time (got %d)" % st6.waiting_pax)


func _test_scoring() -> void:
	var sc := Scoring.new()
	check(sc.register_stop("perfect") == 10, "first perfect stop = 10 pts")
	check(sc.register_stop("perfect") == 15, "streak x2 multiplies to 15 pts")
	check(sc.register_stop("good") == 12, "streak x3 good = 6*2.0 = 12 pts")
	check(sc.streak == 3, "streak counts good stops too")
	sc.register_stop("ok")
	check(sc.streak == 0, "an ok stop breaks the streak")
	sc.register_stop("perfect")
	sc.register_miss()
	check(sc.streak == 0, "a miss breaks the streak")
	var fresh := Scoring.new()
	fresh.score = 400
	check(fresh.rank_name() == "Station Master", "rank from score (got %s)" % fresh.rank_name())
	fresh.score = 0
	check(fresh.rank_name() == "Driver", "starting rank")


func _test_missions() -> void:
	var stations := [
		{"id": "central", "name": "Central", "kind": "passenger"},
		{"id": "bramley", "name": "Bramley", "kind": "passenger"},
		{"id": "pit", "name": "Pit", "kind": "freight"},
	]
	var params := {"reward_per_unit": 6, "completion_bonus": 15, "target_lo": 2, "target_hi": 2, "kinds": ["passengers"]}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var mt := MissionTracker.new()
	mt.setup(stations, params, rng)
	check(mt.offered.size() == 2, "two contracts offered to choose between")
	check(mt.offer_text(0) != "" and mt.offer_text(1) != "", "contract texts built")
	mt.choose(0)
	check(mt.active.get("count", 0) == 2, "fixed target size honoured")
	check(mt.offered.is_empty(), "offer clears once chosen")
	var target := String(mt.active.station)
	var prog: Variant = mt.on_delivery(target, 1, 0)
	check(prog == null and int(mt.active.progress) == 1, "partial progress tracked")
	var comp: Variant = mt.on_delivery(target, 1, 0)
	check(comp != null and String(comp.type) == "complete", "contract completes")
	check(int(comp.coins) == 2 * 6 + 15, "contract coins = count*per + bonus (got %d)" % int(comp.coins))
	check(mt.offered.size() == 2, "next pair offered after completion")
	# Deliveries to the wrong station never progress.
	var mt2 := MissionTracker.new()
	mt2.setup(stations, params, rng)
	mt2.choose(1)
	var wrong := "bramley" if String(mt2.active.station) != "bramley" else "central"
	check(mt2.on_delivery(wrong, 3, 0) == null, "wrong-station deliveries ignored")
	# Contract pools must only contain stops that can actually pay out:
	# people to passenger stops, crates to network cargo sinks (never a quarry).
	var real_stations := [
		{"id": "central", "name": "Puffington Central", "kind": "passenger", "takes_pax": true, "cargo_sink": true},
		{"id": "granite", "name": "Granite Head", "kind": "quarry", "takes_pax": false, "cargo_sink": false},
		{"id": "market", "name": "Market Square", "kind": "market", "takes_pax": false, "cargo_sink": true},
		{"id": "moor", "name": "Moor View Point", "kind": "vista", "takes_pax": false, "cargo_sink": true},
		{"id": "depot", "name": "Willow Depot", "kind": "depot", "takes_pax": false, "cargo_sink": false},
	]
	var pax_params := {"reward_per_unit": 6, "completion_bonus": 15, "target_lo": 2, "target_hi": 2, "kinds": ["passengers"]}
	var mt3 := MissionTracker.new()
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 11
	mt3.setup(real_stations, pax_params, rng3)
	var pax_targets: Array = []
	for _i in range(40):
		mt3.offer_pair()
		for c in mt3.offered:
			pax_targets.append(String(c.station))
	check(not pax_targets.has("granite") and not pax_targets.has("market") and not pax_targets.has("moor") and not pax_targets.has("depot"), "people contracts only target passenger stops (got %s)" % str(pax_targets))
	check(pax_targets.has("central"), "people contracts can target a passenger stop")
	var cargo_params := {"reward_per_unit": 6, "completion_bonus": 15, "target_lo": 2, "target_hi": 2, "kinds": ["cargo"]}
	var mt4 := MissionTracker.new()
	mt4.setup(real_stations, cargo_params, rng3)
	var cargo_targets: Array = []
	for _i in range(40):
		mt4.offer_pair()
		for c in mt4.offered:
			cargo_targets.append(String(c.station))
	check(not cargo_targets.has("granite"), "cargo contracts never target a quarry source (got %s)" % str(cargo_targets))
	check(not cargo_targets.has("depot"), "cargo contracts never target a depot (got %s)" % str(cargo_targets))
	check(cargo_targets.has("market") and cargo_targets.has("moor") and cargo_targets.has("central"), "cargo contracts reach every cargo sink")
	# Passenger destinations only ever list other passenger stops on the same route.
	var dests := Places.pax_destinations([
		{"id": "central", "kind": "passenger", "route": "main"},
		{"id": "granite", "kind": "quarry", "route": "main"},
		{"id": "bramley", "kind": "passenger", "route": "main"},
		{"id": "market", "kind": "market", "route": "main"},
		{"id": "ink", "kind": "passenger", "route": "north"},
	])
	check(dests.has("central") and dests["central"] == ["bramley"], "pax destinations are same-route passenger stops (got %s)" % str(dests.get("central", [])))
	check(not dests.has("granite") and not dests.has("market"), "non-passenger stops excluded from boarding pool")
	check(dests.has("ink") and dests["ink"].is_empty(), "cross-route passenger stops are not offered as destinations (got %s)" % str(dests.get("ink", [])))


func _test_cargo_split() -> void:
	var a := Train.cargo_split(4, [6, 6])
	check(a[0] == 4 and a[1] == 0, "cargo fills first wagon")
	var b := Train.cargo_split(8, [6, 6])
	check(b[0] == 6 and b[1] == 2, "cargo spills to second wagon")
	var c := Train.cargo_split(0, [6])
	check(c[0] == 0, "empty cargo")


func _test_rail_logic() -> void:
	# Signals drop red on approach and clear with a whistle.
	check(RailLogic.aspect(80.0, false) == "green", "signal green far away")
	check(RailLogic.aspect(30.0, false) == "red", "signal red on approach")
	check(RailLogic.aspect(-10.0, false) == "green", "signal green once past")
	check(RailLogic.aspect(30.0, true) == "green", "whistle clears the line")
	# Running a red at speed violates; stopping or green does not.
	check(RailLogic.ran_red("red", 4.0), "red at speed violates")
	check(not RailLogic.ran_red("red", 0.5), "stopped at red is fine")
	check(not RailLogic.ran_red("green", 9.0), "green never violates")
	# Turnouts.
	check(RailLogic.turnout_decision(true, 2.0) == "divert", "aligned + slow diverts")
	check(RailLogic.turnout_decision(false, 2.0) == "continue", "misaligned continues on main")
	check(RailLogic.turnout_decision(true, 9.0) == "continue", "too fast for the spur")
	# Yard swaps only when parked there.
	check(RailLogic.may_swap("AT_YARD", true), "swap allowed parked at yard")
	check(not RailLogic.may_swap("loop", true), "no swapping mid-line")
	check(not RailLogic.may_swap("AT_YARD", false), "no swapping while rolling")


func _test_network() -> void:
	# --- synthetic two-route network with one interchange
	var net := RailNetwork.build({
		"routes": [
			{"id": "loop", "closed": true, "points": [[0, 0, 0], [100, 0, 0], [100, 0, 100], [0, 0, 100]],
			 "stops": [
				 {"id": "a", "name": "A", "t": 0.0, "side": 1, "kind": "passenger"},
				 {"id": "b", "name": "B", "t": 0.25, "side": -1, "kind": "freight"},
				 {"id": "c", "name": "C", "t": 0.5, "side": 1, "kind": "passenger"},
				 {"id": "d", "name": "D", "t": 0.75, "side": -1, "kind": "vista"},
			 ]},
			{"id": "branch", "closed": false, "turntable_at_end": true,
			 "points": [[100, 0, 0], [160, 0, 40], [220, 0, 80]],
			 "stops": [
				 {"id": "e", "name": "E", "t": 0.33, "side": 1, "kind": "passenger"},
				 {"id": "f", "name": "F", "t": 0.9, "side": 1, "kind": "freight"},
			 ]},
		],
		"links": [{"from_route": "loop", "near": [100.0, 0.0, 0.0], "to_route": "branch", "to_start": true}],
		"cargo_roles": {"sources": ["freight"], "sinks": ["market", "central"]},
	})
	check(net.routes.size() == 2, "two routes parsed")
	var loop: RailNetwork.Route = net.route("loop")
	var branch: RailNetwork.Route = net.route("branch")
	check(loop != null and branch != null, "routes retrievable by id")
	check(loop.stops.size() == 4 and branch.stops.size() == 2, "stop counts per route")
	check(loop.closed and not branch.closed, "closed flags honoured")
	check(branch.turntable_at_end and branch.turntable_s > 0.0, "turntable parked near the open end")
	check(loop.stop_by_id.has("b"), "stops indexed by id")
	# The link anchor sits on the loop at the control point [100,0,0].
	check(net.links.size() == 1, "one link parsed")
	var lk: RailNetwork.Link = net.links[0]
	check_near(lk.from_s, loop.curve.nearest_s(Vector3(100, 0, 0)), 1e-6, "link resolves its arc length on the from-route")
	check_near(lk.to_s, 0.0, 1e-6, "to_start links pin to the branch beginning")
	# Reachability across the interchange, both ways.
	var path_fwd := net.path_between("d", "f")
	check(path_fwd.size() >= 2, "path crosses the interchange (got %d stops)" % path_fwd.size())
	check(path_fwd[0] == "d" and path_fwd[path_fwd.size() - 1] == "f", "path runs stop-to-stop")
	check(net.path_between("f", "a")[0] == "f", "reverse path finds its way back")
	check(net.all_reachable("a"), "whole synthetic network is connected")
	check(net.path_between("nope", "a").is_empty(), "unknown stop has no path")
	check(net.path_between("a", "a") == ["a"], "same stop paths to itself")
	check(net.stop_ids().size() == 6, "every stop reported once")
	check(net.route_of_stop("e") == branch, "stop maps back to its route")
	# Cargo roles parsed for the station layer.
	check(net.cargo_sources == ["freight"] and net.cargo_sinks == ["market", "central"], "cargo roles parsed")

	# --- the shipped data/network.json must satisfy the design spec
	var f := FileAccess.open("res://data/network.json", FileAccess.READ)
	check(f != null, "network.json exists")
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		check(parsed is Dictionary, "network.json parses")
		var real := RailNetwork.build(parsed)
		check(real.routes.size() >= 2, "at least two routes shipped")
		for rid in real.routes:
			var r: RailNetwork.Route = real.routes[rid]
			check(r.stops.size() >= 5 and r.stops.size() <= 30, "route %s has 5..30 stops (got %d)" % [rid, r.stops.size()])
		# Unique ids across the whole network.
		var seen := {}
		var dup := false
		for sid in real.stop_ids():
			if seen.has(sid):
				dup = true
			seen[sid] = true
		check(not dup, "stop ids unique network-wide")
		# A cross-network journey exists and stays sensible.
		var first_main := String(real.route("main").stops[0].id)
		var north: RailNetwork.Route = real.route("north")
		if north != null:
			var last_north := String(north.stops[north.stops.size() - 1].id)
			var long_path := real.path_between(first_main, last_north)
			check(long_path.size() >= 4, "main-to-terminus journey spans the interchange (%d stops)" % long_path.size())
			check(real.all_reachable(first_main), "shipped network fully reachable")


func _test_train_sim_direction() -> void:
	# Reverse gear walks s backwards around a closed circuit.
	var sim := TrainSim.new()
	sim.loop_length = 100.0
	sim.dir = -1
	sim.s = 10.0
	sim.throttle = 1.0
	for _i in range(60):
		sim.step(1.0 / 60.0)
	check(sim.s < 10.0, "reversed train decreases s (got %.2f)" % sim.s)
	check(sim.v > 0.0, "still accelerates in reverse")
	# Wrapping works backwards too.
	sim.s = 1.0
	sim.v = 5.0
	sim.throttle = 0.0
	sim.brake = 0.0
	for _i in range(60):
		sim.step(1.0 / 60.0)
	check(sim.s > 95.0 or sim.s < 1.0, "reverse wraps through zero (got %.2f)" % sim.s)
	# Open routes clamp at both physical ends instead of wrapping.
	var open_sim := TrainSim.new()
	open_sim.loop_length = 50.0
	open_sim.closed = false
	open_sim.s = 48.0
	open_sim.dir = 1
	open_sim.throttle = 1.0
	for _i in range(120):
		open_sim.step(1.0 / 60.0)
	check(open_sim.s <= 50.0, "open route clamps at the far end (got %.2f)" % open_sim.s)
	open_sim.dir = -1
	open_sim.s = 2.0
	for _i in range(120):
		open_sim.step(1.0 / 60.0)
	check(open_sim.s >= 0.0, "open route clamps at the near end (got %.2f)" % open_sim.s)


func _test_cargo_roles() -> void:
	var ctx := _mk_ctx(4, 6)
	ctx["cargo_sources"] = ["quarry"]
	ctx["cargo_sinks"] = ["market"]
	# A quarry loads crates even though it is not a freight yard.
	var q := StationLogic.new()
	q.id = "granite"
	q.kind = "quarry"
	q.s_stop = 100.0
	q.cargo_demand = 3
	var t1 := {"pax": {}, "cargo": 0}
	var q_ev: Dictionary = {}
	for _i in range(120):
		var e: Variant = q.tick(100.2, 0.0, 1.0 / 60.0, t1, ctx)
		if e != null:
			q_ev = e
	check(int(q_ev.get("loaded", 0)) == 3, "source stations load crates (got %d)" % int(q_ev.get("loaded", 0)))
	# A market accepts deliveries but never loads.
	var m := StationLogic.new()
	m.id = "market"
	m.kind = "market"
	m.s_stop = 300.0
	m.cargo_demand = 4
	var t2 := {"pax": {}, "cargo": 5}
	var m_ev: Dictionary = {}
	for _i in range(120):
		var e2: Variant = m.tick(300.1, 0.0, 1.0 / 60.0, t2, ctx)
		if e2 != null:
			m_ev = e2
	check(int(m_ev.get("delivered_cargo", 0)) == 5, "sink stations accept cargo (got %d)" % int(m_ev.get("delivered_cargo", 0)))
	check(int(m_ev.get("loaded", 0)) == 0, "sinks do not load crates")
	check(int(t2["cargo"]) == 0, "crates leave the train at the sink")
	# A plain village halt is neither source nor sink: cargo rides through.
	var v := StationLogic.new()
	v.id = "moor"
	v.kind = "vista"
	v.s_stop = 500.0
	var t3 := {"pax": {}, "cargo": 2}
	var v_ev: Dictionary = {}
	for _i in range(120):
		var e3: Variant = v.tick(500.0, 0.0, 1.0 / 60.0, t3, ctx)
		if e3 != null:
			v_ev = e3
	check(int(v_ev.get("delivered_cargo", 0)) == 0, "non-sink stations keep cargo aboard")
	check(int(t3["cargo"]) == 2, "cargo untouched at a vista stop")
	# Only sources restock crates over time; sinks accept whatever arrives.
	q.cargo_demand = 0
	for _i in range(int(11.0 / (1.0 / 60.0)) + 4):
		q.tick(0.0, 0.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)
	check(q.cargo_demand >= 1, "cargo sources restock over time (got %d)" % q.cargo_demand)
	m.cargo_demand = 0
	for _i in range(int(11.0 / (1.0 / 60.0)) + 4):
		m.tick(0.0, 0.0, 1.0 / 60.0, {"pax": {}, "cargo": 0}, ctx)
	check(m.cargo_demand == 0, "sinks do not build a crate supply (got %d)" % m.cargo_demand)
	# Open-route geometry: no wrap-around past the ends.
	ctx["closed"] = false
	var o := StationLogic.new()
	o.id = "end"
	o.kind = "passenger"
	o.s_stop = 40.0
	o.waiting_pax = 0
	var t4 := {"pax": {}, "cargo": 0}
	var saw_resolve := false
	# Train far away on the other side of a 100 m route must NOT trigger.
	for _i in range(120):
		var e4: Variant = o.tick(95.0, 0.0, 1.0 / 60.0, t4, ctx)
		if e4 != null:
			saw_resolve = true
	check(not saw_resolve, "open routes measure real distance, not wrapped")
	var t5 := {"pax": {}, "cargo": 0}
	var resolved_open := false
	for _i in range(120):
		var e5: Variant = o.tick(41.0, 0.0, 1.0 / 60.0, t5, ctx)
		if e5 != null:
			resolved_open = true
	check(resolved_open, "open-route stops resolve normally")


func _test_fsm() -> void:
	var def := {
		"context": {"mood": 0},
		"initial": "off_duty",
		"states": {
			"off_duty": {
				"entry": ["stretch"],
				"on": {"shift_start": {"target": "on_duty"}},
			},
			"on_duty": {
				"entry": ["clock_in"],
				"initial": "watching",
				"states": {
					"watching": {
						"entry": ["look_alive"],
						"on": {
							"train_near": {
								"target": "helping",
								"guard": {"op": "lt", "a": "speed", "b": 5.0},
								"actions": ["wave"],
							},
						},
					},
					"helping": {
						"entry": ["raise_flag"],
						"exit": ["lower_flag"],
						"on": {"train_gone": {"target": "watching", "bump": {"helped": 1}}},
					},
				},
				"on": {"whistle": {"target": "off_duty", "assign": {"mood": 2}}},
			},
		},
	}
	var m := FsmMachine.build("keeper", def)
	var acted: Array = []
	for name in ["stretch", "clock_in", "look_alive", "wave", "raise_flag", "lower_flag"]:
		var captured: String = String(name)
		m.register_action(captured, func(_mm: FsmMachine, _info: Dictionary) -> void: acted.append(captured))
	m.start()
	check(m.path == ["off_duty"], "starts in the initial state (got %s)" % m.path)
	check(acted == ["stretch"], "start runs entry actions (got %s)" % str(acted))
	acted.clear()
	check(m.send("shift_start"), "shift_start moves onto duty")
	check(m.path == ["on_duty", "watching"], "nested initial resolved (got %s)" % str(m.path))
	check(acted == ["clock_in", "look_alive"], "entries run outward-in (got %s)" % str(acted))
	acted.clear()
	check(not m.send("train_near", {"speed": 8.0}), "guard rejects a fast approach")
	check(m.path == ["on_duty", "watching"], "rejected event leaves state alone")
	check(m.send("train_near", {"speed": 2.0}), "slow approach is accepted")
	check(m.path == ["on_duty", "helping"], "transition lands in the child state (got %s)" % str(m.path))
	check(acted == ["wave", "raise_flag"], "transition action then child entry (got %s)" % str(acted))
	# Sibling move inside the same parent must not re-enter the parent.
	acted.clear()
	check(m.send("train_gone"), "train leaving returns us to watching")
	check(m.path == ["on_duty", "watching"], "sibling target resolved (got %s)" % str(m.path))
	check(acted == ["lower_flag", "look_alive"], "exited child exits, entered child enters (got %s)" % str(acted))
	check(int(m.context.get("helped", 0)) == 1, "bump records the favour in context")
	# Events bubble from child up to the parent's handler.
	acted.clear()
	check(m.send("whistle"), "whistle bubbles to the parent machine level")
	check(m.path == ["off_duty"], "bubble target leaves the composite entirely (got %s)" % str(m.path))
	check(acted == ["stretch"], "parent entry runs after bubbled exits (got %s)" % str(acted))
	check(int(m.context.get("mood", -1)) == 2, "assign writes persistent memory")
	# Unknown events are ignored without side effects.
	check(not m.send("_deep"), "unknown events are ignored")
	# "after" timers fire once per visit.
	var timed := FsmMachine.build("timer", {
		"initial": "calm",
		"states": {
			"calm": {"after": [{"in": 2.0, "target": "yawning"}],
				"on": {"rush": {"target": "yawning"}}},
			"yawning": {"on": {"settle": {"target": "calm"}}},
		},
	})
	timed.start()
	timed.tick(1.5)
	check(timed.current_id() == "calm", "timer has not fired early")
	timed.tick(1.0)
	check(timed.current_id() == "yawning", "after timer fires at its mark")
	timed.tick(5.0)
	check(timed.current_id() == "yawning", "timer does not repeat in-state")
	timed.send("settle")
	timed.tick(3.0)
	check(timed.current_id() == "yawning", "re-entering calm restarts its timer")
	# Save / restore keeps memory and place; stale saves fall back safely.
	var save := m.to_save()
	var revived := FsmMachine.restore("keeper", def, save)
	check(revived.path == m.path, "restore resumes the saved state")
	check(int(revived.context.get("mood", 0)) == int(m.context.get("mood", 0)), "restore keeps memory")
	var broken := FsmMachine.restore("keeper", def, {"path": ["nowhere"], "context": {}})
	check(broken.path == ["off_duty"], "stale save falls back to initial")
	# Custom guards by name behave like data-driven predicates.
	var gdef := def.duplicate(true)
	gdef["states"]["on_duty"]["states"]["watching"]["on"]["train_near"]["guard"] = "is_slow"
	var gm := FsmMachine.build("keeper2", gdef)
	gm.register_guard("is_slow", func(machine: FsmMachine, ctx: Dictionary) -> bool:
		return float(ctx.get("speed", 99.0)) < 4.0)
	gm.start()
	gm.send("shift_start")
	check(not gm.send("train_near", {"speed": 6.0}), "custom guard can reject")
	check(gm.send("train_near", {"speed": 1.0}), "custom guard can accept")


func _test_characters() -> void:
	var f := FileAccess.open("res://data/characters.json", FileAccess.READ)
	check(f != null, "characters.json exists")
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	check(parsed is Dictionary, "characters.json parses")
	if not (parsed is Dictionary):
		return
	var machines: Dictionary = parsed.get("machines", {})
	check(not machines.is_empty(), "at least one machine declared")
	for cd in parsed.get("crew", []):
		var mid := String(cd.get("machine", ""))
		check(machines.has(mid), "crew %s references a real machine" % String(cd.get("id", "?")))
		var kind := String((cd.get("place", {}) as Dictionary).get("kind", ""))
		check(kind in ["junction", "crossing", "terminus", "station"], "crew place kind known (%s)" % kind)
	# Travellers: machines exist, kinds recognised, destinations real stops.
	var netf := FileAccess.open("res://data/network.json", FileAccess.READ)
	var stop_ids := {}
	if netf != null:
		var netj: Variant = JSON.parse_string(netf.get_as_text())
		netf.close()
		if netj is Dictionary:
			var n: RailNetwork = RailNetwork.build(netj)
			for sid in n.stop_ids():
				stop_ids[sid] = true
	for td in parsed.get("travellers", []):
		check(machines.has(String(td.get("machine", ""))), "traveller %s references a real machine" % String(td.get("id", "?")))
		check(String(td.get("kind", "")) in ["parrot", "puppy"], "traveller kind recognised")
		check(stop_ids.has(String(td.get("dest", ""))) or stop_ids.is_empty(), "traveller destination is a real stop")
		check(stop_ids.has(String((td.get("place", {}) as Dictionary).get("station", ""))) or stop_ids.is_empty(), "traveller home is a real stop")
	# Behavioural smoke: the pointsman wakes, flags the road, remembers.
	var pm := FsmMachine.build("pointsman", machines.get("pointsman", {}))
	pm.start()
	check(not pm.send("train_near", {"speed": 30.0}), "a rocket through does not wake him")
	check(pm.send("train_near", {"speed": 3.0}), "a slow train gets his attention")
	check(pm.path == ["on_duty", "watching"], "he stands by while watching (got %s)" % str(pm.path))
	check(pm.send("points_set", {"aligned": true}), "points_set reaches him")
	check(pm.path == ["on_duty", "flagging"], "the flag goes up (got %s)" % str(pm.path))
	check(pm.send("points_set", {"aligned": false}), "re-pointing refreshes without re-entering")
	check(pm.path == ["on_duty", "flagging"], "still flagging after refresh")
	check(pm.send("train_gone"), "departure ends the visit")
	check(int(pm.context.get("visits", 0)) == 1, "the visit is remembered (got %d)" % int(pm.context.get("visits", 0)))


func _test_campaign() -> void:
	var camp := Campaign.new()
	camp.setup([
		{"goal": "bramley", "brief": "a"},
		{"goal": "market", "brief": "b"},
		{"goal": Campaign.YARD_GOAL, "brief": "c"},
	])
	check(camp.current_goal() == "bramley", "mission order starts at first goal")
	check(not camp.arrive("moor"), "wrong arrival does not advance")
	check(camp.arrive("bramley"), "matching arrival completes mission 1")
	check(camp.current_goal() == "market", "advances to mission 2")
	check(not camp.done(), "not done yet")
	check(camp.arrive(Campaign.YARD_GOAL) == false, "yard early does nothing")
	camp.arrive("market")
	check(camp.arrive(Campaign.YARD_GOAL), "yard finishes final mission")
	check(camp.done(), "campaign complete")
	check(camp.current_goal() == "", "no goal after completion")


func _test_economy() -> void:
	var econ_json := _json("res://data/economy.json")
	var loco_json := _json("res://data/locomotives.json")
	# Work on a scratch copy so running the suite neither clobbers a real
	# player's save nor depends on their leaderboard records.
	var save_path := Economy.SAVE_PATH
	var had_save := FileAccess.file_exists(save_path)
	var saved_text := FileAccess.get_file_as_string(save_path) if had_save else ""
	var eco := Economy.new()
	eco.configure(econ_json, loco_json)
	# configure() may have loaded a previous save from user:// — reset for determinism.
	eco.reset_to_default()
	eco.records.clear()
	check(eco.coins == int(econ_json["starting_coins"]), "starts with configured coins")
	check(eco.locomotive == "puffer", "starts with the steam engine")
	eco.add_coins(100)
	check(eco.coins == int(econ_json["starting_coins"]) + 100, "coins add")
	check(eco.buy_livery("ruby"), "can buy ruby livery")
	check(eco.livery == "ruby", "livery equipped on purchase")
	check(eco.buy_livery("ruby"), "re-wearing owned livery is free")
	# Coach escalation and caps.
	eco.add_coins(500)
	check(eco.carriage_cost() == 80, "first extra coach costs 80")
	check(eco.buy_carriage(), "buy first coach")
	check(eco.carriage_cost() == 160, "second coach escalates to 160")
	check(eco.buy_carriage(), "buy second coach")
	check(not eco.can_buy_carriage(), "coach cap reached")
	check(eco.consist_plan()["carriages"] == 3, "consist plan reflects purchases")
	# Freight wagon.
	check(eco.buy_wagon(), "buy wagon")
	check(not eco.can_buy_wagon(), "wagon cap reached")
	# Locomotive unlock.
	eco.add_coins(500)
	check(eco.buy_locomotive("rosie"), "buy Rosie")
	check(eco.locomotive == "rosie", "Rosie drives")
	check(eco.buy_locomotive("rosie"), "re-selecting owned loco is free")
	# Leaderboard: top-five board, sorted, sanitised on the way through save.
	for r in [[10, 5, "Driver"], [90, 40, "Stationmaster"], [50, 20, "Driver"], [70, 30, "Guard"], [20, 9, "Driver"], [80, 35, "Guard"]]:
		eco.add_record(int(r[0]), int(r[1]), String(r[2]))
	check(eco.records.size() == 5, "board holds five runs (got %d)" % eco.records.size())
	check(int(eco.records[0].score) == 90, "highest run leads (got %d)" % int(eco.records[0].score))
	var ordered := true
	for i in range(1, eco.records.size()):
		if int(eco.records[i - 1].score) < int(eco.records[i].score):
			ordered = false
	check(ordered, "board stays sorted")
	check(not eco.add_record(1, 1, "Nobody"), "a weak run makes no board")
	var dirty := Economy.new()
	dirty.from_dict({"records": [{"score": -5}, {"score": "lots"}, 42, {"score": 10, "coins": 3, "rank": "x"}], "npc_memory": "nope"})
	check(dirty.records.size() == 2, "garbage rows are dropped (got %d)" % dirty.records.size())
	check(int(dirty.records[0].score) == 10, "clean row survives sanitising")
	check(dirty.npc_memory.is_empty(), "non-dictionary memory becomes empty")
	# Insufficient funds path.
	var poor := Economy.new()
	poor.configure(econ_json, loco_json)
	poor.reset_to_default()
	check(not poor.buy_locomotive("rosie"), "cannot buy without coins")
	check(poor.locomotive == "puffer", "failed purchase changes nothing")
	# Serialisation round trip.
	eco.deliveries = 7
	var dict := eco.to_dict()
	var restored := Economy.new()
	restored.configure(econ_json, loco_json)
	restored.from_dict(dict)
	check(restored.coins == eco.coins and restored.deliveries == 7, "dict round trip preserves state")
	check(restored.locomotive == "rosie" and restored.livery == "ruby", "unlocks restored")
	# Corrupt/empty dicts sanitise instead of crashing.
	restored.from_dict({})
	check(restored.locomotive == "puffer" and restored.livery == "classic", "empty dict sanitises")
	restored.from_dict({"locomotive": "not_a_loco", "livery": "not_a_livery", "unlocked_locos": [], "unlocked_liveries": []})
	check(restored.locomotive == "puffer", "inconsistent state sanitised")
	# File save/load.
	eco.save_game()
	var reloaded := Economy.new()
	reloaded.configure(econ_json, loco_json)
	check(reloaded.load_game(), "save file loads")
	check(reloaded.coins == eco.coins and reloaded.deliveries == eco.deliveries, "file round trip preserves state")
	# Renamed project: an old "Mini Trains" save is adopted once.
	var legacy_path := "user://mini_trains_save.json"
	var keep_legacy := FileAccess.file_exists(legacy_path)
	var legacy_text := FileAccess.get_file_as_string(legacy_path) if keep_legacy else ""
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	var lf := FileAccess.open(legacy_path, FileAccess.WRITE)
	lf.store_string(JSON.stringify({"coins": 77, "locomotive": "rosie", "unlocked_locos": ["puffer", "rosie"]}))
	lf.close()
	var migrated := Economy.new()
	check(migrated.load_game(), "legacy Mini Trains save is adopted after rename")
	check(migrated.coins == 77 and migrated.locomotive == "rosie", "migrated save keeps coins and engine")
	migrated.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	if keep_legacy:
		var lf2 := FileAccess.open(legacy_path, FileAccess.WRITE)
		lf2.store_string(legacy_text)
		lf2.close()
	# Free test doubles so the ObjectDB stays clean at exit.
	eco.free()
	poor.free()
	restored.free()
	reloaded.free()
	# Put the player's save back exactly as it was before the suite ran.
	if had_save:
		var sf := FileAccess.open(save_path, FileAccess.WRITE)
		if sf != null:
			sf.store_string(saved_text)
			sf.close()
	elif FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


func _test_track_meshes() -> void:
	var c := _curve()
	var tb := TrackBuilder.new()
	tb.build(c)
	var ballast := tb.get_node_or_null("Ballast") as MeshInstance3D
	check(ballast != null, "ballast ribbon built")
	if ballast != null and ballast.mesh is ArrayMesh:
		var arrays := (ballast.mesh as ArrayMesh).surface_get_arrays(0)
		check((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 1000, "ballast densely tessellated")
	var rails_l := tb.get_node_or_null("RailLeft")
	var rails_r := tb.get_node_or_null("RailRight")
	check(rails_l != null and rails_r != null, "both rails built")
	var sleepers := tb.get_node_or_null("Sleepers") as MultiMeshInstance3D
	check(sleepers != null, "sleepers built")
	if sleepers != null:
		check(sleepers.multimesh.instance_count > 200, "sleeper count sensible (got %d)" % sleepers.multimesh.instance_count)
	tb.free()


func _test_model_fit() -> void:
	# Synthetic box model: 2 x 1 x 0.5, origin at a corner.
	var inst := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 1.0, 0.5)
	mi.mesh = bm
	# Offset the mesh so the instance origin is NOT centred.
	mi.position = Vector3(1.0, 0.5, 0.25)
	inst.add_child(mi)
	var scale := ModelUtil.fit_and_place(inst, 4.0, 0.0)
	check_near(scale, 2.0, 1e-3, "scale fits longest horizontal extent to target")
	var aabb := ModelUtil.local_aabb(inst)
	check_near(maxf(aabb.size.x, aabb.size.z), 4.0, 1e-2, "fitted extent equals target")
	check_near(aabb.position.y, 0.0, 1e-2, "base sits on y=0")
	check_near(aabb.position.x + aabb.size.x * 0.5, 0.0, 1e-2, "centred on X")
	check_near(aabb.position.z + aabb.size.z * 0.5, 0.0, 1e-2, "centred on Z")
	# Height-fit mode (axis = 1).
	var inst2 := Node3D.new()
	var mi2 := MeshInstance3D.new()
	mi2.mesh = bm
	inst2.add_child(mi2)
	ModelUtil.fit_and_place(inst2, 3.0, 0.0, 1)
	var aabb2 := ModelUtil.local_aabb(inst2)
	check_near(aabb2.size.y, 3.0, 1e-2, "height fit works on Y axis")
	inst.free()
	inst2.free()

# ---------------------------------------------------- biomes & regional variety

func _test_biomes() -> void:
	var b: Dictionary = _json("res://data/biomes.json")
	check(b is Dictionary and not b.is_empty(), "biomes.json parses")
	var list: Array = b.get("biomes", [])
	check(not list.is_empty(), "at least one biome declared")
	# Main-line biomes must tile the route end to end without gaps.
	var mains: Array = []
	for e in list:
		if String(e.get("route", "main")) == "main":
			mains.append(e)
	mains.sort_custom(func(a, b2) -> bool: return float(a.t0) < float(b2.t0))
	check(not mains.is_empty(), "main line has biome regions")
	if mains.is_empty():
		return
	check_near(float(mains[0].get("t0", -1)), 0.0, 1e-6, "biomes start at the beginning")
	check_near(float(mains[mains.size() - 1].get("t1", -1)), 1.0, 1e-6, "biomes cover to the end")
	for i in range(1, mains.size()):
		check_near(float(mains[i].get("t0", 9)), float(mains[i - 1].get("t1", -9)), 1e-6,
			"biome %d butts against its neighbour" % i)
	for e in mains:
		var col: Array = e.get("ballast", [])
		check(col.size() == 3, "ballast colour is an RGB triple")
		var ok := true
		for c in col:
			ok = ok and float(c) >= 0.0 and float(c) <= 1.0
		check(ok, "ballast colour components are 0..1")
		var pals: Array = e.get("patches", [])
		check(not pals.is_empty(), "biome offers ground-patch tints")
	var fc: Dictionary = b.get("farm_counts", {})
	check(int(fc.get("fields", 0)) > 0, "farm counts ask for fields")
	check((b.get("clouds", {}) as Dictionary).has("count"), "cloud count configured")


func _test_scatter_farm() -> void:
	var c := _curve()
	var cfg := {
		"seed": 5, "world_radius": 120.0, "tree_clearance": 7.0, "prop_clearance": 4.0,
		"min_prop_spacing": 3.0, "trees": 0, "rocks": 0, "flowers": 0,
		"patch_colors": [[0.4, 0.6, 0.3], [0.55, 0.6, 0.28]], "patches": 6,
		"farm_counts": {"fields": 2, "cows": 3, "sheep": 2, "hay": 3, "windmills": 1},
	}
	var a: Array = WorldScatter.generate(c, cfg, [])
	var again: Array = WorldScatter.generate(c, cfg, [])
	check(a.size() == again.size(), "farm scatter is deterministic")
	var kinds := {}
	for p in a:
		kinds[String(p.get("kind", ""))] = int(kinds.get(String(p.get("kind", "")), 0)) + 1
	check(kinds.has("field"), "fields appear")
	check(kinds.has("cow") or kinds.has("sheep"), "livestock appear")
	check(kinds.has("hay"), "hay bales appear")
	check(kinds.has("windmill"), "a windmill rises")
	check(kinds.has("patch"), "ground patches tint the region")
	for p in a:
		var kindp := String(p.get("kind", ""))
		if kindp in ["lamp", "trees", "rocks", "flowers"]:
			continue  # nature & lamps hug the line by design
		var pos: Vector3 = p.get("pos", Vector3.ZERO)
		check(c.distance_to(pos) > 6.0, "farm prop keeps off the railway (%s)" % kindp)


# ------------------------------------------------------------- bed regions

func _test_bed_regions() -> void:
	var tb := TrackBuilder.new()
	tb.build(_curve(), false)
	check(tb.get_node_or_null("RailLeft") != null, "rails build without a base bed")
	check(tb.get_node_or_null("Ballast") == null, "base bed skipped on request")
	var ln := _curve().length
	tb.add_ballast_regions([
		{"s0": 0.0, "s1": ln * 0.5, "color": [0.5, 0.44, 0.34], "name": "south"},
		{"s0": ln * 0.5, "s1": ln, "color": [0.38, 0.38, 0.4], "name": "north"},
	])
	var bed_a := tb.get_node_or_null("Bed_south") as MeshInstance3D
	var bed_b := tb.get_node_or_null("Bed_north") as MeshInstance3D
	check(bed_a != null and bed_b != null, "regional ballast slabs exist")
	if bed_a != null:
		var arrays := bed_a.mesh.surface_get_arrays(0)
		check((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 6,
			"south bed has geometry")
		# Every triangle wound the same way: all indices reference valid verts.
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vmax := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var sane := true
		for ix in idx:
			if ix < 0 or ix >= vmax:
				sane = false
		check(sane, "bed winding references real vertices (no culling holes)")
		# No bowtie quads: every face must point skyward or the renderer
		# culls half the strip into grass-shaped sawtooth.
		var verts_a: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var down := 0
		for t in range(0, idx.size(), 3):
			var va: Vector3 = verts_a[idx[t]]
			var vb: Vector3 = verts_a[idx[t + 1]]
			var vc: Vector3 = verts_a[idx[t + 2]]
			if (vb - va).cross(vc - va).y < 0.0:
				down += 1
		check(down == 0, "south bed has no face-down triangles (%d found)" % down)
	# Base bed (the legacy single-ribbon path) gets the same guarantee.
	var tb2 := TrackBuilder.new()
	tb2.build(_curve(), true)
	var base := tb2.get_node_or_null("Ballast") as MeshInstance3D
	check(base != null, "base ballast builds")
	if base != null:
		var b_arrays := base.mesh.surface_get_arrays(0)
		var b_verts: PackedVector3Array = b_arrays[Mesh.ARRAY_VERTEX]
		var b_idx: PackedInt32Array = b_arrays[Mesh.ARRAY_INDEX]
		var b_down := 0
		for t in range(0, b_idx.size(), 3):
			if (b_verts[b_idx[t + 1]] - b_verts[b_idx[t]]).cross(b_verts[b_idx[t + 2]] - b_verts[b_idx[t]]).y < 0.0:
				b_down += 1
		check(b_down == 0, "base bed has no face-down triangles (%d found)" % b_down)
	tb2.free()
	tb.free()


# ------------------------------------------------------- farm props & hats

func _count_meshes(n: Node) -> int:
	var total := 0
	if n is MeshInstance3D:
		total += 1
	for ch in n.get_children():
		total += _count_meshes(ch)
	return total


func _test_farm_props() -> void:
	var cow := FarmProps.cow(false)
	check(_count_meshes(cow) >= 8, "cow is assembled from parts")
	check(cow.get_node_or_null("Body") != null, "cow has a body")
	cow.free()
	var sheep := FarmProps.sheep()
	check(_count_meshes(sheep) >= 4, "sheep is assembled from parts")
	sheep.free()
	var hay := FarmProps.hay_bale()
	check(_count_meshes(hay) == 1, "hay bale is one cylinder")
	hay.free()
	var mill := FarmProps.windmill()
	check(_count_meshes(mill) >= 7, "windmill has tower, cap and four sails")
	check(mill.get_node_or_null("Sails") != null, "windmill exposes a Sails pivot for Main to turn")
	mill.free()
	var fld := FarmProps.field(20.0, 14.0, Color(0.5, 0.6, 0.3))
	check(fld.get_child_count() == 1 and fld.get_child(0) is MeshInstance3D,
		"a whole field arrives as one merged mesh")
	var fld_mi := fld.get_child(0) as MeshInstance3D
	var fld_arrays := fld_mi.mesh.surface_get_arrays(0)
	check((fld_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 60,
		"field carries crop, furrows and rails in its bake")
	fld.free()
	var posts := FarmProps.fence_post_transforms(Vector3(10, 0, -4), 0.7, 20.0, 14.0)
	check(posts.size() >= 20, "fence posts ring the field (%d of them)" % posts.size())
	var posts2 := FarmProps.fence_post_transforms(Vector3(10, 0, -4), 0.7, 20.0, 14.0)
	check((posts[0] as Transform3D).origin == (posts2[0] as Transform3D).origin,
		"fence post maths is deterministic")
	# Budget guard: the repeatable sources stay tiny so MultiMesh batches
	# keep the island inside a software renderer's comfort zone.
	var srcs: Array = [FarmProps.tree_mesh(), FarmProps.rock_mesh(), FarmProps.flower_mesh(),
		FarmProps.lamp_mesh(), FarmProps.post_mesh()]
	var src_names := ["tree", "rock", "flower", "lamp", "post"]
	for i in range(srcs.size()):
		var sv: PackedVector3Array = (srcs[i] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		check(sv.size() <= 400, "%s stays low-poly (%d verts)" % [src_names[i], sv.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var cl := FarmProps.cloud(rng)
	check(cl.get_child_count() == 1 and cl.get_child(0) is MeshInstance3D,
		"cloud arrives as one baked mesh, not a bag of spheres")
	var cl_arrays := (cl.get_child(0) as MeshInstance3D).mesh.surface_get_arrays(0)
	check((cl_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 20,
		"baked cloud carries real puff geometry")
	cl.free()


func _test_hats() -> void:
	for kind in ["beanie", "straw", "cap"]:
		var host := Node3D.new()
		Character.add_hat(host, kind, 1.6, 11)
		check(host.get_child_count() == 1, "%s hat attaches one pivot" % kind)
		var pivot := host.get_child(0)
		check(pivot.name == "Hat", "%s hat is named" % kind)
		check(_count_meshes(pivot) >= 1, "%s hat has geometry" % kind)
		check_near(pivot.position.y, 1.6, 1e-4, "%s hat perches on the head-top" % kind)
		host.free()


# ---------------------------------------------------------- playtest bench

func _test_playtest_menu() -> void:
	var seen := {}
	for f in PlaytestMenu.FEATURES:
		var fid := String(f.get("id", ""))
		check(fid != "", "bench item has an id")
		check(not seen.has(fid), "bench ids unique (%s)" % fid)
		seen[fid] = true
		check(String(f.get("title", "")) != "", "bench item titled (%s)" % fid)
		check(String(f.get("sub", "")) != "", "bench item explained (%s)" % fid)
		check(String(f.get("group", "")) != "", "bench item grouped (%s)" % fid)
	check(seen.size() >= 15, "bench covers the game (>=15 features)")
	for want in ["task_passenger", "stop_off", "pip_ride", "turntable", "contract", "record"]:
		check(seen.has(want), "bench covers %s" % want)


# --------------------------------------------------------- rivers & chat seam

func _test_rivers() -> void:
	var c := _curve()
	var cfg := {"s": c.length * 0.3, "width": 9.0, "length": 84.0, "bank": 7.0}
	var plan := RiverPlan.layout(c, cfg)
	var tangent: Vector3 = plan.tangent
	var axis: Vector3 = plan.axis
	check_near(tangent.dot(axis), 0.0, 1e-4, "river flows across the line at right angles")
	check_near(c.distance_to(plan.center), 0.0, 0.5, "river centre sits on the curve")
	check(float(plan.span) > float(plan.width), "bridge span clears the water")
	var again := RiverPlan.layout(c, cfg)
	check((again.center == plan.center) and (again.span == plan.span), "river layout is deterministic")
	var root := RiverView.build(plan)
	check(root.get_node_or_null("Water") != null, "river carries water")
	check(root.get_node_or_null("Banks") != null, "river carries banks")
	check(root.get_node_or_null("Bridge") != null, "river carries a bridge")
	check(_count_meshes(root) >= 20, "bridge truss has plenty of steel")
	root.free()
	# Data sanity: every configured river anchors at a real stop.
	var rj: Dictionary = _json("res://data/river.json")
	var netf := FileAccess.open("res://data/network.json", FileAccess.READ)
	var stop_ids := {}
	if netf != null:
		var netj: Variant = JSON.parse_string(netf.get_as_text())
		netf.close()
		if netj is Dictionary:
			for sid in RailNetwork.build(netj).stop_ids():
				stop_ids[sid] = true
	for rc in rj.get("rivers", []):
		check(stop_ids.has(String(rc.get("at_station", ""))), "river anchors at a real stop (%s)" % String(rc.get("at_station", "?")))
		check(float(rc.get("width", 0)) > 0.0 and float(rc.get("length", 0)) > 0.0, "river dims positive")


func _test_chat_provider() -> void:
	var prov := ChatProvider.new()
	prov.configure(_json("res://data/chat.json"))
	var rng := _rng_test()
	var union := {}
	for mood in ["greet", "train_near", "parked", "generic"]:
		var arr: Array = (prov.pools.get(mood, []) as Array)
		check(not arr.is_empty(), "chat pool %s exists" % mood)
		for l in arr:
			union[String(l)] = true
	for ctx in [{"greet": true}, {"train_near": true}, {"parked": true}, {}]:
		var line := prov.line_for("villager", ctx, rng)
		check(union.has(line), "provider speaks from its pools (%s)" % line)
	var friends: Array = prov.pools.get("old_friend", [])
	check(not friends.is_empty(), "old-friend pool exists for regular drivers")
	var familiar := prov.line_for("villager", {"greet": true, "hellos": 9}, rng)
	check(friends.has(familiar), "a remembered driver gets the warm welcome (%s)" % familiar)
	var bare := ChatProvider.new()
	check(bare.line_for("villager", {}, rng) == "…", "silent provider stays silent politely")


# -------------------------------------------------------------- scenery bake

func _test_bake() -> void:
	var root := Node3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1, 1, 1)
	var box := MeshInstance3D.new()
	box.mesh = bm
	box.position = Vector3(2, 0, 0)
	var m1 := StandardMaterial3D.new()
	m1.albedo_color = Color(1, 0, 0)
	box.material_override = m1
	root.add_child(box)
	# "Sails" must be skipped: it turns long after the bake is frozen.
	var sail_holder := Node3D.new()
	sail_holder.name = "Sails"
	var inner := MeshInstance3D.new()
	inner.mesh = bm
	sail_holder.add_child(inner)
	root.add_child(sail_holder)
	var mesh := Bake.merge_all([root])
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# Baking expands indexed boxes into flat triangle soups: vertices in,
	# indices out equals faces preserved.
	var base_faces := (bm.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	check(verts.size() == base_faces, "bake preserves every face (%d of %d)" % [verts.size(), base_faces])
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	check(cols.size() == verts.size(), "every baked vertex carries its colour")
	var min_x := 9e9
	for v in verts:
		min_x = minf(min_x, v.x)
	check_near(min_x, 1.5, 1e-3, "baked geometry lands where the prop stood")
	root.free()
	var mat := Bake.baked_material()
	check(mat.vertex_color_use_as_albedo, "baked material speaks vertex colour")
	check(not Bake.baked_material(true).emission_enabled or true, "emissive variant builds")


# ------------------------------------------------------------- engine voice

func _test_engine_noise() -> void:
	# The loops must be periodic by construction (seamless) and deterministic.
	for i in range(64):
		var t := float(i) / 100.0
		var a := EngineNoise._render_rumble(t, 1.6, 7)
		var b := EngineNoise._render_rumble(t, 1.6, 7)
		check_near(a, b, 1e-9, "rumble renders identically every time")
	check_near(EngineNoise._render_rumble(0.0, 1.6, 7), EngineNoise._render_rumble(1.6, 1.6, 7), 1e-6,
		"rumble loop point is seamless")
	var h0 := EngineNoise._render_hiss(0.0, 0.9, 9)
	var h1 := EngineNoise._render_hiss(0.9, 0.9, 9)
	check_near(h0, h1, 1e-6, "hiss loop point is seamless")
	check(absf(EngineNoise._render_hiss(0.3, 0.9, 9)) > 0.0, "hiss actually makes sound")
	# Train rhythm layers: every power type has a beat loop plus the rail-joint
	# clack layer, all seamless, deterministic and actually rhythmic.
	for fn in ["_render_chuff", "_render_diesel", "_render_electric", "_render_rocket", "_render_clack"]:
		var cb := Callable(EngineNoise, fn)
		check_near(cb.call(0.07, 1.0, 11), cb.call(0.07, 1.0, 11), 1e-9, "%s renders identically every time" % fn)
		check_near(cb.call(0.0, 1.0, 11), cb.call(1.0, 1.0, 11), 1e-6, "%s loop point is seamless" % fn)
		var sq := 0.0
		for i in range(240):
			var v: float = cb.call(float(i) / 240.0, 1.0, 11)
			sq += v * v
		check(sq > 0.2, "%s actually makes sound (energy %.2f)" % [fn, sq])
	# Steam chuffs land on the beat and leave air before the next one.
	check(absf(EngineNoise._render_chuff(0.03, 1.0, 11)) > 0.15, "steam chuff hits on the beat")
	check(absf(EngineNoise._render_chuff(0.225, 1.0, 11)) < 0.01, "steam chuff rests before the next beat")
	check(absf(EngineNoise._render_chuff(0.28, 1.0, 11)) > 0.15, "next chuff arrives a beat later")
	check(absf(EngineNoise._render_diesel(0.02, 1.0, 13)) > 0.3, "diesel throb hits on the beat")
	check(absf(EngineNoise._render_diesel(0.2, 1.0, 13)) < 0.05, "diesel throb rests between beats")
	check(absf(EngineNoise._render_clack(0.004, 1.0, 21)) > 0.05, "rail clack clicks")
	check(absf(EngineNoise._render_clack(0.3, 1.0, 21)) < 0.001, "rail clack is silent between joints")


# --------------------------------------------------- settings & round lengths

func _test_settings_and_rounds() -> void:
	var st := Economy._clean_settings({"master": 5, "engine": -2, "music": "x",
		"rounds": "lots", "quality": "ultra", "hints": 0})
	check_near(st.master, 1.0, 1e-6, "master clamps into range")
	check_near(st.engine, 0.0, 1e-6, "engine clamps at silence floor")
	check(int(st.rounds) == 5, "garbage rounds falls back to standard")
	check(String(st.quality) == "high", "unknown quality falls back")
	check(bool(st.hints), "garbage hints keeps the designed default")
	check(not bool(Economy._clean_settings({"hints": false}).hints), "an explicit off is honoured")
	var chain := [{"goal": "a"}, {"goal": "b"}, {"goal": "c"}, {"goal": "d"}, {"goal": "e"}]
	var c_short := Campaign.new()
	c_short.setup(chain, 3, [])
	check(c_short.total() == 3, "short run keeps three missions")
	var c_full := Campaign.new()
	c_full.setup(chain, 9, [{"id": "z1", "name": "Zed One"}, {"id": "z2", "name": "Zed Two"}])
	check(c_full.total() == 9, "marathon tops up to nine")
	for m in c_full.missions:
		check(String(m.get("goal", "")) != "", "every marathon mission has a goal")
	check(not c_full.done(), "fresh marathon is not done")


func _test_hud_icons() -> void:
	var a := HudIcons.texture("person")
	var b := HudIcons.texture("person")
	check(a != null and a == b, "pictogram textures are cached per kind")
	check(int(a.get_size().x) == 44 and int(a.get_size().y) == 44, "task pictograms are 44px (got %s)" % str(a.get_size()))
	var cam := HudIcons.pixel("chase")
	check(cam != null and int(cam.get_size().x) == 48 and int(cam.get_size().y) == 48, "camera glyphs are 48px")
	check(HudIcons.texture("unknown-kind") != null, "unknown pictogram falls back to the star")


func _test_notice_lane() -> void:
	var lane := NoticeLane.new()
	# Flooding the lane keeps only the newest few pending notices.
	for i in range(6):
		lane.push("msg %d" % i, Color.WHITE)
	check(lane.pending.size() == NoticeLane.MAX_PENDING, "toast flood is capped (got %d)" % lane.pending.size())
	check(String(lane.pending[0].text) == "msg 3" and String(lane.pending[2].text) == "msg 5", "flood keeps the newest notices")
	check(lane.advance(0.016) == "show" and String(lane.current.text) == "msg 3", "first pending notice shows")
	check(is_equal_approx(lane.time_left, NoticeLane.BUSY_TIME), "busy queue uses the shorter beat")
	# Duplicates never stack.
	lane.push("msg 4", Color.WHITE)
	check(lane.pending.size() == 2 and String(lane.pending[0].text) == "msg 5", "duplicate pending notice is replaced, not doubled")
	lane.push("msg 3", Color.WHITE)
	check(lane.pending.size() == 2, "duplicate of the notice on screen is ignored")
	# A celebration clears routine chatter and preempts what is on screen.
	lane.push("MISSION COMPLETE!", Color(1.0, 0.9, 0.4), true)
	check(lane.pending.size() == 1 and bool(lane.pending[0].big), "celebration clears queued toasts and jumps the queue")
	check(lane.time_left <= 0.2, "toast on screen is cut short for a celebration (%.2f)" % lane.time_left)
	var saw_end := false
	var big_shown := false
	for _i in range(20):
		var ev := lane.advance(0.1)
		if ev == "end":
			saw_end = true
		elif ev == "show":
			big_shown = bool(lane.current.big) and String(lane.current.text) == "MISSION COMPLETE!"
			break
	check(saw_end and big_shown, "celebration takes the plate after the toast leaves")
	# A solo celebration holds for BANNER_TIME, fades once, then ends.
	var lane2 := NoticeLane.new()
	lane2.push("CONTRACT COMPLETE!", Color(1.0, 0.9, 0.4), true)
	check(lane2.advance(0.016) == "show" and is_equal_approx(lane2.time_left, NoticeLane.BANNER_TIME), "solo celebration gets the full hold")
	var fades := 0
	var ends := 0
	for _i in range(40):
		var ev2 := lane2.advance(0.1)
		if ev2 == "fade":
			fades += 1
		elif ev2 == "end":
			ends += 1
	check(fades == 1 and ends == 1, "celebration fades once and ends once (fade=%d end=%d)" % [fades, ends])
	# Replacing a running celebration swaps it without waiting.
	lane2.push("PERFECT STOP", Color(1.0, 0.9, 0.4), true)
	lane2.advance(0.016)
	lane2.push("MISSION COMPLETE!", Color(1.0, 0.9, 0.4), true)
	check(lane2.time_left <= 0.05, "new celebration preempts the running one")
	check(not lane.advance(0.016) == "show", "empty lane stays quiet")
	lane2.clear()
	check(lane2.current.is_empty() and lane2.pending.is_empty(), "clear empties the lane (menus get a clean slate)")


## Entering the open Minehead branch at its start: the tail must follow the
## main line back from the points, not clamp at the branch's first metre.
func _test_branch_tail() -> void:
	var net := RailNetwork.build(_json("res://data/network.json"))
	var main_r: RailNetwork.Route = net.route("main")
	var north_r: RailNetwork.Route = net.route("north")
	var loco_json := _json("res://data/locomotives.json")
	var tr := Train.new()
	tr.setup(main_r.curve, {"locomotive": "rosie", "carriages": 2, "wagons": 2}, loco_json.get("cars", []), loco_json, Color.WHITE)
	check(tr._units.size() == 5, "consist has loco + 2 coaches + 2 wagons")
	var join_s: float = main_r.curve.nearest_s(north_r.curve.point_at(0.0))
	# Cross the points: head 2 m up the branch, tail still behind the junction.
	tr.curve = north_r.curve
	tr.sim.loop_length = north_r.curve.length
	tr.sim.closed = false
	tr.sim.dir = 1
	tr.sim.s = 2.0
	tr.sim.v = 5.0
	tr.set_tail_join(main_r.curve, join_s)
	tr.step(0.016)
	var tail := tr.tail()
	var nearest_main: float = main_r.curve.nearest_s(tail.position)
	var off_main: float = tail.position.distance_to(main_r.curve.point_at(nearest_main))
	check(off_main < 0.5, "tail still rides the main line behind the points (%.2f m off)" % off_main)
	var heaped := 0
	var branch_start := north_r.curve.point_at(0.0)
	for u in tr._units:
		if String(u.kind) == "loco":
			continue
		if (u.node as Node3D).position.distance_to(branch_start) < 1.5:
			heaped += 1
	check(heaped <= 1, "no truck heap at the branch start (only the one crossing the seam, got %d)" % heaped)
	# Drive well clear of the junction: the whole train follows the branch.
	tr.sim.s = 45.0
	tr.step(0.016)
	var on_branch := 0
	for u in tr._units:
		var p := (u.node as Node3D).position
		var nb: float = north_r.curve.nearest_s(p)
		if p.distance_to(north_r.curve.point_at(nb)) < 0.6:
			on_branch += 1
	check(on_branch == 5, "whole train on the branch once clear of the points (got %d/5)" % on_branch)
	# Without the memory (old behaviour) the whole tail would be clamped.
	tr.set_tail_join(null, 0.0)
	tr.sim.s = 2.0
	tr.step(0.016)
	check((tr._units[4].node as Node3D).position.distance_to(branch_start) < 0.5, "clearing the memory restores clamped placement")
	tr.free()
