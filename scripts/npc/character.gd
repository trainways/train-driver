## character.gd — a person of the railway, driven entirely by a declarative
## FSM from data/characters.json. The machine decides WHEN things happen
## (states, guards, memory); this node only knows HOW they look on screen:
## small procedural dances, hops, flags — all Tweens, no _process loops.
extends Node3D
class_name Character


const ZONE_RADIUS := 45.0

var char_id := ""
var machine: FsmMachine
var anchor_pos := Vector3.ZERO
var walk_axis := Vector3.ZERO   # platform tangent for real strolling steps
var walk_range := 2.4           # how far along that axis a stroll may roam
var chat_provider: ChatProvider = null

var _model: Node3D = null
var _flag_pivot: Node3D = null
var _flag_mat: StandardMaterial3D = null
var _bubble: Label3D = null
var _say_tween: Tween = null
var _rng := RandomNumberGenerator.new()
var _in_zone := false
var _dance_tween: Tween = null
var _base_y := 0.0
var _rest_y := 0.0
var _home_yaw := 0.0

## Little exchange lines folk trade when they spot a friend nearby.
const CHAT_A := ["hello!", "lovely day!", "good train!", "mind the gap!", "oh! hello!", "sunny ride today"]
const CHAT_B := ["hi there!", "choo choo!", "all aboard!", "wheee!", "nice engine!", "see you next stop!"]

const PALETTE := [
	Color(0.85, 0.45, 0.35), Color(0.35, 0.55, 0.8), Color(0.55, 0.7, 0.4),
	Color(0.8, 0.65, 0.3), Color(0.6, 0.45, 0.7),
]


func setup(def: Dictionary, machine_def: Dictionary, saved: Dictionary, pos: Vector3, yaw: float) -> void:
	char_id = String(def.get("id", "npc"))
	position = pos
	rotation.y = yaw
	_base_y = position.y
	_rng.seed = hash(char_id) + 7
	# The machine: restored memory when we have some, fresh otherwise.
	machine = FsmMachine.restore(char_id, machine_def, saved)
	_register_actions()
	_build_visual(def)
	add_to_group("folk")
	_home_yaw = rotation.y


## Zone bookkeeping: tell the machine about approach/departure so its own
## guards decide what to do about it. Driven from Main every frame.
func update_zone(train_pos: Vector3, live: bool, speed: float) -> void:
	var inside := live and train_pos.distance_to(anchor_pos) <= ZONE_RADIUS
	if inside and not _in_zone:
		_in_zone = true
		# Every arrival is remembered: folk warm up to a familiar driver.
		machine.context["hellos"] = int(machine.context.get("hellos", 0)) + 1
		machine.send("train_near", {"speed": speed, "pos": train_pos})
	elif not inside and _in_zone:
		_in_zone = false
		machine.send("train_gone")


func tick_machine(dt: float) -> void:
	machine.tick(dt)


func save() -> Dictionary:
	return machine.to_save()


## ---- visuals ---------------------------------------------------------------

func _build_visual(def: Dictionary) -> void:
	_build_figure(def)
	if _model != null:
		# Snap feet to the ground: nobody stands knee-deep in ballast. The
		# offset is remembered as the resting pose so every tween below can
		# land back on it instead of erasing the snap.
		var bb := ModelUtil.local_aabb(_model)
		_model.position.y -= bb.position.y
		_rest_y = _model.position.y
		var hat_kind := String(def.get("hat", ""))
		if hat_kind != "":
			add_hat(self, hat_kind, bb.size.y - 0.05, hash(char_id) + 31)
	if bool(def.get("flag", false)):
		_flag_pivot = Node3D.new()
		_flag_pivot.position = Vector3(0.45, 1.1, 0.0)
		_flag_pivot.visible = false
		add_child(_flag_pivot)
		var stick := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.06, 1.1, 0.06)
		stick.mesh = sm
		stick.material_override = _flat(Color(0.3, 0.24, 0.18))
		_flag_pivot.add_child(stick)
		var cloth := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.62, 0.4, 0.05)
		cloth.mesh = cm
		cloth.position = Vector3(0.31, 0.35, 0.0)
		_flag_mat = StandardMaterial3D.new()
		_flag_mat.albedo_color = Color(0.9, 0.75, 0.2)
		cloth.material_override = _flag_mat
		_flag_pivot.add_child(cloth)
	# Thought bubbles: little word-pops above the head (pictures not prose).
	_bubble = Label3D.new()
	_bubble.font_size = 44
	_bubble.pixel_size = 0.014
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.outline_size = 10
	_bubble.modulate = Color(1, 1, 1, 0)
	_bubble.position = Vector3(0, 2.45, 0)
	_bubble.text = ""
	add_child(_bubble)
	anchor_pos = global_position


## The body itself: villagers by default; subclasses (Traveller) swap this
## for their own creature while keeping bubbles and flags.
func _build_figure(_def: Dictionary) -> void:
	var model_name := String(_def.get("model", "npc_villager"))
	if ProxyProps.has(model_name):
		# The scan of a villager weighs more than a million triangles;
		# the toy-twin carries the same charm at a kid-safe budget.
		_model = ProxyProps.build(model_name, hash(char_id))
		add_child(_model)
		return
	var path := ModelUtil.resolve_model(model_name)
	if ResourceLoader.exists(path):
		var packed: PackedScene = load(path)
		if packed != null:
			_model = packed.instantiate() as Node3D
			ModelUtil.fit_and_place(_model, 1.7, 0.0, 1)
			# Kids run smaller: scaling about the foot-pivot keeps them grounded.
			var s := float(_def.get("scale", 1.0))
			if s > 0.05 and s != 1.0:
				_model.scale = Vector3.ONE * s
			ModelUtil.tint(_model, PALETTE[_rng.randi_range(0, PALETTE.size() - 1)])
			ModelUtil.play_idle(_model)
			add_child(_model)


func _register_actions() -> void:
	machine.register_action("look_alive", func(_m: FsmMachine, _i: Dictionary) -> void: _pulse())
	machine.register_action("idle_bounce", func(_m: FsmMachine, _i: Dictionary) -> void: _pulse())
	machine.register_action("hum", func(_m: FsmMachine, _i: Dictionary) -> void: _pulse(1.06))
	machine.register_action("yawn", func(_m: FsmMachine, _i: Dictionary) -> void: _stretch())
	machine.register_action("stand_up", func(_m: FsmMachine, _i: Dictionary) -> void: _hop(0.25))
	machine.register_action("refresh_flag", _refresh_flag)
	machine.register_action("raise_flag", _refresh_flag)
	machine.register_action("lower_flag", _lower_flag)
	machine.register_action("tip_cap", func(_m: FsmMachine, _i: Dictionary) -> void: _hop(0.35))
	machine.register_action("cap_up", func(_m: FsmMachine, _i: Dictionary) -> void: _hop(0.35))
	machine.register_action("slouch", func(_m: FsmMachine, _i: Dictionary) -> void: _slouch())
	machine.register_action("dance", func(_m: FsmMachine, _i: Dictionary) -> void: _dance())
	machine.register_action("dance_stop", func(_m: FsmMachine, _i: Dictionary) -> void: _dance_stop())
	machine.register_action("cheer", func(_m: FsmMachine, _i: Dictionary) -> void: _hop(0.5))
	machine.register_action("celebrate", func(_m: FsmMachine, _i: Dictionary) -> void: _celebrate())
	machine.register_action("calm_down", func(_m: FsmMachine, _i: Dictionary) -> void: _slouch_reset())
	machine.register_action("pick_favourite", _pick_favourite)
	machine.register_action("say", _say)
	machine.register_action("stroll", _stroll)
	machine.register_action("walk", _stroll)
	machine.register_action("look_around", func(_m: FsmMachine, _i: Dictionary) -> void: _look_around())
	machine.register_action("face_train", func(_m: FsmMachine, i: Dictionary) -> void: _face_train(i))
	machine.register_action("chat", _chat)
	machine.register_action("chatter_pop", func(_m: FsmMachine, _i: Dictionary) -> void: _bubble_line(_line({"train_near": true})))
	# Proximity predicate the data uses to decide whether gossip is possible.
	machine.register_guard("has_friend", func(_m: FsmMachine, _i: Dictionary) -> bool:
		return _nearest_friend() != null)


## ---- little moves (all Tweens, settled poses kept tidy) ---------------------

## The resting model pose: foot-snapped and ready to be returned to after
## every hop, dance or stroll. Never Vector3.ZERO — that erases the snap.
func _rest() -> Vector3:
	return Vector3(0.0, _rest_y, 0.0)


func _reset_pose() -> void:
	if _model == null:
		return
	_model.position = _rest()
	_model.rotation = Vector3.ZERO
	_model.scale = Vector3.ONE


func _pulse(amount: float = 1.05) -> void:
	if _model == null:
		return
	var t := create_tween()
	t.tween_property(_model, "scale", Vector3.ONE * amount, 0.18)
	t.tween_property(_model, "scale", Vector3.ONE, 0.22)


func _stretch() -> void:
	if _model == null:
		return
	var t := create_tween()
	t.tween_property(_model, "scale", Vector3(0.96, 1.1, 0.96), 0.5)
	t.tween_property(_model, "scale", Vector3.ONE, 0.5)


func _hop(height: float) -> void:
	if _model == null:
		return
	var t := create_tween()
	t.tween_property(_model, "position", _rest() + Vector3.UP * height, 0.16)
	t.tween_property(_model, "position", _rest(), 0.22)


func _slouch() -> void:
	if _model == null:
		return
	_model.scale = Vector3(1.0, 0.93, 1.0)
	_model.rotation.z = 0.05


func _slouch_reset() -> void:
	_reset_pose()


func _dance() -> void:
	if _model == null:
		return
	_dance_stop()
	_dance_tween = create_tween().set_loops()
	_dance_tween.tween_property(_model, "position", Vector3(0, 0.22, 0), 0.22)
	_dance_tween.tween_property(_model, "position", Vector3.ZERO, 0.22)
	_dance_tween.parallel().tween_property(_model, "rotation:y", 0.35, 0.22)
	_dance_tween.tween_property(_model, "rotation:y", -0.35, 0.44)
	_dance_tween.tween_property(_model, "rotation:y", 0.0, 0.22)


func _dance_stop() -> void:
	if _dance_tween != null and _dance_tween.is_valid():
		_dance_tween.kill()
	_dance_tween = null
	if _model != null:
		_model.rotation = Vector3.ZERO
		_model.position = _rest()


func _celebrate() -> void:
	# Three rotations of the same joy, picked by how many times you've spun
	# the turntable together — variety without a single extra line of UI.
	match int(machine.context.get("spins", 0)) % 3:
		0:
			_hop(0.5)
			if _model != null:
				var t := create_tween()
				t.tween_property(_model, "rotation:y", TAU, 0.6)
				t.tween_callback(func() -> void: _model.rotation.y = 0.0)
		1:
			_dance()
			var t := create_tween()
			t.tween_interval(1.2)
			t.tween_callback(_dance_stop)
		_:
			if _model != null:
				var t := create_tween()
				t.tween_property(_model, "rotation:x", 0.6, 0.3)
				t.tween_property(_model, "rotation:x", 0.0, 0.4)


func _pick_favourite(_m: FsmMachine, _i: Dictionary) -> void:
	var picks := ["bow", "juggle", "cartwheel"]
	machine.context["favourite"] = picks[_rng.randi_range(0, picks.size() - 1)]


## A little thought-pop above the head: words kids can read, never prose.
const CHATTER := ["hello!", "lovely day!", "yum!", "zoom zoom!", "nice engine!", "all aboard!", "hee hee!", "toot toot!"]


func _say(_m: FsmMachine, _i: Dictionary) -> void:
	_bubble_line(CHATTER[_rng.randi_range(0, CHATTER.size() - 1)])


## What this character would say right now: provider first (the LLM seam),
## shipped offline pools as the fallback so the game never goes silent.
func _line(ctx: Dictionary) -> String:
	if chat_provider != null:
		var c := ctx.duplicate()
		c["hellos"] = int(machine.context.get("hellos", 0))
		return chat_provider.line_for("villager", c, _rng)
	if bool(ctx.get("train_near", false)):
		return CHAT_B[_rng.randi_range(0, CHAT_B.size() - 1)]
	if bool(ctx.get("greet", false)):
		return CHAT_A[_rng.randi_range(0, CHAT_A.size() - 1)]
	return CHATTER[_rng.randi_range(0, CHATTER.size() - 1)]


## A little thought-pop with specific words above the head: pictures not prose.
func _bubble_line(line: String) -> void:
	if _bubble == null:
		return
	if _say_tween != null and _say_tween.is_valid():
		_say_tween.kill()
	_bubble.text = line
	_bubble.modulate.a = 0.0
	_bubble.scale = Vector3.ONE * 0.4
	_say_tween = create_tween()
	_say_tween.tween_property(_bubble, "modulate:a", 1.0, 0.18)
	_say_tween.parallel().tween_property(_bubble, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_say_tween.tween_interval(2.2)
	_say_tween.tween_property(_bubble, "modulate:a", 0.0, 0.35)


## Amble along the platform in little hops, then settle back where we started.
func _stroll(_m: FsmMachine, _i: Dictionary) -> void:
	## A genuine little walk: shuffle a few steps along the platform axis with
	## bobbing footfalls, turning to face each step, then turn home again.
	if _model == null:
		return
	var axis := walk_axis
	axis.y = 0.0
	if axis.length_squared() < 0.01:
		axis = Vector3(1, 0, 0)
	axis = axis.normalized()
	var tw := create_tween()
	var dir_sign := 1.0 if _rng.randf() < 0.5 else -1.0
	for step in range(4):
		var target := dir_sign * (walk_range * 0.45) if step % 2 == 0 else 0.0
		var dest := anchor_pos + Vector3(axis.x, 0.0, axis.z) * target
		tw.tween_property(self, "position", dest, 0.4)
		tw.parallel().tween_property(self, "rotation:y", _yaw_facing(axis * dir_sign), 0.25)
		tw.parallel().tween_property(_model, "position:y", _rest_y + 0.07, 0.2)
		tw.parallel().tween_property(_model, "position:y", _rest_y, 0.2)
		dir_sign = -dir_sign
	tw.tween_property(self, "rotation:y", _home_yaw, 0.3)


## Turn on the spot to look at a world position (the passing train, mostly).
func _face_train(info: Dictionary) -> void:
	var tp: Variant = info.get("pos", null)
	if tp == null:
		return
	_turn_to(Vector3(tp.x, 0.0, tp.z) - Vector3(global_position.x, 0.0, global_position.z))
	# Watching a train deserves more than silence: a hello and a hop.
	var t := create_tween()
	t.tween_interval(0.35)
	t.tween_callback(func() -> void: _bubble_line(_line({"train_near": true})))
	t.tween_interval(0.2)
	t.tween_callback(func() -> void: _hop(0.16))


## Two folk close enough to hear each other trade a line apiece.
func _chat(_m: FsmMachine, _i: Dictionary) -> void:
	var friend := _nearest_friend()
	if friend == null:
		_bubble_line(CHAT_A[_rng.randi_range(0, CHAT_A.size() - 1)])
		return
	var away := Vector3(friend.global_position.x, 0.0, friend.global_position.z) \
		- Vector3(global_position.x, 0.0, global_position.z)
	_turn_to(away)
	_bubble_line(_line({"greet": true}))
	_hop(0.12)
	get_tree().create_timer(1.3).timeout.connect(func() -> void:
		if is_instance_valid(friend):
			friend._bubble_line(friend._line({"train_near": true}))
			friend._hop(0.12))


func _nearest_friend() -> Character:
	var best: Character = null
	var best_d := 9.0
	for n in get_tree().get_nodes_in_group("folk"):
		var other := n as Character
		if other == null or other == self or not other.visible or not other.is_inside_tree():
			continue
		var d := global_position.distance_to(other.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best


func _look_around() -> void:
	if _model == null:
		return
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var tw := create_tween()
	tw.tween_property(self, "rotation:y", _home_yaw + side * 0.5, 0.5)
	tw.tween_interval(0.7)
	tw.tween_property(self, "rotation:y", _home_yaw, 0.5)


## Shortest-arc yaw tween toward a horizontal direction vector.
func _turn_to(dir: Vector3) -> void:
	if dir.length_squared() < 0.01:
		return
	var target := _yaw_facing(dir)
	var delta := wrapf(target - rotation.y, -PI, PI)
	var tw := create_tween()
	tw.tween_property(self, "rotation:y", rotation.y + delta, 0.35)


static func _yaw_facing(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


func _refresh_flag(_m: FsmMachine, info: Dictionary) -> void:
	if _flag_pivot == null:
		return
	var payload: Dictionary = info.get("payload", {})
	var aligned := bool(payload.get("aligned", machine.context.get("aligned", false)))
	machine.context["aligned"] = aligned
	_flag_pivot.visible = true
	_flag_pivot.rotation.z = -0.7 if aligned else 0.7
	if _flag_mat != null:
		_flag_mat.albedo_color = Color(0.35, 0.8, 0.45) if aligned else Color(0.9, 0.75, 0.2)


func _lower_flag(_m: FsmMachine, _i: Dictionary) -> void:
	if _flag_pivot != null:
		_flag_pivot.visible = false


## Hats for variety: a beanie, a straw sun-hat or a driver's cap, perched on
## the measured head-top. Shared by Characters and the decorative crowd pool.
static func add_hat(host: Node3D, kind: String, top_y: float, seed_val: int) -> void:
	var pivot := Node3D.new()
	pivot.name = "Hat"
	pivot.position = Vector3(0.0, top_y, 0.0)
	host.add_child(pivot)
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed_val)
	match kind:
		"beanie":
			var pick := [Color(0.75, 0.25, 0.25), Color(0.25, 0.5, 0.6), Color(0.8, 0.65, 0.2)]
			var c: Color = pick[rng.randi_range(0, pick.size() - 1)]
			var dome := MeshInstance3D.new()
			var dm := SphereMesh.new()
			dm.radial_segments = 10
			dm.rings = 6
			dm.radius = 0.2
			dm.height = 0.26
			dome.mesh = dm
			dome.position = Vector3(0, 0.03, 0)
			dome.material_override = _flat(c)
			pivot.add_child(dome)
			var pom := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radial_segments = 10
			pm.rings = 6
			pm.radius = 0.06
			pm.height = 0.12
			pom.mesh = pm
			pom.position = Vector3(0, 0.17, 0)
			pom.material_override = _flat(Color(0.95, 0.93, 0.88))
			pivot.add_child(pom)
		"straw":
			var brim := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.radial_segments = 12
			bm.rings = 2
			bm.top_radius = 0.3
			bm.bottom_radius = 0.32
			bm.height = 0.035
			brim.mesh = bm
			brim.material_override = _flat(Color(0.85, 0.72, 0.4))
			pivot.add_child(brim)
			var crown := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.radial_segments = 12
			cm.rings = 2
			cm.top_radius = 0.16
			cm.bottom_radius = 0.18
			cm.height = 0.16
			crown.mesh = cm
			crown.position = Vector3(0, 0.09, 0)
			crown.material_override = _flat(Color(0.8, 0.66, 0.36))
			pivot.add_child(crown)
		"cap":
			var dome2 := MeshInstance3D.new()
			var dm2 := SphereMesh.new()
			dm2.radial_segments = 10
			dm2.rings = 6
			dm2.radius = 0.19
			dm2.height = 0.2
			dome2.mesh = dm2
			dome2.scale = Vector3(1, 0.62, 1)
			dome2.position = Vector3(0, 0.02, 0)
			dome2.material_override = _flat(Color(0.2, 0.28, 0.45))
			pivot.add_child(dome2)
			var bill := MeshInstance3D.new()
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(0.22, 0.03, 0.18)
			bill.mesh = bm2
			bill.position = Vector3(0, 0.0, -0.2)
			bill.material_override = _flat(Color(0.16, 0.22, 0.36))
			pivot.add_child(bill)
		_:
			pivot.queue_free()


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m