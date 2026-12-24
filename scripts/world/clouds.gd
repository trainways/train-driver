## clouds.gd — a lazy drift of cloud clusters high over the line.
##
## Populated once with a seeded RNG; Main calls drift(dt) each frame so the
## nodes themselves stay _process-free (AGENTS.md: Main owns the frame).
extends Node3D
class_name Clouds


var _drifters: Array = []   # [{node: Node3D, speed: float}]
var _radius := 260.0


func populate(count: int, rng: RandomNumberGenerator, y_min := 30.0, y_max := 48.0) -> void:
	for i in range(count):
		var c := FarmProps.cloud(rng)
		c.position = Vector3(
			rng.randf_range(-_radius, _radius),
			rng.randf_range(y_min, y_max),
			rng.randf_range(-_radius, _radius))
		var s := rng.randf_range(0.8, 1.6)
		c.scale = Vector3.ONE * s
		add_child(c)
		_drifters.append({"node": c, "speed": rng.randf_range(0.5, 1.4)})


func drift(dt: float) -> void:
	for d in _drifters:
		var c: Node3D = d.node
		c.position.x += float(d.speed) * dt
		if c.position.x > _radius:
			c.position.x = -_radius
			# Re-roll the depth so the wrap never looks like a conveyor belt.
			c.position.z = randf() * _radius * 2.0 - _radius