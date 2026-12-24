## intro_screen.gd — boot carousel for picking your engine.
##
## Shows every locomotive as a card (name, blurb, top speed, livery swatch).
## Locked engines show their price and cannot be chosen; owned ones can be
## selected freely. "ALL ABOARD!" starts the game. Built in code, touch-first.
extends CanvasLayer
class_name IntroScreen


signal select_pressed(loco_id: String)
signal start_pressed()

var _loco_defs: Array = []
var _unlocked: Array = []
var _current_id := ""
var _accent := Color.WHITE
var _index := 0

var _title: Label
var _card_box: VBoxContainer
var _swatch: Panel
var _start_btn: Button
var _root: Control


func setup(loco_defs: Array, unlocked: Array, current_id: String) -> void:
	_loco_defs = loco_defs
	_unlocked = unlocked
	_current_id = current_id
	_index = _index_of(current_id)


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.07, 0.1, 0.62)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(backdrop)

	var theme := Theme.new()
	theme.default_font_size = 26
	_root.theme = theme

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 18)
	center.add_child(col)

	_title = _label(col, "Mini Trains", 76, Color.WHITE)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := _label(col, "Choose your engine", 30, Color(0.85, 0.9, 0.95))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var carousel := HBoxContainer.new()
	carousel.alignment = BoxContainer.ALIGNMENT_CENTER
	carousel.add_theme_constant_override("separation", 24)
	col.add_child(carousel)

	var prev := _button(carousel, "‹", Vector2(90, 220), 60)
	prev.pressed.connect(func() -> void: _step(-1))
	_card_box = VBoxContainer.new()
	_card_box.custom_minimum_size = Vector2(560, 380)
	_card_box.alignment = BoxContainer.ALIGNMENT_CENTER
	carousel.add_child(_card_box)
	var next := _button(carousel, "›", Vector2(90, 220), 60)
	next.pressed.connect(func() -> void: _step(1))

	_start_btn = _button(col, "ALL ABOARD!", Vector2(420, 96), 40)
	_start_btn.pressed.connect(func() -> void: start_pressed.emit())

	_refresh()


func set_accent(color: Color) -> void:
	_accent = color
	_title.add_theme_color_override("font_color", color.lightened(0.35))
	var sb := _start_btn.get_theme_stylebox("normal") as StyleBoxFlat
	if sb != null:
		sb.bg_color = color.darkened(0.25)
	_refresh()


func show_screen() -> void:
	visible = true


func hide_screen() -> void:
	visible = false


func _step(d: int) -> void:
	if _loco_defs.is_empty():
		return
	_index = (_index + d + _loco_defs.size()) % _loco_defs.size()
	_refresh()


func _index_of(id: String) -> int:
	for i in range(_loco_defs.size()):
		if String(_loco_defs[i].get("id", "")) == id:
			return i
	return 0


## Public refresh after selection/accent changes.
func refresh() -> void:
	_refresh()


func _refresh() -> void:
	for c in _card_box.get_children():
		c.queue_free()
	if _loco_defs.is_empty():
		return
	var def: Dictionary = _loco_defs[_index]
	var id := String(def.get("id", ""))
	var owned := id in _unlocked
	var chosen := id == _current_id

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.2, 0.95)
	sb.corner_radius_top_left = 22
	sb.corner_radius_top_right = 22
	sb.corner_radius_bottom_left = 22
	sb.corner_radius_bottom_right = 22
	sb.border_width_bottom = 6
	sb.border_color = _accent if owned else Color(0.35, 0.37, 0.42)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", sb)
	_card_box.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	_swatch = Panel.new()
	_swatch.custom_minimum_size = Vector2(0, 74)
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = _accent if owned else Color(0.5, 0.5, 0.55)
	ssb.corner_radius_top_left = 12
	ssb.corner_radius_top_right = 12
	ssb.corner_radius_bottom_left = 12
	ssb.corner_radius_bottom_right = 12
	_swatch.add_theme_stylebox_override("panel", ssb)
	box.add_child(_swatch)

	var name_l := _label(box, String(def.get("name", id)), 40, Color.WHITE)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var desc := _label(box, String(def.get("description", "")), 24, Color(0.8, 0.85, 0.9))
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var kmh := int(round(float(def.get("max_speed", 9.0)) * 3.6))
	var power_label := {"steam": "Steam engine", "diesel": "Diesel shunter", "electric": "Electric tram-loco"}
	var stats := _label(box, "%s · Top speed %d km/h" % [
		String(power_label.get(String(def.get("power", "steam")), "Steam engine")), kmh,
	], 24, Color(0.7, 0.9, 1.0))
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	if owned:
		var sel := _button(btn_row, "CHOSEN" if chosen else "SELECT", Vector2(220, 70), 30)
		sel.disabled = chosen
		if not chosen:
			sel.pressed.connect(func() -> void: select_pressed.emit(id))
	else:
		var lock := _button(btn_row, "LOCKED · %d coins" % int(def.get("cost", 0)), Vector2(320, 70), 26)
		lock.disabled = true


func _label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, min_size: Vector2, font: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.28, 0.32, 0.4)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	b.add_theme_stylebox_override("normal", sb)
	parent.add_child(b)
	return b