## station.gd — visual wrapper around StationLogic.
##
## Builds the platform, stop markings, name sign and a shelter (or the big
## station building at Puffington Central), and owns a StationLogic instance
## for the gameplay state. Rendering only — never touches coins or trains.
extends Node3D
class_name Station


const PLATFORM_LEN := 16.0
const PLATFORM_WIDTH := 3.0
const PLATFORM_HEIGHT := 0.55
const PLATFORM_GAP := 1.9          # inner edge distance from track centre

var logic: StationLogic
var station_id := ""
var display_name := ""

var _rng := RandomNumberGenerator.new()


func setup(def: Dictionary, curve: LineCurve, index: int, rng_seed: int) -> void:
	station_id = String(def.get("id", "stop_%d" % index))
	display_name = String(def.get("name", "Halt"))
	_rng.seed = rng_seed + index * 101
	var t := float(def.get("t", 0.5))
	logic = StationLogic.new()
	logic.id = station_id
	logic.station_name = display_name
	logic.kind = String(def.get("kind", "passenger"))
	logic.s_stop = fposmod(t, 1.0) * curve.length
	logic.setup_initial(_rng)
	_build_visuals(curve, int(def.get("side", 1)), index)


func _build_visuals(curve: LineCurve, side: int, index: int) -> void:
	var fr := curve.frame_at(logic.s_stop)
	var track_pos: Vector3 = fr["pos"]
	var tangent: Vector3 = fr["tangent"]
	var right: Vector3 = fr["right"]
	var side_vec: Vector3 = right * float(side)
	var platform_centre: Vector3 = track_pos + side_vec * (PLATFORM_GAP + PLATFORM_WIDTH * 0.5)
	platform_centre.y = PLATFORM_HEIGHT * 0.5

	# Platform slab.
	var platform := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(PLATFORM_WIDTH, PLATFORM_HEIGHT, PLATFORM_LEN)
	platform.mesh = pm
	platform.position = platform_centre
	platform.material_override = _mat(Color(0.6, 0.6, 0.58), 0.9)
	_align_along(platform, fr.tangent)
	add_child(platform)

	# Yellow safety strip along the platform's track-side edge.
	var strip := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.3, 0.04, PLATFORM_LEN)
	strip.mesh = sm
	strip.position = platform_centre - side_vec * (PLATFORM_WIDTH * 0.5 - 0.2)
	strip.position.y = PLATFORM_HEIGHT + 0.02
	strip.material_override = _mat(Color(0.95, 0.8, 0.15), 0.6)
	_align_along(strip, tangent)
	add_child(strip)

	# White stop band across the ballast — wide enough that a near miss
	# still feels fair (grading tolerances match the band).
	var line := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(3.4, 0.03, 2.6)
	line.mesh = lm
	line.position = track_pos + Vector3.UP * 0.1
	line.material_override = _mat(Color(0.95, 0.95, 0.92), 0.5)
	_align_along(line, tangent)
	add_child(line)

	# Name sign beside the platform.
	var sign_pos: Vector3 = platform_centre + side_vec * 1.2 + tangent * (PLATFORM_LEN * 0.5 - 1.0)
	_build_sign(sign_pos, tangent)

	# Behind-platform dressing depends on what kind of place this is.
	var behind: Vector3 = platform_centre + side_vec * 5.5
	match logic.kind:
		"passenger":
			if display_name == "Puffington Central":
				_build_station_building(behind, track_pos)
			else:
				_build_shelter(behind, tangent, index)
		"freight":
			_build_shelter(behind, tangent, index)
			_crate_stack(platform_centre + side_vec * 2.0)
		"quarry":
			_add_prop("prop_crane", 8.0, -1, behind + side_vec * 3.0)
			_rock_pile(behind - side_vec * 1.0)
			_add_prop("prop_minecart", 2.2, -1, track_pos - side_vec * 2.6, 0.4)
		"market":
			_build_stalls(platform_centre + side_vec * 2.2, tangent, side_vec)
		"vista":
			_build_vista(platform_centre + side_vec * 2.0, tangent, side_vec)
		"depot":
			_build_shed(behind, tangent, track_pos)
			_coal_pile(behind - side_vec * 3.0)
	_build_queue(track_pos, platform_centre, tangent, side_vec)


## Little waiting-passenger figures on the platform (count synced by Main).
var _queue_figures: Array = []



func _build_queue(track_pos: Vector3, platform_centre: Vector3, tangent: Vector3, side_vec: Vector3) -> void:
	# Waiting passengers are little proxy folk with faces, not faceless
	# pawns: same crowd language as the villagers, plus a gentle idle bob so
	# the platform never looks frozen.
	for i in range(4):
		var fig := ProxyProps.build("npc_villager", 500 + i)
		var p: Vector3 = platform_centre + tangent * ((float(i) - 1.5) * 1.8) + side_vec * 0.7
		p.y = PLATFORM_HEIGHT
		fig.position = p
		var to_track := track_pos - p
		to_track.y = 0.0
		if to_track.length_squared() > 1e-6:
			fig.rotation.y = atan2(-to_track.x, -to_track.z)
		fig.visible = false
		add_child(fig)
		var tw := fig.create_tween().set_loops()
		tw.tween_property(fig, "position:y", PLATFORM_HEIGHT + 0.06, 0.9 + 0.2 * float(i))
		tw.tween_property(fig, "position:y", PLATFORM_HEIGHT, 0.9 + 0.2 * float(i))
		_queue_figures.append(fig)


func sync_queue(count: int) -> void:
	for i in range(_queue_figures.size()):
		(_queue_figures[i] as Node3D).visible = i < count


## ---- place dressing helpers ---------------------------------------------

func _add_prop(rel_path: String, fit: float, axis: int, pos: Vector3, rot_y: float = 0.0) -> void:
	var path := "res://assets/models/%s/model.glb" % rel_path
	if not ResourceLoader.exists(path):
		return
	var packed: PackedScene = load(path)
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	ModelUtil.fit_and_place(inst, fit, rot_y, axis)
	inst.position += pos
	add_child(inst)


func _crate_stack(pos: Vector3) -> void:
	var mat := _mat(Color(0.55, 0.38, 0.22), 0.9)
	var spots := [Vector3.ZERO, Vector3(0.85, 0, 0), Vector3(0.42, 0.7, 0)]
	for s in spots:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.8, 0.7, 0.8)
		mi.mesh = bm
		mi.position = pos + s + Vector3.UP * (PLATFORM_HEIGHT + 0.35)
		mi.material_override = mat
		add_child(mi)


func _rock_pile(pos: Vector3) -> void:
	for i in range(3):
		_add_prop(
			"prop_rock", 1.6 + float(i) * 0.8, -1,
			pos + Vector3(sin(float(i) * 2.1) * 1.6, 0.0, cos(float(i) * 2.1) * 1.6),
			float(i) * 0.9
		)


func _build_stalls(pos: Vector3, tangent: Vector3, side_vec: Vector3) -> void:
	var wood := _mat(Color(0.5, 0.36, 0.22), 0.9)
	var canvas_red := _mat(Color(0.8, 0.25, 0.2), 0.7)
	for s in [-1.6, 1.6]:
		var centre_at: Vector3 = pos + tangent * float(s)
		var counter := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(2.2, 0.9, 1.1)
		counter.mesh = cm
		counter.position = centre_at + Vector3.UP * (PLATFORM_HEIGHT + 0.45)
		_align_along(counter, tangent)
		counter.material_override = wood
		add_child(counter)
		var awning := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(2.4, 0.12, 1.6)
		awning.mesh = am
		awning.position = centre_at + Vector3.UP * (PLATFORM_HEIGHT + 1.8)
		_align_along(awning, tangent)
		awning.material_override = canvas_red
		add_child(awning)
		for ps in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.radial_segments = 12
			pm.rings = 2
			pm.top_radius = 0.06
			pm.bottom_radius = 0.06
			pm.height = 1.8
			post.mesh = pm
			post.position = centre_at + tangent * ps * 1.05 + Vector3.UP * (PLATFORM_HEIGHT + 0.9)
			post.material_override = wood
			add_child(post)
		var pot := MeshInstance3D.new()
		var pom := CylinderMesh.new()
		pom.radial_segments = 12
		pom.rings = 2
		pom.top_radius = 0.26
		pom.bottom_radius = 0.2
		pom.height = 0.4
		pot.mesh = pom
		pot.position = centre_at + side_vec * 1.1 + Vector3.UP * (PLATFORM_HEIGHT + 0.2)
		pot.material_override = _mat(Color(0.7, 0.35, 0.2), 0.9)
		add_child(pot)
		_add_prop("prop_flowers", 0.5, 1, pot.position + Vector3.UP * 0.2)


func _build_vista(pos: Vector3, tangent: Vector3, side_vec: Vector3) -> void:
	var wood := _mat(Color(0.45, 0.33, 0.22), 0.9)
	for i in range(5):
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.radial_segments = 12
		pm.rings = 2
		pm.top_radius = 0.06
		pm.bottom_radius = 0.06
		pm.height = 1.0
		post.mesh = pm
		post.position = pos + tangent * ((float(i) - 2.0) * 1.6) + Vector3.UP * (PLATFORM_HEIGHT + 0.5)
		post.material_override = wood
		add_child(post)
	var rail := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(0.12, 0.1, 6.6)
	rail.mesh = rm
	rail.position = pos + Vector3.UP * (PLATFORM_HEIGHT + 1.0)
	_align_along(rail, tangent)
	rail.material_override = wood
	add_child(rail)
	var bench := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.12, 1.8)
	bench.mesh = bm
	bench.position = pos + side_vec * 1.1 + Vector3.UP * (PLATFORM_HEIGHT + 0.5)
	bench.material_override = wood
	add_child(bench)
	# A little viewing scope at the head of the platform.
	var post2 := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.radial_segments = 12
	sm.rings = 2
	sm.top_radius = 0.07
	sm.bottom_radius = 0.09
	sm.height = 1.2
	post2.mesh = sm
	post2.position = pos - tangent * 3.6 + Vector3.UP * (PLATFORM_HEIGHT + 0.6)
	post2.material_override = _mat(Color(0.3, 0.32, 0.36), 0.6)
	add_child(post2)
	var scope := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.radial_segments = 12
	tm.rings = 2
	tm.top_radius = 0.12
	tm.bottom_radius = 0.16
	tm.height = 0.5
	scope.mesh = tm
	scope.position = pos - tangent * 3.6 + Vector3.UP * (PLATFORM_HEIGHT + 1.3)
	scope.rotation.x = 0.7
	scope.material_override = _mat(Color(0.55, 0.5, 0.3), 0.4)
	add_child(scope)


func _build_shed(pos: Vector3, tangent: Vector3, track_pos: Vector3) -> void:
	var root := Node3D.new()
	var to_track := track_pos - pos
	to_track.y = 0.0
	root.rotation.y = atan2(-to_track.x, -to_track.z) if to_track.length_squared() > 1e-6 else 0.0
	root.position = pos
	add_child(root)
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(7.0, 3.0, 4.5)
	body.mesh = bm
	body.position = Vector3.UP * 1.5
	body.material_override = _mat(Color(0.42, 0.2, 0.16), 0.85)
	root.add_child(body)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(7.5, 0.25, 5.0)
	roof.mesh = rm
	roof.position = Vector3.UP * 3.1
	roof.material_override = _mat(Color(0.24, 0.24, 0.27), 0.8)
	root.add_child(roof)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(2.4, 2.2, 0.12)
	door.mesh = dm
	door.position = Vector3(0, 1.1, -2.3)
	door.material_override = _mat(Color(0.6, 0.45, 0.25), 0.8)
	root.add_child(door)


func _coal_pile(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.radial_segments = 12
	cm.rings = 2
	cm.top_radius = 0.0
	cm.bottom_radius = 1.3
	cm.height = 1.1
	mi.mesh = cm
	mi.position = pos + Vector3.UP * 0.55
	mi.material_override = _mat(Color(0.13, 0.13, 0.15), 0.95)
	add_child(mi)


func _build_sign(pos: Vector3, tangent: Vector3) -> void:
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.radial_segments = 12
	pm.rings = 2
	pm.top_radius = 0.07
	pm.bottom_radius = 0.07
	pm.height = 2.0
	post.mesh = pm
	post.position = pos + Vector3.UP * 1.0
	post.material_override = _mat(Color(0.25, 0.25, 0.28), 0.7)
	add_child(post)

	var label := Label3D.new()
	label.text = display_name
	label.font_size = 52
	label.pixel_size = 0.02
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 12
	label.modulate = Color(1.0, 0.95, 0.8)
	label.position = pos + Vector3.UP * 2.35
	add_child(label)


var _ROOF_COLORS := [
	Color(0.72, 0.25, 0.2),
	Color(0.25, 0.42, 0.68),
	Color(0.3, 0.55, 0.3),
	Color(0.8, 0.55, 0.15),
]


func _build_shelter(pos: Vector3, tangent: Vector3, index: int) -> void:
	var roof_mat := _mat(_ROOF_COLORS[index % _ROOF_COLORS.size()], 0.7)
	var wood := _mat(Color(0.45, 0.33, 0.22), 0.9)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(3.4, 0.18, 5.2)
	roof.mesh = rm
	roof.position = pos + Vector3.UP * 2.4
	roof.material_override = roof_mat
	_align_along(roof, tangent)
	add_child(roof)
	for sx in [-1.4, 1.4]:
		for sz in [-2.2, 2.2]:
			var leg := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.radial_segments = 12
			lm.rings = 2
			lm.top_radius = 0.09
			lm.bottom_radius = 0.09
			lm.height = 2.4
			leg.mesh = lm
			var local: Vector3 = tangent * sz + tangent.cross(Vector3.UP).normalized() * sx
			leg.position = pos + local + Vector3.UP * 1.2
			leg.material_override = wood
			add_child(leg)


func _build_station_building(behind: Vector3, track_pos: Vector3) -> void:
	var path := "res://assets/models/station/jacetown_station.fbx"
	if not ResourceLoader.exists(path):
		return
	var packed: PackedScene = load(path)
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	ModelUtil.fit_and_place(inst, 11.0, 0.0)
	# Face the building towards the track (-Z forward convention).
	var to_track := track_pos - behind
	to_track.y = 0.0
	if to_track.length_squared() > 1e-6:
		to_track = to_track.normalized()
		inst.rotation.y = atan2(-to_track.x, -to_track.z)
	inst.position += behind
	add_child(inst)


func _align_along(mi: MeshInstance3D, tangent: Vector3) -> void:
	# Align the mesh's local Z with the track tangent.
	var t := tangent.normalized()
	mi.basis = Basis(-t.cross(Vector3.UP).normalized(), Vector3.UP, -t).orthonormalized()


static func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m