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

	# Shelter or station building behind the platform.
	var behind: Vector3 = platform_centre + side_vec * 5.5
	if display_name == "Puffington Central":
		_build_station_building(behind, track_pos)
	else:
		_build_shelter(behind, tangent, index)
	_build_queue(track_pos, platform_centre, tangent, side_vec)


## Little waiting-passenger figures on the platform (count synced by Main).
var _queue_figures: Array = []

const _QUEUE_PALETTE := [
	Color(0.85, 0.55, 0.3),
	Color(0.3, 0.5, 0.8),
	Color(0.5, 0.8, 0.4),
	Color(0.9, 0.7, 0.2),
]


func _build_queue(track_pos: Vector3, platform_centre: Vector3, tangent: Vector3, side_vec: Vector3) -> void:
	for i in range(4):
		var fig := Node3D.new()
		var body := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.16
		bm.bottom_radius = 0.2
		bm.height = 0.75
		body.mesh = bm
		body.position = Vector3.UP * 0.375
		body.material_override = _mat(_QUEUE_PALETTE[i % _QUEUE_PALETTE.size()], 0.8)
		fig.add_child(body)
		var head := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.16
		hm.height = 0.32
		head.mesh = hm
		head.position = Vector3.UP * 0.92
		head.material_override = _mat(Color(0.9, 0.75, 0.6), 0.7)
		fig.add_child(head)
		var p: Vector3 = platform_centre + tangent * ((float(i) - 1.5) * 1.8) + side_vec * 0.7
		p.y = PLATFORM_HEIGHT
		fig.position = p
		var to_track := track_pos - p
		to_track.y = 0.0
		if to_track.length_squared() > 1e-6:
			fig.rotation.y = atan2(-to_track.x, -to_track.z)
		fig.visible = false
		add_child(fig)
		_queue_figures.append(fig)


func sync_queue(count: int) -> void:
	for i in range(_queue_figures.size()):
		(_queue_figures[i] as Node3D).visible = i < count


func _build_sign(pos: Vector3, tangent: Vector3) -> void:
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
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