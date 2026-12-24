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

	# Pasture & fields: big soft ground patches tinted per region palette,
	# fenced fields with livestock and hay nearby, windmills on the rise.
	var palettes: Array = cfg.get("patch_colors", [])
	if not palettes.is_empty():
		for i in range(int(cfg.get("patches", 0))):
			var ang2 := rng.randf() * TAU
			var rad2 := sqrt(rng.randf()) * radius
			var pp := Vector3(cos(ang2) * rad2, 0.0, sin(ang2) * rad2)
			if curve.distance_to(pp) < 12.0 or _inside_keep_out(pp, keep_out):
				continue
			var pal: Array = palettes[rng.randi_range(0, palettes.size() - 1)]
			out.append({
				"kind": "patch",
				"pos": pp,
				"rot_y": rng.randf() * TAU,
				"scale": rng.randf_range(0.8, 1.5),
				"color": [float(pal[0]), float(pal[1]), float(pal[2])],
			})
	var farm: Dictionary = cfg.get("farm_counts", {})
	var fields_wanted := int(farm.get("fields", 0))
	var field_spots: Array = []
	var added_f := 0
	var tries_f := 0
	while added_f < fields_wanted and tries_f < fields_wanted * 120:
		tries_f += 1
		var ang3 := rng.randf() * TAU
		var rad3 := sqrt(rng.randf()) * radius * 0.9
		var fp := Vector3(cos(ang3) * rad3, 0.0, sin(ang3) * rad3)
		if curve.distance_to(fp) < 22.0 or _inside_keep_out(fp, keep_out):
			continue
		if _too_close(fp, field_spots, 46.0):
			continue
		field_spots.append(fp)
		added_f += 1
		var fw := rng.randf_range(16.0, 26.0)
		var fd := rng.randf_range(12.0, 20.0)
		out.append({"kind": "field", "pos": fp, "rot_y": rng.randf() * TAU,
			"scale": 1.0, "size": [fw, fd],
			"wheat": rng.randf() < 0.5})
		# Livestock and hay gather around their own fields.
		var beasts := maxi(1, int(farm.get("cows", 0)) / maxf(fields_wanted, 1) + int(farm.get("sheep", 0)) / maxf(fields_wanted, 1))
		for b in range(beasts):
			var bp := fp + Vector3(rng.randf_range(-fw, fw) * 0.5, 0, rng.randf_range(-fd, fd) * 0.5)
			if curve.distance_to(bp) > 8.0 and not _inside_keep_out(bp, keep_out):
				out.append({"kind": "cow" if rng.randf() < 0.6 else "sheep", "pos": bp,
					"rot_y": rng.randf() * TAU, "scale": rng.randf_range(0.9, 1.15)})
		for h in range(maxi(1, int(farm.get("hay", 0)) / maxf(fields_wanted, 1))):
			var hp := fp + Vector3(rng.randf_range(-fw, fw) * 0.6, 0, rng.randf_range(-fd, fd) * 0.6)
			if curve.distance_to(hp) > 7.0 and not _inside_keep_out(hp, keep_out):
				out.append({"kind": "hay", "pos": hp, "rot_y": rng.randf() * TAU, "scale": rng.randf_range(0.85, 1.2)})
	for wi in range(int(farm.get("windmills", 0))):
		# A few tries per mill: open country is scarce inside a closed loop.
		for attempt in range(12):
			var wa := rng.randf() * TAU
			var wr := rng.randf_range(radius * 0.35, radius * 0.9)
			var wp := Vector3(cos(wa) * wr, 0.0, sin(wa) * wr)
			if curve.distance_to(wp) > 18.0 and not _inside_keep_out(wp, keep_out):
				out.append({"kind": "windmill", "pos": wp, "rot_y": rng.randf() * TAU, "scale": 1.0})
				break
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