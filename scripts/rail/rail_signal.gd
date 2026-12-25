## rail_signal.gd — a wayside signal: post, lamp head, and its own little brain.
##
## Aspects come from RailLogic.aspect(). Whistling within earshot clears a
## red line (the "crossing keeper" fantasy). Passing a red line too fast costs
## points — the signal never stops a train physically, it judges you.
extends Node3D
class_name RailSignal


signal violated(points: int)
signal cleared()

var signal_id := ""
var guard_name := ""

var _cleared := false
var _passed := false
var _lamp_red: MeshInstance3D
var _lamp_green: MeshInstance3D
var _mat_red: StandardMaterial3D
var _mat_green: StandardMaterial3D


func setup(id: String, pos: Vector3, tangent: Vector3, display_name: String) -> void:
	signal_id = id
	guard_name = display_name
	position = pos
	# Face approaching trains: local -Z towards incoming traffic.
	var fwd := tangent.normalized()
	rotation.y = atan2(-fwd.x, -fwd.z)

	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.radial_segments = 12
	pm.rings = 2
	pm.top_radius = 0.09
	pm.bottom_radius = 0.11
	pm.height = 2.6
	post.mesh = pm
	post.position = Vector3.UP * 1.3
	post.material_override = _flat(Color(0.25, 0.26, 0.3), 0.7)
	add_child(post)

	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.5, 0.9, 0.25)
	head.mesh = hm
	head.position = Vector3.UP * 2.5
	head.material_override = _flat(Color(0.15, 0.15, 0.18), 0.6)
	add_child(head)

	_mat_red = _glow(Color(0.9, 0.15, 0.1))
	_mat_green = _glow(Color(0.2, 0.85, 0.3))
	_lamp_red = _lamp(Vector3.UP * 2.72, _mat_red)
	_lamp_green = _lamp(Vector3.UP * 2.28, _mat_green)

	# White stop board beside the track at the signal line.
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.6, 0.5, 0.12)
	board.mesh = bm
	board.position = Vector3(1.4, 1.1, 0.0)
	board.material_override = _flat(Color(0.95, 0.95, 0.92), 0.5)
	add_child(board)
	_set_aspect("green")


func _lamp(pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 10
	sm.rings = 6
	sm.radius = 0.16
	sm.height = 0.32
	mi.mesh = sm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	return mi


func _set_aspect(aspect: String) -> void:
	if _lamp_red == null:
		return
	_lamp_red.visible = aspect == "red"
	_lamp_green.visible = aspect != "red"


func whistle_cleared() -> void:
	if not _cleared:
		_cleared = true
		cleared.emit()


## Called each frame by Main with the train's signed distance ahead.
## Returns true exactly once when the train blows through a red line.
func tick(ahead_dist: float, speed: float) -> bool:
	var aspect_now := RailLogic.aspect(ahead_dist, _cleared)
	_set_aspect(aspect_now)
	var hit := false
	if not _passed and ahead_dist <= 0.0 and ahead_dist > -RailLogic.SIGNAL_ZONE:
		if RailLogic.ran_red(aspect_now, speed):
			hit = true
			violated.emit(RailLogic.PENALTY_POINTS)
		_passed = true
	elif ahead_dist < -RailLogic.SIGNAL_ZONE:
		# Fully past (or behind): reset for the next approach lap.
		if _passed and ahead_dist < -RailLogic.SIGNAL_ZONE * 2.0:
			_passed = false
			_cleared = false
	return hit


func reset_for_new_approach() -> void:
	_passed = false
	_cleared = false


static func _flat(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m


static func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.9
	m.roughness = 0.4
	return m