## train.gd — the player's train: locomotive + coupled cars riding the LineCurve.
##
## Cars follow the head at fixed arc-length offsets ("string" following —
## simple, robust on curves, no physics engine). The scalar simulation lives
## in TrainSim; this node owns visuals, placement, steam puffs and the
## whistle. Driven explicitly by Main.step for deterministic ordering.
extends Node3D
class_name Train


const RAIL_TOP := 0.2
const COUPLING_GAP := 0.6

var curve: LineCurve
var sim := TrainSim.new()
## Power type of the current locomotive ("steam" | "diesel" | "electric") —
## drives smoke, horn sound and the pedal label.
var power := "steam"

## Player input flags (set by Main from keys / touch pedals).
var gas := false
var braking := false

## Live cargo/passenger state (mutated by StationLogic via Main).
var state := {"pax": {}, "cargo": 0}

var pax_cap := 0
var cargo_cap := 0

var _units: Array = []        # [{node, def, len, kind, center_back}]
## Line the train just left, so a tail still behind the points can follow it
## instead of bunching at an open route's start (see set_tail_join).
var _tail_curve: LineCurve = null
var _tail_join_s := 0.0
var _smoke: GPUParticles3D = null
var _smoke_mat: ParticleProcessMaterial = null
var _pop_label: Label3D = null
var _pop_t := -1.0
var _pop_origin := Vector3.ZERO


func setup(curve_in: LineCurve, plan: Dictionary, car_defs: Array, loco_defs_source: Dictionary, livery_color: Color) -> void:
	curve = curve_in
	sim.loop_length = curve.length
	# Locate defs.
	var loco_def := _find(loco_defs_source.get("locomotives", []), String(plan.get("locomotive", "puffer")))
	if loco_def.is_empty():
		loco_def = loco_defs_source.get("locomotives", [{}])[0]
	sim.apply_loco_def(loco_def)
	_rebuild(loco_def, car_defs, plan, livery_color)


## Rebuild the whole consist (after purchases or livery changes).
func rebuild(plan: Dictionary, car_defs: Array, loco_defs_source: Dictionary, livery_color: Color) -> void:
	var loco_def := _find(loco_defs_source.get("locomotives", []), String(plan.get("locomotive", "puffer")))
	if loco_def.is_empty():
		return
	sim.apply_loco_def(loco_def)
	_rebuild(loco_def, car_defs, plan, livery_color)


func _rebuild(loco_def: Dictionary, car_defs: Array, plan: Dictionary, livery_color: Color) -> void:
	for u in _units:
		(u.node as Node).queue_free()
	_units.clear()
	_smoke = null

	pax_cap = 0
	cargo_cap = 0
	power = String(loco_def.get("power", "steam"))

	# Locomotive first.
	var loco_node := _make_unit("Loco", loco_def, true)
	var loco_len := _measure(loco_node)
	_add_unit(loco_node, loco_def, loco_len, "loco", 0.0)
	if power != "electric":
		_attach_smoke(loco_node, loco_def, livery_color, power)
	_apply_livery(loco_node, livery_color)

	# Then carriages and wagons in order.
	var orders: Array = []
	for i in range(int(plan.get("carriages", 1))):
		orders.append(_find(car_defs, "carriage"))
	for i in range(int(plan.get("wagons", 1))):
		orders.append(_find(car_defs, "wagon"))

	var back := loco_len + COUPLING_GAP
	for def in orders:
		if def.is_empty():
			continue
		var node := _make_unit("Car%d" % (_units.size()), def)
		var clen := _measure(node)
		_add_unit(node, def, clen, String(def.get("kind", "passenger")), back)
		var cap := int(def.get("capacity", 0))
		if String(def.get("kind", "")) == "passenger":
			pax_cap += cap
		else:
			cargo_cap += cap
		back += clen + COUPLING_GAP

	# Convert stored front-gap offsets into centre offsets, and hang cargo
	# crates on every freight wagon (visibility follows the load).
	for u in _units:
		u.center_back += u.len * 0.5
		if String(u.kind) == "cargo":
			u.crates = _build_crates(u.node as Node3D)


func _add_unit(node: Node3D, def: Dictionary, length: float, kind: String, front_gap: float) -> void:
	add_child(node)
	_units.append({
		"node": node,
		"def": def,
		"len": length,
		"kind": kind,
		"center_back": front_gap,
		"crates": [],
	})


func _make_unit(node_name: String, def: Dictionary, is_loco := false) -> Node3D:
	var unit := Node3D.new()
	unit.name = node_name
	var path := String(def.get("model", ""))
	var short_name := ProxyProps.short_of(path) if path != "" else ""
	if ProxyProps.has(short_name):
		# Scanned coaches carry megatons; the toy-twin carries the route.
		var proxy := ProxyProps.build(short_name, 0)
		unit.add_child(proxy)
	elif path != "" and ResourceLoader.exists(path):
		var packed: PackedScene = load(path)
		if packed != null:
			var inst := packed.instantiate() as Node3D
			ModelUtil.fit_and_place(inst, float(def.get("fit_length", 5.0)), float(def.get("model_rot_y", 0.0)))
			unit.add_child(inst)
	elif is_loco:
		# No scanned model: build a chunky procedural body instead.
		unit.add_child(LocoVisuals.build_body(def))
	return unit


## Six crate slots per wagon: two layers of three, filled in order.
func _build_crates(wagon: Node3D) -> Array:
	var crates: Array = []
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.38, 0.22)
	mat.roughness = 0.9
	var slot := 0
	for layer in range(2):
		for col in range(3):
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.62, 0.55, 0.62)
			mi.mesh = bm
			mi.position = Vector3(0.0, 1.05 + float(layer) * 0.56, -1.3 + float(col) * 1.3)
			mi.rotation.y = float(slot % 3) * 0.12
			mi.material_override = mat
			mi.visible = false
			wagon.add_child(mi)
			crates.append(mi)
			slot += 1
	return crates


## Split `cargo` across wagon capacities, filling wagons in order.
static func cargo_split(cargo: int, caps: Array) -> Array:
	var out: Array = []
	var left := maxi(cargo, 0)
	for cap in caps:
		var take := clampi(left, 0, int(cap))
		out.append(take)
		left -= take
	return out


func _update_crates() -> void:
	var wagon_units: Array = []
	for u in _units:
		if String(u.kind) == "cargo":
			wagon_units.append(u)
	if wagon_units.is_empty():
		return
	var caps: Array = []
	for u in wagon_units:
		caps.append(int((u.def as Dictionary).get("capacity", 6)))
	var split := cargo_split(int(state.cargo), caps)
	for i in range(wagon_units.size()):
		var crates: Array = wagon_units[i].crates
		for j in range(crates.size()):
			(crates[j] as MeshInstance3D).visible = j < int(split[i])


func _measure(unit: Node3D) -> float:
	var aabb := ModelUtil.local_aabb(unit, "Face")
	if aabb.size == Vector3.ZERO:
		return 4.0
	return maxf(aabb.size.x, aabb.size.z)


func _attach_smoke(loco_node: Node3D, def: Dictionary, livery_color: Color, kind := "steam") -> void:
	var diesel := kind == "diesel"
	_smoke = GPUParticles3D.new()
	_smoke.amount = 18 if diesel else 40
	_smoke.lifetime = 1.25
	var co: Array = def.get("chimney_offset", [0.0, 2.8, -1.4])
	if diesel:
		co = [float(co[0]), float(co[1]) * 0.8, float(co[2])]
	_smoke.position = Vector3(float(co[0]), float(co[1]), float(co[2]))
	_smoke.emitting = false
	_smoke.draw_pass_1 = _smoke_mesh(diesel)

	_smoke_mat = ParticleProcessMaterial.new()
	_smoke_mat.direction = Vector3(0.0, 1.0, 0.25)
	_smoke_mat.spread = 22.0
	_smoke_mat.gravity = Vector3(0.0, 0.35, 0.0)
	_smoke_mat.initial_velocity_min = 0.7
	_smoke_mat.initial_velocity_max = 1.4
	_smoke_mat.damping_min = 0.6
	_smoke_mat.damping_max = 1.2
	_smoke_mat.scale_min = 0.16 if diesel else 0.3
	_smoke_mat.scale_max = 0.34 if diesel else 0.62
	_smoke.process_material = _smoke_mat
	loco_node.add_child(_smoke)


func _smoke_mesh(diesel := false) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if diesel:
		mat.albedo_color = Color(0.55, 0.55, 0.58, 0.45)
	else:
		mat.albedo_color = Color(0.92, 0.92, 0.94, 0.5)
	mat.albedo_texture = _puff_texture()
	mat.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = mat
	return q


static var _puff_tex: Texture2D = null


static func _puff_texture() -> Texture2D:
	if _puff_tex != null:
		return _puff_tex
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	var t := ImageTexture.create_from_image(img)
	_puff_tex = t
	return t


func _apply_livery(loco_node: Node3D, color: Color) -> void:
	ModelUtil.tint(loco_node, color)


func set_gas(g: bool) -> void:
	gas = g


## The locomotive unit node — what the camera and anything else that needs
## "where is the train" should look at (the root stays at the origin).
func head() -> Node3D:
	if _units.is_empty():
		return self
	return _units[0].node as Node3D


## Rearmost vehicle of the consist (the loco itself when running light).
func tail() -> Node3D:
	if _units.is_empty():
		return self
	return _units[_units.size() - 1].node as Node3D


func set_brake(b: bool) -> void:
	braking = b


## Advance simulation + placement. Called by Main after reading inputs.
func step(delta: float) -> void:
	sim.throttle = 1.0 if gas else 0.0
	sim.brake = 1.0 if braking else 0.0
	sim.step(delta)
	_place_units()
	_update_crates()
	_update_smoke(delta)
	_update_pop(delta)


## Main calls this when switching routes at a junction: trailing vehicles
## that would fall behind an open route's start follow the line we just left
## (measured back from `join_s`) instead of clamping at arc length 0.
## Passing a null curve clears the memory.
func set_tail_join(prev_curve: LineCurve, join_s: float) -> void:
	_tail_curve = prev_curve
	_tail_join_s = join_s


func _place_units() -> void:
	for u in _units:
		# Coaches trail behind the head along the direction of travel.
		var cs := sim.s - float(u.center_back) * sim.dir
		var fr: Dictionary
		if curve.closed and curve.length > 1e-6:
			cs = fposmod(cs, curve.length)
			fr = curve.frame_at(cs)
		elif cs < 0.0 and sim.dir > 0 and _tail_curve != null and _tail_curve != curve:
			# Still behind the points, on the route we just turned off: a
			# long consist spans the junction for a moment instead of
			# leaving its trucks heaped at the branch's first metre.
			var ts := _tail_join_s + cs
			if _tail_curve.closed and _tail_curve.length > 1e-6:
				ts = fposmod(ts, _tail_curve.length)
			else:
				ts = clampf(ts, 0.0, _tail_curve.length)
			fr = _tail_curve.frame_at(ts)
		else:
			cs = clampf(cs, 0.0, curve.length)
			fr = curve.frame_at(cs)
		var node := u.node as Node3D
		# The Train root stays at the world origin, so local = world here.
		node.position = (fr.pos as Vector3) + Vector3.UP * RAIL_TOP
		# Face the way we are actually travelling (turntable reversals flip us).
		node.basis = _basis_from_fwd((fr.tangent as Vector3) * float(sim.dir))


static func _basis_from_fwd(fwd: Vector3) -> Basis:
	var r := fwd.cross(Vector3.UP)
	if r.length_squared() < 1e-8:
		r = Vector3.RIGHT
	r = r.normalized()
	var u := r.cross(fwd)
	return Basis(r, u, -fwd).orthonormalized()


func _update_smoke(delta: float) -> void:
	if _smoke == null:
		return
	var activity := clampf(sim.v / maxf(sim.max_speed, 0.1) + (0.5 if gas else 0.0), 0.0, 1.4)
	_smoke.emitting = activity > 0.05
	_smoke.speed_scale = clampf(0.4 + activity * 1.6, 0.0, 3.0)


func play_whistle() -> void:
	pop("TOOT! TOOT!", Color(1.0, 0.95, 0.7))


## World-space celebration pop above the locomotive (results, whistle...).
func pop(text: String, color: Color) -> void:
	if _pop_label == null:
		_pop_label = Label3D.new()
		# Sized to sit over the engine in chase view without running off the
		# sides of the screen on long stop reports.
		_pop_label.font_size = 52
		_pop_label.pixel_size = 0.024
		_pop_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_pop_label.outline_size = 12
		add_child(_pop_label)
	if _units.is_empty():
		return
	_pop_label.text = text
	_pop_label.modulate = color
	var loco := _units[0].node as Node3D
	_pop_origin = loco.global_position + Vector3.UP * 3.6
	_pop_t = 0.0
	_pop_label.visible = true
	_pop_label.global_position = _pop_origin
	_pop_label.modulate.a = 1.0


func _update_pop(delta: float) -> void:
	if _pop_t < 0.0 or _pop_label == null:
		return
	_pop_t += delta
	const LIFE := 1.4
	if _pop_t >= LIFE:
		_pop_t = -1.0
		_pop_label.visible = false
		return
	_pop_label.global_position = _pop_origin + Vector3.UP * (_pop_t * 1.1)
	_pop_label.modulate.a = clampf(1.0 - _pop_t / LIFE, 0.0, 1.0)


static func _find(defs: Array, id: String) -> Dictionary:
	for d in defs:
		if String(d.get("id", "")) == id:
			return d
	return {}