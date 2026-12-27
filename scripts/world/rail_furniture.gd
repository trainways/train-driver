## rail_furniture.gd — everything that decorates the permanent way.
##
## Works out the interchange junction from the network's declared link, lays
## one signal before every stop plus the points and level-crossing signals,
## builds Minehead Terminus (buffers, platform, shed, THE YARD sign, best-runs
## chalkboard, turntable pit and bridge) and the level crossing lamps and
## points lever. Main keeps ticking the lamps, lever and turntable.
extends RefCounted

var m = null   # Main

# State handed back to Main after build().
var junction_s := 0.0
var junction_pos := Vector3.ZERO
var crossing_s := 0.0
var yard_board: Label3D = null
var tt_pivot: Node3D = null
var tt_base_yaw := 0.0
var cross_lamps: Array = []
var lever: Node3D = null
var signals: Array = []


func _init(owner_main: Variant = null) -> void:
	m = owner_main


func build() -> void:
	# The interchange comes from the network's declared link.
	if not m.net.links.is_empty():
		var lk: RailNetwork.Link = m.net.links[0]
		junction_s = lk.from_s
		junction_pos = lk.pos
	else:
		var anchor: Vector3 = m._vec3(m.rail_json.get("junction_at", [40.0, 0.0, 86.0]))
		junction_s = m.curve.nearest_s(anchor)
		junction_pos = m.curve.point_at(junction_s)

	_build_terminus_and_turntable()
	_build_crossing_dressing()
	_build_points_lever()

	# One signal guards the approach to every stop, on every route.
	var off_st := float(m.rail_json.get("signal_station_offset", 12.0))
	for rid in m.net.routes:
		var r: RailNetwork.Route = m.net.routes[rid]
		for sd in r.stops:
			var sig_s := float(sd.s_stop) - off_st
			sig_s = fposmod(sig_s, r.curve.length) if r.curve.closed else maxf(sig_s, 2.0)
			_add_signal("st_%s_%s" % [rid, sd.id], sig_s, String(sd.name), String(rid))
	# Plus the interchange itself and the level crossing on the main line.
	_add_signal("points", fposmod(junction_s - float(m.rail_json.get("signal_junction_offset", 10.0)), m.curve.length), "the points", "main")
	crossing_s = m.curve.nearest_s(m._vec3(m.rail_json.get("crossing_at", [-8.0, 0.0, -96.0])))
	_add_signal("crossing", crossing_s, "the crossing", "main")


func _add_signal(sig_id: String, s: float, display_name: String, route_id: String) -> void:
	var c: LineCurve = m.curve
	var r: RailNetwork.Route = m.net.route(route_id)
	if r != null:
		c = r.curve
	var fr := c.frame_at(s)
	var node := RailSignal.new()
	node.name = "Signal_%s" % sig_id
	m.add_child(node)
	var pos: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * 2.2
	node.setup(sig_id, pos, fr["tangent"], display_name)
	node.violated.connect(m._on_signal_violated)
	signals.append({"node": node, "s": s, "route": route_id})


## The Minehead terminus: buffers, platform, shed, THE YARD sign — plus a
## working turntable on a pivot the train can be spun around on.
func _build_terminus_and_turntable() -> void:
	var r: RailNetwork.Route = m.net.route("north")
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
	m.add_child(beam)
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
		m.add_child(buf)
	# Platform + shed + sign beside the buffers.
	var side := right * -3.4
	var plat := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(3.0, 0.55, 10.0)
	plat.mesh = pm
	plat.position = base + side + Vector3.UP * 0.275
	plat.basis = Basis(right.normalized(), Vector3.UP, -fr["tangent"].normalized()).orthonormalized()
	plat.material_override = _flat_col(Color(0.6, 0.6, 0.58), 0.9)
	m.add_child(plat)
	var shed := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(6.0, 3.0, 4.0)
	shed.mesh = sm
	shed.position = base + side * 1.9 + Vector3.UP * 1.5
	shed.material_override = _flat_col(Color(0.45, 0.22, 0.15), 0.85)
	m.add_child(shed)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(6.4, 0.25, 4.4)
	roof.mesh = rm
	roof.position = base + side * 1.9 + Vector3.UP * 3.1
	roof.material_override = _flat_col(Color(0.24, 0.24, 0.27), 0.8)
	m.add_child(roof)
	var label := Label3D.new()
	label.text = "THE YARD"
	label.font_size = 60
	label.pixel_size = 0.02
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 12
	label.modulate = Color(1.0, 0.85, 0.4)
	label.position = base + side + Vector3.UP * 2.6
	m.add_child(label)
	# Chalkboard: the best runs of the day, written by the economy's save.
	yard_board = Label3D.new()
	yard_board.font_size = 34
	yard_board.pixel_size = 0.016
	yard_board.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	yard_board.outline_size = 8
	yard_board.modulate = Color(0.95, 0.95, 0.9)
	yard_board.position = base + side * 1.2 - (fr["tangent"] as Vector3) * 4.0 + Vector3.UP * 2.0
	m.add_child(yard_board)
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
	m.add_child(board_post)
	m._refresh_yard_board()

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
	m.add_child(pit)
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
	m.add_child(rim)
	tt_pivot = Node3D.new()
	tt_pivot.name = "TurntablePivot"
	tt_pivot.position = tt_pos + Vector3.UP * 0.12
	m.add_child(tt_pivot)
	# Yaw so the bridge lies along the track tangent at the pit.
	tt_base_yaw = atan2(-(tt_fr["tangent"] as Vector3).x, -(tt_fr["tangent"] as Vector3).z)
	tt_pivot.rotation.y = tt_base_yaw
	var bridge := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.7, 0.14, 5.4)
	bridge.mesh = gm
	bridge.material_override = _flat_col(Color(0.36, 0.3, 0.22), 0.85)
	tt_pivot.add_child(bridge)


func _build_crossing_dressing() -> void:
	var fr: Dictionary = m.curve.frame_at(crossing_s)
	var right: Vector3 = (fr["right"] as Vector3)
	var road := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(26.0, 0.06, 3.4)
	road.mesh = rm
	road.position = (fr["pos"] as Vector3) + Vector3.UP * 0.03
	road.basis = Basis(right.normalized(), Vector3.UP, -(fr["tangent"] as Vector3).normalized()).orthonormalized()
	road.material_override = _flat_col(Color(0.45, 0.38, 0.3), 0.95)
	m.add_child(road)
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
		m.add_child(post)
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
		m.add_child(lamp)
		cross_lamps.append(lamp)


func _build_points_lever() -> void:
	var fr: Dictionary = m.curve.frame_at(junction_s)
	var root := Node3D.new()
	root.position = (fr["pos"] as Vector3) - (fr["right"] as Vector3) * 2.6
	m.add_child(root)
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
	lever = Node3D.new()
	lever.position = Vector3.UP * 1.2
	root.add_child(lever)
	var stick := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.1, 0.9, 0.1)
	stick.mesh = sm
	stick.position = Vector3.UP * 0.45
	stick.material_override = _flat_col(Color(0.85, 0.65, 0.2), 0.5)
	lever.add_child(stick)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radial_segments = 10
	km.rings = 6
	km.radius = 0.12
	km.height = 0.24
	knob.mesh = km
	knob.position = Vector3.UP * 0.9
	knob.material_override = _flat_col(Color(0.8, 0.2, 0.15), 0.4)
	lever.add_child(knob)


static func _flat_col(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m
