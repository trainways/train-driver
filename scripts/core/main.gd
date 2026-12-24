## main.gd — assembles the world and orchestrates every frame.
##
## Owns the game loop ordering deliberately: inputs -> train simulation ->
## station logic -> camera -> economy/HUD/save. Nothing else runs per-frame
## logic on its own, which keeps behaviour deterministic and testable.
extends Node3D


const LINE_PATH := "res://data/line.json"
const LOCO_PATH := "res://data/locomotives.json"
const ECON_PATH := "res://data/economy.json"

## Prop catalogue: kind -> {model, fit extent, axis (-1 longest horizontal),
## tint}. Meshy prop GLBs are untextured clay, so they get a flat toy colour
## (same idea as Little Railway Worlds' primitive vegetation).
const PROP_KINDS := {
	"trees": {"model": "res://assets/models/prop_tree/model.glb", "fit": 5.5, "axis": 1, "tint": [0.30, 0.60, 0.28]},
	"rocks": {"model": "res://assets/models/prop_rock/model.glb", "fit": 2.2, "axis": -1, "tint": [0.52, 0.53, 0.56]},
	"flowers": {"model": "res://assets/models/prop_flowers/model.glb", "fit": 0.5, "axis": 1, "tint": [0.95, 0.45, 0.55]},
	"lamp": {"model": "res://assets/models/prop_lamp/model.glb", "fit": 3.4, "axis": 1, "tint": [0.22, 0.24, 0.28]},
}
const BUILDING_FIT := {"building_shop": 7.0, "building_cottage": 5.5}

const HINTS := [
	"Hold the GREEN GAS pedal (or W) to roll out of the station!",
	"Ease off early — BRAKE (or S) slows you down. Aim to stop on the WHITE LINE beside the platform!",
	"Nicely done! People and crates pay coins — deliver them around the line.",
	"Spend your coins in the SHOP: new paints, extra coaches and Rosie the pink diesel!",
]

var line_json: Dictionary = {}
var loco_json: Dictionary = {}
var econ_json: Dictionary = {}

var curve: LineCurve
var economy: Economy
var train: Train
var camera: ChaseCamera
var hud: HUD

var _stations: Array = []       # [{logic: StationLogic, node: Station}]
var _station_by_id := {}
var _rng := RandomNumberGenerator.new()
var _btn_gas := false
var _btn_brake := false
var _hud_t := 0.0
var _hint_idx := 0
var _moved_flag := false


func _ready() -> void:
	_rng.seed = 20261225
	_load_data()
	_build_environment()
	_build_track_and_stations()
	_build_scenery()
	_build_economy_and_train()
	_build_ui()
	get_tree().set_auto_accept_quit(false)
	train.step(0.0)  # Place the consist before the first frame.
	hud.set_hint(HINTS[0])


func _load_data() -> void:
	line_json = _load_json(LINE_PATH, {})
	loco_json = _load_json(LOCO_PATH, {"locomotives": [], "cars": []})
	econ_json = _load_json(ECON_PATH, {})
	var pts: Array = line_json.get("curve", {}).get("points", [])
	curve = LineCurve.build(pts, bool(line_json.get("curve", {}).get("closed", true)), 0.5)


func _load_json(path: String, fallback: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("Main: missing %s, using fallback" % path)
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		return parsed
	push_warning("Main: corrupt %s" % path)
	return fallback


func _build_environment() -> void:
	# Friendly afternoon sky, soft fog, no shadows (Surface Pro friendly).
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pm := ProceduralSkyMaterial.new()
	pm.sky_top_color = Color(0.36, 0.6, 0.85)
	pm.sky_horizon_color = Color(0.8, 0.88, 0.95)
	pm.ground_bottom_color = Color(0.45, 0.5, 0.42)
	pm.ground_horizon_color = Color(0.75, 0.8, 0.82)
	sky.sky_material = pm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.85, 0.92)
	env.fog_density = 0.0028
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, 38.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = false
	add_child(sun)

	var ground := MeshInstance3D.new()
	var gm := PlaneMesh.new()
	gm.size = Vector2(560, 560)
	ground.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.37, 0.58, 0.31)
	gmat.roughness = 1.0
	ground.material_override = gmat
	add_child(ground)


func _build_track_and_stations() -> void:
	var track := TrackBuilder.new()
	track.name = "Track"
	add_child(track)
	track.build(curve)

	var seed_base := int(line_json.get("scatter", {}).get("seed", 7))
	var defs: Array = line_json.get("stations", [])
	for i in range(defs.size()):
		var st := Station.new()
		st.name = "Station_%d" % i
		st.setup(defs[i], curve, i, seed_base)
		add_child(st)
		_stations.append({"logic": st.logic, "node": st})
		_station_by_id[st.logic.id] = st.logic


func _build_scenery() -> void:
	var keep_out: Array = []
	for st in _stations:
		var fr := curve.frame_at(st.logic.s_stop)
		keep_out.append({"pos": fr.pos, "radius": 15.0})

	# Explicit buildings from data.
	for b in line_json.get("buildings", []):
		var model_name := String(b.get("model", ""))
		var path := "res://assets/models/%s/model.glb" % model_name
		if not ResourceLoader.exists(path):
			continue
		var packed: PackedScene = load(path)
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		ModelUtil.fit_and_place(inst, float(BUILDING_FIT.get(model_name, 6.0)), float(b.get("rot_y", 0.0)))
		var pos: Vector3 = _vec3(b.get("pos", [0, 0, 0]))
		inst.position += pos
		var jitter := float(b.get("scale", 1.0))
		if jitter != 1.0:
			inst.scale *= jitter
		add_child(inst)
		keep_out.append({"pos": pos, "radius": 9.0})

	# Villagers waiting around the stations.
	for n in line_json.get("npcs", []):
		var logic: StationLogic = _station_by_id.get(String(n.get("station", "")))
		if logic == null:
			continue
		var path2 := "res://assets/models/%s/model.glb" % String(n.get("model", "npc_villager"))
		if not ResourceLoader.exists(path2):
			continue
		var packed2: PackedScene = load(path2)
		if packed2 == null:
			continue
		var inst2 := packed2.instantiate() as Node3D
		ModelUtil.fit_and_place(inst2, 1.7, 0.0, 1)
		var fr := curve.frame_at(logic.s_stop)
		inst2.position += (fr["pos"] as Vector3) + _vec3(n.get("offset", [0, 0, 0]))
		add_child(inst2)
		ModelUtil.play_idle(inst2)

	# Scattered nature + lamps.
	var placements := WorldScatter.generate(curve, line_json.get("scatter", {}), keep_out)
	for p in placements:
		var kind := String(p.get("kind", ""))
		if not PROP_KINDS.has(kind):
			continue
		var info: Dictionary = PROP_KINDS[kind]
		var ppath := String(info.model)
		if not ResourceLoader.exists(ppath):
			continue
		var pp: PackedScene = load(ppath)
		if pp == null:
			continue
		var pinv := pp.instantiate() as Node3D
		ModelUtil.fit_and_place(pinv, float(info.fit), float(p.get("rot_y", 0.0)), int(info.axis))
		var tint_arr: Array = info.get("tint", [])
		if tint_arr.size() >= 3:
			ModelUtil.tint(pinv, Color(float(tint_arr[0]), float(tint_arr[1]), float(tint_arr[2])))
		pinv.position += p.get("pos", Vector3.ZERO)
		var ps := float(p.get("scale", 1.0))
		if ps != 1.0:
			pinv.scale *= ps
		add_child(pinv)


func _build_economy_and_train() -> void:
	economy = Economy.new()
	economy.name = "Economy"
	add_child(economy)
	economy.configure(econ_json, loco_json)

	train = Train.new()
	train.name = "Train"
	add_child(train)
	var plan := economy.consist_plan()
	train.setup(curve, plan, loco_json.get("cars", []), loco_json, economy.livery_color(economy.livery))
	# Start parked a little before Puffington Central so the player makes
	# the very first stop themselves.
	var first: StationLogic = _stations[0].logic if !_stations.is_empty() else null
	if first != null:
		train.sim.s = fposmod(first.s_stop - 8.0, curve.length)


func _build_ui() -> void:
	camera = ChaseCamera.new()
	camera.name = "Camera"
	add_child(camera)
	camera.make_current()

	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.gas_down.connect(func() -> void: _btn_gas = true)
	hud.gas_up.connect(func() -> void: _btn_gas = false)
	hud.brake_down.connect(func() -> void: _btn_brake = true)
	hud.brake_up.connect(func() -> void: _btn_brake = false)
	hud.whistle_pressed.connect(_on_whistle)
	hud.camera_pressed.connect(_on_camera)
	hud.shop_toggled.connect(_on_shop_toggled)
	hud.shop_close_requested.connect(func() -> void: hud.close_shop())
	hud.shop_action.connect(_on_shop_action)


func _process(delta: float) -> void:
	var d := minf(delta, 0.05)

	var gas := _btn_gas or Input.is_action_pressed("gas")
	var brake := _btn_brake or Input.is_action_pressed("brake")
	train.set_gas(gas and not brake)
	train.set_brake(brake)
	train.step(d)

	if not _moved_flag and train.sim.v > 0.5:
		_moved_flag = true
		_advance_hint(1)

	_tick_stations(d)
	camera.follow(train.head(), d)
	economy.tick_save(d)

	_hud_t += d
	if _hud_t >= 0.12:
		_hud_t = 0.0
		_update_hud()


func _tick_stations(dt: float) -> void:
	var onboard_total := 0
	for k in train.state.pax:
		onboard_total += int(train.state.pax[k])
	var ctx := {
		"fares": econ_json.get("fares", {}),
		"pax_cap": train.pax_cap,
		"cargo_cap": train.cargo_cap,
		"rng": _rng,
		"loop_length": curve.length,
	}
	for st in _stations:
		var ev: Variant = st.logic.tick(train.sim.s, train.sim.v, dt, train.state, ctx)
		if ev != null:
			_handle_station_event(ev)


func _handle_station_event(ev: Dictionary) -> void:
	match String(ev.get("type", "")):
		"resolved":
			_advance_hint(2)
			var coins := int(ev.get("coins", 0))
			if coins > 0:
				economy.add_coins(coins)
				economy.add_delivery()
				_advance_hint(3)
			var grade := String(ev.get("grade", "ok"))
			var delivered := int(ev.get("delivered_pax", 0)) + int(ev.get("delivered_cargo", 0))
			var msg := "%s stop!" % grade.capitalize()
			if coins > 0:
				msg += "  +%d coins" % coins
			if delivered > 0:
				msg += "  (%d delivered)" % delivered
			var boarded := int(ev.get("boarded", 0))
			if boarded > 0:
				msg += "  %d aboard" % boarded
			elif int(ev.get("loaded", 0)) > 0:
				msg += "  %d crates loaded" % int(ev.get("loaded", 0))
			var color := Color.WHITE
			match grade:
				"perfect":
					color = Color(1.0, 0.9, 0.3)
				"good":
					color = Color(0.6, 1.0, 0.6)
			hud.toast(msg, color)
		"missed":
			var sid := String(ev.get("station", ""))
			var logic: StationLogic = _station_by_id.get(sid)
			var nm := logic.station_name if logic != null else "the stop"
			hud.toast("Missed %s — stop on the white line!" % nm, Color(0.85, 0.85, 0.9))


func _update_hud() -> void:
	var onboard := 0
	for k in train.state.pax:
		onboard += int(train.state.pax[k])
	# Next station ahead along the direction of travel.
	var next_name := "—"
	var next_dist := 0
	var best := INF
	for st in _stations:
		var dl := LineCurve.wrapped_delta(train.sim.s, st.logic.s_stop, curve.length)
		if dl > 0.5 and dl < best:
			best = dl
			next_name = st.logic.station_name
			next_dist = int(round(dl))
	hud.update({
		"coins": economy.coins,
		"deliveries": economy.deliveries,
		"pax": onboard,
		"pax_cap": train.pax_cap,
		"cargo": int(train.state.cargo),
		"cargo_cap": train.cargo_cap,
		"next_name": next_name,
		"next_dist": next_dist,
		"kmh": int(round(train.sim.kmh())),
	})
	if hud.is_shop_open():
		hud.refresh_shop(_shop_rows())


func _on_whistle() -> void:
	train.play_whistle()


func _on_camera() -> void:
	camera.cycle_mode()


func _on_shop_toggled() -> void:
	hud.toggle_shop()
	if hud.is_shop_open():
		_advance_hint(4)


func _on_shop_action(action_id: String) -> void:
	var ok := false
	var msg := ""
	if action_id.begins_with("livery:"):
		var lid := action_id.get_slice(":", 1)
		ok = economy.buy_livery(lid)
		msg = "Wearing the %s paintjob!" if ok else "Not enough coins…"
	elif action_id.begins_with("loco:"):
		var loco_id := action_id.get_slice(":", 1)
		ok = economy.buy_locomotive(loco_id)
		if ok:
			var def := economy.loco_def(loco_id)
			msg = "%s takes the lead!" % String(def.get("name", "Engine"))
		else:
			msg = "Not enough coins…"
	elif action_id == "carriage":
		ok = economy.buy_carriage()
		msg = "New coach coupled on!" if ok else "Not enough coins…"
	elif action_id == "wagon":
		ok = economy.buy_wagon()
		msg = "New freight wagon coupled on!" if ok else "Not enough coins…"
	if ok:
		_rebuild_consist()
	hud.toast(msg, Color(1.0, 0.95, 0.6) if ok else Color(0.9, 0.6, 0.6))
	if hud.is_shop_open():
		hud.refresh_shop(_shop_rows())


func _rebuild_consist() -> void:
	var plan := economy.consist_plan()
	train.rebuild(plan, loco_json.get("cars", []), loco_json, economy.livery_color(economy.livery))


func _shop_rows() -> Array:
	var rows: Array = []
	for l in econ_json.get("liveries", []):
		var lid := String(l.get("id", ""))
		if lid == "classic":
			continue
		var owned := lid in economy.unlocked_liveries
		var equipped := economy.livery == lid
		var cost := int(l.get("cost", 0))
		rows.append({
			"label": "%s paintjob" % String(l.get("name", lid)),
			"sub": "" if owned else "%d coins" % cost,
			"button": "ON" if equipped else ("WEAR" if owned else "BUY"),
			"enabled": equipped or owned or economy.coins >= cost,
			"action": "livery:" + lid,
		})
	for def in loco_json.get("locomotives", []):
		var cost2 := int(def.get("cost", 0))
		if cost2 <= 0:
			continue
		var did := String(def.get("id", ""))
		var owned2 := did in economy.unlocked_locos
		var driving := economy.locomotive == did
		rows.append({
			"label": String(def.get("name", did)),
			"sub": String(def.get("description", "")) if not owned2 else "",
			"button": "DRIVING" if driving else ("SELECT" if owned2 else "BUY %d" % cost2),
			"enabled": driving or owned2 or economy.coins >= cost2,
			"action": "loco:" + did,
		})
	if economy.can_buy_carriage():
		rows.append({
			"label": "Extra passenger coach",
			"sub": "+8 seats",
			"button": "BUY %d" % economy.carriage_cost(),
			"enabled": economy.coins >= economy.carriage_cost(),
			"action": "carriage",
		})
	if economy.can_buy_wagon():
		rows.append({
			"label": "Extra freight wagon",
			"sub": "+6 cargo slots",
			"button": "BUY %d" % economy.wagon_cost(),
			"enabled": economy.coins >= economy.wagon_cost(),
			"action": "wagon",
		})
	return rows


func _advance_hint(idx: int) -> void:
	if idx > _hint_idx:
		_hint_idx = idx
		hud.set_hint("" if _hint_idx >= HINTS.size() else HINTS[_hint_idx])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("whistle"):
		_on_whistle()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("camera"):
		_on_camera()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		economy.save_game()
		get_tree().quit()
	elif what == NOTIFICATION_EXIT_TREE:
		if economy != null:
			economy.save_game()


static func _vec3(a: Variant) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO