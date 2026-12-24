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


enum Mode { CHASE, CLOSE, TOP }

var mode := Mode.CHASE

var _smooth_pos := Vector3.INF
var _smooth_focus := Vector3.INF
var _snapped := false


func cycle_mode() -> Mode:
	mode = (mode + 1) % 3 as Mode
	_snapped = false
	return mode


## Called by Main every frame after the train has stepped.
func follow(train: Node3D, delta: float) -> void:
	var fwd := -train.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var pos := train.global_position

	var desired_pos: Vector3
	var desired_focus: Vector3
	match mode:
		Mode.CHASE:
			desired_pos = pos - fwd * 11.0 + Vector3.UP * 5.5
			desired_focus = pos + fwd * 4.0 + Vector3.UP * 1.2
		Mode.CLOSE:
			desired_pos = pos - fwd * 4.5 + Vector3.UP * 3.2
			desired_focus = pos + fwd * 6.0 + Vector3.UP * 1.0
		Mode.TOP:
			desired_pos = pos + Vector3.UP * 34.0 - fwd * 0.75
			desired_focus = pos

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
		Mode.CHASE:
			return "Chase"
		Mode.CLOSE:
			return "Close"
	return "Top"