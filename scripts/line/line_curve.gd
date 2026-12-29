## line_curve.gd — the single closed rail circuit Train Driver runs on.
##
## A Catmull-Rom spline through data-driven control points, resampled into a
## dense polyline with cumulative arc lengths. Everything else (track mesh,
## stations, trains, scattering) derives its position from this one curve.
##
## Pure logic (RefCounted, no scene tree) so it is fully headless-testable.
extends RefCounted
class_name LineCurve


## Dense sample points (loop closes implicitly last->first when `closed`).
var pts: PackedVector3Array = PackedVector3Array()
## Cumulative arc length at each sample. `length` is the full loop length.
var cum: PackedFloat64Array = PackedFloat64Array()
var length: float = 0.0
var closed := true

var _ctrl: PackedVector3Array = PackedVector3Array()


## Build a curve from raw control points ([[x,y,z], ...]).
static func build(ctrl_points: Array, closed_in: bool, spacing: float = 0.5) -> LineCurve:
	var c := LineCurve.new()
	c.closed = closed_in
	for p in ctrl_points:
		c._ctrl.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	c._resample(maxf(spacing, 0.05))
	return c


func _resample(spacing: float) -> void:
	var n := _ctrl.size()
	if n < 2:
		return
	var raw := PackedVector3Array()
	for i in range(n):
		var p0: Vector3
		var p2: Vector3
		var p3: Vector3
		if closed:
			p0 = _ctrl[(i - 1 + n) % n]
			p2 = _ctrl[(i + 1) % n]
			p3 = _ctrl[(i + 2) % n]
		else:
			p0 = _ctrl[maxi(i - 1, 0)]
			p2 = _ctrl[mini(i + 1, n - 1)]
			p3 = _ctrl[mini(i + 2, n - 1)]
		var p1 := _ctrl[i]
		var steps := maxi(4, int(ceil(p1.distance_to(p2) / (spacing * 2.0))))
		for k in range(steps):
			raw.append(_catmull_rom(p0, p1, p2, p3, float(k) / float(steps)))
	# Drop duplicate consecutive samples (segment joins).
	for p in raw:
		if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 1e-4:
			pts.append(p)
	if closed and pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) < 1e-3:
		pts.remove_at(pts.size() - 1)
	cum.resize(pts.size())
	var acc := 0.0
	for i in range(pts.size()):
		if i > 0:
			acc += pts[i - 1].distance_to(pts[i])
		cum[i] = acc
	if closed and pts.size() > 1:
		length = acc + pts[pts.size() - 1].distance_to(pts[0])
	else:
		length = acc


static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


## Position at arc length `s` (wrapped when closed).
func point_at(s: float) -> Vector3:
	if pts.is_empty():
		return Vector3.ZERO
	if length > 1e-6 and closed:
		s = fposmod(s, length)
	var idx := _segment_index(s)
	if idx >= pts.size() - 1:
		if closed and length > 1e-6:
			# Wrapping segment: last sample -> first sample.
			var span := length - cum[idx]
			var tw := clampf((s - cum[idx]) / maxf(span, 1e-6), 0.0, 1.0)
			return pts[idx].lerp(pts[0], tw)
		return pts[pts.size() - 1]
	var seg := cum[idx + 1] - cum[idx]
	var t := clampf((s - cum[idx]) / maxf(seg, 1e-6), 0.0, 1.0)
	return pts[idx].lerp(pts[idx + 1], t)


## Unit tangent (direction of travel) at arc length `s`.
func tangent_at(s: float) -> Vector3:
	const D := 0.25
	var a := point_at(s - D)
	var b := point_at(s + D)
	var t := b - a
	if t.length_squared() < 1e-10:
		return Vector3.FORWARD
	return t.normalized()


## Local frame {pos, tangent, right} at arc length `s`.
## `right` = tangent x up (points to the LEFT of travel in Godot coords —
## consistent everywhere, signs are tuned per-station via `side`).
func frame_at(s: float) -> Dictionary:
	var f := tangent_at(s)
	var r := f.cross(Vector3.UP)
	if r.length_squared() < 1e-8:
		r = Vector3.RIGHT
	return {"pos": point_at(s), "tangent": f, "right": r.normalized()}


## Index of the segment containing arc length `s` (largest i with cum[i] <= s).
func _segment_index(s: float) -> int:
	var lo := 0
	var hi := cum.size()  # exclusive upper bound so the last sample is reachable
	while lo < hi:
		var mid := int(floor((lo + hi) * 0.5))
		if cum[mid] <= s:
			lo = mid + 1
		else:
			hi = mid
	return maxi(lo - 1, 0)


## Nearest arc length to a world position (coarse scan + refine).
func nearest_s(p: Vector3) -> float:
	if pts.is_empty():
		return 0.0
	var stride := maxi(1, int(pts.size() / 200.0))
	var best_i := 0
	var best_d := INF
	for i in range(0, pts.size(), stride):
		var d := pts[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best_i = i
	# Refine around the coarse hit.
	var approx_step := length / float(pts.size()) * float(stride)
	var lo := maxi(best_i - stride, 0)
	var hi := mini(best_i + stride, pts.size() - 1)
	for i in range(lo, hi + 1):
		var d := pts[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best_i = i
	return cum[best_i]


## Shortest distance from a world position to the curve.
func distance_to(p: Vector3) -> float:
	return sqrt(nearest_point(p).distance_squared_to(p))


func nearest_point(p: Vector3) -> Vector3:
	return point_at(nearest_s(p))


## Signed shortest delta from `from` to `to` along the loop, in (-L/2, L/2].
## Positive means `to` is ahead in the direction of travel.
static func wrapped_delta(from: float, to: float, loop_length: float) -> float:
	if loop_length <= 1e-6:
		return 0.0
	var d := fposmod(to - from, loop_length)
	if d > loop_length * 0.5:
		d -= loop_length
	return d