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


func build(curve_in: LineCurve, bed := true) -> void:
	curve = curve_in
	if curve.pts.size() < 4:
		push_warning("TrackBuilder: curve has no samples")
		return
	if bed:
		_add_ribbon(BALLAST_WIDTH * 0.5, BALLAST_Y, _mat_ballast(), "Ballast")
	_add_ribbon(0.05, RAIL_Y, _mat_rail(), "RailLeft", -RAIL_OFFSET)
	_add_ribbon(0.05, RAIL_Y, _mat_rail(), "RailRight", RAIL_OFFSET)
	_add_sleepers()


## Regional trackbeds: coloured ballast slabs laid over [s0, s1] so the
## line changes character as it crosses the island. Sits a hair above the
## base bed (or stands alone when build(..., false) skipped it).
func add_ballast_regions(regions: Array) -> void:
	for r in regions:
		var col: Array = r.get("color", [0.42, 0.39, 0.35])
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(float(col[0]), float(col[1]), float(col[2]))
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add_ribbon(BALLAST_WIDTH * 0.5, BALLAST_Y + 0.012, m,
			"Bed_%s" % String(r.get("name", "region")), 0.0,
			float(r.get("s0", 0.0)), float(r.get("s1", curve.length)))


func _add_ribbon(half_width: float, y: float, mat: Material, node_name: String, lateral_offset: float = 0.0, s_from: float = -1.0, s_to: float = -1.0) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _ribbon_mesh(half_width, y, lateral_offset, s_from, s_to)
	mi.material_override = mat
	add_child(mi)


## Closed ribbon mesh following the curve. Triangles are wound so the
## geometric normal points up (+Y) regardless of travel direction. The
## winding decision is made ONCE from the first quad and reused — testing
## per-quad flips half the bed face-down on curves, which culls into holes
## (the old "grass showing through the trackbed" triangles).
func _ribbon_mesh(half_width: float, y: float, lateral_offset: float, s_from: float = -1.0, s_to: float = -1.0) -> ArrayMesh:
	var n := curve.pts.size()
	var i0 := 0
	var i1 := n
	var closes_ring := false
	if s_from >= 0.0 or s_to >= 0.0:
		i0 = _sample_index_at(s_from)
		if curve.closed and i0 == 0 and s_to >= curve.length - 1e-3:
			i1 = n
			closes_ring = true
		else:
			i1 = clampi(_sample_index_at(s_to), i0 + 2, n)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(i0, i1):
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
	# One orientation test on the opening quad decides every triangle after.
	# NOTE the fan runs through the DIAGONAL (a,b,d / a,d,c): fanning along
	# the chain edge twists each quad into a bowtie — half its triangles end
	# up face-down and get culled, which is the old sawtooth "grass showing
	# through the trackbed".
	var flip := false
	if verts.size() >= 6:
		var n1 := (verts[1] - verts[0]).cross(verts[3] - verts[0])
		flip = n1.y < 0.0
	for i in range(i0, i1 - 1):
		var a := (i - i0) * 2
		var b := a + 1
		var c := a + 2
		var d := a + 3
		if flip:
			indices.append_array(PackedInt32Array([a, d, b, a, c, d]))
		else:
			indices.append_array(PackedInt32Array([a, b, d, a, d, c]))
	if closes_ring and verts.size() >= 6:
		# Stitch the last sample back to the first so a full-length region
		# has no seam at the curve's start/end junction.
		var a := (n - 1 - i0) * 2
		var b := a + 1
		if flip:
			indices.append_array(PackedInt32Array([a, 1, b, a, 0, 1]))
		else:
			indices.append_array(PackedInt32Array([a, b, 1, a, 1, 0]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Nearest sample index to an arc length (clamped into the ring). A region
## ending at/over the curve length means "close the ring here".
func _sample_index_at(s: float) -> int:
	var n := curve.pts.size()
	if n == 0:
		return 0
	var v := s
	if curve.closed:
		v = fposmod(s, curve.length)
		if s >= curve.length - 1e-3 and v < 1e-3:
			v = curve.length
	else:
		v = clampf(s, 0.0, curve.length)
	var lo := 0
	var hi := n - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if curve.cum[mid] < v:
			lo = mid + 1
		else:
			hi = mid
	return clampi(lo, 0, maxi(n - 1, 0))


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
	# Ribbons hug the ground and are viewed from above only: drawing both
	# faces sidesteps any winding-convention quirks of the compat renderer.
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _mat_rail() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.63, 0.66)
	m.metallic = 0.85
	m.roughness = 0.35
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _mat_sleeper() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.29, 0.21, 0.15)
	m.roughness = 0.95
	return m