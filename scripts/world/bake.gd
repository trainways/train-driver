## bake.gd — fold many tiny prop nodes into ONE vertex-coloured mesh.
##
## A compatibility renderer pays a draw call per mesh, and a countryside
## (fence posts, furrows, cattle, hay, trees) is thousands of them. Static
## scenery therefore gets captured once at build time into a single
## vertex-coloured ArrayMesh with one shared material: one draw call for
## the whole island's dressing. Dynamic things (windmill sails, clouds,
## trains, people) never pass through here.
extends RefCounted
class_name Bake


## Merge every MeshInstance3D under `roots`, baking each one's albedo into
## vertex colours. Nodes named "Sails" are skipped (they turn, later).
static func merge_all(roots: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in roots:
		var rn := r as Node
		if rn is MeshInstance3D:
			_emit(rn as MeshInstance3D, st, Transform3D.IDENTITY)
		_walk(rn, st, Transform3D.IDENTITY)
	return st.commit()


static func _walk(node: Node, st: SurfaceTool, parent_xf: Transform3D) -> void:
	if node == null:
		return
	for ch in node.get_children():
		if not (ch is Node3D):
			continue
		if ch.name == "Sails":
			continue
		var xf := parent_xf * (ch as Node3D).transform
		if ch is MeshInstance3D:
			_emit(ch as MeshInstance3D, st, xf)
		_walk(ch, st, xf)


static func _emit(mi: MeshInstance3D, st: SurfaceTool, xform: Transform3D) -> void:
	var mesh := mi.mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var col := Color.WHITE
	var mat := mi.material_override as StandardMaterial3D
	if mat != null:
		col = mat.albedo_color
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return
	# Some meshes ship no UVs, no normals, even no indices: never let a
	 # missing array poison the whole island bake.
	var norms := PackedVector3Array()
	if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
		norms = arrays[Mesh.ARRAY_NORMAL]
	var uvs := PackedVector2Array()
	if arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
		uvs = arrays[Mesh.ARRAY_TEX_UV]
	var idx := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
		idx = arrays[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array(range(verts.size()))
	var nb := xform.basis
	for t in range(0, idx.size(), 3):
		for k in range(3):
			var vi := idx[t + k]
			if vi < 0 or vi >= verts.size():
				continue
			st.set_color(Color(col.r, col.g, col.b, 1.0))
			if norms.size() > vi:
				var n := nb * norms[vi]
				st.set_normal(n.normalized() if n.length_squared() > 1e-8 else Vector3.UP)
			else:
				st.set_normal(Vector3.UP)
			if uvs.size() > vi:
				st.set_uv(uvs[vi])
			else:
				st.set_uv(Vector2.ZERO)
			st.add_vertex(xform * verts[vi])


## The shared material for baked islands: vertex colour does the talking.
static func baked_material(emissive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	if emissive:
		m.emission_enabled = true
		m.emission = Color(0.9, 0.92, 0.98)
		m.emission_energy_multiplier = 0.35
	return m