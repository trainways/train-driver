## map_overlay.gd — schematic network briefing shown at the start of each mission.
##
## Draws the whole railway flat-on: the circuit, the spur to The Yard, every
## stop, signal, crossing and the points, with the current goal marked. Kids
## read pictures, not paragraphs: shapes and names only, one BEGIN button.
extends CanvasLayer
class_name MapOverlay


signal begin_pressed()


func _ready() -> void:
	# Nothing drawn until build(); stay out of the way (and silent).
	visible = false


const MAP_W := 1080.0
const MAP_H := 520.0
const MARGIN := 70.0

var _dim: ColorRect
var _map: Control
var _begin_btn: Button
var _lines_2d: Array = []       # [{pts: PackedVector2Array, closed: bool, width: float}]
var _marks_2d: Array = []     # [{p: Vector2, kind: String, color: Color, label: String}]
var _goal_2d := Vector2.INF
var _text_labels: Array = []
var _t := 0.0


## polylines: [{pts: Array[Vector3], closed: bool, width: float}] — one per
## route. markers: [{pos: Vector3, kind: String, color: Color, label: String, goal: bool}]
func build(polylines: Array, markers: Array) -> void:
	layer = 30
	_dim = ColorRect.new()
	_dim.color = Color(0.03, 0.04, 0.06, 0.78)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	_map = Control.new()
	_map.custom_minimum_size = Vector2(MAP_W, MAP_H)
	add_child(_map)
	_place_centred(_map, 0.50)
	_map.draw.connect(_on_draw)

	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for pl in polylines:
		for p in pl.pts:
			var v := Vector2(float(p.x), float(p.z))
			mn = mn.min(v)
			mx = mx.max(v)
	var span := Vector2(maxf(mx.x - mn.x, 1.0), maxf(mx.y - mn.y, 1.0))
	var sc := minf((MAP_W - MARGIN * 2.0) / span.x, (MAP_H - MARGIN * 2.0) / span.y)
	var centre := (mn + mx) * 0.5

	for pl in polylines:
		var pts2d := PackedVector2Array()
		var src: Array = pl.pts
		var stride := 8 if src.size() > 200 else 1
		for i in range(0, src.size(), stride):
			pts2d.append(_project(src[i], mn, centre, sc))
		if bool(pl.closed) and pts2d.size() > 1:
			pts2d.append(pts2d[0])
		_lines_2d.append({"pts": pts2d, "closed": bool(pl.closed), "width": float(pl.get("width", 5.0))})

	for m in markers:
		var p2 := _project(m.pos, mn, centre, sc)
		_marks_2d.append({
			"p": p2,
			"kind": String(m.get("kind", "station")),
			"color": m.get("color", Color.WHITE),
			"label": String(m.get("label", "")),
		})
		if bool(m.get("goal", false)):
			_goal_2d = p2

	_begin_btn = Button.new()
	_begin_btn.text = "BEGIN THE RUN"
	_begin_btn.focus_mode = Control.FOCUS_NONE
	_begin_btn.add_theme_font_size_override("font_size", 34)
	_begin_btn.custom_minimum_size = Vector2(420, 92)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.25, 0.62, 0.3)
	sb.corner_radius_top_left = 20
	sb.corner_radius_top_right = 20
	sb.corner_radius_bottom_left = 20
	sb.corner_radius_bottom_right = 20
	_begin_btn.add_theme_stylebox_override("normal", sb)
	_begin_btn.pressed.connect(func() -> void: begin_pressed.emit())
	add_child(_begin_btn)
	_begin_btn.anchor_left = 0.5
	_begin_btn.anchor_right = 0.5
	_begin_btn.offset_left = -210.0
	_begin_btn.offset_right = 210.0
	_begin_btn.offset_top = 700.0
	_begin_btn.offset_bottom = 792.0


func show_briefing(number: int, total: int, brief: String) -> void:
	visible = true
	for l in _text_labels:
		(l as Node).queue_free()
	_text_labels.clear()
	# Instructions live in their own banner ABOVE the schematic — never on it.
	_add_banner("Mission %d of %d" % [number, total], Vector2(110, 26), 28, Color(0.9, 0.95, 1.0))
	_add_banner(brief, Vector2(110, 66), 22, Color(0.8, 0.85, 0.9))
	for m in _marks_2d:
		if String(m.kind) == "station" and String(m.label) != "":
			_add_text(String(m.label), (m.p as Vector2) + Vector2(14, -10), 17, Color(0.85, 0.9, 0.95))
	_map.queue_redraw()


func hide_briefing() -> void:
	visible = false


func _process(delta: float) -> void:
	if not visible or _map == null:
		return
	_t += delta
	_map.queue_redraw()


func _project(p: Variant, mn: Vector2, centre: Vector2, sc: float) -> Vector2:
	var v := Vector2(float((p as Vector3).x), float((p as Vector3).z))
	return (v - centre) * sc + Vector2(MAP_W, MAP_H) * 0.5


func _add_text(text: String, pos: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	l.position = pos
	_map.add_child(l)
	_text_labels.append(l)


## Screen-space banner text (briefings): lives on the overlay itself, so it
## never rides along with the schematic underneath.
func _add_banner(text: String, pos: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 8)
	l.position = pos
	l.custom_minimum_size = Vector2(MAP_W - 220.0, 0)
	add_child(l)
	_text_labels.append(l)


func _place_centred(c: Control, anchor_y: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = anchor_y
	c.anchor_bottom = anchor_y
	c.offset_left = -MAP_W * 0.5
	c.offset_right = MAP_W * 0.5
	c.offset_top = -MAP_H * 0.5
	c.offset_bottom = MAP_H * 0.5


func _on_draw() -> void:
	for l in _lines_2d:
		var pts: PackedVector2Array = l.pts
		if pts.size() > 1:
			_map.draw_polyline(pts, Color(0.33, 0.29, 0.25), float(l.width), bool(l.closed))
	for m in _marks_2d:
		var p: Vector2 = m.p
		match String(m.kind):
			"station":
				_map.draw_circle(p, 9.0, m.color as Color)
			"signal":
				_map.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color(0.95, 0.95, 0.9))
			"crossing":
				_map.draw_line(p - Vector2(8, 8), p + Vector2(8, 8), Color(0.95, 0.75, 0.2), 3.0)
				_map.draw_line(p - Vector2(8, -8), p + Vector2(8, -8), Color(0.95, 0.75, 0.2), 3.0)
			"points":
				_map.draw_polygon(PackedVector2Array([p + Vector2(0, -9), p + Vector2(8, 5), p + Vector2(-8, 5)]), PackedColorArray([Color(0.95, 0.7, 0.2)]))
			"turntable":
				_map.draw_circle(p, 10.0, Color(0.55, 0.6, 0.65))
				_map.draw_circle(p, 7.0, Color(0.1, 0.12, 0.16))
				_map.draw_line(p - Vector2(7, 0), p + Vector2(7, 0), Color(0.55, 0.6, 0.65), 2.0)
				_map.draw_line(p - Vector2(0, 7), p + Vector2(0, 7), Color(0.55, 0.6, 0.65), 2.0)
			"yard":
				_map.draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), Color(0.9, 0.65, 0.2))
			_:
				pass
	if _goal_2d != Vector2.INF:
		# Fake a pulsing ring: bright disc over a dark one.
		var r := 15.0 + sin(_t * 4.0) * 3.0
		_map.draw_circle(_goal_2d, r, Color(1.0, 0.85, 0.3))
		_map.draw_circle(_goal_2d, r - 5.0, Color(0.1, 0.12, 0.16))
