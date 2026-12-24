## cinematic_director.gd — the station-arrival camera brain.
##
## When the train approaches a stop, the director takes over and frames the
## arrival from the side (opposite the platform, so the train reads against
## the platform backdrop). It holds the framing through the result — a good
## stop or a miss alike — then hands back to the player's chosen camera.
##
## Pure logic: Main feeds it the train state each frame and it returns an
## optional override {pos, focus} for ChaseCamera.
extends RefCounted
class_name CinematicDirector


enum State { IDLE, APPROACH, RESULT }

const TRIGGER_DISTANCE := 75.0
const RESULT_HOLD := 2.8
const MISS_HOLD := 2.2

var state := State.IDLE
var loop_length := 700.0

var _target: Dictionary = {}
var _result_t := 0.0
var _hold := RESULT_HOLD


## stations: [{id, s_stop, side, pos, right, zone}]. Returns {} or an override.
func update(train_s: float, train_v: float, dt: float, stations: Array, train_pos: Vector3) -> Dictionary:
	match state:
		State.IDLE:
			var best: Dictionary = {}
			var bd := INF
			for st in stations:
				var dl := LineCurve.wrapped_delta(train_s, float(st.s_stop), loop_length)
				if dl > 0.5 and dl < bd:
					bd = dl
					best = st
			if not best.is_empty() and bd < TRIGGER_DISTANCE and train_v > 0.3:
				state = State.APPROACH
				_target = best
				_result_t = 0.0
			return {}
		State.APPROACH:
			var dl := LineCurve.wrapped_delta(train_s, float(_target.s_stop), loop_length)
			if absf(dl) <= float(_target.zone) + 1.0:
				state = State.RESULT
				_result_t = 0.0
			elif train_v < 0.25 and absf(dl) < 14.0:
				# Parked just short of the stop: still frame the arrival.
				state = State.RESULT
				_result_t = 0.0
			return _frame(train_pos)
		State.RESULT:
			_result_t += dt
			if _result_t >= _hold:
				state = State.IDLE
				_target = {}
				return {}
			return _frame(train_pos)
	return {}


## Main forwards stop events so misses extend/trigger the hold correctly.
func notify_event(ev: Dictionary) -> void:
	if ev == null or _target.is_empty():
		return
	if String(ev.get("station", "")) != String(_target.get("id", "")):
		return
	match state:
		State.APPROACH:
			state = State.RESULT
			_result_t = 0.0
			_hold = MISS_HOLD if String(ev.get("type", "")) == "missed" else RESULT_HOLD
		State.RESULT:
			if String(ev.get("type", "")) == "missed":
				_hold = MISS_HOLD
				_result_t = 0.0


func _frame(train_pos: Vector3) -> Dictionary:
	var side := float(_target.get("side", 1))
	var base: Vector3 = _target.pos
	var right: Vector3 = _target.right
	# Stand opposite the platform so the train silhouettes against it.
	var cam_pos := base - right * side * 10.0 + Vector3.UP * 3.1
	var focus := train_pos + Vector3.UP * 1.3
	return {"pos": cam_pos, "focus": focus}