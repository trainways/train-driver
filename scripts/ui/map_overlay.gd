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


const MAP_W := 1240.0
const MAP_H := 500.0
const MARGIN := 84.0

var _dim: ColorRect
var _map: Control
var _begin_btn: Button
var _lines_2d: Array = []       # [{pts: PackedVector2Array, closed: bool, width: float}]
var _marks_2d: Array = []     # [{p: Vector2, kind: String, color: Color, label: String}]
var _goal_2d := Vector2.INF
var _mw := MAP_W
var _mh := MAP_H
var _text_labels: Array = []
var _t := 0.0


## polylines: [{pts: Array[Vector3], closed: bool, width: float}] — one per
## route. markers: [{pos: Vector3, kind: String, color: Color, label: String, goal: bool}]
func build(polylines: Array, markers: Array) -> void:
	layer = 30
	# Size the schematic to whatever canvas we actually have: a remote
	# session renders into 960x640 and must not lose its start button or
	 # its margins to a pixel layout calibrated on a big monitor.
	var vp := get_viewport().get_visible_rect().size
	# Claim nearly all of the canvas: only the banner strip and the button
	 # band are sacred; everything else belongs to the schematic.
	_mw = clampf(vp.x - 24.0, 640.0, 1600.0)
	_mh = clampf(vp.y - 150.0, 360.0, 640.0)
	# Rebuilds replace everything: stale lines or dots would ghost through.
	_lines_2d.clear()
	_marks_2d.clear()
	_goal_2d = Vector2.INF
	if _dim == null:
		_dim = ColorRect.new()
		_dim.color = Color(0.03, 0.04, 0.06, 0.78)
		_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_dim)

	if _map == null:
		_map = Control.new()
		_map.custom_minimum_size = Vector2(MAP_W, MAP_H)
		add_child(_map)
	_place_centred(_map, 0.49)
	if not _map.draw.is_connected(_on_draw):
		_map.draw.connect(_on_draw)

	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for pl in polylines:
		for p in pl.pts:
			var v := Vector2(float(p.x), float(p.z))
			mn = mn.min(v)
			mx = mx.max(v)
	var span := Vector2(maxf(mx.x - mn.x, 1.0), maxf(mx.y - mn.y, 1.0))
	var scx := (_mw - MARGIN * 2.0) / maxf(span.x, 1.0)
	var scy := (_mh - MARGIN * 2.0) / maxf(span.y, 1.0)
	# Each axis takes all the space it can while staying within 2x of the
	 # other's scale: fills the canvas without turning the net into taffy
	 # (or, twice upon it, off the screen).
	var sx := minf(scx, scy * 2.0)
	var sy := minf(scy, scx * 2.0)
	var centre := (mn + mx) * 0.5

	for pl in polylines:
		var pts2d := PackedVector2Array()
		var src: Array = pl.pts
		var stride := 8 if src.size() > 200 else 1
		for i in range(0, src.size(), stride):
			pts2d.append(_project(src[i], mn, centre, sx, sy))
		if bool(pl.closed) and pts2d.size() > 1:
			pts2d.append(pts2d[0])
		_lines_2d.append({"pts": pts2d, "closed": bool(pl.closed), "width": float(pl.get("width", 5.0))})

	for m in markers:
		var p2 := _project(m.pos, mn, centre, sx, sy)
		_marks_2d.append({
			"p": p2,
			"kind": String(m.get("kind", "station")),
			"color": m.get("color", Color.WHITE),
			"label": String(m.get("label", "")),
			"detail": String(m.get("detail", "")),
		})
		if bool(m.get("goal", false)):
			_goal_2d = p2
	_layout_labels()

	if _begin_btn == null:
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
		_begin_btn.anchor_top = 0.88
		_begin_btn.anchor_bottom = 0.97
		_begin_btn.offset_left = -210.0
		_begin_btn.offset_right = 210.0
		_begin_btn.offset_top = 0.0
		_begin_btn.offset_bottom = 0.0

	# Hover + click: rings on the schematic, a story card for the chosen dot.
	if not _map.gui_input.is_connected(_on_map_gui):
		_map.gui_input.connect(_on_map_gui)
		_dim.gui_input.connect(func(_ev: InputEvent) -> void: _clear_selection())
	if _card == null:
		_build_detail_card()


## The little parchment card that tells you what a chosen dot means.
var _card: PanelContainer
var _card_name: Label
var _card_detail: Label


func _build_detail_card() -> void:
	_card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.15, 0.95)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	sb.border_width_bottom = 4
	sb.border_color = Color(0.95, 0.8, 0.3)
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 14.0
	_card.add_theme_stylebox_override("panel", sb)
	_map.add_child(_card)
	_card.anchor_left = 0.0
	_card.anchor_right = 1.0
	_card.anchor_top = 1.0
	_card.anchor_bottom = 1.0
	_card.offset_left = 40.0
	_card.offset_right = -40.0
	_card.offset_top = -128.0
	_card.offset_bottom = -14.0
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_card.add_child(box)
	_card_name = Label.new()
	_card_name.add_theme_font_size_override("font_size", 27)
	_card_name.add_theme_color_override("font_color", Color(0.98, 0.9, 0.55))
	box.add_child(_card_name)
	_card_detail = Label.new()
	_card_detail.add_theme_font_size_override("font_size", 20)
	_card_detail.add_theme_color_override("font_color", Color(0.88, 0.92, 0.97))
	_card_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_card_detail)
	_card.visible = false


var _hover := -1
var _sel := -1


## Marker under the pointer, if any (generous radius — touch-first).
func _marker_at(pos: Vector2) -> int:
	var best := -1
	var best_d := 26.0
	for i in range(_marks_2d.size()):
		var d := pos.distance_to(_marks_2d[i].p as Vector2)
		if d < best_d:
			best_d = d
			best = i
	return best


func _on_map_gui(ev: InputEvent) -> void:
	var mm := ev as InputEventMouseMotion
	if mm != null:
		var h := _marker_at(mm.position)
		if h != _hover:
			_hover = h
			_map.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h >= 0 else Control.CURSOR_ARROW
			_map.queue_redraw()
		return
	var mb := ev as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var hit := _marker_at(mb.position)
		if hit >= 0:
			_sel = hit
			_show_card(hit)
		else:
			_clear_selection()
		_map.queue_redraw()


func _show_card(idx: int) -> void:
	var m: Dictionary = _marks_2d[idx]
	var name_txt := String(m.label)
	if name_txt == "":
		match String(m.kind):
			"signal":
				name_txt = "Signal"
			"crossing":
				name_txt = "Level crossing"
			"points":
				name_txt = "Interchange points"
			"turntable":
				name_txt = "Turntable"
			"yard":
				name_txt = "THE YARD"
			_:
				name_txt = String(m.kind).capitalize()
	_card_name.text = name_txt
	var detail := String(m.detail)
	if detail == "":
		detail = "A stop on the line." if String(m.kind) == "station" else "Look — no work here, just railway."
	_card_detail.text = detail
	_card.visible = true


func _clear_selection() -> void:
	if _sel >= 0 or (_card != null and _card.visible):
		_sel = -1
		if _card != null:
			_card.visible = false
		if _map != null:
			_map.queue_redraw()


## Nudge station names into free air: try six offsets around each dot, keep
## the first that clears every label placed so far. As the network grows the
## map stays readable instead of turning into soup.
const LABEL_DIRS := [
	Vector2(15, -9), Vector2(15, 11), Vector2(-15, -9), Vector2(-15, 11),
	Vector2(0, -28), Vector2(0, 32), Vector2(26, -20), Vector2(-26, -20),
	Vector2(26, 22), Vector2(-26, 22), Vector2(0, -46), Vector2(0, 50),
	Vector2(44, -14), Vector2(-44, -14), Vector2(44, 16), Vector2(-44, 16),
	Vector2(10, -62), Vector2(-10, -62), Vector2(10, 64), Vector2(-10, 64),
	Vector2(60, -40), Vector2(-60, -40), Vector2(60, 42), Vector2(-60, 42),
]


func _layout_labels() -> void:
	var placed: Array = []
	for m in _marks_2d:
		if String(m.kind) != "station" or String(m.label) == "":
			continue
		var base: Vector2 = m.p
		var w := 8.6 * String(m.label).length() + 10.0
		var h := 20.0
		var chosen := Vector2(15, -9)
		var ok := false
		for d in LABEL_DIRS:
			var rect := Rect2(base + d - Vector2(0, h * 0.5), Vector2(w, h))
			if d.x < 0.0:
				rect.position.x = base.x + d.x - w
			var clash := false
			for pr in placed:
				if rect.intersects(pr):
					clash = true
					break
			if not clash:
				chosen = d
				ok = true
				placed.append(rect)
				break
		if not ok:
			# Crowded corner: stagger downwards so nothing ever sits on top.
			chosen = Vector2(14, 12 + float(placed.size()) * 6.0)
			placed.append(Rect2(base + chosen - Vector2(0, h * 0.5), Vector2(w, h)))
		m["loff"] = chosen
	_relax(_marks_2d)


## A few gentle passes nudging any still-touching labels apart, clamped to
## the schematic: crowded networks stay legible instead of stacking soup.
func _relax(marks: Array) -> void:
	for pass_i in range(8):
		var moved := false
		for i in range(marks.size()):
			var mi: Dictionary = marks[i]
			if String(mi.kind) != "station" or String(mi.label) == "":
				continue
			for j in range(i + 1, marks.size()):
				var mj: Dictionary = marks[j]
				if String(mj.kind) != "station" or String(mj.label) == "":
					continue
				var ri := _label_rect(mi)
				var rj := _label_rect(mj)
				if not ri.intersects(rj):
					continue
				var push := rj.get_center() - ri.get_center()
				if push.length_squared() < 1.0:
					push = Vector2(0, 10)
				push = push.limit_length(16.0) * 0.5
				mi["loff"] = _clamp_off((mi["loff"] as Vector2) - push)
				mj["loff"] = _clamp_off((mj["loff"] as Vector2) + push)
				moved = true
		if not moved:
			return


func _label_rect(m: Dictionary) -> Rect2:
	var w := 8.6 * String(m.label).length() + 10.0
	var off: Vector2 = m.get("loff", Vector2(15, -9))
	return Rect2((m.p as Vector2) + off - Vector2(0, 10.0), Vector2(w, 20.0))


func _clamp_off(off: Vector2) -> Vector2:
	return Vector2(clampf(off.x, -_mw * 0.5 + 12.0, _mw * 0.5 - 12.0),
		clampf(off.y, -_mh * 0.5 + 12.0, _mh * 0.5 - 12.0))


func show_briefing(number: int, total: int, brief: String) -> void:
	visible = true
	_sel = -1
	_hover = -1
	if _card != null:
		_card.visible = false
	for l in _text_labels:
		(l as Node).queue_free()
	_text_labels.clear()
	# Instructions live in their own banner ABOVE the schematic — never on it.
	_add_banner("Mission %d of %d" % [number, total], Vector2(110, 26), 28, Color(0.9, 0.95, 1.0))
	_add_banner(brief, Vector2(110, 66), 22, Color(0.8, 0.85, 0.9))
	for m in _marks_2d:
		if String(m.kind) == "station" and String(m.label) != "":
			var off: Vector2 = m.get("loff", Vector2(15, -9))
			_add_text(String(m.label), (m.p as Vector2) + off, 17, Color(0.88, 0.92, 0.96))
	_map.queue_redraw()


func hide_briefing() -> void:
	visible = false


func _process(delta: float) -> void:
	if not visible or _map == null:
		return
	_t += delta
	_map.queue_redraw()


func _project(p: Variant, mn: Vector2, centre: Vector2, sx: float, sy: float) -> Vector2:
	var v := Vector2(float((p as Vector3).x), float((p as Vector3).z))
	return (v - centre) * Vector2(sx, sy) + Vector2(_mw, _mh) * 0.5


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
	c.offset_left = -_mw * 0.5
	c.offset_right = _mw * 0.5
	c.offset_top = -_mh * 0.5
	c.offset_bottom = _mh * 0.5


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
	# Hover halo + selected pulse — the map answers your finger.
	if _hover >= 0 and _hover < _marks_2d.size():
		_map.draw_arc(_marks_2d[_hover].p as Vector2, 14.0, 0.0, TAU, 30, Color(1, 1, 1, 0.85), 3.0)
	if _sel >= 0 and _sel < _marks_2d.size():
		var sr := 17.0 + sin(_t * 5.0) * 1.5
		_map.draw_arc(_marks_2d[_sel].p as Vector2, sr, 0.0, TAU, 34, Color(0.95, 0.8, 0.3), 4.0)
