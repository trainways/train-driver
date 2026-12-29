## engine_noise.gd — the engine's voice under everything.
##
## Four looped layers rendered once at startup into seamless WAVs (periodic
## by construction: integer cycles per loop and envelopes that return to
## zero at the seam):
##   • rumble — the low boiler / chassis body under everything
##   • beat   — the TRAIN rhythm, chosen by power type:
##              steam    four breathy exhaust chuffs + low thump per second
##              diesel   four lumpy putter-throbs with a clatter edge
##              electric a smooth traction hum with a gentle wub
##              rocket   a fluttering jet roar
##   • clack  — rail joints: two double "clack-clack" pairs per second,
##              only audible once the wheels are rolling (rate follows speed)
##   • hiss   — air brakes: an attack on the lever, breathy sustain, soft sigh
## Pitch and level chase throttle and speed; powering on from silence spins
## the whole train up like a cold boiler waking.
extends Node
class_name EngineNoise


const RATE := 48000   # meets most hardware; less resampling churn at the loop
const TARGET_RMS := 0.42   # honest sustain before playback trim
const RUMBLE_LOOP := 1.2
const BEAT_LOOP := 1.0        # 4 beats / second at pitch 1.0
const CLACK_LOOP := 1.0       # 2 double-clacks / second at pitch 1.0
const HISS_LOOP := 0.7
const BRAKE_ONSET_DB := -4.0
const BRAKE_SUSTAIN_DB := -14.0

var _rumble: AudioStreamPlayer
var _beat: AudioStreamPlayer
var _clack: AudioStreamPlayer
var _hiss: AudioStreamPlayer

# Intent, pushed by Main each frame; this node owns the smoothing.
var _throttle := 0.0
var _speed01 := 0.0
var _brake := false
var _live := false
var _power := "steam"

var _beats_cache := {}        # power kind -> AudioStreamWAV (built lazily)
var _engaged := false
var _pitch := 0.8
var _beat_pitch := 0.5
var _clack_pitch := 0.5
var _rumble_db := -40.0
var _beat_db := -40.0
var _clack_db := -40.0
var _hiss_db := -40.0
var _pitch_tick := 0.0
var _vol_mult := 1.0   # the settings panel's engine dial
var _brake_prev := false
var _hiss_env := -40.0


func _ready() -> void:
	_rumble = _make_player(_build_looped(_render_rumble, RUMBLE_LOOP, 7))
	_clack = _make_player(_build_looped(_render_clack, CLACK_LOOP, 21))
	_hiss = _make_player(_build_looped(_render_hiss, HISS_LOOP, 9))
	_beat = _make_player(null)


func _make_player(stream: AudioStreamWAV) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -40.0
	add_child(p)
	return p


## Settings-panel dial: 0.0 mutes, 1.0 is the designed house level.
func set_volume_multiplier(mult: float) -> void:
	_vol_mult = clampf(mult, 0.0, 1.5)


## Pick the engine's voice from the locomotive's power type.
func set_power(kind: String) -> void:
	var k := kind if kind in ["steam", "diesel", "electric", "rocket"] else "steam"
	if k == _power and (_beat == null or _beat.stream != null):
		return
	_power = k
	if _beat != null:
		_assign_beat()


## Throttle 0..1, brake held, speed 0..1, railway alive (outside cinematics).
func set_intent(throttle: float, brake: bool, speed01: float, live: bool) -> void:
	_throttle = throttle
	_brake = brake
	_speed01 = clampf(speed01, 0.0, 1.0)
	_live = live


func _assign_beat() -> void:
	if not _beats_cache.has(_power):
		var method: Callable = _render_chuff
		var seed_val := 11
		match _power:
			"diesel":
				method = _render_diesel
				seed_val = 13
			"electric":
				method = _render_electric
				seed_val = 15
			"rocket":
				method = _render_rocket
				seed_val = 17
		_beats_cache[_power] = _build_looped(method, BEAT_LOOP, seed_val)
	_beat.stream = _beats_cache[_power]
	if _beat.playing:
		_beat.play()   # swapping streams mid-run restarts the new voice


func _process(delta: float) -> void:
	var want := _live and (_throttle > 0.05 or _speed01 > 0.02)
	if want and not _engaged:
		_engaged = true
		_pitch = 0.55          # spin-up: a cold engine waking warm
		_beat_pitch = 0.5
		_clack_pitch = 0.5
		_rumble_db = -18.0
		_beat_db = -16.0
		if _beat.stream == null:
			_assign_beat()
		for p in [_rumble, _beat, _clack, _hiss]:
			if not (p as AudioStreamPlayer).playing:
				(p as AudioStreamPlayer).play()
	elif not want and _engaged:
		_engaged = false

	# Air brakes speak with an attack: a shhhk on the lever, a breathy
	# sustain while held, a soft sigh off.
	if _brake and not _brake_prev:
		_hiss_env = BRAKE_ONSET_DB
	elif _brake:
		_hiss_env = lerpf(_hiss_env, BRAKE_SUSTAIN_DB, clampf(1.6 * delta, 0.0, 1.0))
	else:
		_hiss_env = lerpf(_hiss_env, -40.0, clampf(5.0 * delta, 0.0, 1.0))
	_brake_prev = _brake

	# Chase the pedals with a gentle exponential ease.
	var k := clampf(6.0 * delta, 0.0, 1.0)
	var sp := _speed01
	var t_rumble_pitch := lerpf(0.8, 1.55, sp) * (0.8 if _brake else 1.0)
	var t_beat_pitch := lerpf(0.46, 1.75, sp) * (0.85 if _brake else 1.0)
	var t_clack_pitch := lerpf(0.5, 2.2, sp)
	var level := clampf(_throttle * 0.8 + sp * 0.5, 0.0, 1.0)
	# Power strokes are always present while driving; throttle makes them
	# heavier, speed makes them faster (the pitch above).
	var beat_level := clampf(0.32 + sp * 0.45 + _throttle * 0.33, 0.0, 1.0)
	var t_rumble := lerpf(-12.0, -5.5, level)
	var t_beat := lerpf(-18.0, -3.5, beat_level)
	# Rail joints: silent at a crawl, fully in once rolling.
	var clack_gate := clampf((sp - 0.03) / 0.38, 0.0, 1.0)
	clack_gate = clack_gate * clack_gate * (3.0 - 2.0 * clack_gate)
	var t_clack := lerpf(-46.0, -7.0, clack_gate)
	if _power == "rocket":
		t_clack -= 5.0
	if _engaged:
		# Pitch chases at 10Hz, not per frame: the resampler dislikes churn
		# more than it dislikes a slightly slower glide.
		_pitch_tick += delta
		if _pitch_tick >= 0.1:
			_pitch_tick = 0.0
			_pitch = lerpf(_pitch, t_rumble_pitch, 0.6)
			_beat_pitch = lerpf(_beat_pitch, t_beat_pitch, 0.6)
			_clack_pitch = lerpf(_clack_pitch, t_clack_pitch, 0.6)
		_rumble_db = lerpf(_rumble_db, t_rumble, k)
		_beat_db = lerpf(_beat_db, t_beat, k)
		_clack_db = lerpf(_clack_db, t_clack, clampf(9.0 * delta, 0.0, 1.0))
	else:
		var fade := clampf(0.12, 0.0, 1.0)
		_rumble_db = lerpf(_rumble_db, -40.0, fade)
		_beat_db = lerpf(_beat_db, -40.0, fade)
		_clack_db = lerpf(_clack_db, -40.0, fade)
		if _rumble_db < -36.0:
			for p in [_rumble, _beat, _clack]:
				if (p as AudioStreamPlayer).playing:
					(p as AudioStreamPlayer).stop()
	_hiss_db = _hiss_env
	var lift := 0.0 if _vol_mult <= 0.001 else linear_to_db(_vol_mult)
	_rumble.pitch_scale = _pitch
	_beat.pitch_scale = _beat_pitch
	_clack.pitch_scale = _clack_pitch
	_rumble.volume_db = _rumble_db + lift
	_beat.volume_db = _beat_db + lift
	_clack.volume_db = _clack_db + lift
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


## Deterministic pseudo-random number in [0, 1) for fixed partial phases.
static func _rnd01(key: float) -> float:
	var x := sin(key * 127.1 + 311.7) * 43758.5453
	return x - floor(x)


## Integer cycles per loop so any partial is seamless at the loop point.
static func _cycle(freq: float, dur: float) -> float:
	return maxf(1.0, round(freq * dur)) / dur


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
	var env := pow(sin(PI * p), 2.0)
	# Integer cycles per loop keep the thump phase-locked to the seam.
	var thump := sin(TAU * (45.0 / dur) * t) * env * 0.35
	# Machinery clatter up where ears actually listen: the body stack alone
	# lived below 35Hz and vanished on small speakers and remote audio.
	var clank := 0.0
	for k in range(480, 1440, 53):
		clank += sin(TAU * f0 * float(k) * t + rng.randf() * TAU) / pow(float(k) / 300.0, 1.3)
	return (s * 0.9 + clank * 0.35 + thump) * (0.85 + 0.15 * env)


## Steam exhaust: four chuffs per loop — a breathy noise breath with a fast
## attack and short tail, each landing on a low "chuff" thump. Accents vary
## per beat so it reads as a working engine, not a metronome.
static func _render_chuff(t: float, dur: float, seed_val: int) -> float:
	var per := dur / 4.0
	var bi := int(floorf(t / per)) % 4
	var bt := t - floorf(t / per) * per
	var accents := [1.0, 0.74, 0.92, 0.68]
	var accent: float = accents[bi]
	var env := 0.0
	if bt < 0.22:
		if bt < 0.016:
			env = bt / 0.016
		else:
			env = exp(-(bt - 0.016) / 0.05)
		env *= 1.0 - smoothstep(0.13, 0.21, bt)
	var noise := 0.0
	for k in range(150, 940, 23):
		var fk := _cycle(float(k), dur)
		var ph := _rnd01(float(k) * 3.17 + float(seed_val) * 0.73) * TAU
		var w := 1.0 / pow(float(k) / 150.0, 0.85)
		noise += sin(TAU * fk * t + ph) * w
	noise /= 6.5
	# Low thump: 78 Hz body with a little octave for small speakers.
	var tf := _cycle(78.0, dur)
	var thump := (sin(TAU * tf * t) + 0.35 * sin(TAU * 2.0 * tf * t)) * exp(-bt / 0.055)
	thump *= 1.0 - smoothstep(0.10, 0.20, bt)
	return (noise * env + thump * 0.95) * accent


## Diesel shunter: four lumpy putter-throbs per loop with a clatter edge and
## a different phase on every beat (uneven lope, not a smooth car drone).
static func _render_diesel(t: float, dur: float, seed_val: int) -> float:
	var per := dur / 4.0
	var bi := int(floorf(t / per)) % 4
	var bt := t - floorf(t / per) * per
	var accents := [1.0, 0.82, 0.94, 0.78]
	var accent: float = accents[bi]
	var f1 := _cycle(57.0, dur)
	var f2 := _cycle(114.0, dur)
	var f3 := _cycle(171.0, dur)
	var ph := float(bi) * 0.4
	var throb := (sin(TAU * f1 * t + ph) + 0.45 * sin(TAU * f2 * t + ph * 0.5) + 0.2 * sin(TAU * f3 * t)) \
		* exp(-bt / 0.062) * (1.0 - smoothstep(0.14, 0.22, bt))
	var clatter := 0.0
	for k in range(160, 740, 29):
		var fk := _cycle(float(k), dur)
		var p := _rnd01(float(k) * 2.41 + float(seed_val) * 0.59) * TAU
		clatter += sin(TAU * fk * t + p)
	clatter /= 6.0
	var cenv := 0.0
	if bt < 0.1:
		cenv = minf(bt / 0.006, 1.0) * exp(-bt / 0.026)
	return (throb * 0.95 + clatter * cenv * 0.55) * accent


## Electric traction: smooth mains-ish hum with a gentle 4 Hz wub + whine.
static func _render_electric(t: float, dur: float, seed_val: int) -> float:
	var wub := 0.8 + 0.2 * sin(TAU * _cycle(4.0, dur) * t)
	var hum := sin(TAU * _cycle(100.0, dur) * t) * 0.6 + sin(TAU * _cycle(200.0, dur) * t + 0.6) * 0.25
	var whine := sin(TAU * _cycle(620.0, dur) * t + 0.3) * 0.12
	return (hum + whine) * wub


## Rocket: a deep band roar with a 5 Hz jet flutter.
static func _render_rocket(t: float, dur: float, seed_val: int) -> float:
	var flutter := 0.7 + 0.3 * sin(TAU * _cycle(5.0, dur) * t)
	var roar := 0.0
	for k in range(70, 720, 17):
		var fk := _cycle(float(k), dur)
		var ph := _rnd01(float(k) * 2.31 + float(seed_val) * 0.41) * TAU
		roar += sin(TAU * fk * t + ph) * (1.0 / pow(float(k) / 70.0, 0.9))
	roar /= 8.0
	return roar * flutter


## Rail joints: two double "clack-clack" pairs per loop; short bright metallic
## clicks with a little ring, silent between hits.
static func _render_clack(t: float, dur: float, seed_val: int) -> float:
	var per := dur / 2.0
	var pair := int(floorf(t / per)) % 2
	var pt := t - floorf(t / per) * per
	var accent := 1.0 if pair == 0 else 0.82
	var noise := 0.0
	for k in range(850, 3100, 125):
		var fk := _cycle(float(k), dur)
		var ph := _rnd01(float(k) * 1.73 + float(seed_val) * 0.37) * TAU
		noise += sin(TAU * fk * t + ph)
	noise /= 9.0
	var ring := sin(TAU * _cycle(1140.0, dur) * t + 0.2) * 0.4
	var s := 0.0
	for click in [[0.0, 1.0], [0.085, 0.72]]:
		var dt: float = pt - float(click[0])
		if dt >= 0.0 and dt < 0.09:
			var env := minf(dt / 0.0012, 1.0) * exp(-dt / 0.012)
			s += (noise + ring) * env * float(click[1])
	return s * accent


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