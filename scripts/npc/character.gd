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


## Zone bookkeeping: tell the machine about approach/departure so its own
## guards decide what to do about it. Driven from Main every frame.
func update_zone(train_pos: Vector3, live: bool, speed: float) -> void:
	var inside := live and train_pos.distance_to(anchor_pos) <= ZONE_RADIUS
	if inside and not _in_zone:
		_in_zone = true
		machine.send("train_near", {"speed": speed})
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
	var path := ModelUtil.resolve_model(model_name)
	if ResourceLoader.exists(path):
		var packed: PackedScene = load(path)
		if packed != null:
			_model = packed.instantiate() as Node3D
			ModelUtil.fit_and_place(_model, 1.7, 0.0, 1)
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
	if _bubble == null:
		return
	if _say_tween != null and _say_tween.is_valid():
		_say_tween.kill()
	_bubble.text = CHATTER[_rng.randi_range(0, CHATTER.size() - 1)]
	_bubble.modulate.a = 0.0
	_bubble.scale = Vector3.ONE * 0.4
	_say_tween = create_tween()
	_say_tween.tween_property(_bubble, "modulate:a", 1.0, 0.18)
	_say_tween.parallel().tween_property(_bubble, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_say_tween.tween_interval(2.2)
	_say_tween.tween_property(_bubble, "modulate:a", 0.0, 0.35)


## Amble along the platform in little hops, then settle back where we started.
func _stroll(_m: FsmMachine, _i: Dictionary) -> void:
	if _model == null:
		return
	var tw := create_tween()
	var sign := 1.0 if _rng.randf() < 0.5 else -1.0
	for step in range(4):
		var target_x := sign * 0.9 if step % 2 == 0 else 0.0
		tw.tween_property(_model, "position:x", target_x, 0.42)
		tw.parallel().tween_property(_model, "position:y", _rest_y + 0.14, 0.21)
		tw.parallel().tween_property(_model, "position:y", _rest_y, 0.21)
		sign = -sign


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


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m