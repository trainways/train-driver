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


static func build_diesel(body_color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "DieselShunter"
	var dark := Color(0.16, 0.16, 0.18)
	var glass := Color(0.55, 0.78, 0.88)
	var accent := Color(0.95, 0.8, 0.25)

	# Footplate / chassis.
	_box(root, Vector3(2.0, 0.4, 4.4), Vector3(0, 0.3, 0), dark, "Chassis")
	# Long low hood over the engine.
	_box(root, Vector3(1.7, 1.0, 2.4), Vector3(0, 1.0, -0.9), body_color, "Hood")
	# Cab at the rear with window band.
	_box(root, Vector3(1.8, 1.3, 1.5), Vector3(0, 1.15, 1.2), body_color, "Cab")
	_box(root, Vector3(1.86, 0.5, 1.56), Vector3(0, 1.45, 1.2), glass, "CabWindows")
	_box(root, Vector3(1.94, 0.14, 1.7), Vector3(0, 1.86, 1.2), dark, "CabRoof")
	# Exhaust stack on the hood.
	_cyl(root, 0.14, 0.16, 0.6, Vector3(0, 1.8, -1.5), dark, "Stack")
	# Front lamp + buffer beams.
	_box(root, Vector3(2.0, 0.3, 0.2), Vector3(0, 0.55, -2.2), accent, "BufferBeam")
	_cyl(root, 0.12, 0.12, 0.15, Vector3(0, 1.1, -2.15), accent, "Lamp", Vector3(PR_PI_2, 0, 0))
	return root


const PR_PI_2 := PI / 2.0


## Signature body colour for a locomotive definition (fallback white).
static func base_color(def: Dictionary) -> Color:
	var c: Array = def.get("base_color", [])
	if c.size() >= 3:
		return Color(float(c[0]), float(c[1]), float(c[2]))
	return Color.WHITE


## Build the body node for a locomotive definition (scanned model or
## procedural), fitted and ready for ModelUtil.tint().
static func build_body(def: Dictionary) -> Node3D:
	var path := String(def.get("model", ""))
	if path != "" and ResourceLoader.exists(path):
		var packed: PackedScene = load(path)
		if packed != null:
			var inst := packed.instantiate() as Node3D
			ModelUtil.fit_and_place(inst, float(def.get("fit_length", 5.0)), float(def.get("model_rot_y", 0.0)))
			# NOTE: scanned meshes get no auto-face yet — their fronts curve
			# and inset unpredictably. Per-model face anchors are a later
			# polish task; procedural engines carry faces today.
			return inst
	var body: Node3D
	match String(def.get("power", "steam")):
		"diesel":
			body = build_diesel(base_color(def))
		"electric":
			body = build_electric(base_color(def))
		_:
			body = build_electric(base_color(def))
	ModelUtil.fit_and_place(body, float(def.get("fit_length", 5.0)), 0.0)
	attach_face(body, String(def.get("power", "steam")))
	return body


## Friendly original cartoon face on the front of any engine: round eyes
## with pupils plus a happy mouth, sized from the fitted bounding box so it
## works on scanned models and procedural bodies alike. Styled per power
## type. Lives under a "FaceRoot" node which the livery tint skips.
static func attach_face(body: Node3D, power: String) -> void:
	var bb := ModelUtil.local_aabb(body, "Face")
	if bb.size == Vector3.ZERO:
		return
	var s := maxf(bb.size.x, bb.size.z) / 5.0
	var root := Node3D.new()
	root.name = "FaceRoot"
	body.add_child(root)
	# bb.position is the MIN corner: the front plane is just its z, nudged
	# clear of the surface. (Subtracting half the size here twice would float
	# the whole face a body-length in front.)
	var front_z := bb.position.z - 0.03 * s
	var eye_y := bb.position.y + bb.size.y * (0.55 if power == "electric" else 0.62)
	var eye_dx := bb.size.x * 0.20
	var eye_r := 0.30 * s
	var eye_squash := 0.7 if power == "diesel" else 1.0
	# Face parts are deep plates that pierce the body surface: scanned models
	# have curved or inset fronts, so a razor-thin floating disc can miss
	# them entirely while an embedded plate always reads.
	for sx in [-1.0, 1.0]:
		_flat_disc(root, eye_r, 0.5 * s, Vector3(eye_dx * sx, eye_y, front_z + 0.25 * s), Color(0.98, 0.98, 0.96), Vector3(1, eye_squash, 1))
		_flat_disc(root, eye_r * 0.45, 0.6 * s, Vector3(eye_dx * sx + 0.02 * s, eye_y, front_z + 0.1 * s), Color(0.08, 0.08, 0.1), Vector3.ONE)
	# Happy mouth: a squashed dark sphere reads as an open smile at toy scale.
	var mouth_r := 0.24 * s if power != "diesel" else 0.18 * s
	_flat_disc(root, mouth_r, 0.5 * s, Vector3(0, eye_y - eye_r * 1.9, front_z + 0.25 * s), Color(0.36, 0.12, 0.14), Vector3(1.3, 0.6, 0.5))


## A thin cylinder facing -Z (towards the viewer in front view).
static func _flat_disc(parent: Node3D, radius: float, depth: float, pos: Vector3, color: Color, scale_mul: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = depth
	mi.mesh = cm
	mi.rotation = Vector3(PR_PI_2, 0, 0)
	mi.position = pos
	mi.scale = scale_mul
	mi.name = "FacePart"
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.set_surface_override_material(0, mat)
	parent.add_child(mi)


static func _cyl(parent: Node3D, top_r: float, bot_r: float, height: float, pos: Vector3, color: Color, name: String, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = height
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	mi.set_surface_override_material(0, mat)
	mi.name = name
	parent.add_child(mi)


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