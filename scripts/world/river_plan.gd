## river_plan.gd — where a river lies, decided purely from the curve.
##
## The river crosses the line perpendicular to it, centred on an arc length
## supplied by the caller (usually "the stop named Moss Bridge, plus a few
## metres"). Pure maths — headless-testable, no scene tree anywhere near.
extends RefCounted
class_name RiverPlan


## {center, tangent, axis, width, length, bank, span} for one configured river.
static func layout(curve: LineCurve, cfg: Dictionary) -> Dictionary:
	var s := float(cfg.get("s", 0.0))
	var fr := curve.frame_at(s)
	var tangent: Vector3 = fr["tangent"]
	tangent.y = 0.0
	tangent = tangent.normalized()
	# Horizontal perpendicular: the flow direction of the water.
	var axis := Vector3(tangent.z, 0.0, -tangent.x)
	var width := float(cfg.get("width", 10.0))
	var bank := float(cfg.get("bank", 7.0))
	return {
		"center": fr["pos"],
		"tangent": tangent,
		"axis": axis,
		"width": width,
		"length": float(cfg.get("length", 80.0)),
		"bank": bank,
		# How far the girder bridge must reach past the waterline each side.
		"span": width + bank * 2.0 + 6.0,
	}