## engine_noise.gd — the engine's voice under everything.
##
## White-noise-style rumble rendered once at startup into loopable WAVs
## (periodic by construction: sums of integer-cycle components with random
## phases, so the loop point is mathematically seamless). The rumble breathes
## with throttle and speed — pitch and level chase the pedals — and stepping
## on the brake drops the rumble a step while an air-hiss fades in. Powering
## on from silence spins the whole thing up like a real boiler waking.
extends Node
class_name EngineNoise


const RATE := 48000   # meets most hardware; less resampling churn at the loop
const TARGET_RMS := 0.42   # honest sustain before playback trim
const RUMBLE_LOOP := 1.2      # seconds; the chug pulses lock to it
const HISS_LOOP := 0.7


var _rumble: AudioStreamPlayer
var _hiss: AudioStreamPlayer

# Intent, pushed by Main each frame; this node owns the smoothing.
var _throttle := 0.0
var _speed01 := 0.0
var _brake := false
var _live := false

var _engaged := false
var _pitch := 0.8
var _rumble_db := -40.0
var _hiss_db := -40.0
var _pitch_tick := 0.0
var _vol_mult := 1.0   # the settings panel's engine dial
var _brake_prev := false
var _hiss_env := -40.0
const BRAKE_ONSET_DB := -4.0
const BRAKE_SUSTAIN_DB := -14.0


func _ready() -> void:
	_rumble = AudioStreamPlayer.new()
	_rumble.stream = _build_looped(_render_rumble, RUMBLE_LOOP, 7)
	_rumble.volume_db = -40.0
	add_child(_rumble)
	_hiss = AudioStreamPlayer.new()
	_hiss.stream = _build_looped(_render_hiss, HISS_LOOP, 9)
	_hiss.volume_db = -40.0
	add_child(_hiss)


## Throttle 0..1, brake held, speed 0..1, railway alive (outside cinematics).
## Settings-panel dial: 0.0 mutes, 1.0 is the designed house level.
func set_volume_multiplier(mult: float) -> void:
	_vol_mult = clampf(mult, 0.0, 1.5)


func set_intent(throttle: float, brake: bool, speed01: float, live: bool) -> void:
	_throttle = throttle
	_brake = brake
	_speed01 = clampf(speed01, 0.0, 1.0)
	_live = live


func _process(delta: float) -> void:
	var want := _live and (_throttle > 0.05 or _speed01 > 0.02)
	if want and not _engaged:
		_engaged = true
		_pitch = 0.55          # the spin-up: a cold engine waking warm
		_rumble_db = -14.0
		if not _rumble.playing:
			_rumble.play()
	if not want and _engaged and _rumble.playing:
		_engaged = false
	if want and not _hiss.playing:
		_hiss.play()           # the air-hiss layer was never started, silently
	# Air brakes speak with an attack: a shhhk on the lever, a breathy
	# sustain while held, a soft sigh off. The old version faded in and
	# read as silence with a rumour attached.
	if _brake and not _brake_prev:
		_hiss_env = BRAKE_ONSET_DB
	elif _brake:
		_hiss_env = lerpf(_hiss_env, BRAKE_SUSTAIN_DB, clampf(1.6 * delta, 0.0, 1.0))
	else:
		_hiss_env = lerpf(_hiss_env, -40.0, clampf(5.0 * delta, 0.0, 1.0))
	_brake_prev = _brake
	# Chase the pedals with a gentle exponential ease.
	var k := clampf(6.0 * delta, 0.0, 1.0)
	var t_pitch := lerpf(0.8, 1.55, _speed01) * (0.8 if _brake else 1.0)
	var level := clampf(_throttle * 0.8 + _speed01 * 0.5, 0.0, 1.0)
	var t_rumble := lerpf(-10.0, -2.0, level)   # buffers carry their own mass now
	if _engaged:
		# Pitch chases at 10Hz, not per frame: the resampler dislikes churn
		# more than it dislikes a slightly slower glide.
		_pitch_tick += delta
		if _pitch_tick >= 0.1:
			_pitch_tick = 0.0
			_pitch = lerpf(_pitch, t_pitch, 0.6)
		_rumble_db = lerpf(_rumble_db, t_rumble, k)
	else:
		_rumble_db = lerpf(_rumble_db, -40.0, clampf(0.12, 0.0, 1.0))
		if _rumble_db < -36.0:
			_rumble.stop()
	_hiss_db = _hiss_env
	_rumble.pitch_scale = _pitch
	var lift := 0.0 if _vol_mult <= 0.001 else linear_to_db(_vol_mult)
	_rumble.volume_db = _rumble_db + lift
	_hiss.volume_db = _hiss_db + lift


# ---- rendering -------------------------------------------------------------

func _build_looped(method: Callable, dur: float, seed_val: int) -> AudioStreamWAV:
	var n := int(dur * RATE)
	# Generate as floats first: what ears judge is RMS, and these stacks carry
	 # a crest of nearly 3x — peak-referenced levels read as silence with
	 # body. Scale to an honest sustain, clipped by the peak ceiling.
	var floats := PackedFloat32Array()
	floats.resize(n)
	var peak := 0.0
	var sq_sum := 0.0
	for i in range(n):
		var t := float(i) / float(RATE)
		var s := clampf(method.call(t, dur, seed_val), -1.0, 1.0)
		floats[i] = s
		peak = maxf(peak, absf(s))
		sq_sum += s * s
	var rms := sqrt(sq_sum / float(n)) if n > 0 else 0.0
	var gain := 1.0
	if rms > 1e-6:
		gain = minf(TARGET_RMS / rms, 0.95 / maxf(peak, 1e-6))
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		bytes.encode_s16(i * 2, int(clampf(floats[i] * gain, -1.0, 1.0) * 32767.0))
	print("[engine] loop ", method.get_method(), " rms=", snappedf(rms, 0.01), " peak=", snappedf(peak, 0.01), " gain=", snappedf(gain, 0.01))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	w.data = bytes
	return w


## Boiler rumble: harmonic-stack "filtered noise" plus a chug pulse train
## locked to the loop. Integer cycle counts make tail meet head exactly.
static func _render_rumble(t: float, dur: float, seed_val: int) -> float:
	var f0 := 1.0 / dur
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var s := 0.0
	for k in range(48, 420, 7):
		var amp := 1.0 / pow(float(k) / 48.0, 0.8)
		s += sin(TAU * f0 * float(k) * t + rng.randf() * TAU) * amp
	s /= 6.0
	var pulses := 9
	var p := fposmod(t * float(pulses) / dur, 1.0)
	# A squared-sine bell, not an exponential snap: the old attack was a
	 # percussive click every beat and read as staccato rather than steam.
	var env := pow(sin(PI * p), 2.0)
	# Integer cycles per loop keep the thump phase-locked to the seam.
	var thump := sin(TAU * (45.0 / dur) * t) * env * 0.25
	# Machinery clatter up where ears actually listen: the body stack alone
	# lived below 35Hz and vanished on small speakers and remote audio.
	var clank := 0.0
	for k in range(480, 1440, 53):
		clank += sin(TAU * f0 * float(k) * t + rng.randf() * TAU) / pow(float(k) / 300.0, 1.3)
	return (s * 0.9 + clank * 0.35 + thump) * (0.85 + 0.15 * env)


## Air brakes: bright periodic noise well above the rumble band, with a slow
## release wobble that is also integer-locked (seamless loop guaranteed).
static func _render_hiss(t: float, dur: float, seed_val: int) -> float:
	var f0 := 1.0 / dur
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 101
	var s := 0.0
	for k in range(350, 2100, 47):
		var amp := 1.0 / pow(float(k) / 350.0, 1.1)
		s += sin(TAU * f0 * float(k) * t + rng.randf() * TAU) * amp
	var wob := 0.8 + 0.2 * sin(TAU * f0 * 3.0 * t)
	return s / 5.0 * wob