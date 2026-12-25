## traveller.gd — named characters who wait at a platform and RIDE your
## train to somewhere else. Pip the parrot wants the southbound express;
## the puppy is lost in Bramley Woods. Their whole life is a declarative
## FSM in data/characters.json; this node only knows how a bird sits on a
## funnel and how a dog hops off onto a platform.
extends Character
class_name Traveller


var train_head: Node3D = null
var aboard := false
var home_id := ""
var dest_id := ""
var kind := "parrot"
## Set by Main: called with a coin amount when a transition files "reward".
var reward_cb: Callable
## Set by Main: (station_id) -> {pos, yaw} for settling a traveller down.
var place_resolver: Callable

const PERCH_OFF := Vector3(0.0, 1.76, -1.95)   # smokebox crown: clear sky above the face
const PUPPY_OFF := Vector3(0.72, 0.45, -1.2)  # footplate, right of the buffers
const TRAVEL_CHATTER := ["pip pip!", "woof!", "♪", "hello!", "look at me!", "toot toot!"]


func setup_traveller(def: Dictionary, machine_def: Dictionary, saved: Dictionary, pos: Vector3, yaw: float, head: Node3D) -> void:
	train_head = head
	kind = String(def.get("kind", "parrot"))
	home_id = String((def.get("place", {}) as Dictionary).get("station", ""))
	dest_id = String(def.get("dest", ""))
	setup(def, machine_def, saved, pos, yaw)


## Creatures instead of villagers: same bubble/flag machinery, new body.
func _build_figure(def: Dictionary) -> void:
	match String(def.get("kind", "parrot")):
		"puppy":
			_model = _build_puppy()
		_:
			_model = _build_parrot()
	if _model != null:
		add_child(_model)


func _register_actions() -> void:
	super()
	machine.register_action("board", _board)
	machine.register_action("alight", _alight)
	machine.register_action("perk", _perk)
	machine.register_action("salute", _salute)
	machine.register_action("reward", _reward)


## Hop onto the moving train and settle on the funnel / footplate.
func _board(_m: FsmMachine, _i: Dictionary) -> void:
	if aboard or train_head == null or _model == null:
		return
	aboard = true
	_model.reparent(train_head, true)
	_model.position = PUPPY_OFF if kind == "puppy" else PERCH_OFF
	_model.rotation = Vector3.ZERO
	_hop(0.3)
	print("[traveller] %s boarded" % char_id)


## Step back down onto the platform — at the journey's end, in town. With a
## proper leap off the footplate, because arriving deserves ceremony.
func _alight(_m: FsmMachine, _i: Dictionary) -> void:
	if not aboard:
		return
	aboard = false
	var from := _model.position if _model != null else Vector3.ZERO
	_model.reparent(get_parent(), true)
	_model.position = from
	_model.rotation = Vector3.ZERO
	# Deliveries finish at the destination platform, not the home roost.
	if place_resolver.is_valid() and dest_id != "":
		var spot: Dictionary = place_resolver.call(dest_id)
		if not spot.is_empty():
			position = spot.get("pos", position)
			rotation.y = float(spot.get("yaw", rotation.y))
	if _model == null:
		return
	var rest := _rest()
	var tw := create_tween()
	tw.tween_property(_model, "position", from + Vector3.UP * 0.65, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_model, "rotation:y", TAU, 0.45)
	tw.tween_property(_model, "position", rest, 0.34).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		_model.rotation.y = 0.0
		_bubble_line("woof!!" if kind == "puppy" else "pip pip!"))
	print("[traveller] %s leapt off at the journey's end" % char_id)


func _perk(_m: FsmMachine, _i: Dictionary) -> void:
	_bubble_line(TRAVEL_CHATTER[_rng.randi_range(0, TRAVEL_CHATTER.size() - 1)])


func _salute(_m: FsmMachine, _i: Dictionary) -> void:
	_hop(0.45)
	_bubble_line("thank you!")


func _reward(_m: FsmMachine, _i: Dictionary) -> void:
	if reward_cb.is_valid():
		reward_cb.call(int(machine.context.get("bonus", 10)))


func _bubble_line(line: String) -> void:
	if _bubble == null:
		return
	_bubble.text = line
	_bubble.modulate.a = 0.0
	_bubble.scale = Vector3.ONE * 0.4
	var tw := create_tween()
	tw.tween_property(_bubble, "modulate:a", 1.0, 0.15)
	tw.parallel().tween_property(_bubble, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.8)
	tw.tween_property(_bubble, "modulate:a", 0.0, 0.3)


static func _tmat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.7
	return m


static func _part(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, name: String, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = _tmat(color)
	mi.name = name
	parent.add_child(mi)


## A little green-and-red parrot with a proud tail.
static func _build_parrot() -> Node3D:
	var root := Node3D.new()
	root.name = "Parrot"
	var green := Color(0.25, 0.65, 0.35)
	var red := Color(0.85, 0.25, 0.25)
	var gold := Color(0.95, 0.75, 0.2)
	var body_mesh := SphereMesh.new()
	body_mesh.radial_segments = 10
	body_mesh.rings = 6
	body_mesh.radius = 0.16
	body_mesh.height = 0.32
	_part(root, body_mesh, Vector3(0, 0.16, 0), green, "Body")
	var head_mesh := SphereMesh.new()
	head_mesh.radial_segments = 10
	head_mesh.rings = 6
	head_mesh.radius = 0.1
	head_mesh.height = 0.2
	_part(root, head_mesh, Vector3(0, 0.34, -0.06), red, "Head")
	var beak := CylinderMesh.new()
	beak.radial_segments = 12
	beak.rings = 2
	beak.top_radius = 0.0
	beak.bottom_radius = 0.05
	beak.height = 0.12
	_part(root, beak, Vector3(0, 0.33, -0.17), gold, "Beak", Vector3(-PI / 2.0, 0, 0))
	var tail := BoxMesh.new()
	tail.size = Vector3(0.06, 0.05, 0.3)
	_part(root, tail, Vector3(0, 0.18, 0.18), green, "Tail", Vector3(0.35, 0, 0))
	for sx in [-0.14, 0.14]:
		var wing := BoxMesh.new()
		wing.size = Vector3(0.04, 0.16, 0.2)
		_part(root, wing, Vector3(sx, 0.18, 0.0), red, "Wing")
	return root


## A small tan puppy with floppy ears and an optimistic tail.
static func _build_puppy() -> Node3D:
	var root := Node3D.new()
	root.name = "Puppy"
	var tan := Color(0.75, 0.55, 0.35)
	var dark := Color(0.45, 0.3, 0.18)
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.28, 0.22, 0.42)
	_part(root, body_mesh, Vector3(0, 0.14, 0), tan, "Body")
	var head_mesh := SphereMesh.new()
	head_mesh.radial_segments = 10
	head_mesh.rings = 6
	head_mesh.radius = 0.13
	head_mesh.height = 0.26
	_part(root, head_mesh, Vector3(0, 0.32, -0.22), tan, "Head")
	for sx in [-0.1, 0.1]:
		var ear := BoxMesh.new()
		ear.size = Vector3(0.06, 0.14, 0.05)
		_part(root, ear, Vector3(sx, 0.38, -0.2), dark, "Ear", Vector3(0.2, 0, sx * 2.0))
	var snout := BoxMesh.new()
	snout.size = Vector3(0.1, 0.08, 0.1)
	_part(root, snout, Vector3(0, 0.28, -0.34), dark, "Snout")
	var tail := BoxMesh.new()
	tail.size = Vector3(0.05, 0.05, 0.18)
	_part(root, tail, Vector3(0, 0.24, 0.24), tan, "Tail", Vector3(-0.6, 0, 0))
	for lx in [-0.1, 0.1]:
		for lz in [-0.14, 0.14]:
			var leg := BoxMesh.new()
			leg.size = Vector3(0.07, 0.12, 0.07)
			_part(root, leg, Vector3(lx, 0.05, lz), dark, "Leg")
	return root