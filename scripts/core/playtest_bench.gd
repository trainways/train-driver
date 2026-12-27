## playtest_bench.gd — QA helpers: bench features and dev placements.
##
## One tap per discrete feature: the bench either teleports the train into
## the exact situation or fires the subsystem directly. Temporary by design:
## delete this file, scripts/ui/playtest_menu.gd and the `bench` hook lines
## in Main when the polish ship sails.
extends RefCounted


var m = null   # Main (owns the world, train, HUD and economy)
var _cele_idx := 0


func _init(owner_main: Variant = null) -> void:
	m = owner_main


func feature(id: String) -> void:
	match id:
		"task_passenger":
			visit_kind("passenger")
		"task_quarry":
			visit_kind("quarry")
		"task_market":
			visit_kind("market")
		"task_depot":
			visit_kind("depot")
		"task_vista":
			visit_kind("vista")
		"task_freight":
			visit_kind("freight")
		"stop_clean":
			stop_at("central", 0.0)
		"stop_off":
			stop_wide()
		"whistle":
			enter_run()
			stop_at("central", -2.0)
			m._on_whistle()
		"cameras":
			m._on_camera()
		"pip_ride":
			pip_ride()
		"pip_deliver":
			pip_ride()
			# Slow renderers run sim time slower than wall time; give the first stop
			# room to finish its dwell before hopping on.
			m.get_tree().create_timer(3.6).timeout.connect(func() -> void: visit_station("central"))
		"puppy_deliver":
			visit_station("bramley")
			m.get_tree().create_timer(3.6).timeout.connect(func() -> void: visit_station("market"))
		"crew_cheer":
			crew_cheer()
		"turntable":
			turntable()
		"contract":
			contract()
		"record":
			m.economy.add_record(maxi(m.scoring.score, 90), m.economy.coins, m.scoring.rank_name())
			m.economy.save_game()
			m._refresh_yard_board()
			m.hud.toast("Record chalked up on the yard board!", Color(0.8, 0.9, 1.0))
		"celebrate":
			var samples := [
				["PERFECT STOP!", Color(0.6, 1.0, 0.7)],
				["BULLSEYE! +15", Color(1.0, 0.85, 0.3)],
				["CONTRACT COMPLETE!", Color(0.7, 0.95, 1.0)],
				["MISSION COMPLETE!", Color(0.95, 0.7, 1.0)],
			]
			var pick: Array = samples[_cele_idx % samples.size()]
			_cele_idx += 1
			m.hud.celebrate(String(pick[0]), pick[1])
			m.audio.play("victory")
		"coins":
			m.economy.add_coins(25)
			m.audio.play("chime")
			m.hud.toast("Play test: +25 coins.", Color(1.0, 0.95, 0.6))
		"shop":
			m.hud.toggle_shop()
		"map":
			if m._intro_active:
				enter_run()  # starts the game; its briefing is the map
			elif not m._map_open:
				m._show_briefing()
		_:
			m.hud.toast("Unknown bench item: %s" % id, Color(0.9, 0.6, 0.6))


## The bench only makes sense inside a live run; bridge the doors for it.
func enter_run() -> void:
	if m._intro_active:
		m._start_game()
	elif m._map_open:
		m._on_begin_run()


func visit_station(sid: String) -> void:
	enter_run()
	var meta: Dictionary = m._station_meta_by_id(sid)
	if meta.is_empty():
		return
	m._enter_route(String(meta.route), float(meta.s_stop) - 1.5, 1)
	m.train.sim.v = 0.0
	m._mode = "run"  # leaving a parked yard must not strand the bench in park
	# Anyone waiting here hops aboard at once — the bench never waits on dwells.
	for t in m._travellers:
		var tr := t as Traveller
		if not tr.aboard and tr.home_id == String(sid):
			tr.machine.start()  # fresh cycle, memories kept: dock is heard
			tr.machine.send("dock")
	m.hud.toast("Play test — %s" % String(meta.name), Color(0.8, 0.9, 1.0))


func visit_kind(kind: String) -> void:
	# Prefer the campaign's current goal when it is this kind of stop, so the
	# bench can walk the mission chain (e.g. ENJOY THE VIEW -> Moor View Point).
	var goal: String = m.campaign.current_goal()
	var gmeta: Dictionary = m._station_meta_by_id(goal)
	if not gmeta.is_empty() and String(gmeta.get("kind", "")) == kind:
		visit_station(goal)
		return
	for st in m._stations:
		if String(st.meta.kind) == kind:
			visit_station(String(st.meta.id))
			return
	m.hud.toast("No %s stop on the line yet." % kind, Color(0.9, 0.75, 0.6))


## Drop the train at a stop, `offset` metres from the mark, dead still.
func stop_at(sid: String, offset: float) -> void:
	enter_run()
	var meta: Dictionary = m._station_meta_by_id(sid)
	if meta.is_empty():
		return
	m._enter_route(String(meta.route), float(meta.s_stop) + offset, 1)
	m.train.sim.v = 0.0
	m._mode = "run"


## Park somewhere genuinely mid-line: the discipline demo needs empty air.
func stop_wide() -> void:
	enter_run()
	var curve: LineCurve = m.curve
	var best_s := curve.length * 0.25
	var best_gap := -1e9
	var s := 0.0
	while s < curve.length:
		var gap := 1e9
		for st in m._stations:
			var d := absf(LineCurve.wrapped_delta(s, float(st.meta.s_stop), curve.length)) \
				- float(st.logic.zone_half)
			gap = minf(gap, d)
		if gap > best_gap:
			best_gap = gap
			best_s = s
		s += 4.0
	m._enter_route("main", best_s, 1)
	m.train.sim.v = 0.0
	m._mode = "run"
	m.hud.toast("Play test — stranded mid-line; watch the manners meter.", Color(0.85, 0.9, 1.0))


func pip_ride() -> void:
	enter_run()
	var ry: RailNetwork.Route = m.net.route("north")
	if ry == null:
		return
	m._enter_route("north", ry.turntable_s, 1)
	m.train.sim.v = 0.0
	m._park_at_terminus()
	m.hud.toast("Play test — Pip should hop aboard at Minehead.", Color(0.8, 0.9, 1.0))


func crew_cheer() -> void:
	for c in m._all_folk():
		var ch := c as Character
		ch.machine.send("whistle")
		if ch.machine.machine_id == "townsfolk":
			ch._face_train({"pos": m.train.head().global_position})
	m.hud.toast("Everyone says hello back!", Color(0.7, 1.0, 0.7))


func turntable() -> void:
	if m._mode != "parked":
		pip_ride()
	m._turntable_depart()


func contract() -> void:
	enter_run()
	var comp: Variant = m.missions.on_delivery("market", 0, 3)
	if comp != null:
		m.economy.add_coins(int(comp.coins))
		m.scoring.add_contract_points(int(comp.points))
		m.hud.toast("%s +%d coins" % [String(comp.text), int(comp.coins)], Color(1.0, 0.95, 0.6))
	else:
		m.economy.add_coins(15)
		m.scoring.adjust(10)
		m.hud.toast("No live contract — payout simulated: +15c, +10 pts.", Color(1.0, 0.95, 0.6))
	m.hud.celebrate("CONTRACT COMPLETE!", Color(0.7, 0.95, 1.0))
	m.audio.play("victory")


## Debug helper: MINITRAINS_DEV=junction|north|yard pre-places the train so
## visual checks of the rail system don't need minute-long drives.
func apply_dev_placement() -> void:
	if not OS.has_environment("MINITRAINS_DEV"):
		return
	match OS.get_environment("MINITRAINS_DEV"):
		"junction":
			m.train.sim.s = fposmod(m._junction_s - 12.0, m.curve.length)
			m.train.sim.v = 3.5
		"divert":
			m._switch_aligned = true
			m.train.sim.s = fposmod(m._junction_s - 10.0, m.curve.length)
			m.train.sim.v = 5.0
		"north":
			var r: RailNetwork.Route = m.net.route("north")
			if r != null:
				m._enter_route("north", r.curve.length * 0.4, 1)
				m.train.sim.v = 8.0
		"yard":
			var ry: RailNetwork.Route = m.net.route("north")
			if ry != null:
				m._enter_route("north", ry.turntable_s, 1)
				m.train.sim.v = 0.0
				m._park_at_terminus()
		"rejoin":
			var rj: RailNetwork.Route = m.net.route("north")
			if rj != null:
				m._enter_route("north", 6.0, -1)
				m.train.sim.v = 3.0
		"crossing":
			m.train.sim.s = fposmod(m._crossing_s - 10.0, m.curve.length)
			m.train.sim.v = 4.0
		"river":
			var rm: Dictionary = m._station_meta_by_id("north_4")
			var rn: RailNetwork.Route = m.net.route("north")
			if rn != null and not rm.is_empty():
				m._enter_route("north", float(rm.s_stop) + 42.0, -1)
				m.train.sim.v = 0.0
