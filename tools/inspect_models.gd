## inspect_models.gd — prints size/orientation facts about every imported model.
##
## Run with:  godot --headless -s tools/inspect_models.gd
## Used to tune fit lengths, rotations and chimney offsets in the data files
## whenever models are added or re-exported.
extends SceneTree


const MODELS := [
	"train_steam/model.glb",
	"pink_diesel/pink_diesel.fbx",
	"carriage_passenger/model.glb",
	"wagon_freight/model.glb",
	"station/jacetown_station.fbx",
	"building_cottage/model.glb",
	"building_shop/model.glb",
	"prop_tree/model.glb",
	"prop_rock/model.glb",
	"prop_flowers/model.glb",
	"prop_lamp/model.glb",
	"npc_villager/model.glb",
]


func _init() -> void:
	for rel in MODELS:
		var path := "res://assets/models/%s" % rel
		if not ResourceLoader.exists(path):
			print("MISSING  %s" % rel)
			continue
		var packed: PackedScene = load(path)
		if packed == null:
			print("UNREADABLE  %s" % rel)
			continue
		var inst := packed.instantiate() as Node3D
		var aabb := ModelUtil.local_aabb(inst)
		var meshes := _count_meshes(inst)
		var ap := ModelUtil.find_animation_player(inst)
		var anims := ""
		if ap != null:
			anims = str(ap.get_animation_list())
		print("%-38s size=(%.2f, %.2f, %.2f) centre=(%.2f, %.2f, %.2f) meshes=%d anims=%s" % [
			rel, aabb.size.x, aabb.size.y, aabb.size.z,
			aabb.position.x + aabb.size.x * 0.5,
			aabb.position.y + aabb.size.y * 0.5,
			aabb.position.z + aabb.size.z * 0.5,
			meshes, anims if anims != "" else "-"
		])
		inst.free()
	quit()


func _count_meshes(node: Node) -> int:
	var n := 0
	if node is MeshInstance3D:
		n += 1
	for child in node.get_children():
		n += _count_meshes(child)
	return n