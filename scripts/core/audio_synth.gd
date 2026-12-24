## audio_synth.gd — procedural sound effects, no audio assets needed.
##
## Every sound is rendered to a small AudioStreamWAV at startup (offline
## friendly, zero downloads). Power types get appropriate horns: a steam
## chord toot, a low diesel beep-beep, a bright electric bell.
extends Node
class_name AudioSynth


const RATE := 22050

var _players := {}


func _ready() -> void:
	_add("whistle_steam", _render("_steam_whistle", 0.9))
	_add("whistle_diesel", _render("_diesel_horn", 0.7))
	_add("whistle_electric", _render("_electric_bell", 0.7))
	_add("ding", _render("_ding", 0.5))
	_add("chime", _render("_chime", 0.45))
	_add("sad", _render("_sad", 0.6))
	_add("tap", _render("_tap", 0.12))
	_add("victory", _render("_victory", 0.75))


func whistle(power: String) -> void:
	var key := "whistle_" + power
	if not _players.has(key):
		key = "whistle_steam"
	play(key)


func play(sound: String) -> void:
	if _players.has(sound):
		(_players[sound] as AudioStreamPlayer).play()


func _add(sound_name: String, stream: AudioStreamWAV) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -8.0
	add_child(p)
	_players[sound_name] = p


func _render(method: String, dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(RATE)
		var s := clampf(call(method, t), -1.0, 1.0)
		bytes.encode_s16(i * 2, int(s * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


# ---- waveforms ---------------------------------------------------------

func _env(t: float, attack: float, decay: float) -> float:
	var a := clampf(t / attack, 0.0, 1.0)
	return a * exp(-decay * t)


func _steam_whistle(t: float) -> float:
	var vib := 1.0 + 0.004 * sin(TAU * 6.0 * t)
	var s := sin(TAU * 392.0 * vib * t) + sin(TAU * 494.0 * vib * t) + sin(TAU * 587.0 * vib * t)
	return s / 3.0 * _env(t, 0.05, 1.6) * 0.9


func _diesel_horn(t: float) -> float:
	var on := 1.0 if (t < 0.28 or (t > 0.36 and t < 0.62)) else 0.0
	var s := signf(sin(TAU * 220.0 * t)) * 0.5 + signf(sin(TAU * 277.0 * t)) * 0.3
	return s * on * _env(t, 0.02, 2.0) * 0.7


func _electric_bell(t: float) -> float:
	var strike := 0.0
	if t < 0.16:
		strike = _env(t, 0.005, 9.0)
	elif t > 0.26 and t < 0.42:
		strike = _env(t - 0.26, 0.005, 9.0)
	var s := sin(TAU * 1568.0 * t) + sin(TAU * 2093.0 * t) * 0.6
	return s / 1.6 * strike * 0.8


func _ding(t: float) -> float:
	var s := sin(TAU * 1318.0 * t) + sin(TAU * 2637.0 * t) * 0.25
	return s / 1.25 * _env(t, 0.005, 6.0)


func _chime(t: float) -> float:
	var f := 880.0 if t < 0.14 else 1318.0
	return sin(TAU * f * t) * _env(t, 0.005, 7.0) * 0.8


func _sad(t: float) -> float:
	var f := lerpf(330.0, 247.0, clampf(t / 0.5, 0.0, 1.0))
	return sin(TAU * f * t) * _env(t, 0.02, 3.0) * 0.7


func _tap(t: float) -> float:
	return sin(TAU * 660.0 * t) * _env(t, 0.002, 30.0) * 0.6


## A small, tasteful fanfare: four rising notes, soft attack, quick decay.
func _victory(t: float) -> float:
	var s := 0.0
	var notes := [523.0, 659.0, 784.0, 1046.0]
	for i in range(notes.size()):
		var start := float(i) * 0.13
		if t >= start:
			s += sin(TAU * notes[i] * (t - start)) * _env(t - start, 0.01, 6.0) * 0.5
	return s * 0.5