## fsm_machine.gd — declarative finite-state machines, XState-inspired.
##
## A machine is plain data (see data/characters.json): states, transitions
## keyed by event, guards, actions, assign/bump context updates, nested
## child regions (events bubble up like XState) and "after" timers. This
## class is the interpreter: pure logic, no scene tree, headless-testable.
##
## Behaviour lives in the JSON; screens and world objects only register
## named actions/guards and listen for `changed`. Thousands of NPCs can
## run machines without a line of per-character code.
extends RefCounted
class_name FsmMachine


## Emitted after every successful transition: (state path, event name).
signal changed(path: Array, event: String)

var machine_id := ""
## Current state as a path of ids, root first: ["on_duty", "watching"].
var path: Array = []
## Machine context: persistent memory (moods, counters, favours...).
var context := {}

var _def := {}
var _in_state_t := 0.0
var _after_fired := {}
var _guards := {}     # custom guard name -> Callable(machine, ctx) -> bool
var _actions := {}    # action name -> Callable(machine, info) -> void
var _trace: Array = []  # test/debug hook: ordered action names run
## Payload of the most recent send(), handed to action handlers so world
## reactions can read what the player actually did.
var _last_payload := {}


static func build(id: String, def: Dictionary) -> FsmMachine:
	var m := FsmMachine.new()
	m.machine_id = id
	m._def = def
	m.context = def.get("context", {}).duplicate(true)
	return m


## Enter the configured initial state (running entry actions outward-in).
func start() -> void:
	path = _resolve_initial(String(_def.get("initial", "")))
	var defs := _active_defs()
	for i in range(defs.size()):
		_run_actions(defs[i], "entry", "")
	_in_state_t = 0.0
	_after_fired.clear()


## Feed an event. Returns true when a transition fired. Events are offered
## to the deepest state first and bubble up through ancestors (XState).
func send(event: String, payload: Dictionary = {}) -> bool:
	_last_payload = payload
	var merged := _merged_ctx(payload)
	var defs := _active_defs()
	for i in range(defs.size() - 1, -1, -1):
		var table: Dictionary = defs[i].get("on", {})
		if not table.has(event):
			continue
		var tr: Dictionary = table[event]
		if not _eval_guard(tr.get("guard", null), merged):
			continue
		return _fire(tr, event, merged)
	return false


## Drives "after" timers in the current state. Call once per frame.
func tick(dt: float) -> void:
	_in_state_t += dt
	var defs := _active_defs()
	if defs.is_empty():
		return
	var leaf: Dictionary = defs[defs.size() - 1]
	var afters: Array = leaf.get("after", [])
	for i in range(afters.size()):
		if _after_fired.has(i):
			continue
		var a: Dictionary = afters[i]
		if _in_state_t >= float(a.get("in", 0.0)):
			_after_fired[i] = true
			if _eval_guard(a.get("guard", null), _merged_ctx({})):
				_fire(a, "$after", _merged_ctx({}))
			return


func register_guard(name: String, cb: Callable) -> void:
	_guards[name] = cb


func register_action(name: String, cb: Callable) -> void:
	_actions[name] = cb


## Leaf state id of the current path ("").
func current_id() -> String:
	return String(path[path.size() - 1]) if not path.is_empty() else ""


## Snapshot for saving: where the machine stands and what it remembers.
func to_save() -> Dictionary:
	return {"id": machine_id, "path": path.duplicate(), "context": context.duplicate(true)}


## Rebuild from a save; falls back to a fresh start when the save is stale
## (machine reauthoring must never crash a running game).
static func restore(id: String, def: Dictionary, save: Dictionary) -> FsmMachine:
	var m := FsmMachine.build(id, def)
	if save.is_empty():
		m.start()
		return m
	var saved_path: Array = save.get("path", [])
	if _path_valid(def, saved_path):
		m.path = saved_path
		m.context = save.get("context", m.context).duplicate(true)
	else:
		m.start()
	return m


# ------------------------------------------------------------------ internals

## Definitions from the root state down to the leaf, in order.
func _active_defs() -> Array:
	var out: Array = []
	var level: Dictionary = _def.get("states", {})
	for sid in path:
		if not level.has(sid):
			break
		out.append(level[sid])
		level = level[sid].get("states", {})
	return out


func _resolve_initial(top: String) -> Array:
	var p := [top]
	var level: Dictionary = _def.get("states", {})
	while level.has(top):
		var children: Dictionary = level[top].get("states", {})
		if children.is_empty():
			return p
		var child_top := String(level[top].get("initial", ""))
		if child_top == "" or not children.has(child_top):
			child_top = String(children.keys()[0])
		p.append(child_top)
		top = child_top
		level = children
	push_warning("FsmMachine %s: missing state %s" % [machine_id, top])
	return []


## Exit innermost-first down to the common ancestor, apply memory updates
## and transition actions, then enter the new branch outward-in — the
## XState ordering that makes nested regions behave.
func _fire(tr: Dictionary, event: String, merged: Dictionary) -> bool:
	var target_path := _resolve_target(String(tr.get("target", "")))
	if target_path.is_empty():
		return false
	var old_defs := _active_defs()
	var cut := _common_prefix_len(path, target_path)
	for i in range(path.size() - 1, cut - 1, -1):
		_run_actions(old_defs[i], "exit", event)
	_apply_memory(tr)
	_run_actions(tr, "actions", event)
	path = target_path
	var new_defs := _active_defs()
	for i in range(cut, new_defs.size()):
		_run_actions(new_defs[i], "entry", event)
	_in_state_t = 0.0
	_after_fired.clear()
	changed.emit(path.duplicate(), event)
	return true


## Resolve a transition target: sibling of the current leaf first (XState
## relative semantics), falling back to a machine-root path. Dotted targets
## descend; unset child initials are auto-entered.
func _resolve_target(target: String) -> Array:
	if target == "":
		return []
	var parts := target.split(".")
	var leaf_parent := path.slice(0, maxi(path.size() - 1, 0))
	var r := _resolve_from(leaf_parent, _parent_level(), parts)
	if r.is_empty():
		r = _resolve_from([], _def.get("states", {}), parts)
	if r.is_empty():
		push_warning("FsmMachine %s: bad target %s" % [machine_id, target])
	return r


func _parent_level() -> Dictionary:
	var level: Dictionary = _def.get("states", {})
	for sid in path.slice(0, maxi(path.size() - 1, 0)):
		if not level.has(String(sid)):
			break
		level = level[String(sid)].get("states", {})
	return level


func _resolve_from(base_prefix: Array, level: Dictionary, parts: Array) -> Array:
	var p := base_prefix.duplicate()
	var cur_def: Dictionary = {}
	for part in parts:
		if not level.has(part):
			return []
		cur_def = level[part]
		p.append(part)
		level = cur_def.get("states", {})
	# Auto-enter any unset child initials below the target (bounded descent).
	for _depth in range(8):
		var children: Dictionary = cur_def.get("states", {})
		if children.is_empty():
			return p
		var child := String(cur_def.get("initial", ""))
		if child == "" or not children.has(child):
			child = String(children.keys()[0])
		p.append(child)
		cur_def = children[child]
	return p


func _active_defs_for(p: Array) -> Array:
	var out: Array = []
	var level: Dictionary = _def.get("states", {})
	for sid in p:
		if not level.has(sid):
			break
		out.append(level[sid])
		level = level[sid].get("states", {})
	return out


static func _common_prefix_len(a: Array, b: Array) -> int:
	var n := mini(a.size(), b.size())
	var i := 0
	while i < n and a[i] == b[i]:
		i += 1
	return i


func _apply_memory(tr: Dictionary) -> void:
	var assign: Dictionary = tr.get("assign", {})
	for k in assign:
		context[k] = _literal(assign[k], _merged_ctx({}))
	var bump: Dictionary = tr.get("bump", {})
	for k in bump:
		context[k] = float(context.get(k, 0)) + float(_literal(bump[k], _merged_ctx({})))


func _eval_guard(g: Variant, merged: Dictionary) -> bool:
	if g == null:
		return true
	if g is String:
		var cb: Variant = _guards.get(g)
		return bool((cb as Callable).call(self, merged)) if cb is Callable and (cb as Callable).is_valid() else true
	if g is Dictionary:
		var op := String(g.get("op", ""))
		match op:
			"":
				var named: Variant = _guards.get(String(g.get("guard", "")))
				return bool((named as Callable).call(self, merged)) if named is Callable and (named as Callable).is_valid() else true
			"eq":
				return _val(g.get("a"), merged) == _val(g.get("b"), merged)
			"ne":
				return _val(g.get("a"), merged) != _val(g.get("b"), merged)
			"lt":
				return float(_val(g.get("a"), merged)) < float(_val(g.get("b"), merged))
			"lte":
				return float(_val(g.get("a"), merged)) <= float(_val(g.get("b"), merged))
			"gt":
				return float(_val(g.get("a"), merged)) > float(_val(g.get("b"), merged))
			"gte":
				return float(_val(g.get("a"), merged)) >= float(_val(g.get("b"), merged))
			"has":
				return merged.has(String(g.get("a", "")))
			"not":
				return not _eval_guard(g.get("x", null), merged)
			"and":
				for sub in g.get("xs", []):
					if not _eval_guard(sub, merged):
						return false
				return true
			"or":
				for sub2 in g.get("xs", []):
					if _eval_guard(sub2, merged):
						return true
				return false
	return true


## Values are literals unless they are bare names looked up in the merged
## context (payload wins over persistent memory for this one decision).
func _val(v: Variant, merged: Dictionary) -> Variant:
	if v is String and not (v as String).begins_with("'"):
		var key := (v as String).trim_prefix("'")
		return merged.get(key, v)
	return _literal(v, merged)


func _literal(v: Variant, merged: Dictionary) -> Variant:
	if v is String and not (v as String).begins_with("'"):
		return merged.get(v, v)
	if v is String:
		return (v as String).trim_prefix("'")
	return v


func _merged_ctx(payload: Dictionary) -> Dictionary:
	var out := context.duplicate(true)
	out.merge(payload, true)
	return out


func _run_actions(spec: Variant, key: String, event: String) -> void:
	var list: Array = []
	if spec is Dictionary:
		list = spec.get(key, [])
	elif spec is Array:
		list = spec
	for a in list:
		var name := ""
		if a is String:
			name = a
		elif a is Dictionary:
			name = String(a.get("do", ""))
		if name == "":
			continue
		_trace.append(name)
		var cb: Variant = _actions.get(name)
		if cb is Callable and (cb as Callable).is_valid():
			(cb as Callable).call(self, {"event": event, "machine": self, "payload": _last_payload})


static func _path_valid(def: Dictionary, p: Array) -> bool:
	if p.is_empty():
		return false
	var level: Dictionary = def.get("states", {})
	for sid in p:
		if not level.has(String(sid)):
			return false
		level = level[sid].get("states", {})
	return true


## Ordered list of action names executed since the last clear (tests).
func trace() -> Array:
	return _trace.duplicate()


func clear_trace() -> void:
	_trace.clear()