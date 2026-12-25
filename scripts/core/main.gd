## main.gd — assembles the world and orchestrates every frame.
##
## Owns the game loop ordering deliberately: inputs -> train simulation ->
## station logic -> missions/scoring -> cinematic director -> camera ->
## HUD/save. Nothing else runs per-frame logic on its own.
extends Node3D


const LINE_PATH := "res://data/line.json"
const LOCO_PATH := "res://data/locomotives.json"
const ECON_PATH := "res://data/economy.json"
const MISSIONS_PATH := "res://data/missions.json"
const TASKS_PATH := "res://data/tasks.json"
const RAIL_PATH := "res://data/railway.json"
const CAMPAIGN_PATH := "res://data/campaign.json"
const NETWORK_PATH := "res://data/network.json"
const CHARACTERS_PATH := "res://data/characters.json"
const BIOME_PATH := "res://data/biomes.json"
const RIVER_PATH := "res://data/river.json"
const CHAT_PATH := "res://data/chat.json"
const SPLASH_MUSIC := "res://assets/music/splash.mp3"

## Prop catalogue retired: repeats are MultiMesh batches of low-poly source
## meshes now (FarmProps.tree_mesh & friends) — one draw call per category.

const BUILDING_FIT := {"building_shop": 7.0, "building_cottage": 5.5}
const POWER_WORD := {"steam": "STEAM", "diesel": "DIESEL", "electric": "POWER", "rocket": "ROCKET"}

const HINTS := [
	"Hold the GREEN %s pedal (or W) to roll out of the station!",
	"Ease off early — BRAKE (or S) slows you down. Stop inside the WHITE BAND beside the platform!",
	"Nicely done! People and crates pay coins — and contracts pay bonus coins.",
	"New jobs appear top-right — pick the run that suits your train.",
	"Visit THE YARD for fresh paint, extra coaches and new engines!",
]

const FLYOVER_TIME := 3.5

var line_json: Dictionary = {}
var loco_json: Dictionary = {}
var econ_json: Dictionary = {}
var missions_json: Dictionary = {}
var tasks_json: Dictionary = {}
var rail_json: Dictionary = {}
var campaign_json: Dictionary = {}
var network_json: Dictionary = {}
var characters_json: Dictionary = {}
var biomes_json: Dictionary = {}
var river_json: Dictionary = {}
var _chat_prov: ChatProvider = null
var net: RailNetwork
var campaign: Campaign
var _map_overlay: MapOverlay
var _map_open := false

var curve: LineCurve
var economy: Economy
var train: Train
var camera: ChaseCamera
var hud: HUD
var intro: IntroScreen
var audio: AudioSynth
var missions: MissionTracker
var scoring := Scoring.new()
var director := CinematicDirector.new()

var _stations: Array = []       # [{logic, node, meta}]
var _station_by_id := {}
var _station_side := {}
var _crew: Array = []          # Character nodes running declarative machines
var _travellers: Array = []    # Named riders: Pip the parrot, the puppy...
var _spinners: Array = []      # Windmills whose sails Main turns each frame
var _clouds: Clouds = null     # Lazy sky traffic overhead
var _playtest: PlaytestMenu = null
var _cele_idx := 0
var _splash: SplashScreen = null
var _fps_probe := 0.0
var _finale_shown := false
var _engine_noise: EngineNoise = null
var _remote_mode := false
var _rng := RandomNumberGenerator.new()
var _btn_gas := false
var _btn_brake := false
var _hud_t := 0.0
var _hint_idx := 0
var _moved_flag := false
var _intro_active := true
var _fly_t := -1.0
var _fly_from := Vector3.INF
var _rank_idx := 0
var _task_taps := 0
var _task_needed := 1
var _task_station: StationLogic = null
var _task_cfg: Dictionary = {}

# Showroom plinth for the intro carousel.
var _showroom := Node3D.new()
var _show_pivot := Node3D.new()
var _show_model: Node3D = null

# Rail network state: which route we are on, the interchange, the turntable.
var _mode := "run"              # "run" | "parked" at the terminus buffers
var _route_id := "main"
var _junction_s := 0.0
var _junction_pos := Vector3.ZERO
var _switch_aligned := false   # points default to the main line
var _junction_latched := false
var _prev_ahead := 1.0
var _crossing_s := 0.0
var _signals: Array = []       # [{node, s, route}]
var _cross_lamps: Array = []
var _lever: Node3D = null
var _tt_pivot: Node3D = null
var _tt_base_yaw := 0.0
var _tt_rot := 0.0
var _tt_target_rot := 0.0
var _yard_board: Label3D = null
var _blink_t := 0.0
var _points_toast_done := false
var _yard_counted := false
## Stop-discipline learning phase: warnings first, fines once learned.
const LEARNING_STOPS := 6
var _stops_resolved := 0
var _idle_t := 0.0
var _idle_fined := false


func _ready() -> void:
	_rng.seed = 20261225
	# Cap the frame rate: a stationary scene should not burn the battery/CPU.
	Engine.max_fps = 60
	# Software rasterisers (llvmpipe & friends) choke at 60fps and heat up:
	# half the ceiling keeps them responsive instead of molten.
	var adapter := RenderingServer.get_video_adapter_name().to_lower()
	if "llvmpipe" in adapter or "softpipe" in adapter \
			or "swiftshader" in adapter or "software" in adapter:
		Engine.max_fps = 30
	# Remote-desktop sessions (RDP et al) choke on full-rate, full-size frames:
	# the encoder, not the GPU, is the ceiling. Fewer pixels, half rate, no
	# drifting clouds = a stream that actually feels smooth.
	_remote_mode = OS.has_environment("MINITRAINS_REMOTE")
	if _remote_mode:
		Engine.max_fps = 30
		get_window().content_scale_size = Vector2i(int(1280.0 * 0.75), int(854.0 * 0.75))
	_load_data()
	_build_environment()
	_build_track_and_stations()
	_build_scenery()
	_build_rivers()
	_build_economy_and_train()
	_build_rail()
	_build_crew()
	_build_travellers()
	_build_ui()
	get_tree().set_auto_accept_quit(false)
	train.step(0.0)
	intro.setup(loco_json.get("locomotives", []), economy.unlocked_locos, economy.locomotive)
	intro.set_accent(economy.livery_color(economy.livery))
	intro.refresh()
	_play_splash_once()
	# QA door: preview any engine without walking the carousel or paying for it.
	var show_id := OS.get_environment("MINITRAINS_SHOW_ID")
	if show_id != "":
		_show_set.call_deferred(show_id)
	_splash = SplashScreen.new()
	_splash.name = "Splash"
	add_child(_splash)
	_splash.play()
	if OS.has_environment("MINITRAINS_SHOW_FINALE"):
		_show_finale.call_deferred()
	if OS.has_environment("MINITRAINS_DUMP_FOLK"):
		_dump_folk.call_deferred()
	if OS.has_environment("MINITRAINS_DUMP_TRACK"):
		_dump_track.call_deferred()


## One-shot report on every rendered track part: where it is, what it wears.
func _dump_track() -> void:
	await get_tree().create_timer(2.0).timeout
	for t in get_children():
		if not t.name.begins_with("Track_"):
			continue
		print("[track] ", t.name, " pos=", t.global_position, " visible=", t.visible)
		for part in t.get_children():
			var mi := part as MeshInstance3D
			if mi == null:
				continue
			var surfaces := mi.mesh.get_surface_count() if mi.mesh != null else -1
			var tris := 0
			if surfaces > 0 and mi.mesh is ArrayMesh:
				tris = (mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			print("   ", part.name, " vis=", part.visible, " y=", part.global_position.y,
				" surfaces=", surfaces, " tris=", tris, " mat=", part.material_override)


## The opening theme sting: three seconds of splash.mp3 over the title, then
## a gentle fade so it never fights the first hint. Missing file = silence.
var _music_player: AudioStreamPlayer = null


func _play_splash_once() -> void:
	if not ResourceLoader.exists(SPLASH_MUSIC):
		return
	var player := AudioStreamPlayer.new()
	_music_player = player
	player.name = "SplashMusic"
	player.stream = load(SPLASH_MUSIC)
	# Half volume is the house ceiling for stings: present, never startling.
	player.volume_db = -6.0
	add_child(player)
	player.play()
	var tw := create_tween()
	tw.tween_interval(3.0)
	# Godot 4 speaks decibels: a glide down is its gentle fade-out.
	tw.tween_property(player, "volume_db", -50.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(player):
			player.stop()
			player.queue_free())


## One-shot grounding report for tuning NPC placement: who stands where and
## how deep their feet sit under the y=0 plane every surface agrees on.
func _dump_folk() -> void:
	await get_tree().create_timer(2.5).timeout
	for c in _all_folk():
		var ch := c as Character
		var bb := ModelUtil.local_aabb(ch)
		print("[folk] %s pos=(%.1f, %.2f, %.1f) feet_y=%.2f head_y=%.2f" % [
			String(ch.char_id), ch.global_position.x, ch.global_position.y, ch.global_position.z,
			bb.position.y, bb.position.y + bb.size.y])


func _load_data() -> void:
	line_json = _load_json(LINE_PATH, {})
	loco_json = _load_json(LOCO_PATH, {"locomotives": [], "cars": []})
	econ_json = _load_json(ECON_PATH, {})
	missions_json = _load_json(MISSIONS_PATH, {})
	tasks_json = _load_json(TASKS_PATH, {})
	rail_json = _load_json(RAIL_PATH, {})
	campaign_json = _load_json(CAMPAIGN_PATH, {"missions": []})
	network_json = _load_json(NETWORK_PATH, {})
	characters_json = _load_json(CHARACTERS_PATH, {})
	biomes_json = _load_json(BIOME_PATH, {"biomes": []})
	river_json = _load_json(RIVER_PATH, {"rivers": []})
	_chat_prov = ChatProvider.new()
	_chat_prov.configure(_load_json(CHAT_PATH, {"pools": {}}))
	net = RailNetwork.build(network_json)
	var pts: Array = line_json.get("curve", {}).get("points", [])
	curve = LineCurve.build(pts, bool(line_json.get("curve", {}).get("closed", true)), 0.5)
	# The shipped network supersedes the legacy single curve when present.
	var main_route: RailNetwork.Route = net.route("main")
	if main_route != null:
		curve = main_route.curve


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
	# One track ribbon set per route in the network.
	var ri := 0
	for rid in net.routes:
		var r: RailNetwork.Route = net.routes[rid]
		var track := TrackBuilder.new()
		track.name = "Track_%s" % rid
		add_child(track)
		track.build(r.curve)
		if not OS.has_environment("MINITRAINS_NOBED"):
			_add_bed_regions(track, String(rid), r)
		ri += 1
	director.loop_length = curve.length

	# Windmill sails and clouds get driven from Main's frame (see
	# _tick_world_fx) so prop nodes stay _process-free.
	_spinners.clear()

	var seed_base := int(line_json.get("scatter", {}).get("seed", 7))
	var idx := 0
	for rid in net.routes:
		var r: RailNetwork.Route = net.routes[rid]
		for sd in r.stops:
			var def := {
				"id": sd.id,
				"name": sd.name,
				"t": float(sd.s_stop) / maxf(r.curve.length, 1.0),
				"side": int(sd.side),
				"kind": String(sd.kind),
			}
			var st := Station.new()
			st.name = "Station_%d" % idx
			st.setup(def, r.curve, idx, seed_base)
			add_child(st)
			var fr := r.curve.frame_at(st.logic.s_stop)
			var meta := {
				"id": st.logic.id,
				"name": st.logic.station_name,
				"kind": st.logic.kind,
				"s_stop": st.logic.s_stop,
				"side": int(sd.side),
				"pos": fr["pos"],
				"right": fr["right"],
				"zone": st.logic.zone_half,
				"route": String(rid),
				"curve": r.curve,
			}
			_stations.append({"logic": st.logic, "node": st, "meta": meta})
			_station_by_id[st.logic.id] = st.logic
			_station_side[st.logic.id] = int(sd.side)
			idx += 1

	# Boarding picks a destination among the other passenger stops on the
	# same route: never a quarry, viewpoint or depot where nobody can alight.
	var stop_rows: Array = []
	for st in _stations:
		stop_rows.append({"id": st.logic.id, "kind": st.logic.kind, "route": String(st.meta.route)})
	var dests: Dictionary = Places.pax_destinations(stop_rows)
	for st in _stations:
		if dests.has(st.logic.id):
			st.logic.destinations = (dests[st.logic.id] as Array).duplicate()


func _build_scenery() -> void:
	var keep_out: Array = []
	for st in _stations:
		keep_out.append({"pos": st.meta.pos, "radius": 15.0})

	# Buildings sit beside stations (data: station + along + side + back),
	# never on the railway.
	for b in line_json.get("buildings", []):
		var model_name := String(b.get("model", ""))
		var st_meta := _station_meta_by_id(String(b.get("station", "")))
		if st_meta.is_empty():
			continue
		var inst: Node3D = null
		if ProxyProps.has(model_name):
			inst = ProxyProps.build(model_name, 3)
		else:
			inst = _load_model(model_name)
			if inst != null:
				ModelUtil.fit_and_place(inst, float(BUILDING_FIT.get(model_name, 6.0)), float(b.get("rot_offset", 0.0)))
		if inst == null:
			continue
		var b_curve: LineCurve = st_meta.get("curve", curve)
		var fr := b_curve.frame_at(float(st_meta.s_stop) + float(b.get("along", 0.0)))
		var side := float(b.get("side", _station_side.get(String(b.get("station", "")), 1)))
		var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * side * float(b.get("back", 10.0))
		inst.position += pos
		var to_track := (fr["pos"] as Vector3) - pos
		to_track.y = 0.0
		if to_track.length_squared() > 1e-6:
			inst.rotation.y = atan2(-to_track.x, -to_track.z) + float(b.get("rot_offset", 0.0))
		add_child(inst)
		keep_out.append({"pos": pos, "radius": 9.0})

	# Landmark extras: parked exhibits and footbridge arches over the line.
	for e in line_json.get("extras", []):
		var ex_name := String(e.get("model", ""))
		var ex_inst: Node3D = null
		if ProxyProps.has(ex_name):
			ex_inst = ProxyProps.build(ex_name, 5)
		else:
			ex_inst = _load_model(ex_name)
			if ex_inst != null:
				ModelUtil.fit_and_place(ex_inst, float(e.get("fit", 5.0)), float(e.get("rot_offset", 0.0)))
		if ex_inst == null:
			continue
		var ex_meta := _station_meta_by_id(String(e.get("station", "")))
		if ex_meta.is_empty():
			continue
		var ex_curve: LineCurve = ex_meta.get("curve", curve)
		var ex_fr := ex_curve.frame_at(float(ex_meta.s_stop) + float(e.get("along", 0.0)))
		var ex_pos: Vector3 = ex_fr["pos"]
		if not bool(e.get("over_track", false)):
			ex_pos += (ex_fr["right"] as Vector3) * float(e.get("side", 1)) * float(e.get("back", 10.0))
		ex_pos += Vector3.UP * float(e.get("lift", 0.0))
		ex_inst.position += ex_pos
		add_child(ex_inst)

	# Scattered nature + lamps along every route.
	var placements: Array = []
	var scatter_cfg: Dictionary = line_json.get("scatter", {})
	var si := 0
	var tree_xforms: Array = []
	var rock_xforms: Array = []
	var flower_xforms: Array = []
	var lamp_xforms: Array = []
	var post_xforms: Array = []
	for rid in net.routes:
		var sc: Dictionary = scatter_cfg.duplicate()
		sc["seed"] = int(scatter_cfg.get("seed", 7)) + si * 1000
		_variety_for_route(sc, String(rid))
		placements.append_array(WorldScatter.generate(net.route(String(rid)).curve, sc, keep_out))
		si += 1
	for p in placements:
		var kind := String(p.get("kind", ""))
		var ppos: Vector3 = p.get("pos", Vector3.ZERO)
		var prot := float(p.get("rot_y", 0.0))
		var pscale := float(p.get("scale", 1.0))
		match kind:
			"patch":
				if OS.has_environment("MINITRAINS_NOPATCH"):
					continue
				var quad := MeshInstance3D.new()
				var pm := PlaneMesh.new()
				pm.size = Vector2(34.0 * pscale, 26.0 * pscale)
				quad.mesh = pm
				quad.position = ppos + Vector3(0, 0.02, 0)
				quad.rotation.y = prot
				var qcol: Array = p.get("color", [0.4, 0.6, 0.32])
				var qm := StandardMaterial3D.new()
				qm.albedo_color = Color(float(qcol[0]), float(qcol[1]), float(qcol[2]))
				qm.roughness = 1.0
				quad.material_override = qm
				add_child(quad)
			"field":
				var sz: Array = p.get("size", [18.0, 14.0])
				var fnode := FarmProps.field(float(sz[0]), float(sz[1]),
					Color(0.78, 0.66, 0.32) if bool(p.get("wheat", false)) else Color(0.44, 0.6, 0.3))
				fnode.position = ppos
				fnode.rotation.y = prot
				add_child(fnode)
				# The posts around this field join the island-wide fence batch.
				post_xforms.append_array(FarmProps.fence_post_transforms(ppos, prot, float(sz[0]), float(sz[1])))
			"hay":
				var hb := FarmProps.hay_bale()
				hb.position = ppos
				hb.rotation.y = prot
				hb.scale = Vector3.ONE * pscale
				add_child(hb)
			"cow":
				var crng := RandomNumberGenerator.new()
				crng.seed = hash(ppos) + 17
				var cw := FarmProps.cow(crng.randf() < 0.25)
				# One animal, one draw: fold its parts into a single mesh here
				# (a handful of primitives — microseconds), keep colour variety.
				var cmesh := Bake.merge_all([cw])
				cw.free()
				var cmi := MeshInstance3D.new()
				cmi.mesh = cmesh
				cmi.material_override = FarmProps.vertex_material()
				cmi.position = ppos
				cmi.rotation.y = prot
				cmi.scale = Vector3.ONE * pscale
				add_child(cmi)
			"sheep":
				var shn := FarmProps.sheep()
				var smesh := Bake.merge_all([shn])
				shn.free()
				var smi := MeshInstance3D.new()
				smi.mesh = smesh
				smi.material_override = FarmProps.vertex_material()
				smi.position = ppos
				smi.rotation.y = prot
				smi.scale = Vector3.ONE * pscale
				add_child(smi)
			"windmill":
				var wmn := FarmProps.windmill()
				var sails := wmn.get_node_or_null("Sails")
				if sails != null:
					wmn.remove_child(sails)
				var wmesh := Bake.merge_all([wmn])
				wmn.free()
				var mill := Node3D.new()
				mill.position = ppos
				mill.rotation.y = prot
				var wmi := MeshInstance3D.new()
				wmi.mesh = wmesh
				wmi.material_override = FarmProps.vertex_material()
				mill.add_child(wmi)
				if sails != null:
					mill.add_child(sails)
				add_child(mill)
				_spinners.append(mill)
			"trees":
				tree_xforms.append(_scat_xform(ppos, prot, pscale))
			"rocks":
				rock_xforms.append(_scat_xform(ppos, prot, pscale))
			"flowers":
				flower_xforms.append(_scat_xform(ppos, prot, pscale))
			"lamp":
				lamp_xforms.append(_scat_xform(ppos, prot, pscale))
			_:
				pass

	# Repetition is MultiMesh territory: every tree/rock/flower/lamp/post on
	# the island costs ONE draw call each, however many stand. Sources are the
	# PROVIDED prop models, folded once into single meshes so library art and
	# the software renderer's budget agree.
	_mm_batch("Trees", FarmProps.tree_mesh(), tree_xforms, Color(0.30, 0.60, 0.28))
	_mm_batch("Rocks", FarmProps.rock_mesh(), rock_xforms, Color(0.52, 0.53, 0.56))
	_mm_batch("Flowers", FarmProps.flower_mesh(), flower_xforms, Color(0.95, 0.45, 0.55))
	_mm_batch("Lamps", FarmProps.lamp_mesh(), lamp_xforms, Color(0.22, 0.24, 0.28))
	_mm_batch("FencePosts", FarmProps.post_mesh(), post_xforms, Color(0.45, 0.34, 0.22))

	# Clouds: a soft ceiling of drifting clusters above the whole island.
	var low_power := OS.has_environment("MINITRAINS_LOW_POWER") or _remote_mode
	var cloud_cfg: Dictionary = biomes_json.get("clouds", {})
	if int(cloud_cfg.get("count", 0)) > 0 and not low_power and _clouds == null:
		_clouds = Clouds.new()
		_clouds.name = "Clouds"
		add_child(_clouds)
		var crng2 := RandomNumberGenerator.new()
		crng2.seed = int(scatter_cfg.get("seed", 7)) + 4242
		_clouds.populate(int(cloud_cfg.get("count", 0)), crng2)


## Region palettes handed to the scatter generator for one route: ground
## patch tints come from the biome table, farm counts are shared.
func _variety_for_route(sc: Dictionary, rid: String) -> void:
	var pals: Array = []
	if String(rid) == "north":
		pals = (biomes_json.get("north", {}) as Dictionary).get("patches", [])
	else:
		for b in biomes_json.get("biomes", []):
			if String(b.get("route", "main")) != rid:
				continue
			pals.append_array(b.get("patches", []))
	if pals.is_empty():
		pals = [[0.38, 0.58, 0.32], [0.44, 0.62, 0.3]]
	sc["patch_colors"] = pals
	sc["patches"] = 16
	sc["farm_counts"] = biomes_json.get("farm_counts", {})


## Coloured ballast slabs per biome region so the trackbed changes character
## across the island — warm gravel through the fields, stone grey up north.
func _add_bed_regions(track: TrackBuilder, rid: String, r: RailNetwork.Route) -> void:
	var regions: Array = []
	if String(rid) == "north":
		var nb: Dictionary = biomes_json.get("north", {})
		if not nb.is_empty():
			regions.append({"s0": 0.0, "s1": r.curve.length,
				"color": nb.get("ballast", [0.42, 0.4, 0.36]), "name": "north"})
	else:
		for b in biomes_json.get("biomes", []):
			if String(b.get("route", "main")) != rid:
				continue
			regions.append({
				"s0": float(b.get("t0", 0.0)) * r.curve.length,
				"s1": float(b.get("t1", 1.0)) * r.curve.length,
				"color": b.get("ballast", [0.42, 0.39, 0.35]),
				"name": "%s%d" % [rid, regions.size()],
			})
	if not regions.is_empty():
		track.add_ballast_regions(regions)


## Transform for a scattered prop: yaw + uniform scale about its feet.
static func _scat_xform(pos: Vector3, rot_y: float, s: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3.UP * rot_y).scaled(Vector3.ONE * s), pos)


## One MultiMeshInstance3D carrying a whole category of repeatable props.
func _mm_batch(node_name: String, src: Mesh, xforms: Array, color: Color) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = src
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mmi.material_override = mat
	add_child(mmi)


## Load any library model that survives the budget (light scans only).
func _load_model(short_name: String) -> Node3D:
	var path := ModelUtil.resolve_model(short_name)
	if not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = load(path)
	if packed == null:
		return null
	return packed.instantiate() as Node3D


## Build the mission chain at the requested length, topping up with extra
## stops when Marathon is chosen.
func _setup_campaign() -> void:
	var rounds := int(economy.settings.get("rounds", 5))
	var pool: Array = []
	for st in _stations:
		pool.append({"id": String(st.meta.id), "name": String(st.meta.name)})
	campaign.setup(campaign_json.get("missions", []), rounds, pool)


## Push every saved knob into the world: buses, engine gain, quality tier,
## hint gate. Called at boot and whenever the panel moves a dial.
func _apply_settings() -> void:
	var st := economy.settings
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		var m := clampf(float(st.get("master", 0.8)), 0.001, 1.0)
		AudioServer.set_bus_volume_db(bus, linear_to_db(m))
	if _engine_noise != null:
		_engine_noise.set_volume_multiplier(clampf(float(st.get("engine", 1.0)), 0.0, 1.5))
	if _music_player != null:
		var mv := clampf(float(st.get("music", 0.6)), 0.001, 1.0)
		_music_player.volume_db = linear_to_db(mv)
	# Quality tier scales the render under any remote-mode base resolution.
	var qscale: float = {"high": 1.0, "medium": 0.8, "low": 0.6}.get(String(st.get("quality", "high")), 1.0)
	var base := 0.75 if _remote_mode else 1.0
	var win := get_window().size
	get_window().content_scale_size = Vector2i(int(win.x * base * qscale), int(win.y * base * qscale))
	if _clouds != null:
		_clouds.visible = String(st.get("quality", "high")) != "low"
	hud.set_hints_enabled(bool(st.get("hints", true)))


func _on_settings_changed(changes: Dictionary) -> void:
	var prev_rounds := int(economy.settings.get("rounds", 5))
	for key in changes.keys():
		economy.settings[key] = changes[key]
	economy.save_game()
	_apply_settings()
	if int(economy.settings.get("rounds", 5)) != prev_rounds:
		# Changing the length mid-run must not throw away the missions already
		# done: rebuild the chain around the same index.
		var keep_index: int = campaign.index if campaign != null else 0
		_setup_campaign()
		campaign.index = clampi(keep_index, 0, campaign.total())
		hud.toast("The line now runs %d rounds." % int(economy.settings.get("rounds", 5)), Color(0.8, 0.9, 1.0))


## Rivers cut across the line where the data says so; Moss Bridge finally
## earns its name with water flowing under a little girder span.
func _build_rivers() -> void:
	for rc in river_json.get("rivers", []):
		var meta := _station_meta_by_id(String(rc.get("at_station", "")))
		if meta.is_empty():
			push_warning("Main: river anchored at unknown stop %s" % String(rc.get("at_station", "?")))
			continue
		var c: LineCurve = meta.get("curve", curve)
		var cfg := {
			"s": float(meta.s_stop) + float(rc.get("along", 0.0)),
			"width": float(rc.get("width", 10.0)),
			"length": float(rc.get("length", 80.0)),
			"bank": float(rc.get("bank", 7.0)),
		}
		add_child(RiverView.build(RiverPlan.layout(c, cfg)))


## Ambient world motion each frame: sails spin, clouds ride the breeze.
func _tick_world_fx(dt: float) -> void:
	for s in _spinners:
		var sails := (s as Node3D).get_node_or_null("Sails")
		if sails != null:
			sails.rotation.z += dt * 0.8
	if _clouds != null:
		_clouds.drift(dt)


func _station_meta_by_id(id: String) -> Dictionary:
	for st in _stations:
		if String(st.meta.id) == id:
			return st.meta
	return {}


## ---- rail network: interchange, turntable, signals ------------------------

func _build_rail() -> void:
	# The interchange comes from the network's declared link.
	if not net.links.is_empty():
		var lk: RailNetwork.Link = net.links[0]
		_junction_s = lk.from_s
		_junction_pos = lk.pos
	else:
		var anchor := _vec3(rail_json.get("junction_at", [40.0, 0.0, 86.0]))
		_junction_s = curve.nearest_s(anchor)
		_junction_pos = curve.point_at(_junction_s)

	_build_terminus_and_turntable()
	_build_crossing_dressing()
	_build_points_lever()

	# One signal guards the approach to every stop, on every route.
	var off_st := float(rail_json.get("signal_station_offset", 12.0))
	for rid in net.routes:
		var r: RailNetwork.Route = net.routes[rid]
		for sd in r.stops:
			var sig_s := float(sd.s_stop) - off_st
			sig_s = fposmod(sig_s, r.curve.length) if r.curve.closed else maxf(sig_s, 2.0)
			_add_signal("st_%s_%s" % [rid, sd.id], sig_s, String(sd.name), String(rid))
	# Plus the interchange itself and the level crossing on the main line.
	_add_signal("points", fposmod(_junction_s - float(rail_json.get("signal_junction_offset", 10.0)), curve.length), "the points", "main")
	_crossing_s = curve.nearest_s(_vec3(rail_json.get("crossing_at", [-8.0, 0.0, -96.0])))
	_add_signal("crossing", _crossing_s, "the crossing", "main")


func _add_signal(sig_id: String, s: float, display_name: String, route_id: String) -> void:
	var c: LineCurve = curve
	var r: RailNetwork.Route = net.route(route_id)
	if r != null:
		c = r.curve
	var fr := c.frame_at(s)
	var node := RailSignal.new()
	node.name = "Signal_%s" % sig_id
	add_child(node)
	var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * 2.2
	node.setup(sig_id, pos, fr["tangent"], display_name)
	node.violated.connect(_on_signal_violated)
	_signals.append({"node": node, "s": s, "route": route_id})


func _on_signal_violated(points: int) -> void:
	scoring.adjust(-points)
	scoring.register_miss()
	audio.play("sad")
	hud.toast("Ran a red signal! -%d pts" % points, Color(1.0, 0.55, 0.5))


## The Minehead terminus: buffers, platform, shed, THE YARD sign — plus a
## working turntable on a pivot the train can be spun around on.
func _build_terminus_and_turntable() -> void:
	var r: RailNetwork.Route = net.route("north")
	if r == null:
		return
	var fr := r.curve.frame_at(r.curve.length - 1.0)
	var right: Vector3 = (fr["right"] as Vector3)
	var base: Vector3 = fr["pos"]
	# Buffers beam across the rails just past the turntable.
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.0, 0.5, 0.4)
	beam.mesh = bm
	beam.position = base + Vector3.UP * 0.55
	beam.basis = Basis(right.normalized(), Vector3.UP, -fr["tangent"].normalized()).orthonormalized()
	beam.material_override = _flat_col(Color(0.12, 0.12, 0.14), 0.8)
	add_child(beam)
	for sx in [-0.9, 0.9]:
		var buf := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radial_segments = 10
		cm.rings = 6
		cm.radius = 0.2
		cm.height = 0.4
		buf.mesh = cm
		buf.position = base + right * sx + Vector3.UP * 0.55
		buf.material_override = _flat_col(Color(0.2, 0.2, 0.22), 0.7)
		add_child(buf)
	# Platform + shed + sign beside the buffers.
	var side := right * -3.4
	var plat := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(3.0, 0.55, 10.0)
	plat.mesh = pm
	plat.position = base + side + Vector3.UP * 0.275
	plat.basis = Basis(right.normalized(), Vector3.UP, -fr["tangent"].normalized()).orthonormalized()
	plat.material_override = _flat_col(Color(0.6, 0.6, 0.58), 0.9)
	add_child(plat)
	var shed := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(6.0, 3.0, 4.0)
	shed.mesh = sm
	shed.position = base + side * 1.9 + Vector3.UP * 1.5
	shed.material_override = _flat_col(Color(0.45, 0.22, 0.15), 0.85)
	add_child(shed)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(6.4, 0.25, 4.4)
	roof.mesh = rm
	roof.position = base + side * 1.9 + Vector3.UP * 3.1
	roof.material_override = _flat_col(Color(0.24, 0.24, 0.27), 0.8)
	add_child(roof)
	var label := Label3D.new()
	label.text = "THE YARD"
	label.font_size = 60
	label.pixel_size = 0.02
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 12
	label.modulate = Color(1.0, 0.85, 0.4)
	label.position = base + side + Vector3.UP * 2.6
	add_child(label)
	# Chalkboard: the best runs of the day, written by the economy's save.
	_yard_board = Label3D.new()
	_yard_board.font_size = 34
	_yard_board.pixel_size = 0.016
	_yard_board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_yard_board.outline_size = 8
	_yard_board.modulate = Color(0.95, 0.95, 0.9)
	_yard_board.position = base + side * 1.2 - (fr["tangent"] as Vector3) * 4.0 + Vector3.UP * 2.0
	add_child(_yard_board)
	var board_post := MeshInstance3D.new()
	var bpm := CylinderMesh.new()
	bpm.radial_segments = 12
	bpm.rings = 2
	bpm.top_radius = 0.07
	bpm.bottom_radius = 0.09
	bpm.height = 2.0
	board_post.mesh = bpm
	board_post.position = base + side * 1.2 - (fr["tangent"] as Vector3) * 4.0 + Vector3.UP * 1.0
	board_post.material_override = _flat_col(Color(0.35, 0.26, 0.18), 0.9)
	add_child(board_post)
	_refresh_yard_board()

	# Turntable: sunken pit disc, rim ring, and a rotating bridge on a pivot.
	var tt_pos: Vector3 = r.curve.point_at(r.turntable_s)
	var tt_fr := r.curve.frame_at(r.turntable_s)
	var pit := MeshInstance3D.new()
	var km := CylinderMesh.new()
	km.radial_segments = 12
	km.rings = 2
	km.top_radius = 2.6
	km.bottom_radius = 2.6
	km.height = 0.1
	pit.mesh = km
	pit.position = tt_pos + Vector3.UP * 0.03
	pit.material_override = _flat_col(Color(0.16, 0.16, 0.18), 0.9)
	add_child(pit)
	var rim := MeshInstance3D.new()
	var rmesh := CylinderMesh.new()
	rmesh.radial_segments = 12
	rmesh.rings = 2
	rmesh.top_radius = 3.0
	rmesh.bottom_radius = 3.0
	rmesh.height = 0.08
	rim.mesh = rmesh
	rim.position = tt_pos + Vector3.UP * 0.02
	rim.material_override = _flat_col(Color(0.5, 0.48, 0.44), 0.9)
	add_child(rim)
	_tt_pivot = Node3D.new()
	_tt_pivot.name = "TurntablePivot"
	_tt_pivot.position = tt_pos + Vector3.UP * 0.12
	add_child(_tt_pivot)
	# Yaw so the bridge lies along the track tangent at the pit.
	_tt_base_yaw = atan2(-(tt_fr["tangent"] as Vector3).x, -(tt_fr["tangent"] as Vector3).z)
	_tt_pivot.rotation.y = _tt_base_yaw
	var bridge := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.7, 0.14, 5.4)
	bridge.mesh = gm
	bridge.material_override = _flat_col(Color(0.36, 0.3, 0.22), 0.85)
	_tt_pivot.add_child(bridge)


func _build_crossing_dressing() -> void:
	var fr := curve.frame_at(_crossing_s)
	var right: Vector3 = (fr["right"] as Vector3)
	var road := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(26.0, 0.06, 3.4)
	road.mesh = rm
	road.position = (fr["pos"] as Vector3) + Vector3.UP * 0.03
	road.basis = Basis(right.normalized(), Vector3.UP, -(fr["tangent"] as Vector3).normalized()).orthonormalized()
	road.material_override = _flat_col(Color(0.45, 0.38, 0.3), 0.95)
	add_child(road)
	for sx in [-3.2, 3.2]:
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.radial_segments = 12
		pm.rings = 2
		pm.top_radius = 0.08
		pm.bottom_radius = 0.1
		pm.height = 2.4
		post.mesh = pm
		post.position = (fr["pos"] as Vector3) + right * sx + Vector3.UP * 1.2
		post.material_override = _flat_col(Color(0.3, 0.3, 0.32), 0.7)
		add_child(post)
		var lamp := MeshInstance3D.new()
		var lm := SphereMesh.new()
		lm.radial_segments = 10
		lm.rings = 6
		lm.radius = 0.2
		lm.height = 0.4
		lamp.mesh = lm
		lamp.position = (fr["pos"] as Vector3) + right * sx + Vector3.UP * 2.5
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.9, 0.75, 0.2)
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.7, 0.2)
		lamp.material_override = mat
		add_child(lamp)
		_cross_lamps.append(lamp)


func _build_points_lever() -> void:
	var fr := curve.frame_at(_junction_s)
	var root := Node3D.new()
	root.position = (fr["pos"] as Vector3) - (fr["right"] as Vector3) * 2.6
	add_child(root)
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.radial_segments = 12
	pm.rings = 2
	pm.top_radius = 0.09
	pm.bottom_radius = 0.11
	pm.height = 1.2
	post.mesh = pm
	post.position = Vector3.UP * 0.6
	post.material_override = _flat_col(Color(0.3, 0.3, 0.32), 0.7)
	root.add_child(post)
	_lever = Node3D.new()
	_lever.position = Vector3.UP * 1.2
	root.add_child(_lever)
	var stick := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.1, 0.9, 0.1)
	stick.mesh = sm
	stick.position = Vector3.UP * 0.45
	stick.material_override = _flat_col(Color(0.85, 0.65, 0.2), 0.5)
	_lever.add_child(stick)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radial_segments = 10
	km.rings = 6
	km.radius = 0.12
	km.height = 0.24
	knob.mesh = km
	knob.position = Vector3.UP * 0.9
	knob.material_override = _flat_col(Color(0.8, 0.2, 0.15), 0.4)
	_lever.add_child(knob)


static func _flat_col(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m


const PR_HALF_PI := PI / 2.0


func _tick_rail(dt: float) -> void:
	_blink_t += dt
	# The turntable bridge eases towards whichever way it was last spun.
	if _tt_pivot != null:
		_tt_rot = lerpf(_tt_rot, _tt_target_rot, 1.0 - exp(-3.0 * dt))
		_tt_pivot.rotation.y = _tt_base_yaw + _tt_rot
	match _mode:
		"run":
			_tick_run(dt)
		"parked":
			pass  # a parked train waits for the whistle to spin the turntable
	# Crossing lamps flash while a train is near (main line only).
	var cahead := INF
	if _route_id == "main":
		cahead = absf(LineCurve.wrapped_delta(train.sim.s, _crossing_s, curve.length))
	var flash := cahead < 45.0 and sin(_blink_t * 7.0) > 0.0
	for lamp in _cross_lamps:
		(lamp as MeshInstance3D).visible = flash


## Junction crossings and the turntable, per route.
func _tick_run(dt: float) -> void:
	if _route_id == "main":
		var ahead := LineCurve.wrapped_delta(train.sim.s, _junction_s, curve.length)
		if ahead > 20.0 or ahead < -20.0:
			_junction_latched = false
		elif not _junction_latched and ahead <= 0.0 and _prev_ahead > 0.0:
			_junction_latched = true
			var decision := RailLogic.turnout_decision(_switch_aligned, train.sim.v, float(rail_json.get("max_spur_speed", 4.0)))
			if decision == "divert":
				var to_s := 0.0
				if not net.links.is_empty():
					to_s = (net.links[0] as RailNetwork.Link).to_s
				_enter_route("north", to_s, 1)
				hud.toast("Points taken — onto the Minehead branch!", Color(0.8, 1.0, 0.8))
				audio.play("chime")
		_prev_ahead = ahead
		if _lever != null:
			var target := 0.5 if _switch_aligned else -0.5
			_lever.rotation.z = lerpf(_lever.rotation.z, target, 1.0 - exp(-8.0 * dt))
	else:
		var r: RailNetwork.Route = net.route(_route_id)
		if r == null:
			return
		if train.sim.dir < 0 and train.sim.s <= 3.0:
			# Branch foot: the interchange merges back onto the circuit.
			_enter_route("main", fposmod(_junction_s + 1.0, curve.length), 1)
			_junction_latched = true
			hud.toast("Junction joined — back on the main line!", Color(0.8, 1.0, 0.8))
			audio.play("chime")
		elif train.sim.dir > 0 and train.sim.s >= r.turntable_s:
			if train.sim.v < 0.25:
				_park_at_terminus()
			else:
				train.sim.s = r.turntable_s
				train.sim.v = 0.0
				hud.toast("Ease on! Slow down for the turntable.", Color(1.0, 0.8, 0.5))
				audio.play("sad")
	_tick_signals()


## Swap the train onto another route at a continuous world position.
func _enter_route(rid: String, s: float, new_dir: int) -> void:
	var r: RailNetwork.Route = net.route(rid)
	if r == null:
		return
	_route_id = rid
	train.curve = r.curve
	train.sim.loop_length = r.curve.length
	train.sim.closed = r.curve.closed
	train.sim.dir = new_dir
	train.sim.s = s
	director.loop_length = r.curve.length
	print("[rail] route=%s s=%.1f dir=%d" % [rid, s, new_dir])


func _park_at_terminus() -> void:
	_mode = "parked"
	train.sim.v = 0.0
	var r: RailNetwork.Route = net.route(_route_id)
	if r != null:
		train.sim.s = r.turntable_s
	_refresh_yard_board()
	hud.toast("Parked at Minehead — whistle to spin the turntable!", Color(1.0, 0.95, 0.6))
	var north_r: RailNetwork.Route = net.route("north")
	if north_r != null and not north_r.stops.is_empty():
		var term_id := String(north_r.stops[north_r.stops.size() - 1].id)
		_notify_travellers(term_id, true)
	for c in _crew:
		(c as Character).machine.send("parked")
	if campaign.current_goal() == Campaign.YARD_GOAL and not _yard_counted:
		_yard_counted = true
		if campaign.arrive(Campaign.YARD_GOAL):
			scoring.add_contract_points(25)
			audio.play("chime")
			hud.celebrate("MISSION COMPLETE!", Color(1.0, 0.9, 0.4))
			audio.play("victory")
			hud.toast("Mission complete! The Yard job done.", Color(1.0, 0.9, 0.4))
			if not campaign.done():
				_show_briefing()
			else:
				hud.toast("Every run complete — the whole line is yours!", Color(1.0, 0.85, 0.35))
				_show_finale()


func _turntable_depart() -> void:
	_mode = "run"
	train.sim.dir = -1
	# Spin the bridge half a turn each visit — it never looks the same twice.
	_tt_target_rot = 0.0 if absf(_tt_target_rot - PI) < 0.1 else PI
	_junction_latched = false
	_yard_counted = false
	hud.toast("The turntable spins you round — running back down the branch!", Color(0.8, 1.0, 0.8))
	audio.play("chime")
	for c in _crew:
		(c as Character).machine.send("departed")


## ---- leaderboard: the Yard chalkboard -------------------------------------

func _record_run() -> bool:
	var made := economy.add_record(scoring.score, economy.coins, scoring.rank_name())
	_refresh_yard_board()
	if made:
		hud.toast("Your run is on the Yard board!", Color(1.0, 0.9, 0.4))
		audio.play("chime")
	return made


## The warm landing: one card summarising the whole campaign, once per boot.
func _show_finale() -> void:
	if _finale_shown:
		return
	_finale_shown = true
	var made := _record_run()
	var stats := {
		"lines": [
			"Rank reached: %s" % scoring.rank_name(),
			"Score: %d pts   ·   Coins: %d" % [scoring.score, economy.coins],
			"The Yard board: %s" % ("a new best!" if made else "your mark is chalked."),
		],
	}
	hud.show_finale(stats)
	audio.play("victory")


func _refresh_yard_board() -> void:
	if _yard_board == null:
		return
	var lines := "BEST RUNS"
	if economy.records.is_empty():
		lines += "\nNo runs yet —\nbe the first!"
	else:
		for i in range(mini(3, economy.records.size())):
			var r: Dictionary = economy.records[i]
			lines += "\n%d. %d pts · %s" % [i + 1, int(r.score), String(r.rank)]
	_yard_board.text = lines


## ---- crew: people driven by declarative FSMs ------------------------------

func _build_crew() -> void:
	var machines: Dictionary = characters_json.get("machines", {})
	for cd in characters_json.get("crew", []):
		var fr := _place_frame(cd.get("place", {}))
		if fr.is_empty():
			continue
		var mdef: Dictionary = machines.get(String(cd.get("machine", "")), {})
		if mdef.is_empty():
			push_warning("Main: crew member %s has no machine" % String(cd.get("id", "?")))
			continue
		var ch := Character.new()
		ch.name = "Crew_%s" % String(cd.get("id", "npc"))
		add_child(ch)
		var place: Dictionary = cd.get("place", {})
		var side := float(place.get("side", 1))
		var along := float(place.get("along", 0.0))
		var pos: Vector3 = (fr["pos"] as Vector3) \
			+ (fr["right"] as Vector3) * side * 3.2 \
			+ (fr["tangent"] as Vector3) * along
		# Crew on the SAME side as the platform stand on top of the slab;
		# anyone waiting across the line stays on the grass at ground level.
		if String(place.get("kind", "")) == "station" \
				and int(side) == int(_station_side.get(String(place.get("station", "")), 1)):
			pos.y += Station.PLATFORM_HEIGHT
		var to_track := (fr["pos"] as Vector3) - pos
		to_track.y = 0.0
		var yaw := atan2(-to_track.x, -to_track.z) if to_track.length_squared() > 1e-6 else 0.0
		var saved: Dictionary = economy.npc_memory.get(String(cd.get("id", "")), {})
		ch.setup(cd, mdef, saved, pos, yaw)
		ch.chat_provider = _chat_prov
		if String(cd.get("machine", "")) == "townsfolk":
			ch.walk_axis = fr["tangent"]
			ch.walk_range = 2.4
		_crew.append(ch)

	# Villagers waiting on platforms: full Characters with their own little
	# machines — they stroll the platform, turn to watch trains go by, trade
	# greetings with neighbours and never stand statue-still. Scale/hat keys
	# in the data give the crowd its variety (kids, straw hats, beanies).
	var villager_pool := ["npc_villager", "npc_villager2"]
	var crowd_machine: Dictionary = characters_json.get("machines", {}).get("townsfolk", {})
	for ni in range(line_json.get("npcs", []).size()):
		var n: Dictionary = line_json.get("npcs", [])[ni]
		var st_meta2: Dictionary = _station_meta_by_id(String(n.get("station", "")))
		if st_meta2.is_empty() or crowd_machine.is_empty():
			continue
		var cid2 := "crowd_%d" % ni
		var cdef2 := {
			"id": cid2,
			"machine": "townsfolk",
			"model": villager_pool[ni % villager_pool.size()],
			"scale": float(n.get("scale", 1.0)),
			"hat": String(n.get("hat", "")),
		}
		var n_curve: LineCurve = st_meta2.get("curve", curve)
		var fr2 := n_curve.frame_at(float(st_meta2.s_stop) + float(n.get("along", 0.0)))
		var side2 := float(_station_side.get(String(n.get("station", "")), 1))
		var lat2 := float(n.get("lateral", 3.2))
		var p2: Vector3 = (fr2["pos"] as Vector3) + (fr2["right"] as Vector3) * side2 * lat2
		# Anyone whose lateral lands on the slab stands on top of it.
		if lat2 >= Station.PLATFORM_GAP and lat2 <= Station.PLATFORM_GAP + Station.PLATFORM_WIDTH:
			p2.y += Station.PLATFORM_HEIGHT
		var to_track2 := (fr2["pos"] as Vector3) - p2
		to_track2.y = 0.0
		var yaw2 := atan2(-to_track2.x, -to_track2.z) if to_track2.length_squared() > 1e-6 else 0.0
		var ch2 := Character.new()
		ch2.name = "Crowd_%d" % ni
		add_child(ch2)
		ch2.setup(cdef2, crowd_machine, economy.npc_memory.get(cid2, {}), p2, yaw2)
		ch2.chat_provider = _chat_prov
		ch2.walk_axis = fr2["tangent"]
		ch2.walk_range = 2.4
		_crew.append(ch2)


## Frame for a crew placement: junction / crossing / terminus / station.
func _place_frame(place: Dictionary) -> Dictionary:
	match String(place.get("kind", "")):
		"junction":
			return curve.frame_at(_junction_s)
		"crossing":
			return curve.frame_at(_crossing_s)
		"terminus":
			var r: RailNetwork.Route = net.route("north")
			if r == null:
				return {}
			return r.curve.frame_at(r.turntable_s)
		_:
			var meta := _station_meta_by_id(String(place.get("station", "")))
			if meta.is_empty():
				return {}
			var c: LineCurve = meta.get("curve", curve)
			# `along` is applied by _build_crew for every placement kind.
			return c.frame_at(float(meta.s_stop))
	return {}


func _tick_crew(dt: float) -> void:
	var head_pos := train.head().global_position
	var live := _mode == "run"
	for c in _all_folk():
		(c as Character).update_zone(head_pos, live, train.sim.v)
		(c as Character).tick_machine(dt)


## Travellers share the crew's placement machinery but ride the train.
func _build_travellers() -> void:
	var machines: Dictionary = characters_json.get("machines", {})
	for td in characters_json.get("travellers", []):
		var mdef: Dictionary = machines.get(String(td.get("machine", "")), {})
		if mdef.is_empty():
			continue
		var fr := _place_frame(td.get("place", {}))
		if fr.is_empty():
			continue
		var tr := Traveller.new()
		tr.name = "Traveller_%s" % String(td.get("id", "npc"))
		add_child(tr)
		var place: Dictionary = td.get("place", {})
		var side := float(place.get("side", 1))
		var along := float(place.get("along", 0.0))
		var pos: Vector3 = (fr["pos"] as Vector3) \
			+ (fr["right"] as Vector3) * side * 2.6 \
			+ (fr["tangent"] as Vector3) * along
		if String(place.get("kind", "")) == "station" \
				and int(side) == int(_station_side.get(String(place.get("station", "")), 1)):
			pos.y += Station.PLATFORM_HEIGHT
		var to_track := (fr["pos"] as Vector3) - pos
		to_track.y = 0.0
		var yaw := atan2(-to_track.x, -to_track.z) if to_track.length_squared() > 1e-6 else 0.0
		tr.setup_traveller(td, mdef, economy.npc_memory.get(String(td.get("id", "")), {}), pos, yaw, train.head())
		tr.reward_cb = func(amount: int) -> void:
			economy.add_coins(amount)
			hud.toast("%s sends thanks! +%d coins" % [String(td.get("id", "traveller")).capitalize(), amount], Color(1.0, 0.95, 0.6))
			audio.play("chime")
		tr.place_resolver = _traveller_spot
		_travellers.append(tr)


## Where a traveller settles after a delivery: beside the destination stop.
func _traveller_spot(sid: String) -> Dictionary:
	var meta := _station_meta_by_id(sid)
	if meta.is_empty():
		return {}
	var c: LineCurve = meta.get("curve", curve)
	var s := float(meta.s_stop) + 6.0
	var fr := c.frame_at(s)
	var side := float(meta.side)
	var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * side * 2.8
	pos.y += Station.PLATFORM_HEIGHT
	var to_track := (fr["pos"] as Vector3) - pos
	to_track.y = 0.0
	var yaw := atan2(-to_track.x, -to_track.z) if to_track.length_squared() > 1e-6 else 0.0
	return {"pos": pos, "yaw": yaw}


## Everyone with a machine, crew and travellers alike.
func _all_folk() -> Array:
	var out: Array = []
	out.append_array(_crew)
	out.append_array(_travellers)
	return out


func _tick_signals() -> void:
	for sg in _signals:
		if String(sg.route) != _route_id:
			continue
		var node: RailSignal = sg.node
		node.tick(_ahead_to(float(sg.s)), train.sim.v)


## Signed distance from the train to a point along its current route,
## measured positive in the direction of travel.
func _ahead_to(target_s: float) -> float:
	var c: LineCurve = train.curve
	var d := target_s - train.sim.s
	if c.closed and c.length > 1e-6:
		d = LineCurve.wrapped_delta(train.sim.s, target_s, c.length)
	return d * float(train.sim.dir)



func _build_economy_and_train() -> void:
	economy = Economy.new()
	economy.name = "Economy"
	add_child(economy)
	economy.configure(econ_json, loco_json)
	economy.changed.connect(_apply_accent)

	train = Train.new()
	train.name = "Train"
	add_child(train)
	train.curve = curve
	train.sim.closed = bool(curve.closed)
	train.sim.dir = 1
	_rebuild_consist()
	var first: Dictionary = _stations[0].meta if !_stations.is_empty() else {}
	if not first.is_empty():
		train.sim.s = fposmod(float(first.s_stop) - 8.0, curve.length)

	missions = MissionTracker.new()
	var st_list: Array = []
	for st in _stations:
		var st_kind := String(st.meta.kind)
		st_list.append({
			"id": st.meta.id,
			"name": st.meta.name,
			"kind": st_kind,
			"takes_pax": Places.takes_passengers(st_kind),
			"cargo_sink": Places.is_cargo_sink(st_kind, net.cargo_sinks),
		})
	missions.setup(st_list, missions_json, _rng)

	_build_showroom()
	_show_set(economy.locomotive)


## A plinth beside the line where the intro carousel displays engines.
func _build_showroom() -> void:
	add_child(_showroom)
	var fr := curve.frame_at(float(_stations[0].meta.s_stop) + 26.0)
	var side := float(_stations[0].meta.side)
	_showroom.position = (fr["pos"] as Vector3) - (fr["right"] as Vector3) * side * 26.0
	# A garden plinth, not a grey drum: stone base, lawn top, gold rim,
	# flowers at the corners — an engine deserves a nice address.
	var base := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.radial_segments = 12
	pm.rings = 2
	pm.top_radius = 4.8
	pm.bottom_radius = 5.1
	pm.height = 0.45
	base.mesh = pm
	base.position = Vector3.UP * 0.22
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.52, 0.5, 0.47)
	bmat.roughness = 0.9
	base.material_override = bmat
	_showroom.add_child(base)
	var lawn := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.radial_segments = 12
	lm.rings = 2
	lm.top_radius = 4.4
	lm.bottom_radius = 4.4
	lm.height = 0.14
	lawn.mesh = lm
	lawn.position = Vector3.UP * 0.5
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.42, 0.62, 0.32)
	lmat.roughness = 1.0
	lawn.material_override = lmat
	_showroom.add_child(lawn)
	var rim := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.radial_segments = 12
	rm.rings = 2
	rm.top_radius = 4.52
	rm.bottom_radius = 4.52
	rm.height = 0.08
	rim.mesh = rm
	rim.position = Vector3.UP * 0.5
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.9, 0.72, 0.25)
	rmat.roughness = 0.5
	rim.material_override = rmat
	_showroom.add_child(rim)
	var frng := RandomNumberGenerator.new()
	frng.seed = 4242
	for i in range(8):
		var a := float(i) / 8.0 * TAU + 0.3
		var pot := Node3D.new()
		pot.position = Vector3(cos(a) * 3.6, 0.56, sin(a) * 3.6)
		_showroom.add_child(pot)
		var stem := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, 0.3, 0.05)
		stem.mesh = sm
		stem.position = Vector3.UP * 0.15
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.3, 0.5, 0.25)
		stem.material_override = smat
		pot.add_child(stem)
		var bloom := MeshInstance3D.new()
		var bm2 := SphereMesh.new()
		bm2.radial_segments = 10
		bm2.rings = 6
		bm2.radius = 0.12
		bm2.height = 0.24
		bloom.mesh = bm2
		bloom.position = Vector3.UP * 0.34
		var bcol: Array = [[0.9, 0.4, 0.45], [0.95, 0.75, 0.25], [0.7, 0.5, 0.85]][i % 3]
		var blmat := StandardMaterial3D.new()
		blmat.albedo_color = Color(bcol[0], bcol[1], bcol[2])
		bloom.material_override = blmat
		pot.add_child(bloom)
	_showroom.add_child(_show_pivot)


## Top of the garden plinth: engines stand here, feet planted.
const SHOW_TOP_Y := 0.57


func _show_set(id: String) -> void:
	if _show_model != null:
		_show_model.queue_free()
		_show_model = null
	for n in _show_fx:
		n.queue_free()
	_show_fx.clear()
	var def := economy.loco_def(id)
	if def.is_empty():
		return
	var owned := id in economy.unlocked_locos
	var def_body := LocoVisuals.build_body(def)
	# Plant every engine by its measured feet: whatever power type builds,
	# nobody hovers over the lawn (Comet used to fly).
	def_body.position = Vector3.ZERO
	var bb := ModelUtil.local_aabb(def_body)
	def_body.position = Vector3(
		-(bb.position.x + bb.size.x * 0.5),
		SHOW_TOP_Y - bb.position.y,
		-(bb.position.z + bb.size.z * 0.5))
	var tint := economy.livery_color(economy.livery) if owned else Color.WHITE
	ModelUtil.tint(def_body, tint)
	_show_pivot.add_child(def_body)
	_show_model = def_body
	if String(def.get("power", "")) == "rocket":
		# Comets do not stand: they hover, ready to launch. A launch pad and
		# a flickering jet turn the float into a story.
		var pad := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.radial_segments = 12
		pm.rings = 2
		pm.top_radius = 1.1
		pm.bottom_radius = 1.25
		pm.height = 0.14
		pad.mesh = pm
		pad.position = Vector3(0, SHOW_TOP_Y + 0.07, 1.9)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.3, 0.3, 0.34)
		pad.material_override = pmat
		_show_pivot.add_child(pad)
		var flame := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.radial_segments = 12
		fm.rings = 2
		fm.top_radius = 0.06
		fm.bottom_radius = 0.42
		fm.height = 1.15
		flame.mesh = fm
		flame.position = Vector3(0, SHOW_TOP_Y + 0.7, 1.9)
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(1.0, 0.62, 0.15)
		fmat.emission_enabled = true
		fmat.emission = Color(1.0, 0.5, 0.1)
		fmat.emission_energy_multiplier = 0.8
		flame.material_override = fmat
		_show_pivot.add_child(flame)
		var ft := create_tween().set_loops()
		ft.tween_property(flame, "scale", Vector3(1.15, 0.8, 1.15), 0.18)
		ft.tween_property(flame, "scale", Vector3.ONE, 0.22)
		_show_fx.append(pad)
		_show_fx.append(flame)


var _show_fx: Array = []   # launch-pad & jet flame attached to a previewed engine




func _on_intro_preview(id: String) -> void:
	_show_set(id)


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
	hud.station_task_pressed.connect(_on_task_pressed)
	hud.contract_chosen.connect(_on_contract_chosen)
	_set_pedal_label()

	intro = IntroScreen.new()
	intro.name = "Intro"
	add_child(intro)
	intro.select_pressed.connect(_on_intro_select)
	intro.start_pressed.connect(_start_game)
	intro.preview_changed.connect(_on_intro_preview)
	intro.close_requested.connect(func() -> void: intro.hide_screen())
	# The intro owns the screen: gameplay controls step aside until BEGIN.
	hud.set_play_ui(false)

	campaign = Campaign.new()
	_setup_campaign()
	_map_overlay = MapOverlay.new()
	add_child(_map_overlay)
	_map_overlay.begin_pressed.connect(_on_begin_run)

	# Temporary QA bench: home-page door in, one tap per discrete feature.
	hud.settings_changed.connect(_on_settings_changed)
	hud.ensure_settings_ui()
	hud.apply_settings(economy.settings)
	_apply_settings()

	_playtest = PlaytestMenu.new()
	_playtest.name = "Playtest"
	add_child(_playtest)
	_playtest.feature_requested.connect(_on_playtest_feature)
	intro.playtest_requested.connect(func() -> void: _playtest.show_menu())

	# Product-shot framing for the intro: fixed three-quarter angle centred
	# between the info panel (top) and the arrows (bottom).
	camera.mode = ChaseCamera.Mode.PRODUCT
	camera.product_pos_off = Vector3(5.4, 2.4, 6.8)
	camera.product_focus_off = Vector3.ZERO

	audio = AudioSynth.new()
	audio.name = "Audio"
	add_child(audio)

	_engine_noise = EngineNoise.new()
	_engine_noise.name = "EngineNoise"
	add_child(_engine_noise)


func _process(delta: float) -> void:
	var d := minf(delta, 0.05)
	if OS.has_environment("MINITRAINS_FPS"):
		_fps_probe += d
		if _fps_probe >= 5.0:
			_fps_probe = 0.0
			print("[fps] %.1f" % Engine.get_frames_per_second())

	var cinematic := _intro_active or _fly_t >= 0.0 or _map_open
	var gas := (not cinematic) and (_btn_gas or Input.is_action_pressed("gas"))
	var brake := (not cinematic) and (_btn_brake or Input.is_action_pressed("brake"))
	train.set_gas(gas and not brake)
	train.set_brake(brake)
	train.step(d)
	if _engine_noise != null:
		var speed01 := clampf(train.sim.kmh() / 60.0, 0.0, 1.0)
		_engine_noise.set_intent(1.0 if gas else 0.0, brake, speed01, not cinematic)
	_tick_rail(d)
	_tick_crew(d)
	_tick_world_fx(d)

	if not _moved_flag and train.sim.v > 0.5:
		_moved_flag = true
		_advance_hint(1)

	_tick_stations(d)

	var override: Dictionary = {}
	if _fly_t >= 0.0:
		override = _flyover_override(d)
	elif not _intro_active and _mode == "run":
		var head := train.head()
		var fwd := -head.global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		override = director.update(
			train.sim.s, train.sim.v, d, _director_stations(), head.global_position, fwd
		)
	else:
		# Intro: the engine presents itself to the viewer — face the camera
		# with a gentle welcome-wobble. The pivot carries the aim so each
		# model keeps its own baked-in rotation offset.
		if _show_pivot != null:
			var to_cam := camera.global_position - _showroom.position
			to_cam.y = 0.0
			if to_cam.length_squared() > 1e-6:
				to_cam = to_cam.normalized()
				var face_yaw := atan2(-to_cam.x, -to_cam.z)
				var wobble := sin(Time.get_ticks_msec() * 0.0012) * 0.12
				_show_pivot.rotation.y = face_yaw + wobble
	camera.follow(_showroom if _intro_active else train.head(), d, override, null if _intro_active else train.tail())

	economy.tick_save(d)

	_hud_t += d
	if _hud_t >= 0.12:
		_hud_t = 0.0
		_update_hud()


func _director_stations() -> Array:
	var out: Array = []
	for st in _stations:
		if String(st.meta.route) == _route_id:
			out.append(st.meta)
	return out


func _flyover_override(d: float) -> Dictionary:
	_fly_t += d
	var k := clampf(_fly_t / FLYOVER_TIME, 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	var head := train.head()
	var fwd := -head.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var chase_pos := head.global_position - fwd * 11.0 + Vector3.UP * 5.5
	var pos := _fly_from.lerp(chase_pos, k)
	if k >= 1.0:
		_fly_t = -1.0
		camera.mode = ChaseCamera.Mode.CHASE
	return {"pos": pos, "focus": head.global_position + Vector3.UP * 1.5}


func _tick_stations(dt: float) -> void:
	var live := _mode == "run"
	var ctx := {
		"fares": econ_json.get("fares", {}),
		"pax_cap": train.pax_cap,
		"cargo_cap": train.cargo_cap,
		"rng": _rng,
		"loop_length": train.curve.length,
		"closed": bool(train.sim.closed),
		"cargo_sources": net.cargo_sources,
		"cargo_sinks": net.cargo_sinks,
	}
	var stopped: StationLogic = null
	for st in _stations:
		if String(st.meta.route) != _route_id:
			continue
		var ev: Variant = st.logic.tick(train.sim.s, train.sim.v, dt, train.state, ctx) if live else null
		var queue_count: int = int(st.logic.waiting_pax) if Places.takes_passengers(String(st.logic.kind)) else 0
		st.node.sync_queue(queue_count)
		if ev != null:
			_handle_station_event(ev)
		if not live:
			continue
		var dl := absf(_ahead_to(float(st.logic.s_stop)))
		if dl <= st.logic.zone_half and train.sim.v <= st.logic.stop_speed:
			stopped = st.logic
	_apply_task(stopped)
	_tick_idle_discipline(dt, stopped)


## Stopping mid-line (nowhere near a platform) is bad manners: a nudge
## while learning, a fine once you've earned better.
func _tick_idle_discipline(dt: float, stopped: StationLogic) -> void:
	if _mode == "run" and stopped == null and train.sim.v <= 0.05:
		_idle_t += dt
		if _idle_t >= 2.0 and not _idle_fined:
			_idle_fined = true
			if _stops_resolved <= LEARNING_STOPS:
				hud.toast("Trains don't park on the line! Roll on.", Color(0.85, 0.9, 1.0))
			else:
				scoring.adjust(-5)
				hud.toast("Stopping mid-line costs -5 pts.", Color(1.0, 0.7, 0.6))
	else:
		_idle_t = 0.0
		if train.sim.v > 0.5 or stopped != null:
			_idle_fined = false


func _apply_task(stopped: StationLogic) -> void:
	var desc := _compute_task_desc(stopped)
	var key := ""
	if not desc.is_empty():
		key = String(desc.get("kind", "")) + "|" + String(desc.get("label", ""))
	if key == _task_key:
		return
	_task_key = key
	_task_taps = 0
	_task_station = null
	if desc.is_empty():
		hud.set_station_task("")
		return
	_task_kind = String(desc.get("kind", ""))
	if desc.has("taps"):
		_task_needed = int(desc.get("taps", 1))
		_task_coins = int(desc.get("coins", 0))
		_task_station = desc.get("station", null)
	hud.set_station_task(String(desc.get("label", "")), String(desc.get("icon", "")))


var _task_key := ""
var _task_kind := ""
var _task_coins := 0


func _compute_task_desc(stopped: StationLogic) -> Dictionary:
	if _mode == "parked":
		return {"kind": "yardservices", "label": "OPEN THE YARD", "icon": "yard"}
	if _mode == "run":
		# The station's own job comes first: Moor View Point and Ember Hall
		# sit within the points zone, and the points pill must not swallow
		# their task while the train is stopped there.
		if stopped != null and not stopped.task_done:
			var cfg: Dictionary = tasks_json.get(String(stopped.kind), {})
			if not cfg.is_empty():
				var taps := int(cfg.get("taps", 1))
				if bool(cfg.get("load_based", false)):
					taps = clampi(int(train.state.cargo), 1, 4)
				return {
					"kind": "tap",
					"label": "%s +%dc" % [String(cfg.get("label", "TASK")), int(cfg.get("coins", 0)) * taps],
					"taps": taps,
					"coins": int(cfg.get("coins", 0)),
					"station": stopped,
					"icon": String(stopped.kind),
				}
		if _route_id == "main":
			var jahead := absf(LineCurve.wrapped_delta(train.sim.s, _junction_s, curve.length))
			if jahead < float(rail_json.get("points_zone", 30.0)):
				if not _points_toast_done:
					_points_toast_done = true
					hud.toast("Points ahead! Pick your road, then ease off to take them.", Color(1.0, 0.95, 0.6))
				return {"kind": "points", "label": "POINTS → %s" % ("MINEHEAD" if _switch_aligned else "MAIN"), "icon": "points"}
	return {}


func _on_task_pressed() -> void:
	match _task_kind:
		"points":
			_switch_aligned = not _switch_aligned
			audio.play("tap")
			hud.toast("Points set to %s." % ["MINEHEAD BRANCH" if _switch_aligned else "THE MAIN"], Color(0.8, 0.9, 1.0))
			for c in _crew:
				var ch := c as Character
				if ch.machine.machine_id == "pointsman":
					ch.machine.send("points_set", {"aligned": _switch_aligned})
		"yardservices":
			hud.toggle_shop()
		_:
			if _task_station == null:
				return
			_task_taps += 1
			economy.add_coins(_task_coins)
			scoring.add_task_points()
			audio.play("tap")
			if _task_taps >= _task_needed:
				_task_station.task_done = true
				var total := _task_coins * _task_needed
				_task_taps = 0
				hud.toast("Task done at %s! +%d coins" % [_task_station.station_name, total], Color(0.7, 1.0, 0.7))
				hud.celebrate("TASK DONE!", Color(0.7, 1.0, 0.7))
				audio.play("victory")


func _handle_station_event(ev: Dictionary) -> void:
	director.notify_event(ev)
	match String(ev.get("type", "")):
		"resolved":
			_advance_hint(2)
			var grade := String(ev.get("grade", "ok"))
			var pts := scoring.register_stop(grade)
			var coins := int(ev.get("coins", 0))
			if coins > 0:
				economy.add_coins(coins)
				economy.add_delivery()
				_advance_hint(3)
				if grade != "ok":
					audio.play("ding")
			# Results pop in the world above the train — the HUD stays calm.
			var pop_color := Color(1.0, 0.9, 0.3) if grade == "perfect" else Color(0.6, 1.0, 0.6)
			var delivered_now := int(ev.get("delivered_pax", 0)) + int(ev.get("delivered_cargo", 0))
			if delivered_now > 0:
				coins += int(economy.loco_def(economy.locomotive).get("charm", 0))
			var acc := clampi(int(ev.get("accuracy", 100)), 0, 100)
			var pop_text := "%s stop! +%d · %d%% mark" % [grade.capitalize(), pts, acc]
			if coins > 0:
				pop_text += "  +%dc" % coins
			train.pop(pop_text, pop_color)
			_stops_resolved += 1
			if acc >= 90:
				hud.celebrate("BULLSEYE %d%%" % acc, Color(1.0, 0.9, 0.4))
				audio.play("victory")
			elif grade == "perfect":
				hud.celebrate("PERFECT STOP", Color(0.7, 1.0, 0.6))
			# Early/late stops: a warning while learning, a fine afterwards.
			var fine := int(ev.get("fine", 0))
			if fine > 0:
				if _stops_resolved <= LEARNING_STOPS:
					hud.toast("Gentle! Settle inside the white band next time.", Color(0.85, 0.9, 1.0))
				else:
					scoring.adjust(-fine)
					hud.toast("Off the mark — -%d pts" % fine, Color(1.0, 0.7, 0.6))
			if scoring.streak >= 2:
				hud.toast("Stop streak x%d!" % scoring.streak, Color(1.0, 0.75, 0.3))
			var sid := String(ev.get("station", ""))
			_notify_travellers(sid, true)
			var comp: Variant = missions.on_delivery(sid, int(ev.get("delivered_pax", 0)), int(ev.get("delivered_cargo", 0)))
			if comp != null:
				economy.add_coins(int(comp.coins))
				scoring.add_contract_points(int(comp.points))
				hud.toast("%s +%d coins" % [String(comp.text), int(comp.coins)], Color(1.0, 0.95, 0.6))
				hud.celebrate("CONTRACT COMPLETE!", Color(0.7, 0.95, 1.0))
				audio.play("victory")
				_advance_hint(4)
			if campaign.arrive(sid):
				scoring.add_contract_points(25)
				audio.play("chime")
				hud.celebrate("MISSION COMPLETE!", Color(1.0, 0.9, 0.4))
				audio.play("victory")
				hud.toast("Mission complete! +25 pts", Color(1.0, 0.9, 0.4))
				if campaign.done():
					hud.toast("Every run complete — the whole line is yours!", Color(1.0, 0.85, 0.35))
					_show_finale()
				else:
					_show_briefing()
			_check_rank()
		"missed":
			scoring.register_miss()
			audio.play("sad")
			var sid2 := String(ev.get("station", ""))
			var logic: StationLogic = _station_by_id.get(sid2)
			var nm := logic.station_name if logic != null else "the stop"
			hud.toast("Missed %s — stop in the white band!" % nm, Color(0.85, 0.85, 0.9))


## A resolved stop is a moment for riders: board at home, alight at dest.
func _notify_travellers(sid: String, docking_ok: bool) -> void:
	for t in _travellers:
		var tr := t as Traveller
		if not docking_ok:
			continue
		if not tr.aboard and tr.home_id == sid:
			tr.machine.send("dock")
		elif tr.aboard and tr.dest_id == sid:
			tr.machine.send("arrived")


func _check_rank() -> void:
	var idx := scoring.rank_index()
	if idx > _rank_idx:
		_rank_idx = idx
		hud.toast("Rank up: %s!" % scoring.rank_name(), Color(0.8, 0.9, 1.0))
		audio.play("chime")


## Docket line one: what the campaign asks of the driver right now.
func _mission_line() -> String:
	if campaign.done():
		return "FREE PLAY · every stop is yours!"
	var g := campaign.current_goal()
	var gname := "The Yard"
	if g != Campaign.YARD_GOAL:
		gname = String(_station_meta_by_id(g).get("name", g.capitalize()))
	return "MISSION %d/%d · reach %s" % [campaign.mission_number(), campaign.total(), gname]


## Docket line two: the active job, or a nudge to pick one.
func _job_line_text() -> String:
	if not missions.active.is_empty():
		var a: Dictionary = missions.active
		var is_cargo := String(a.get("kind", "")) == "cargo"
		var dest := _station_meta_by_id(String(a.get("station", "")))
		return "%d/%d %s → %s" % [int(a.get("progress", 0)), int(a.get("count", 0)),
			"crates" if is_cargo else "people",
			String(dest.get("name", String(a.get("station", "?"))))]
	if missions.offered.size() == 2:
		return "Pick a job →"
	return ""


func _job_line_icon() -> String:
	if not missions.active.is_empty():
		var dest := _station_meta_by_id(String(missions.active.get("station", "")))
		return String(dest.get("kind", "passenger"))
	return ""


func _update_hud() -> void:
	var onboard := 0
	for k in train.state.pax:
		onboard += int(train.state.pax[k])
	var next_name := "—"
	var next_dist := 0
	if _mode == "run":
		var best := INF
		for st in _stations:
			if String(st.meta.route) != _route_id:
				continue
			var dl := _ahead_to(float(st.meta.s_stop))
			# Once a stop is served, a train sitting a few metres short of the
			# sign is done with it: NEXT moves on to the following station.
			var served_here: bool = dl <= float(st.logic.zone_half) and bool(st.logic.is_resolved())
			if dl > 0.5 and not served_here and dl < best:
				best = dl
				next_name = String(st.meta.name)
				next_dist = int(round(dl))
	else:
		next_name = "Minehead Terminus"
		next_dist = 0
	hud.update({
		"coins": economy.coins,
		"pax": onboard,
		"pax_cap": train.pax_cap,
		"pax_ratio": float(onboard) / maxf(float(train.pax_cap), 1.0),
		"cargo": int(train.state.cargo),
		"cargo_cap": train.cargo_cap,
		"cargo_ratio": float(int(train.state.cargo)) / maxf(float(train.cargo_cap), 1.0),
		"approach_ratio": clampf(1.0 - float(next_dist) / 120.0, 0.0, 1.0),
		"next_name": next_name,
		"mission": _mission_line(),
		"job_text": _job_line_text(),
		"job_icon": _job_line_icon(),
		"rank": scoring.rank_name(),
		"rank_ratio": _rank_ratio(),
		"kmh": int(round(train.sim.kmh())),
	})
	if missions.offered.size() == 2 and not _intro_active:
		hud.set_contracts(_contract_cards())
	else:
		hud.set_contracts([])
	if hud.is_shop_open():
		hud.refresh_shop(ShopBuilder.build(economy, loco_json, econ_json))
	# Crew memories ride along with the save: what they remember about you
	# (favours, visits, favourite celebration) survives between sessions.
	var mem := {}
	for c in _all_folk():
		mem[String((c as Character).char_id)] = (c as Character).save()
	economy.npc_memory = mem


## Progress towards the next rank threshold, 0..1.
func _rank_ratio() -> float:
	var ranks := Scoring.RANKS
	var idx := scoring.rank_index()
	var cur := int(ranks[idx][1])
	if idx + 1 >= ranks.size():
		return 1.0
	var nxt := int(ranks[idx + 1][1])
	return clampf(float(scoring.score - cur) / maxf(float(nxt - cur), 1.0), 0.0, 1.0)


## Kid-clear job cards: destination pictogram, who rides, the purse — and an
## honest verdict on whether THIS train can carry the load, star on the best.
func _contract_cards() -> Array:
	var out: Array = []
	var best_i := -1
	var best_coins := -1
	for i in range(missions.offered.size()):
		var c: Dictionary = missions.offered[i]
		var is_cargo := String(c.get("kind", "")) == "cargo"
		var dest_id := String(c.get("station", ""))
		var meta := _station_meta_by_id(dest_id)
		var count := int(c.get("count", 0))
		var cap := int(train.cargo_cap) if is_cargo else int(train.pax_cap)
		var coins := int(c.get("coins", 0))
		out.append({
			"icon": String(meta.get("kind", "freight")) if not meta.is_empty() else ("freight" if is_cargo else "passenger"),
			"title": String(meta.get("name", dest_id.capitalize())),
			"pax": 0 if is_cargo else count,
			"cargo": count if is_cargo else 0,
			"coins": coins,
			"ready": cap >= count,
		})
		if cap >= count and coins > best_coins:
			best_coins = coins
			best_i = i
	for i in range(out.size()):
		if i == best_i:
			out[i]["badge"] = "BEST FIT ★"
		elif bool(out[i].ready):
			out[i]["badge"] = "FITS YOUR TRAIN!"
		else:
			out[i]["badge"] = "TOO BIG — GROW THE TRAIN"
	return out


func _on_contract_chosen(index: int) -> void:
	missions.choose(index)
	hud.set_contracts([])
	hud.toast("Contract accepted: %s" % missions.progress_text(), Color(1.0, 0.95, 0.6))
	audio.play("chime")
	_advance_hint(3)


func _on_whistle() -> void:
	if _mode == "parked":
		_turntable_depart()
		return
	train.play_whistle()
	audio.whistle(train.power)
	# Everyone within earshot reacts in their own way.
	for c in _all_folk():
		var ch := c as Character
		if ch.global_position.distance_to(train.head().global_position) <= 30.0:
			ch.machine.send("whistle")
	# A whistle clears any red signal within earshot on the current route.
	for sg in _signals:
		if String(sg.route) != _route_id:
			continue
		if absf(_ahead_to(float(sg.s))) <= 60.0:
			(sg.node as RailSignal).whistle_cleared()
	# A salute from a stopped platform earns a wave back.
	for st in _stations:
		if String(st.meta.route) != _route_id:
			continue
		var dl := absf(_ahead_to(float(st.meta.s_stop)))
		if dl <= st.logic.zone_half and train.sim.v <= st.logic.stop_speed and not st.logic.saluted:
			st.logic.saluted = true
			economy.add_coins(2)
			hud.toast("The stationmaster waves back! +2 coins", Color(1.0, 0.95, 0.6))
			audio.play("chime")
			break


func _on_camera() -> void:
	camera.cycle_mode()
	hud.set_cam_mode(camera.mode_name())


func _on_shop_toggled() -> void:
	hud.toggle_shop()
	if hud.is_shop_open():
		_advance_hint(5)


func _on_shop_action(action_id: String) -> void:
	var ok := false
	var msg := ""
	if action_id.begins_with("livery:"):
		ok = economy.buy_livery(action_id.get_slice(":", 1))
		msg = "Paintjob applied!" if ok else "Not enough coins…"
	elif action_id.begins_with("loco:"):
		ok = economy.buy_locomotive(action_id.get_slice(":", 1))
		if ok:
			var def := economy.loco_def(action_id.get_slice(":", 1))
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
		_set_pedal_label()
	hud.toast(msg, Color(1.0, 0.95, 0.6) if ok else Color(0.9, 0.6, 0.6))
	if hud.is_shop_open():
		hud.refresh_shop(ShopBuilder.build(economy, loco_json, econ_json))


func _on_intro_select(id: String) -> void:
	economy.locomotive = id
	_rebuild_consist()
	_set_pedal_label()
	intro.refresh()


func _start_game() -> void:
	_intro_active = false
	intro.hide_screen()
	_showroom.visible = false
	_apply_dev_placement()
	var head := train.head()
	var fwd := -head.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	_fly_from = head.global_position + Vector3.UP * 55.0 - fwd * 50.0
	_fly_t = 0.0
	if _hint_idx == 0:
		hud.set_hint(HINTS[0] % String(POWER_WORD.get(train.power, "STEAM")))
	_show_briefing()


## Mission briefing map: the whole network schematic with the goal marked.
func _show_briefing() -> void:
	_map_open = true
	hud.set_play_ui(false)
	var goal := campaign.current_goal()
	var polylines: Array = []
	for rid in net.routes:
		var r: RailNetwork.Route = net.routes[rid]
		polylines.append({"pts": r.curve.pts, "closed": r.curve.closed, "width": 7.0 if String(rid) == "main" else 5.0})
	var markers: Array = []
	for st in _stations:
		markers.append({
			"pos": st.meta.pos,
			"kind": "station",
			"color": _kind_color(String(st.meta.kind)),
			"label": String(st.meta.name),
			"detail": _station_detail(String(st.meta.kind), String(st.meta.name)),
			"goal": String(st.meta.id) == goal,
		})
	for sg in _signals:
		var src: RailNetwork.Route = net.route(String(sg.route))
		if src != null:
			markers.append({"pos": src.curve.point_at(float(sg.s)), "kind": "signal",
				"detail": "Signal — a whistle clears reds within earshot."})
	markers.append({"pos": curve.point_at(_crossing_s), "kind": "crossing", "label": "crossing",
		"detail": "Level crossing — the keeper watches the road for traffic."})
	markers.append({"pos": _junction_pos, "kind": "points", "label": "interchange",
		"detail": "Interchange points — choose MAIN or MINEHEAD before arriving."})
	var north: RailNetwork.Route = net.route("north")
	if north != null:
		markers.append({
			"pos": north.curve.point_at(north.turntable_s),
			"kind": "turntable",
			"label": "turntable",
			"detail": "Turntable pit — the boy swings engines round at THE YARD.",
		})
		markers.append({
			"pos": north.curve.point_at(maxf(north.curve.length - 1.0, 0.0)),
			"kind": "yard",
			"label": "THE YARD",
			"detail": "THE YARD — paint, extra coaches and new engines live here.",
			"goal": goal == Campaign.YARD_GOAL,
		})
	_map_overlay.build(polylines, markers)
	_map_overlay.show_briefing(campaign.mission_number(), campaign.total(), campaign.current_brief())


## One-line "what happens here" for a station kind, straight from the task
## table so the map never lies about the jobs waiting.
func _station_detail(kind: String, name: String) -> String:
	match kind:
		"passenger":
			return "%s — passengers board here. Punch tickets when you stop." % name
		"quarry":
			return "%s — stone loads onto your wagons. Three taps earns the coins." % name
		"market":
			return "%s — market stalls to set up; traders pay for a swift team." % name
		"depot":
			return "%s — depot visit: coal, polish and a shine for the boots." % name
		"vista":
			return "%s — a lookout stop. No work, just the view (and a coin)." % name
		"freight":
			return "%s — freight loading. Crates stack as many as you carry." % name
		_:
			return "%s — a stop on the line." % name


func _on_begin_run() -> void:
	_map_open = false
	_map_overlay.hide_briefing()
	hud.set_play_ui(true)
	audio.play("tap")


static func _kind_color(kind: String) -> Color:
	match kind:
		"passenger":
			return Color(0.35, 0.75, 0.95)
		"freight":
			return Color(0.95, 0.6, 0.25)
		"quarry":
			return Color(0.65, 0.6, 0.55)
		"market":
			return Color(0.9, 0.5, 0.6)
		"vista":
			return Color(0.45, 0.8, 0.5)
		"depot":
			return Color(0.6, 0.4, 0.25)
	return Color.WHITE


## ---- play test bench ------------------------------------------------------
## One tap per discrete feature: the bench either teleports the train into
## the exact situation or fires the subsystem directly. Temporary by design.

func _on_playtest_feature(id: String) -> void:
	_playtest.hide_menu()
	match id:
		"task_passenger":
			_pt_visit_kind("passenger")
		"task_quarry":
			_pt_visit_kind("quarry")
		"task_market":
			_pt_visit_kind("market")
		"task_depot":
			_pt_visit_kind("depot")
		"task_vista":
			_pt_visit_kind("vista")
		"task_freight":
			_pt_visit_kind("freight")
		"stop_clean":
			_pt_stop_at("central", 0.0)
		"stop_off":
			_pt_stop_wide()
		"whistle":
			_pt_enter_run()
			_pt_stop_at("central", -2.0)
			_on_whistle()
		"cameras":
			_on_camera()
		"pip_ride":
			_pt_pip_ride()
		"pip_deliver":
			_pt_pip_ride()
			# Slow renderers run sim time slower than wall time; give the first stop
			# room to finish its dwell before hopping on.
			get_tree().create_timer(3.6).timeout.connect(func() -> void: _pt_visit_station("central"))
		"puppy_deliver":
			_pt_visit_station("bramley")
			get_tree().create_timer(3.6).timeout.connect(func() -> void: _pt_visit_station("market"))
		"crew_cheer":
			_pt_crew_cheer()
		"turntable":
			_pt_turntable()
		"contract":
			_pt_contract()
		"record":
			economy.add_record(maxi(scoring.score, 90), economy.coins, scoring.rank_name())
			economy.save_game()
			_refresh_yard_board()
			hud.toast("Record chalked up on the yard board!", Color(0.8, 0.9, 1.0))
		"celebrate":
			var samples := [
				["PERFECT STOP!", Color(0.6, 1.0, 0.7)],
				["BULLSEYE! +15", Color(1.0, 0.85, 0.3)],
				["CONTRACT COMPLETE!", Color(0.7, 0.95, 1.0)],
				["MISSION COMPLETE!", Color(0.95, 0.7, 1.0)],
			]
			var pick: Array = samples[_cele_idx % samples.size()]
			_cele_idx += 1
			hud.celebrate(String(pick[0]), pick[1])
			audio.play("victory")
		"coins":
			economy.add_coins(25)
			audio.play("chime")
			hud.toast("Play test: +25 coins.", Color(1.0, 0.95, 0.6))
		"shop":
			hud.toggle_shop()
		"map":
			if _intro_active:
				_pt_enter_run()  # starts the game; its briefing is the map
			elif not _map_open:
				_show_briefing()
		_:
			hud.toast("Unknown bench item: %s" % id, Color(0.9, 0.6, 0.6))


## The bench only makes sense inside a live run; bridge the doors for it.
func _pt_enter_run() -> void:
	if _intro_active:
		_start_game()
	elif _map_open:
		_on_begin_run()


func _pt_visit_station(sid: String) -> void:
	_pt_enter_run()
	var meta := _station_meta_by_id(sid)
	if meta.is_empty():
		return
	_enter_route(String(meta.route), float(meta.s_stop) - 1.5, 1)
	train.sim.v = 0.0
	_mode = "run"  # leaving a parked yard must not strand the bench in park
	# Anyone waiting here hops aboard at once — the bench never waits on dwells.
	for t in _travellers:
		var tr := t as Traveller
		if not tr.aboard and tr.home_id == String(sid):
			tr.machine.start()  # fresh cycle, memories kept: dock is heard
			tr.machine.send("dock")
	hud.toast("Play test — %s" % String(meta.name), Color(0.8, 0.9, 1.0))


func _pt_visit_kind(kind: String) -> void:
	# Prefer the campaign's current goal when it is this kind of stop, so the
	# bench can walk the mission chain (e.g. ENJOY THE VIEW -> Moor View Point).
	var goal := campaign.current_goal()
	var gmeta := _station_meta_by_id(goal)
	if not gmeta.is_empty() and String(gmeta.get("kind", "")) == kind:
		_pt_visit_station(goal)
		return
	for st in _stations:
		if String(st.meta.kind) == kind:
			_pt_visit_station(String(st.meta.id))
			return
	hud.toast("No %s stop on the line yet." % kind, Color(0.9, 0.75, 0.6))


## Drop the train at a stop, `offset` metres from the mark, dead still.
func _pt_stop_at(sid: String, offset: float) -> void:
	_pt_enter_run()
	var meta := _station_meta_by_id(sid)
	if meta.is_empty():
		return
	_enter_route(String(meta.route), float(meta.s_stop) + offset, 1)
	train.sim.v = 0.0
	_mode = "run"


## Park somewhere genuinely mid-line: the discipline demo needs empty air.
func _pt_stop_wide() -> void:
	_pt_enter_run()
	var best_s := curve.length * 0.25
	var best_gap := -1e9
	var s := 0.0
	while s < curve.length:
		var gap := 1e9
		for st in _stations:
			var d := absf(LineCurve.wrapped_delta(s, float(st.meta.s_stop), curve.length)) \
				- float(st.logic.zone_half)
			gap = minf(gap, d)
		if gap > best_gap:
			best_gap = gap
			best_s = s
		s += 4.0
	_enter_route("main", best_s, 1)
	train.sim.v = 0.0
	_mode = "run"
	hud.toast("Play test — stranded mid-line; watch the manners meter.", Color(0.85, 0.9, 1.0))


func _pt_pip_ride() -> void:
	_pt_enter_run()
	var ry: RailNetwork.Route = net.route("north")
	if ry == null:
		return
	_enter_route("north", ry.turntable_s, 1)
	train.sim.v = 0.0
	_park_at_terminus()
	hud.toast("Play test — Pip should hop aboard at Minehead.", Color(0.8, 0.9, 1.0))


func _pt_crew_cheer() -> void:
	for c in _all_folk():
		var ch := c as Character
		ch.machine.send("whistle")
		if ch.machine.machine_id == "townsfolk":
			ch._face_train({"pos": train.head().global_position})
	hud.toast("Everyone says hello back!", Color(0.7, 1.0, 0.7))


func _pt_turntable() -> void:
	if _mode != "parked":
		_pt_pip_ride()
	_turntable_depart()


func _pt_contract() -> void:
	_pt_enter_run()
	var comp: Variant = missions.on_delivery("market", 0, 3)
	if comp != null:
		economy.add_coins(int(comp.coins))
		scoring.add_contract_points(int(comp.points))
		hud.toast("%s +%d coins" % [String(comp.text), int(comp.coins)], Color(1.0, 0.95, 0.6))
	else:
		economy.add_coins(15)
		scoring.adjust(10)
		hud.toast("No live contract — payout simulated: +15c, +10 pts.", Color(1.0, 0.95, 0.6))
	hud.celebrate("CONTRACT COMPLETE!", Color(0.7, 0.95, 1.0))
	audio.play("victory")


## Debug helper: MINITRAINS_DEV=junction|north|yard pre-places the train so
## visual checks of the rail system don't need minute-long drives.
func _apply_dev_placement() -> void:
	if not OS.has_environment("MINITRAINS_DEV"):
		return
	match OS.get_environment("MINITRAINS_DEV"):
		"junction":
			train.sim.s = fposmod(_junction_s - 12.0, curve.length)
			train.sim.v = 3.5
		"divert":
			_switch_aligned = true
			train.sim.s = fposmod(_junction_s - 10.0, curve.length)
			train.sim.v = 5.0
		"north":
			var r: RailNetwork.Route = net.route("north")
			if r != null:
				_enter_route("north", r.curve.length * 0.4, 1)
				train.sim.v = 8.0
		"yard":
			var ry: RailNetwork.Route = net.route("north")
			if ry != null:
				_enter_route("north", ry.turntable_s, 1)
				train.sim.v = 0.0
				_park_at_terminus()
		"rejoin":
			var rj: RailNetwork.Route = net.route("north")
			if rj != null:
				_enter_route("north", 6.0, -1)
				train.sim.v = 3.0
		"crossing":
			train.sim.s = fposmod(_crossing_s - 10.0, curve.length)
			train.sim.v = 4.0
		"river":
			var rm := _station_meta_by_id("north_4")
			var rn: RailNetwork.Route = net.route("north")
			if rn != null and not rm.is_empty():
				_enter_route("north", float(rm.s_stop) + 42.0, -1)
				train.sim.v = 0.0


func _rebuild_consist() -> void:
	var plan := economy.consist_plan()
	train.rebuild(plan, loco_json.get("cars", []), loco_json, economy.livery_color(economy.livery))


func _set_pedal_label() -> void:
	var word := String(POWER_WORD.get(train.power, "STEAM"))
	hud.set_pedal_label(word)
	if _hint_idx == 0:
		hud.set_hint(HINTS[0] % word)


func _apply_accent() -> void:
	var c := economy.livery_color(economy.livery)
	hud.set_accent(c)
	intro.set_accent(c)


func _advance_hint(idx: int) -> void:
	if idx > _hint_idx:
		_hint_idx = idx
		var text := "" if _hint_idx >= HINTS.size() else String(HINTS[_hint_idx])
		if "%" in text:
			text = text % String(POWER_WORD.get(train.power, "STEAM"))
		hud.set_hint(text)


func _unhandled_input(event: InputEvent) -> void:
	# F1 opens the feature bench from anywhere — QA never walks back home.
	var kb := event as InputEventKey
	if kb != null and kb.pressed and kb.keycode == KEY_F1:
		if _playtest.visible:
			_playtest.hide_menu()
		else:
			_playtest.show_menu()
		get_viewport().set_input_as_handled()
		return
	if _intro_active:
		return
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
