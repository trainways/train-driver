## loco_visuals.gd — procedural locomotive bodies for engines without a
## scanned model (the electric tram-loco, for instance).
##
## Chunky toy proportions in metres, forward = -Z, base at y=0 — same
## conventions as the imported models, so the fit/place pipeline treats them
## identically.
extends RefCounted
class_name LocoVisuals


static func build_electric(body_color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "ElectricLoco"
	var body := body_color
	var dark := Color(0.16, 0.16, 0.18)
	var glass := Color(0.55, 0.78, 0.88)
	var accent := Color(0.95, 0.8, 0.25)

	# Underframe / skirt hides the "wheels".
	_box(root, Vector3(2.1, 0.5, 4.6), Vector3(0, 0.35, 0), dark, "Skirt")
	# Main body block.
	_box(root, Vector3(2.2, 1.5, 4.4), Vector3(0, 1.35, 0), body, "Body")
	# Window band all round.
	_box(root, Vector3(2.26, 0.55, 3.4), Vector3(0, 1.7, 0), glass, "Windows")
	# Roof with a slight crown.
	_box(root, Vector3(2.3, 0.18, 4.5), Vector3(0, 2.18, 0), dark, "Roof")
	# Cab front accent stripe.
	_box(root, Vector3(2.24, 0.3, 0.5), Vector3(0, 1.0, -2.05), accent, "FrontStripe")
	# Pantograph: two angled arms + contact bar.
	_box(root, Vector3(0.08, 0.9, 0.08), Vector3(-0.3, 2.6, 0.6), dark, "PantoA", Vector3(0.5, 0, 0))
	_box(root, Vector3(0.08, 0.9, 0.08), Vector3(0.3, 2.6, 0.6), dark, "PantoB", Vector3(0.5, 0, 0))
	_box(root, Vector3(1.2, 0.06, 0.12), Vector3(0, 3.0, 1.0), dark, "PantoBar")
	return root


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, name: String, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	mi.set_surface_override_material(0, mat)
	mi.name = name
	parent.add_child(mi)