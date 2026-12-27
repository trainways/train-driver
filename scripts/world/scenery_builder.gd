## scenery_builder.gd — the world outside the rails.
##
## Places station buildings and landmark extras, scatters biome-tinted
## fields, cows, sheep, windmills and MultiMesh trees/rocks/flowers/lamps
## (one draw call per category), raises the cloud ceiling and lays rivers
## with their bridges. Owns no per-frame state: Main still ticks the
## windmill sails and drifts the clouds it hands back.
extends RefCounted


const BUILDING_FIT := {"building_shop": 7.0, "building_cottage": 5.5}

var m = null   # Main
var cloud_layer: Clouds = null


func _init(owner_main: Variant = null) -> void:
	m = owner_main


func build() -> void:
	var keep_out: Array = []
	for st in m._stations:
		keep_out.append({"pos": st.meta.pos, "radius": 15.0})

	# Buildings sit beside stations (data: station + along + side + back),
	# never on the railway.
	for b in m.line_json.get("buildings", []):
		var model_name := String(b.get("model", ""))
		var st_meta: Dictionary = m._station_meta_by_id(String(b.get("station", "")))
		if st_meta.is_empty():
			continue
		var inst: Node3D = null
		if ProxyProps.has(model_name):
			inst = ProxyProps.build(model_name, 3)
		else:
			inst = load_model(model_name)
			if inst != null:
				ModelUtil.fit_and_place(inst, float(BUILDING_FIT.get(model_name, 6.0)), float(b.get("rot_offset", 0.0)))
		if inst == null:
			continue
		var b_curve: LineCurve = st_meta.get("curve", m.curve)
		var fr := b_curve.frame_at(float(st_meta.s_stop) + float(b.get("along", 0.0)))
		var side := float(b.get("side", m._station_side.get(String(b.get("station", "")), 1)))
		var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * side * float(b.get("back", 10.0))
		inst.position += pos
		var to_track := (fr["pos"] as Vector3) - pos
		to_track.y = 0.0
		if to_track.length_squared() > 1e-6:
			inst.rotation.y = atan2(-to_track.x, -to_track.z) + float(b.get("rot_offset", 0.0))
		m.add_child(inst)
		keep_out.append({"pos": pos, "radius": 9.0})

	# Landmark extras: parked exhibits and footbridge arches over the line.
	for e in m.line_json.get("extras", []):
		var ex_name := String(e.get("model", ""))
		var ex_inst: Node3D = null
		if ProxyProps.has(ex_name):
			ex_inst = ProxyProps.build(ex_name, 5)
		else:
			ex_inst = load_model(ex_name)
			if ex_inst != null:
				ModelUtil.fit_and_place(ex_inst, float(e.get("fit", 5.0)), float(e.get("rot_offset", 0.0)))
		if ex_inst == null:
			continue
		var ex_meta: Dictionary = m._station_meta_by_id(String(e.get("station", "")))
		if ex_meta.is_empty():
			continue
		var ex_curve: LineCurve = ex_meta.get("curve", m.curve)
		var ex_fr := ex_curve.frame_at(float(ex_meta.s_stop) + float(e.get("along", 0.0)))
		var ex_pos: Vector3 = ex_fr["pos"]
		if not bool(e.get("over_track", false)):
			ex_pos += (ex_fr["right"] as Vector3) * float(e.get("side", 1)) * float(e.get("back", 10.0))
		ex_pos += Vector3.UP * float(e.get("lift", 0.0))
		ex_inst.position += ex_pos
		m.add_child(ex_inst)

	# Scattered nature + lamps along every route.
	var placements: Array = []
	var scatter_cfg: Dictionary = m.line_json.get("scatter", {})
	var si := 0
	var tree_xforms: Array = []
	var rock_xforms: Array = []
	var flower_xforms: Array = []
	var lamp_xforms: Array = []
	var post_xforms: Array = []
	for rid in m.net.routes:
		var sc: Dictionary = scatter_cfg.duplicate()
		sc["seed"] = int(scatter_cfg.get("seed", 7)) + si * 1000
		variety_for_route(sc, String(rid))
		placements.append_array(WorldScatter.generate(m.net.route(String(rid)).curve, sc, keep_out))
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
				m.add_child(quad)
			"field":
				var sz: Array = p.get("size", [18.0, 14.0])
				var fnode := FarmProps.field(float(sz[0]), float(sz[1]),
					Color(0.78, 0.66, 0.32) if bool(p.get("wheat", false)) else Color(0.44, 0.6, 0.3))
				fnode.position = ppos
				fnode.rotation.y = prot
				m.add_child(fnode)
				# The posts around this field join the island-wide fence batch.
				post_xforms.append_array(FarmProps.fence_post_transforms(ppos, prot, float(sz[0]), float(sz[1])))
			"hay":
				var hb := FarmProps.hay_bale()
				hb.position = ppos
				hb.rotation.y = prot
				hb.scale = Vector3.ONE * pscale
				m.add_child(hb)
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
				m.add_child(cmi)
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
				m.add_child(smi)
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
				m.add_child(mill)
				m._spinners.append(mill)
			"trees":
				tree_xforms.append(scat_xform(ppos, prot, pscale))
			"rocks":
				rock_xforms.append(scat_xform(ppos, prot, pscale))
			"flowers":
				flower_xforms.append(scat_xform(ppos, prot, pscale))
			"lamp":
				lamp_xforms.append(scat_xform(ppos, prot, pscale))
			_:
				pass

	# Repetition is MultiMesh territory: every tree/rock/flower/lamp/post on
	# the island costs ONE draw call each, however many stand. Sources are the
	# PROVIDED prop models, folded once into single meshes so library art and
	# the software renderer's budget agree.
	mm_batch("Trees", FarmProps.tree_mesh(), tree_xforms, Color(0.30, 0.60, 0.28))
	mm_batch("Rocks", FarmProps.rock_mesh(), rock_xforms, Color(0.52, 0.53, 0.56))
	mm_batch("Flowers", FarmProps.flower_mesh(), flower_xforms, Color(0.95, 0.45, 0.55))
	mm_batch("Lamps", FarmProps.lamp_mesh(), lamp_xforms, Color(0.22, 0.24, 0.28))
	mm_batch("FencePosts", FarmProps.post_mesh(), post_xforms, Color(0.45, 0.34, 0.22))

	# Clouds: a soft ceiling of drifting clusters above the whole island.
	var low_power: bool = OS.has_environment("MINITRAINS_LOW_POWER") or m._remote_mode
	var cloud_cfg: Dictionary = m.biomes_json.get("clouds", {})
	if int(cloud_cfg.get("count", 0)) > 0 and not low_power and cloud_layer == null:
		cloud_layer = Clouds.new()
		cloud_layer.name = "Clouds"
		m.add_child(cloud_layer)
		var crng2 := RandomNumberGenerator.new()
		crng2.seed = int(scatter_cfg.get("seed", 7)) + 4242
		cloud_layer.populate(int(cloud_cfg.get("count", 0)), crng2)



## Region palettes handed to the scatter generator for one route: ground
## patch tints come from the biome table, farm counts are shared.
func variety_for_route(sc: Dictionary, rid: String) -> void:
	var pals: Array = []
	if String(rid) == "north":
		pals = (m.biomes_json.get("north", {}) as Dictionary).get("patches", [])
	else:
		for b in m.biomes_json.get("biomes", []):
			if String(b.get("route", "main")) != rid:
				continue
			pals.append_array(b.get("patches", []))
	if pals.is_empty():
		pals = [[0.38, 0.58, 0.32], [0.44, 0.62, 0.3]]
	sc["patch_colors"] = pals
	sc["patches"] = 16
	sc["farm_counts"] = m.biomes_json.get("farm_counts", {})


## Transform for a scattered prop: yaw + uniform scale about its feet.


static func scat_xform(pos: Vector3, rot_y: float, s: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3.UP * rot_y).scaled(Vector3.ONE * s), pos)


## One MultiMeshInstance3D carrying a whole category of repeatable props.
func mm_batch(node_name: String, src: Mesh, xforms: Array, color: Color) -> void:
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
	m.add_child(mmi)


## Load any library model that survives the budget (light scans only).
static func load_model(short_name: String) -> Node3D:
	var path := ModelUtil.resolve_model(short_name)
	if not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = load(path)
	if packed == null:
		return null
	return packed.instantiate() as Node3D

## Rivers cut across the line where the data says so; Moss Bridge finally
## earns its name with water flowing under a little girder span.
func build_rivers() -> void:
	for rc in m.river_json.get("rivers", []):
		var meta: Dictionary = m._station_meta_by_id(String(rc.get("at_station", "")))
		if meta.is_empty():
			push_warning("Main: river anchored at unknown stop %s" % String(rc.get("at_station", "?")))
			continue
		var c: LineCurve = meta.get("curve", m.curve)
		var cfg := {
			"s": float(meta.s_stop) + float(rc.get("along", 0.0)),
			"width": float(rc.get("width", 10.0)),
			"length": float(rc.get("length", 80.0)),
			"bank": float(rc.get("bank", 7.0)),
		}
		m.add_child(RiverView.build(RiverPlan.layout(c, cfg)))

