## track_builder.gd — derives all rendered track geometry from a LineCurve.
##
## Builds one ballast ribbon, two rail ribbons and a MultiMesh field of
## sleepers. Everything is generated once at startup; nothing per-frame.
## Materials are plain coloured StandardMaterial3Ds (compatibility renderer,
## no textures needed — AGENTS.md performance rules).
extends Node3D
class_name TrackBuilder


const BALLAST_WIDTH := 3.2
const BALLAST_Y := 0.07
const RAIL_OFFSET := 0.72
const RAIL_Y := 0.2
const SLEEPER_EVERY := 1.25

var curve: LineCurve


func build(curve_in: LineCurve) -> void:
	curve = curve_in
	if curve.pts.size() < 4:
		push_warning("TrackBuilder: curve has no samples")
		return
	_add_ribbon(BALLAST_WIDTH * 0.5, BALLAST_Y, _mat_ballast(), "Ballast")
	_add_ribbon(0.05, RAIL_Y, _mat_rail(), "RailLeft", -RAIL_OFFSET)
	_add_ribbon(0.05, RAIL_Y, _mat_rail(), "RailRight", RAIL_OFFSET)
	_add_sleepers()


func _add_ribbon(half_width: float, y: float, mat: Material, node_name: String, lateral_offset: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _ribbon_mesh(half_width, y, lateral_offset)
	mi.material_override = mat
	add_child(mi)


## Closed ribbon mesh following the curve. Triangles are wound so the
## geometric normal points up (+Y) regardless of travel direction.
func _ribbon_mesh(half_width: float, y: float, lateral_offset: float) -> ArrayMesh:
	var n := curve.pts.size()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(n):
		var fr := curve.frame_at(curve.cum[i])
		var centre: Vector3 = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lateral_offset
		centre.y = y
		verts.append(centre - (fr["right"] as Vector3) * half_width)
		verts.append(centre + (fr["right"] as Vector3) * half_width)
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		var u := curve.cum[i] * 0.25
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	for i in range(n):
		var j := (i + 1) % n
		if not curve.closed and j == 0:
			break
		var a := i * 2
		var b := i * 2 + 1
		var c := j * 2
		var d := j * 2 + 1
		# Winding check on the first quad: normal must point up.
		var n1 := (verts[b] - verts[a]).cross(verts[c] - verts[a])
		if n1.y >= 0.0:
			indices.append_array(PackedInt32Array([a, b, c, a, c, d]))
		else:
			indices.append_array(PackedInt32Array([a, c, b, a, d, c]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_sleepers() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(2.3, 0.09, 0.26)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	var count := int(curve.length / SLEEPER_EVERY)
	mm.instance_count = count
	var i := 0
	var s := 0.0
	while i < count:
		var fr := curve.frame_at(s)
		var t := (fr["tangent"] as Vector3).normalized()
		var r := (fr["right"] as Vector3).normalized()
		var origin: Vector3 = (fr["pos"] as Vector3) + Vector3.UP * 0.115
		var xform := Transform3D(Basis(r, Vector3.UP, -t).orthonormalized(), origin)
		mm.set_instance_transform(i, xform)
		i += 1
		s += SLEEPER_EVERY
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Sleepers"
	mmi.multimesh = mm
	mmi.material_override = _mat_sleeper()
	add_child(mmi)


func _mat_ballast() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.39, 0.35)
	m.roughness = 1.0
	return m


func _mat_rail() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.63, 0.66)
	m.metallic = 0.85
	m.roughness = 0.35
	return m


func _mat_sleeper() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.29, 0.21, 0.15)
	m.roughness = 0.95
	return m