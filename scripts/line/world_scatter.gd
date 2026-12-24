## world_scatter.gd — deterministic scenery placement around the line.
##
## Generates lamp posts along the track and scatters trees / rocks / flowers
## with seeded RNG, keeping everything clear of the railway corridor, the
## station platforms and each other. Pure logic — headless-testable.
extends RefCounted
class_name WorldScatter


## Returns an array of placement dictionaries:
##   {"kind": String, "pos": Vector3, "rot_y": float, "scale": float}
static func generate(curve: LineCurve, cfg: Dictionary, keep_out: Array) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.get("seed", 0))
	var out: Array = []

	# Lamp posts: deterministic, alternating sides of the track, keeping
	# clear of platforms and buildings (keep_out zones).
	var lamp_every := float(cfg.get("lamp_spacing", 70.0))
	if lamp_every > 1.0:
		var side := 1
		var s := 10.0
		while s < curve.length:
			var fr := curve.frame_at(s)
			var p: Vector3 = fr.pos + fr.right * float(side) * 2.7
			if not _inside_keep_out(p, keep_out):
				out.append({"kind": "lamp", "pos": p, "rot_y": 0.0, "scale": 1.0})
			side = -side
			s += lamp_every

	# Scattered nature props.
	var radius := float(cfg.get("world_radius", 180.0))
	var tree_clear := float(cfg.get("tree_clearance", 7.0))
	var prop_clear := float(cfg.get("prop_clearance", 4.0))
	var spacing := float(cfg.get("min_prop_spacing", 3.0))
	var placed: Array = []
	for kind in ["trees", "rocks", "flowers"]:
		var count := int(cfg.get(kind, 0))
		var clearance := tree_clear if kind == "trees" else prop_clear
		var added := 0
		var tries := 0
		while added < count and tries < count * 80:
			tries += 1
			var ang := rng.randf() * TAU
			var rad := sqrt(rng.randf()) * radius
			var p := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			if curve.distance_to(p) < clearance:
				continue
			if _too_close(p, placed, spacing):
				continue
			if _inside_keep_out(p, keep_out):
				continue
			placed.append(p)
			out.append({
				"kind": kind,
				"pos": p,
				"rot_y": rng.randf() * TAU,
				"scale": rng.randf_range(0.8, 1.3),
			})
			added += 1
	return out


static func _too_close(p: Vector3, placed: Array, spacing: float) -> bool:
	for q in placed:
		if (q as Vector3).distance_to(p) < spacing:
			return true
	return false


## keep_out entries: {"pos": Vector3, "radius": float}
static func _inside_keep_out(p: Vector3, keep_out: Array) -> bool:
	for zone in keep_out:
		var pos: Vector3 = zone.get("pos", Vector3.ZERO)
		var r := float(zone.get("radius", 8.0))
		if Vector3(pos.x, 0.0, pos.z).distance_to(Vector3(p.x, 0.0, p.z)) < r:
			return true
	return false