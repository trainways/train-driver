## showroom.gd — the garden plinth beside the line where the intro carousel
## displays engines.
##
## A stone base with a lawn top, gold rim and eight potted flowers; engines
## stand on TOP_Y by their measured feet so nothing hovers (Comet is the
## deliberate exception: launch pad + flickering jet flame).
extends Node3D
class_name Showroom


## Top of the garden plinth: engines stand here, feet planted.
const TOP_Y := 0.57

## Node the previewed engine hangs from (Main wobbles it to face the camera).
var pivot := Node3D.new()
var model: Node3D = null
var _fx: Array = []   # launch-pad & jet flame attached to a previewed engine


func build(origin: Vector3) -> void:
	position = origin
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
	base.material_override = _mat(Color(0.52, 0.5, 0.47), 0.9)
	add_child(base)
	var lawn := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.radial_segments = 12
	lm.rings = 2
	lm.top_radius = 4.4
	lm.bottom_radius = 4.4
	lm.height = 0.14
	lawn.mesh = lm
	lawn.position = Vector3.UP * 0.5
	lawn.material_override = _mat(Color(0.42, 0.62, 0.32), 1.0)
	add_child(lawn)
	var rim := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.radial_segments = 12
	rm.rings = 2
	rm.top_radius = 4.52
	rm.bottom_radius = 4.52
	rm.height = 0.08
	rim.mesh = rm
	rim.position = Vector3.UP * 0.5
	rim.material_override = _mat(Color(0.9, 0.72, 0.25), 0.5)
	add_child(rim)
	for i in range(8):
		var a := float(i) / 8.0 * TAU + 0.3
		var pot := Node3D.new()
		pot.position = Vector3(cos(a) * 3.6, 0.56, sin(a) * 3.6)
		add_child(pot)
		var stem := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, 0.3, 0.05)
		stem.mesh = sm
		stem.position = Vector3.UP * 0.15
		stem.material_override = _mat(Color(0.3, 0.5, 0.25), 1.0)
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
		bloom.material_override = _mat(Color(bcol[0], bcol[1], bcol[2]), 0.8)
		pot.add_child(bloom)
	add_child(pivot)


## Swap the engine on the plinth. `def` is a locomotives.json entry; `owned`
## decides whether the chosen livery tint applies (locked engines show plain).
func show_loco(def: Dictionary, owned: bool, tint: Color) -> void:
	if model != null:
		model.queue_free()
		model = null
	for n in _fx:
		n.queue_free()
	_fx.clear()
	if def.is_empty():
		return
	var def_body := LocoVisuals.build_body(def)
	# Plant every engine by its measured feet: whatever power type builds,
	# nobody hovers over the lawn (Comet used to fly).
	def_body.position = Vector3.ZERO
	var bb := ModelUtil.local_aabb(def_body)
	def_body.position = Vector3(
		-(bb.position.x + bb.size.x * 0.5),
		TOP_Y - bb.position.y,
		-(bb.position.z + bb.size.z * 0.5))
	ModelUtil.tint(def_body, tint)
	pivot.add_child(def_body)
	model = def_body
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
		pad.position = Vector3(0, TOP_Y + 0.07, 1.9)
		pad.material_override = _mat(Color(0.3, 0.3, 0.34), 0.9)
		pivot.add_child(pad)
		var flame := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.radial_segments = 12
		fm.rings = 2
		fm.top_radius = 0.06
		fm.bottom_radius = 0.42
		fm.height = 1.15
		flame.mesh = fm
		flame.position = Vector3(0, TOP_Y + 0.7, 1.9)
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(1.0, 0.62, 0.15)
		fmat.emission_enabled = true
		fmat.emission = Color(1.0, 0.5, 0.1)
		fmat.emission_energy_multiplier = 0.8
		flame.material_override = fmat
		pivot.add_child(flame)
		var ft := create_tween().set_loops()
		ft.tween_property(flame, "scale", Vector3(1.15, 0.8, 1.15), 0.18)
		ft.tween_property(flame, "scale", Vector3.ONE, 0.22)
		_fx.append(pad)
		_fx.append(flame)


static func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m
