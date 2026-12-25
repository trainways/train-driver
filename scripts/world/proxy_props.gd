## proxy_props.gd — stylised low-poly stand-ins for the heavy scans.
##
## The provided library is beautiful photogrammetry: a single cottage scan
## carries two million triangles. A game for small hands on tablet-class
## hardware cannot carry sixty of them, so anything heavier than a few tens
## of thousands of triangles gets a chunky toy-twin here instead — same
## silhouette, same reading distance, a hundredth of the budget. Light
## assets (the diesel & rocket FBX, the Scotsman) keep their real models.
extends RefCounted
class_name ProxyProps


## Names routed to proxies instead of the scanned originals.
const PROXIED := [
	"building_cottage", "building_shop", "building_townhall",
	"npc_villager", "npc_villager2",
	"carriage_passenger", "wagon_freight",
	"prop_bridge", "prop_crane",
]


static func has(short_name: String) -> bool:
	return short_name in PROXIED


## Short catalogue name out of any res://…/name/model.glb path.
static func short_of(path: String) -> String:
	var parts := path.split("/")
	for i in range(parts.size() - 1, 0, -1):
		if parts[i] != "models":
			return parts[i]
	return ""


static func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 10
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


static func build(short_name: String, seed_val := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "Proxy_%s" % short_name
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + hash(short_name)
	match short_name:
		"building_cottage":
			_cottage(root)
		"building_shop":
			_shop(root)
		"building_townhall":
			_townhall(root)
		"npc_villager", "npc_villager2":
			_villager(root, rng)
		"carriage_passenger":
			_carriage(root)
		"wagon_freight":
			_wagon(root)
		"prop_bridge":
			_bridge(root)
		"prop_crane":
			_crane(root)
		_:
			_box(root, Vector3(1, 1, 1), Vector3.UP * 0.5, Color.WHITE)
	return root


# ---- buildings ----------------------------------------------------------------

static func _cottage(root: Node3D) -> void:
	_box(root, Vector3(5.0, 2.6, 4.0), Vector3(0, 1.3, 0), Color(0.92, 0.88, 0.78))
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(5.4, 1.8, 4.4)
	roof.mesh = pm
	roof.position = Vector3(0, 3.5, 0)
	roof.rotation = Vector3(0, 90.0, 0) * PI / 180.0
	roof.material_override = _mat(Color(0.62, 0.3, 0.26))
	root.add_child(roof)
	_box(root, Vector3(0.9, 1.5, 0.1), Vector3(-1.2, 0.75, -2.02), Color(0.42, 0.3, 0.2))
	_box(root, Vector3(0.9, 0.8, 0.1), Vector3(1.2, 1.5, -2.02), Color(0.6, 0.8, 0.9))
	_box(root, Vector3(0.6, 1.2, 0.6), Vector3(1.6, 3.6, 0.8), Color(0.55, 0.4, 0.35))


static func _shop(root: Node3D) -> void:
	_box(root, Vector3(6.0, 3.0, 5.0), Vector3(0, 1.5, 0), Color(0.66, 0.32, 0.28))
	_box(root, Vector3(6.4, 0.4, 5.4), Vector3(0, 3.2, 0), Color(0.5, 0.26, 0.22))
	_box(root, Vector3(5.6, 0.15, 1.6), Vector3(0, 2.4, -3.1), Color(0.2, 0.55, 0.5), Vector3(-0.35, 0, 0))
	_box(root, Vector3(3.4, 0.7, 0.15), Vector3(0, 3.9, -2.55), Color(0.95, 0.85, 0.5))
	_box(root, Vector3(1.2, 1.8, 0.1), Vector3(1.8, 0.9, -2.52), Color(0.35, 0.28, 0.22))


static func _townhall(root: Node3D) -> void:
	_box(root, Vector3(7.0, 3.4, 5.5), Vector3(0, 1.7, 0), Color(0.55, 0.62, 0.7))
	_box(root, Vector3(2.4, 2.4, 2.4), Vector3(0, 4.6, -1.2), Color(0.48, 0.55, 0.64))
	var spire := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 1.7
	cm.height = 1.4
	cm.radial_segments = 4
	spire.mesh = cm
	spire.position = Vector3(0, 6.5, -1.2)
	spire.material_override = _mat(Color(0.35, 0.4, 0.5))
	root.add_child(spire)
	_cyl(root, 0.7, 0.12, Vector3(0, 4.6, -2.45), Color(0.96, 0.95, 0.88), Vector3(PI / 2, 0, 0))
	for cx in [-2.6, -0.9, 0.9, 2.6]:
		_box(root, Vector3(0.35, 2.6, 0.35), Vector3(cx, 1.3, -2.8), Color(0.85, 0.85, 0.8))


# ---- people ------------------------------------------------------------------

static func _ball(parent: Node3D, radius: float, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 10
	sm.rings = 6
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.position = pos
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


static func _villager(root: Node3D, rng: RandomNumberGenerator) -> void:
	# Charming toy person: face on the -Z front (same convention as engines),
	# varied clothes and hair, a little collar so the silhouette reads as a
	# person at a glance instead of a pawn.
	var cloth_pick: Array = [Color(0.35, 0.5, 0.75), Color(0.7, 0.45, 0.3),
		Color(0.45, 0.65, 0.4), Color(0.62, 0.36, 0.55), Color(0.82, 0.62, 0.25)]
	var cloth: Color = cloth_pick[rng.randi_range(0, cloth_pick.size() - 1)]
	var skin: Color = [Color(0.9, 0.75, 0.62), Color(0.78, 0.6, 0.46), Color(0.6, 0.44, 0.32)][rng.randi_range(0, 2)]
	var hair: Color = [Color(0.3, 0.22, 0.16), Color(0.55, 0.36, 0.2), Color(0.2, 0.2, 0.22), Color(0.72, 0.6, 0.35)][rng.randi_range(0, 3)]
	for lx in [-0.13, 0.13]:
		_box(root, Vector3(0.17, 0.55, 0.17), Vector3(lx, 0.27, 0), Color(0.25, 0.24, 0.3))
	_box(root, Vector3(0.46, 0.6, 0.28), Vector3(0, 0.85, 0), cloth)
	_box(root, Vector3(0.5, 0.06, 0.3), Vector3(0, 1.12, 0), cloth.darkened(0.25))  # collar
	_box(root, Vector3(0.12, 0.45, 0.12), Vector3(-0.3, 0.85, 0), cloth, Vector3(0, 0, 0.25))
	_box(root, Vector3(0.12, 0.45, 0.12), Vector3(0.3, 0.85, 0), cloth, Vector3(0, 0, -0.25))
	_ball(root, 0.2, Vector3(0, 1.34, 0), skin)
	# Hair cap sits a little further back so the face stays clear.
	_box(root, Vector3(0.42, 0.15, 0.4), Vector3(0, 1.5, 0.03), hair)
	_box(root, Vector3(0.42, 0.2, 0.12), Vector3(0, 1.4, 0.17), hair)
	# Eyes and a friendly smile.
	for ex in [-0.075, 0.075]:
		_ball(root, 0.05, Vector3(ex, 1.4, -0.175), Color(0.98, 0.98, 0.96))
		_ball(root, 0.026, Vector3(ex, 1.4, -0.212), Color(0.08, 0.08, 0.1))
	_box(root, Vector3(0.1, 0.03, 0.04), Vector3(0, 1.275, -0.19), Color(0.45, 0.2, 0.18))
	# Rosy cheeks.
	for cx in [-0.12, 0.12]:
		_ball(root, 0.035, Vector3(cx, 1.325, -0.16), Color(0.9, 0.55, 0.5))


# ---- rolling stock -------------------------------------------------------------

static func _carriage(root: Node3D) -> void:
	_box(root, Vector3(2.3, 0.3, 5.6), Vector3(0, 0.55, 0), Color(0.25, 0.24, 0.26))
	_box(root, Vector3(2.5, 1.5, 5.4), Vector3(0, 1.45, 0), Color(0.25, 0.5, 0.32))
	_cyl(root, 1.28, 5.4, Vector3(0, 2.2, 0), Color(0.55, 0.57, 0.6), Vector3(PI / 2, 0, 0))
	for wz in [-1.7, 1.7]:
		_box(root, Vector3(1.9, 0.35, 1.1), Vector3(0, 0.3, wz), Color(0.2, 0.2, 0.22))
		for wx in [-0.95, 0.95]:
			_cyl(root, 0.28, 0.12, Vector3(wx, 0.28, wz), Color(0.15, 0.15, 0.17), Vector3(0, 0, PI / 2))
	for wx in [-1.26, 1.26]:
		for wy in [-1.8, -0.6, 0.6, 1.8]:
			_box(root, Vector3(0.06, 0.7, 0.8), Vector3(wx, 1.6, wy), Color(0.7, 0.85, 0.92))


static func _wagon(root: Node3D) -> void:
	_box(root, Vector3(2.3, 0.25, 4.6), Vector3(0, 0.5, 0), Color(0.3, 0.26, 0.22))
	_box(root, Vector3(2.4, 0.9, 0.15), Vector3(0, 1.05, -2.2), Color(0.55, 0.4, 0.26))
	_box(root, Vector3(2.4, 0.9, 0.15), Vector3(0, 1.05, 2.2), Color(0.55, 0.4, 0.26))
	_box(root, Vector3(0.15, 0.9, 4.4), Vector3(-1.15, 1.05, 0), Color(0.55, 0.4, 0.26))
	_box(root, Vector3(0.15, 0.9, 4.4), Vector3(1.15, 1.05, 0), Color(0.55, 0.4, 0.26))
	for wz in [-1.5, 1.5]:
		_box(root, Vector3(1.8, 0.3, 0.9), Vector3(0, 0.28, wz), Color(0.2, 0.2, 0.22))
		for wx in [-0.9, 0.9]:
			_cyl(root, 0.26, 0.12, Vector3(wx, 0.26, wz), Color(0.15, 0.15, 0.17), Vector3(0, 0, PI / 2))
	_box(root, Vector3(0.9, 0.8, 0.9), Vector3(-0.4, 1.05, -0.8), Color(0.7, 0.52, 0.32))
	_box(root, Vector3(0.9, 0.8, 0.9), Vector3(0.5, 1.05, 0.6), Color(0.62, 0.46, 0.3))


# ---- landmarks ------------------------------------------------------------------

static func _bridge(root: Node3D) -> void:
	for pz in [-4.5, 4.5]:
		_box(root, Vector3(3.4, 2.2, 1.6), Vector3(0, 1.1, pz), Color(0.6, 0.58, 0.55))
	_box(root, Vector3(3.0, 0.4, 12.0), Vector3(0, 2.4, 0), Color(0.5, 0.5, 0.52))
	for i in range(5):
		var t := -4.0 + float(i) * 2.0
		_box(root, Vector3(3.0, 0.3, 0.3), Vector3(0, 1.9 - absf(t) * 0.12, t), Color(0.42, 0.42, 0.46), Vector3(t * 0.06, 0, 0))
	for rz in [-5.6, -3.4, -1.2, 1.0, 3.2, 5.4]:
		_box(root, Vector3(0.12, 0.8, 0.12), Vector3(-1.4, 2.9, rz), Color(0.35, 0.3, 0.26))
		_box(root, Vector3(0.12, 0.8, 0.12), Vector3(1.4, 2.9, rz), Color(0.35, 0.3, 0.26))
	_box(root, Vector3(0.1, 0.1, 11.4), Vector3(-1.4, 3.3, 0), Color(0.35, 0.3, 0.26))
	_box(root, Vector3(0.1, 0.1, 11.4), Vector3(1.4, 3.3, 0), Color(0.35, 0.3, 0.26))


static func _crane(root: Node3D) -> void:
	_box(root, Vector3(2.2, 0.7, 2.2), Vector3(0, 0.35, 0), Color(0.35, 0.35, 0.38))
	_box(root, Vector3(0.8, 5.2, 0.8), Vector3(0, 3.2, 0), Color(0.9, 0.72, 0.15))
	_box(root, Vector3(0.5, 0.5, 5.6), Vector3(0, 5.6, -2.2), Color(0.9, 0.72, 0.15), Vector3(-0.28, 0, 0))
	_box(root, Vector3(0.9, 0.9, 1.0), Vector3(0, 5.3, 1.0), Color(0.4, 0.4, 0.42))
	_box(root, Vector3(0.06, 2.6, 0.06), Vector3(0, 4.3, -4.6), Color(0.2, 0.2, 0.22))
	_box(root, Vector3(0.35, 0.35, 0.35), Vector3(0, 2.9, -4.6), Color(0.25, 0.25, 0.27))