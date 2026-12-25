## chase_camera.gd — smooth follow camera with three viewing modes.
##
## CHASE: relaxed behind-and-above the locomotive.
## CLOSE: just over the cab, immersive.
## TOP:   straight down, screen-up aligned with travel (great for aiming
##        at stop lines).
## Position and focus are exponentially damped so movement feels weighty
## without jitter. Driven explicitly by Main (no _process) for determinism.
extends Camera3D
class_name ChaseCamera


enum Mode { FP, CHASE, CLOSE, TOP, ORBIT, PRODUCT }

var mode := Mode.CHASE

## Fixed product-shot offsets used by the intro carousel (set by Main).
var product_pos_off := Vector3(11.0, 5.0, 12.0)
var product_focus_off := Vector3.ZERO

var _smooth_pos := Vector3.INF
var _smooth_focus := Vector3.INF
var _snapped := false
var _orbit_a := 0.0


func cycle_mode() -> Mode:
	# ORBIT/PRODUCT are reserved for screens; cycling walks the driver views.
	mode = (mode % 4 + 1) % 4 as Mode
	_snapped = false
	return mode


## Called by Main every frame after the train has stepped.
## `override` ({pos, focus}) from the cinematic director wins when present.
func follow(train: Node3D, delta: float, override: Dictionary = {}, tail: Node3D = null) -> void:
	var fwd := -train.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var pos := train.global_position

	var desired_pos: Vector3
	var desired_focus: Vector3
	if not override.is_empty():
		desired_pos = override.pos
		desired_focus = override.focus
	else:
		match mode:
			Mode.FP:
				desired_pos = pos + fwd * 0.9 + Vector3.UP * 2.35
				desired_focus = pos + fwd * 14.0 + Vector3.UP * 1.7
			Mode.CHASE:
				# Anchor the pull-back to the rear vehicle along the track's
				# own tangent: a longer consist or a tight bend can no longer
				# swallow the camera (the tail sits on the curve, the old
				# straight 15 m behind the loco cut through coaches on bends).
				var anchor := tail if tail != null else train
				var anchor_pos: Vector3 = anchor.global_position
				var afwd := -anchor.global_basis.z
				afwd.y = 0.0
				if afwd.length_squared() < 1e-6:
					afwd = fwd
				afwd = afwd.normalized()
				desired_pos = anchor_pos - afwd * 9.5 + Vector3.UP * 7.2
				desired_focus = pos + fwd * 3.0 + Vector3.UP * 1.0
			Mode.CLOSE:
				desired_pos = pos - fwd * 4.5 + Vector3.UP * 3.2
				desired_focus = pos + fwd * 6.0 + Vector3.UP * 1.0
			Mode.TOP:
				desired_pos = pos + Vector3.UP * 34.0 - fwd * 0.75
				desired_focus = pos
			Mode.ORBIT:
				_orbit_a += delta * 0.35
				desired_pos = pos + Vector3(cos(_orbit_a), 0.0, sin(_orbit_a)) * 13.0 + Vector3.UP * 6.0
				desired_focus = pos + Vector3.UP * 1.5
			Mode.PRODUCT:
				desired_pos = pos + product_pos_off
				desired_focus = pos + product_focus_off + Vector3.UP * 1.4

	if not _snapped:
		_smooth_pos = desired_pos
		_smooth_focus = desired_focus
		_snapped = true
	else:
		var k_pos := 1.0 - exp(-6.0 * delta)
		var k_focus := 1.0 - exp(-8.0 * delta)
		_smooth_pos = _smooth_pos.lerp(desired_pos, k_pos)
		_smooth_focus = _smooth_focus.lerp(desired_focus, k_focus)

	global_position = _smooth_pos
	if mode == Mode.TOP:
		# Exact vertical: build the basis manually (look_at degenerates).
		var x := fwd.cross(Vector3.UP)
		if x.length_squared() < 1e-6:
			x = Vector3.RIGHT
		global_basis = Basis(x.normalized(), fwd, Vector3.UP).orthonormalized()
	else:
		look_at(_smooth_focus, Vector3.UP)


func mode_name() -> String:
	match mode:
		Mode.FP:
			return "First person"
		Mode.CHASE:
			return "Chase"
		Mode.CLOSE:
			return "Close"
		Mode.ORBIT:
			return "Orbit"
		Mode.PRODUCT:
			return "Product"
	return "Top"