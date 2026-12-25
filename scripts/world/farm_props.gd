## farm_props.gd — procedural pasture & field props, built from plain boxes
## and cylinders (compatibility renderer, no assets, no textures).
##
## Everything is static builders returning ready Node3Ds; Main parents them
## and drives any animated parts (windmill sails) itself — no _process here.
extends RefCounted
class_name FarmProps


static func _mat(color: Color, rough := 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, node_name := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(color)
	mi.name = node_name
	parent.add_child(mi)
	return mi


## A blocky cow (or its darker cousin). Faces -Z like everything else.
static func cow(dark := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Cow"
	var body_c := Color(0.24, 0.2, 0.18) if dark else Color(0.92, 0.9, 0.86)
	_box(root, Vector3(1.5, 0.85, 0.8), Vector3(0, 0.78, 0), body_c, "Body")
	_box(root, Vector3(0.46, 0.44, 0.42), Vector3(0, 0.98, -0.92), body_c, "Head")
	_box(root, Vector3(0.3, 0.16, 0.14), Vector3(0, 0.86, -1.16), Color(0.85, 0.7, 0.68), "Muzzle")
	var leg_c := Color(0.16, 0.14, 0.13)
	for lx in [-0.55, 0.55]:
		for lz in [-0.42, 0.42]:
			_box(root, Vector3(0.16, 0.5, 0.16), Vector3(lx, 0.25, lz), leg_c, "Leg")
	_box(root, Vector3(0.08, 0.5, 0.08), Vector3(0, 0.95, 0.85), leg_c, "Tail")
	if not dark:
		# A couple of patches so no two cows read the same.
		_box(root, Vector3(0.5, 0.02, 0.4), Vector3(-0.3, 1.21, 0.1), Color(0.2, 0.18, 0.16), "Patch")
		_box(root, Vector3(0.34, 0.02, 0.3), Vector3(0.42, 1.21, -0.2), Color(0.2, 0.18, 0.16), "Patch2")
	return root


static func sheep() -> Node3D:
	var root := Node3D.new()
	root.name = "Sheep"
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.66
	sm.radial_segments = 7
	sm.rings = 4
	mi.mesh = sm
	mi.position = Vector3(0, 0.62, 0)
	mi.scale = Vector3(1.25, 1.0, 1.0)
	mi.material_override = _mat(Color(0.88, 0.86, 0.8))
	root.add_child(mi)
	_box(root, Vector3(0.26, 0.24, 0.24), Vector3(0, 0.72, -0.55), Color(0.3, 0.27, 0.24), "Head")
	for lx in [-0.2, 0.2]:
		for lz in [-0.22, 0.22]:
			_box(root, Vector3(0.09, 0.4, 0.09), Vector3(lx, 0.2, lz), Color(0.3, 0.27, 0.24), "Leg")
	return root


## A golden hay bale lying on its side.
static func hay_bale() -> Node3D:
	var root := Node3D.new()
	root.name = "HayBale"
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.radial_segments = 12
	cm.rings = 2
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 0.8
	mi.mesh = cm
	mi.rotation_degrees = Vector3(0, 0, 90)
	mi.position = Vector3(0, 0.5, 0)
	mi.material_override = _mat(Color(0.83, 0.68, 0.3))
	root.add_child(mi)
	return root


## Turret windmill: stone tower, wooden cap, and a Sails node spun by Main.
static func windmill() -> Node3D:
	var root := Node3D.new()
	root.name = "Windmill"
	var tower := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.radial_segments = 12
	tm.rings = 2
	tm.top_radius = 0.55
	tm.bottom_radius = 0.95
	tm.height = 5.6
	tower.mesh = tm
	tower.position = Vector3(0, 2.8, 0)
	tower.material_override = _mat(Color(0.62, 0.58, 0.54))
	root.add_child(tower)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.radial_segments = 12
	cm.rings = 2
	cm.top_radius = 0.0
	cm.bottom_radius = 0.72
	cm.height = 0.9
	cap.mesh = cm
	cap.position = Vector3(0, 5.95, 0)
	cap.material_override = _mat(Color(0.45, 0.3, 0.22))
	root.add_child(cap)
	var sails := Node3D.new()
	sails.name = "Sails"
	sails.position = Vector3(0, 5.3, -0.85)
	root.add_child(sails)
	_box(sails, Vector3(0.16, 0.16, 0.3), Vector3.ZERO, Color(0.3, 0.24, 0.2), "Hub")
	for i in range(4):
		var ang := float(i) * PI * 0.5
		var blade := _box(sails, Vector3(0.22, 2.5, 0.05), Vector3.ZERO,
			Color(0.88, 0.84, 0.74) if i % 2 == 0 else Color(0.55, 0.4, 0.3), "Blade%d" % i)
		blade.rotation.z = ang
		var off := Vector2.RIGHT.rotated(ang) * 1.3
		blade.position = Vector3(off.x, off.y, 0.0)
	return root


## A ploughed field: ONE merged mesh (crop + furrows + rails) so a whole
## field costs a single draw call. Posts are left out on purpose — they live
## in the island-wide fence MultiMesh (see fence_post_transforms).
static func field(w: float, d: float, color: Color) -> Node3D:
	var tmp := Node3D.new()
	tmp.name = "FieldTmp"
	var quad := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, d)
	quad.mesh = pm
	quad.position = Vector3(0, 0.03, 0)
	var qmat := _mat(color, 1.0)
	quad.material_override = qmat
	tmp.add_child(quad)
	# Furrows: thin darker stripes so fields read as ploughed, not painted.
	var stripes := maxi(int(w / 3.0), 2)
	for i in range(stripes):
		var x := -w * 0.5 + (float(i) + 0.5) * (w / stripes)
		_box(tmp, Vector3(w / stripes * 0.42, 0.02, d * 0.96), Vector3(x, 0.045, 0),
			color.darkened(0.18), "Furrow")
	var wood := Color(0.45, 0.34, 0.22)
	var hx := w * 0.5
	var hz := d * 0.5
	_box(tmp, Vector3(w, 0.06, 0.06), Vector3(0, 0.62, -hz), wood, "RailA")
	_box(tmp, Vector3(w, 0.06, 0.06), Vector3(0, 0.62, hz), wood, "RailB")
	_box(tmp, Vector3(0.06, 0.06, d), Vector3(-hx, 0.62, 0), wood, "RailC")
	_box(tmp, Vector3(0.06, 0.06, d), Vector3(hx, 0.62, 0), wood, "RailD")
	var root := Node3D.new()
	root.name = "Field"
	var mi := MeshInstance3D.new()
	mi.mesh = Bake.merge_all([tmp])
	tmp.free()
	# Vertex colours carried the materials through the bake; give the merged
	# mesh its own plain material instead (colours are baked per vertex).
	mi.material_override = vertex_material()
	root.add_child(mi)
	return root


static func vertex_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	return m


## Low-poly source meshes for MultiMesh crowds: one draw call covers every
## copy on the island. Budget-first shapes (a tree is two boxes, ~24 tris)
## because the compat renderer pays per triangle AND per draw call.
static func tree_mesh() -> ArrayMesh:
	var tmp := Node3D.new()
	_box(tmp, Vector3(0.35, 1.6, 0.35), Vector3(0, 0.8, 0), Color.WHITE, "Trunk")
	_box(tmp, Vector3(1.6, 1.5, 1.6), Vector3(0, 2.2, 0), Color.WHITE, "Lower")
	_box(tmp, Vector3(1.1, 1.1, 1.1), Vector3(0, 3.3, 0), Color.WHITE, "Upper")
	var m := Bake.merge_all([tmp])
	tmp.free()
	return m


static func rock_mesh() -> ArrayMesh:
	var tmp := Node3D.new()
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.6
	sm.height = 1.2
	# Chunky facets on purpose: this mesh feeds a MultiMesh of island rocks.
	sm.radial_segments = 7
	sm.rings = 4
	mi.mesh = sm
	mi.scale = Vector3(1.2, 0.6, 1.0)
	mi.position = Vector3(0, 0.3, 0)
	tmp.add_child(mi)
	var m := Bake.merge_all([tmp])
	tmp.free()
	return m


static func flower_mesh() -> ArrayMesh:
	var tmp := Node3D.new()
	_box(tmp, Vector3(0.06, 0.34, 0.06), Vector3(0, 0.17, 0), Color.WHITE, "Stem")
	_box(tmp, Vector3(0.22, 0.16, 0.22), Vector3(0, 0.4, 0), Color.WHITE, "Bloom")
	var m := Bake.merge_all([tmp])
	tmp.free()
	return m


static func lamp_mesh() -> ArrayMesh:
	var tmp := Node3D.new()
	_box(tmp, Vector3(0.1, 2.6, 0.1), Vector3(0, 1.3, 0), Color.WHITE, "Post")
	_box(tmp, Vector3(0.34, 0.4, 0.34), Vector3(0, 2.7, 0), Color.WHITE, "Head")
	var m := Bake.merge_all([tmp])
	tmp.free()
	return m


## A single fence post, base at y=0: the source of the island's fence batch.
static func post_mesh() -> ArrayMesh:
	var tmp := Node3D.new()
	_box(tmp, Vector3(0.1, 0.85, 0.1), Vector3(0, 0.425, 0), Color.WHITE, "Post")
	var m := Bake.merge_all([tmp])
	tmp.free()
	return m


## Every fence post standing around a field rectangle, in world space.
## Pure maths: one MultiMesh can then carry a thousand posts.
static func fence_post_transforms(pos: Vector3, rot_y: float, w: float, d: float, step := 3.0) -> Array:
	var out: Array = []
	var basis := Basis.from_euler(Vector3.UP * rot_y)
	var hx := w * 0.5
	var hz := d * 0.5
	var pts: Array = []
	var x := -hx
	while x <= hx + 0.01:
		pts.append(Vector3(x, 0, -hz))
		pts.append(Vector3(x, 0, hz))
		x += step
	var z := -hz + step
	while z <= hz - step + 0.01:
		pts.append(Vector3(-hx, 0, z))
		pts.append(Vector3(hx, 0, z))
		z += step
	for p in pts:
		out.append(Transform3D(basis, pos + basis * (p as Vector3)))
	return out


## One fluffy cloud cluster: squashed spheres baked into a single mesh so
## twelve clusters cost twelve draw calls, not sixty. Softly self-lit.
static func cloud(rng: RandomNumberGenerator) -> Node3D:
	var tmp := Node3D.new()
	tmp.name = "PuffBatch"
	var puffs := rng.randi_range(3, 6)
	for i in range(puffs):
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 8
		sm.rings = 5
		mi.mesh = sm
		mi.scale = Vector3(rng.randf_range(3.5, 8.0), rng.randf_range(1.4, 2.4), rng.randf_range(2.8, 5.0))
		mi.position = Vector3(rng.randf_range(-6.0, 6.0), rng.randf_range(-0.6, 0.6), rng.randf_range(-3.5, 3.5))
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.98, 0.98, 1.0)
		mi.material_override = m
		tmp.add_child(mi)
	var mesh := Bake.merge_all([tmp])
	tmp.free()
	var root := Node3D.new()
	root.name = "Cloud"
	var cm := MeshInstance3D.new()
	cm.mesh = mesh
	cm.material_override = Bake.baked_material(true)
	root.add_child(cm)
	return root