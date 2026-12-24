## model_util.gd — helpers for instantiating and normalising imported models.
##
## The imported assets vary wildly in native scale and pivot: some Meshy GLBs
## are tiny, some FBX carry baked transforms (trainworld notes a "baked 100x
## scale" on several). Rather than hardcoding fragile scale factors, scenes
## are measured and uniformly scaled to a target world size, then re-centred
## so the model's horizontal centre sits at the origin and its base at y=0.
##
## Conventions (shared with Little Railway Worlds):
##   - forward is -Z
##   - a "unit" node rides at rail-top height; models are ground-aligned so
##     their lowest point sits at y=0 in unit space.
extends RefCounted
class_name ModelUtil


## Resolve a short model name ("prop_tree", "scotsman", "train") to its file:
## most Meshy exports are model.glb, some scanned FBX keep their own names.
static func resolve_model(short_name: String) -> String:
	match short_name:
		"scotsman":
			return "res://assets/models/scotsman/scotsman.fbx"
		"train":
			return "res://assets/models/train/train.fbx"
		"purple_rocket":
			return "res://assets/models/purple_rocket/purple_rocket.fbx"
		_:
			return "res://assets/models/%s/model.glb" % short_name


## Combined AABB of every MeshInstance3D under `root`, in root-parent space.
## Includes `root`'s own transform. Works without the node being in the
## tree. Subtrees whose name starts with `skip_prefix` are ignored (used to
## keep cartoon faces out of size measurements).
static func local_aabb(root: Node, skip_prefix: String = "") -> AABB:
	var acc := _Accumulator.new()
	_accumulate(root, root.transform if root is Node3D else Transform3D(), acc, skip_prefix)
	if acc.empty:
		return AABB()
	return AABB(acc.mn, acc.mx - acc.mn)


static func _accumulate(node: Node, xform: Transform3D, acc: _Accumulator, skip_prefix: String = "") -> void:
	if skip_prefix != "" and String(node.name).begins_with(skip_prefix):
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var t := xform * mi.transform
			var a := mi.get_aabb()
			for i in range(8):
				var c := t * Vector3(
					a.position.x + a.size.x * float(i & 1),
					a.position.y + a.size.y * float((i >> 1) & 1),
					a.position.z + a.size.z * float((i >> 2) & 1)
				)
				acc.grow(c)
	for child in node.get_children():
		_accumulate(child, xform * (child.transform if child is Node3D else Transform3D()), acc, skip_prefix)


## Scale + orient + re-centre a freshly instantiated model scene.
##
## `inst` must be a fresh PackedScene.instantiate() (identity transform).
## Applies rotation.y, uniform scale so the chosen extent equals
## `target_extent` (when > 0), centres x/z at the origin and drops the base
## to y=0. Returns the applied uniform scale factor.
##
## `axis`: -1 = longest horizontal extent (vehicles, buildings),
##          0 = X, 1 = Y (height-fit props like trees/lamps), 2 = Z.
static func fit_and_place(inst: Node3D, target_extent: float, rot_y: float = 0.0, axis: int = -1) -> float:
	assert(inst.transform == Transform3D(), "fit_and_place expects a fresh instance")
	_strip_skins(inst)
	_disable_culling(inst)
	inst.rotation.y = rot_y
	var aabb := local_aabb(inst)
	if aabb.size == Vector3.ZERO:
		return 1.0
	var extent: float
	match axis:
		0:
			extent = aabb.size.x
		1:
			extent = aabb.size.y
		2:
			extent = aabb.size.z
		_:
			# Longest horizontal extent (models may face X or Z).
			extent = maxf(aabb.size.x, aabb.size.z)
	var scale_factor := 1.0
	if target_extent > 0.0 and extent > 1e-5:
		scale_factor = target_extent / extent
	inst.scale = Vector3.ONE * scale_factor
	# Re-measure analytically: uniform scale about the (still) origin.
	aabb = AABB(aabb.position * scale_factor, aabb.size * scale_factor)
	# Centre horizontally, drop to the ground.
	inst.position = Vector3(
		-(aabb.position.x + aabb.size.x * 0.5),
		-aabb.position.y,
		-(aabb.position.z + aabb.size.z * 0.5)
	)
	return scale_factor


## Some FBX exports arrive with Armature/Skin whose bones carry baked-in
## scales; the skinned render geometry then lands somewhere else entirely
## even though the mesh's own AABB reads fine. We need no skeletal animation
## for the toy look, so skins are stripped and meshes draw in bind pose.
static func _strip_skins(inst: Node) -> void:
	if inst is MeshInstance3D:
		var mi := inst as MeshInstance3D
		if mi.skin != null:
			print("DBG stripped skin on ", mi.name)
			mi.skin = null
	for child in inst.get_children():
		_strip_skins(child)


## Some exported meshes carry inverted normals or corrupted baked vertex
## colours (a known export quirk of some of these FBX files: vertex colour
## multiplied into albedo blanks the fragments). These are chunky toy-style
## assets with no real vertex-colour art, so the prepare pass disables both
## culling and vertex-colour albedo — reliably visible for negligible cost.
static func _disable_culling(inst: Node) -> void:
	if inst is MeshInstance3D:
		var mi := inst as MeshInstance3D
		if mi.mesh != null:
			for i in range(mi.mesh.get_surface_count()):
				var m := mi.mesh.surface_get_material(i)
				if m is BaseMaterial3D:
					var b := m as BaseMaterial3D
					b.cull_mode = BaseMaterial3D.CULL_DISABLED
					b.vertex_color_use_as_albedo = false
	for child in inst.get_children():
		_disable_culling(child)


## Find the first AnimationPlayer under `inst` (if any).
static func find_animation_player(inst: Node) -> AnimationPlayer:
	if inst is AnimationPlayer:
		return inst as AnimationPlayer
	for child in inst.get_children():
		var found := find_animation_player(child)
		if found != null:
			return found
	return null


## Play the first suitable idle-ish animation, if the model has one.
static func play_idle(inst: Node) -> void:
	var ap := find_animation_player(inst)
	if ap == null:
		return
	for anim in ap.get_animation_list():
		if anim.containsn("idle") or anim.containsn("stand"):
			ap.play(anim)
			return
	var list := ap.get_animation_list()
	if list.size() > 0:
		ap.play(list[0])


## Tint every surface of `inst` with `color` (multiplied over the source
## albedo colour, textures preserved). Materials are duplicated once each so
## the source scene resources are never modified.
static func tint(inst: Node, color: Color) -> void:
	if color == Color.WHITE:
		return
	var cache := {}
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name).begins_with("Face"):
			continue  # faces keep their own colours
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			for i in range(mi.mesh.get_surface_count()):
				var src: Material = mi.mesh.surface_get_material(i)
				if src == null:
					continue
				var key := src.get_instance_id()
				if not cache.has(key):
					if src is BaseMaterial3D:
						var dupe := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
						dupe.albedo_color = dupe.albedo_color * color
						cache[key] = dupe
					else:
						cache[key] = src
				var mat: Material = cache[key]
				if mat is BaseMaterial3D:
					mi.set_surface_override_material(i, mat)
		for child in n.get_children():
			stack.push_back(child)


class _Accumulator:
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	var empty := true

	func grow(p: Vector3) -> void:
		empty = false
		mn = mn.min(p)
		mx = mx.max(p)