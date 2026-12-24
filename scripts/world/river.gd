## river.gd — turns a RiverPlan into water, banks and a little girder bridge.
##
## The water ribbon sits just above the grass; the ballast causeway carries
## the line over it while pony trusses flank the train like guard rails of
## steel. Plain boxes and quads, compatibility-renderer friendly.
extends RefCounted
class_name RiverView


const WATER := Color(0.3, 0.52, 0.72)
const BANK := Color(0.62, 0.55, 0.4)
const STONE := Color(0.55, 0.53, 0.5)
const STEEL := Color(0.42, 0.36, 0.3)


static func _mat(color: Color, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = alpha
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


## Builds one river root at the plan's centre. Children are named so tests
## (and curious children) can find Water, Banks and the Bridge.
static func build(plan: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "River"
	var center: Vector3 = plan["center"]
	var axis: Vector3 = plan["axis"]
	var tangent: Vector3 = plan["tangent"]
	var width := float(plan["width"])
	var length := float(plan["length"])
	var bank := float(plan["bank"])
	var span := float(plan["span"])

	# Orientation helper: local -Z follows the given direction.
	var yaw_axis := atan2(-axis.x, -axis.z)
	var yaw_tan := atan2(-tangent.x, -tangent.z)

	# Mud banks first (a touch wider than the water, sunk a hair lower).
	var banks := Node3D.new()
	banks.name = "Banks"
	banks.rotation.y = yaw_axis
	banks.position = center
	root.add_child(banks)
	_box(banks, Vector3(width + bank * 2.0, 0.05, length), Vector3(0, 0.012, 0), BANK, "BankSlab")

	# Water: slightly transparent, gently below the ballast causeway.
	var water := Node3D.new()
	water.name = "Water"
	water.rotation.y = yaw_axis
	water.position = center
	root.add_child(water)
	var wm := _box(water, Vector3(width, 0.05, length), Vector3(0, 0.03, 0), WATER, "Surface")
	var wmat := wm.material_override as StandardMaterial3D
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.albedo_color.a = 0.88
	wmat.roughness = 0.35

	# The bridge itself: runs along the track, straddling everything.
	var bridge := Node3D.new()
	bridge.name = "Bridge"
	bridge.rotation.y = yaw_tan
	bridge.position = center
	root.add_child(bridge)
	for side in [-1.75, 1.75]:
		_box(bridge, Vector3(0.2, 0.24, span), Vector3(side, 0.26, 0), STEEL, "BottomChord")
		_box(bridge, Vector3(0.14, 0.14, span), Vector3(side, 1.2, 0), STEEL, "TopChord")
		var posts := int(span / 3.5)
		for i in range(posts + 1):
			var z := -span * 0.5 + float(i) * (span / float(posts))
			_box(bridge, Vector3(0.14, 1.1, 0.14), Vector3(side, 0.72, z), STEEL, "Post")
		# One diagonal per bay keeps the truss honest.
		for i in range(posts):
			var zc := -span * 0.5 + (float(i) + 0.5) * (span / float(posts))
			var diag := _box(bridge, Vector3(0.1, 0.1, span / float(posts) * 1.25),
				Vector3(side, 0.72, zc), STEEL, "Diagonal")
			diag.rotation.x = (0.42 if i % 2 == 0 else -0.42)
	# Stone abutments anchor both ends on dry land.
	for end in [-1.0, 1.0]:
		_box(bridge, Vector3(4.4, 0.9, 2.4), Vector3(0, 0.35, end * (span * 0.5 + 1.0)), STONE, "Abutment")
	return root