## cinematic_director.gd — the station-arrival camera brain.
##
## As the train closes on a stop, the camera takes over and sits AHEAD of
## the train on the track, facing back at it: the engine comes towards the
## viewer while the camera dollies backwards with it, easing in until the
## stop. The framing then holds through the result — success or miss — and
## hands back to the player's chosen camera.
##
## Pure logic: Main feeds it train state each frame; it returns an optional
## override {pos, focus} for ChaseCamera.
extends RefCounted
class_name CinematicDirector


enum State { IDLE, APPROACH, RESULT }

const TRIGGER_DISTANCE := 80.0
const FAR_DIST := 26.0
const NEAR_DIST := 11.0
const FAR_HEIGHT := 4.5
const NEAR_HEIGHT := 2.6
const RESULT_HOLD := 2.6
const MISS_HOLD := 2.2

var state := State.IDLE
var loop_length := 700.0

var _target: Dictionary = {}
var _result_t := 0.0
var _hold := RESULT_HOLD
var _frozen: Dictionary = {}


## stations: [{id, s_stop, zone}]. Returns {} or an override dict.
func update(train_s: float, train_v: float, dt: float, stations: Array, train_pos: Vector3, train_fwd: Vector3) -> Dictionary:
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
				_frozen = {}
			return {}
		State.APPROACH:
			var dl := LineCurve.wrapped_delta(train_s, float(_target.s_stop), loop_length)
			if dl < 0.0:
				# Overshot without registering — give up gracefully.
				state = State.IDLE
				return {}
			var t := clampf(1.0 - dl / TRIGGER_DISTANCE, 0.0, 1.0)
			var dist := lerpf(FAR_DIST, NEAR_DIST, t)
			var height := lerpf(FAR_HEIGHT, NEAR_HEIGHT, t)
			var ov := {
				"pos": train_pos + train_fwd * dist + Vector3.UP * height,
				"focus": train_pos + Vector3.UP * 1.2,
			}
			_frozen = ov
			if dl <= float(_target.zone) + 1.0 or (train_v < 0.25 and dl < 14.0):
				state = State.RESULT
				_result_t = 0.0
				_hold = RESULT_HOLD
			return ov
		State.RESULT:
			_result_t += dt
			if _result_t >= _hold:
				state = State.IDLE
				_target = {}
				return {}
			return _frozen
	return {}


## Main forwards stop events so a miss holds the (sad) moment too.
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