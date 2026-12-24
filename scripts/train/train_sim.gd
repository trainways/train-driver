## train_sim.gd — the lightweight rail-following simulation core.
##
## A scalar model: position is arc length `s` along the LineCurve, speed `v`
## evolves from commanded throttle/brake. No physics engine, no nodes — pure
## and deterministic so it can be unit-tested headless (AGENTS.md: trains
## are rail-following, not full physics).
extends RefCounted
class_name TrainSim


## Arc length of the locomotive reference point along the loop.
var s := 0.0
## Current speed in world units (metres) per second, always >= 0.
var v := 0.0
## Commanded inputs, 0..1 (set by the player each frame).
var throttle := 0.0
var brake := 0.0

var max_speed := 9.0
var acceleration := 2.4
var brake_force := 6.0
var coast_decel := 1.2
var loop_length := 700.0


func apply_loco_def(def: Dictionary) -> void:
	max_speed = float(def.get("max_speed", 9.0))
	acceleration = float(def.get("acceleration", 2.4))
	# Grip scales braking: grippy engines stop short, silly ones slide.
	brake_force = float(def.get("brake_force", 6.0)) * float(def.get("grip", 1.0))


## Advance the simulation by `dt` seconds.
func step(dt: float) -> void:
	var a := 0.0
	if brake > 0.0:
		a = -brake_force * brake
	elif throttle > 0.0:
		# Taper approach to top speed so acceleration feels smooth.
		a = acceleration * throttle * (1.0 - v / maxf(max_speed, 0.1))
	else:
		a = -coast_decel
	v += a * dt
	v = clampf(v, 0.0, max_speed)
	if throttle <= 0.0 and brake <= 0.0 and v < 0.03:
		v = 0.0
	if loop_length > 1e-6:
		s = fposmod(s + v * dt, loop_length)
	else:
		s += v * dt


## Speed in km/h for the HUD.
func kmh() -> float:
	return v * 3.6