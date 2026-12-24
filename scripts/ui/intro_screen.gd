## intro_screen.gd — boot carousel for picking your engine.
##
## Each card shows a LIVE 3D preview of the engine (rotating on a plinth,
## wearing the current livery), plus name, blurb, power type and top speed.
## Locked engines render dimmed behind a price badge. Built in code,
## touch-first. The preview lives in a SubViewport so it costs one extra
## camera on a tiny target.
extends CanvasLayer
class_name IntroScreen


signal select_pressed(loco_id: String)
signal start_pressed()
signal preview_changed(loco_id: String)
signal close_requested()
signal playtest_requested()


const PREVIEW_SIZE := Vector2i(520, 250)
const BTN_CLOSE := Color(0.7, 0.22, 0.2)

var _loco_defs: Array = []
var _unlocked: Array = []
var _current_id := ""
var _accent := Color.WHITE
var _index := 0

var _title: Label
var _card_box: VBoxContainer
var _start_btn: Button
var _close_btn: Button
var _root: Control
var _swap_mode := false


func setup(loco_defs: Array, unlocked: Array, current_id: String, swap := false) -> void:
	_loco_defs = loco_defs
	_unlocked = unlocked
	_current_id = current_id
	_index = _index_of(current_id)
	_swap_mode = swap


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.07, 0.1, 0.45)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(backdrop)

	var theme := Theme.new()
	theme.default_font_size = 26
	_root.theme = theme

	# The engine itself is the hero shot (world behind); controls sit below
	# it: arrows, then a one-strip info card, then ALL ABOARD at the bottom.
	var arrows := HBoxContainer.new()
	arrows.alignment = BoxContainer.ALIGNMENT_CENTER
	arrows.add_theme_constant_override("separation", 56)
	_root.add_child(arrows)
	_place_arrows(arrows)
	var prev := _button(arrows, "‹", Vector2(96, 96), 60)
	prev.pressed.connect(func() -> void: _step(-1))
	_take_btn = _button(arrows, "TAKE", Vector2(250, 96), 30)
	var tsb := _take_btn.get_theme_stylebox("normal") as StyleBoxFlat
	if tsb != null:
		tsb.bg_color = Color(0.3, 0.5, 0.35)
	_take_btn.pressed.connect(func() -> void:
		if _loco_defs.is_empty():
			return
		var d: Dictionary = _loco_defs[_index]
		select_pressed.emit(String(d.get("id", ""))))
	var next := _button(arrows, "›", Vector2(96, 96), 60)
	next.pressed.connect(func() -> void: _step(1))

	_info_panel = PanelContainer.new()
	var ip_sb := StyleBoxFlat.new()
	ip_sb.bg_color = Color(0.1, 0.12, 0.16, 0.88)
	ip_sb.corner_radius_top_left = 18
	ip_sb.corner_radius_top_right = 18
	ip_sb.corner_radius_bottom_left = 18
	ip_sb.corner_radius_bottom_right = 18
	ip_sb.border_width_bottom = 5
	ip_sb.border_color = _accent
	ip_sb.content_margin_left = 26.0
	ip_sb.content_margin_right = 26.0
	ip_sb.content_margin_top = 14.0
	ip_sb.content_margin_bottom = 14.0
	_info_panel.add_theme_stylebox_override("panel", ip_sb)
	_root.add_child(_info_panel)
	_place_info_panel(_info_panel)
	_info_label = _label(_info_panel, "", 24, Color.WHITE)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(560, 0)

	if _swap_mode:
		_close_btn = _button(_root, "X", Vector2(84, 84), 34)
		var csb := _close_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if csb != null:
			csb.bg_color = BTN_CLOSE
		_close_btn.pressed.connect(func() -> void: close_requested.emit())
		_place_top_right(_close_btn)
	else:
		_start_btn = _button(_root, "ALL ABOARD!", Vector2(430, 96), 38)
		_start_btn.pressed.connect(func() -> void: start_pressed.emit())
		_place_bottom_centre(_start_btn)
		# Temporary QA door (removed before ship): jumps straight to the
		# feature bench from the home page.
		var test_btn := _button(_root, "PLAY TEST", Vector2(190, 64), 22)
		var tsbb := test_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if tsbb != null:
			tsbb.bg_color = Color(0.35, 0.3, 0.45)
		test_btn.pressed.connect(func() -> void: playtest_requested.emit())
		test_btn.anchor_left = 0.0
		test_btn.anchor_top = 1.0
		test_btn.anchor_bottom = 1.0
		test_btn.offset_left = 18.0
		test_btn.offset_right = 208.0
		test_btn.offset_top = -84.0
		test_btn.offset_bottom = -20.0

	_refresh()


var _info_label: Label
var _info_panel: PanelContainer


func _shortcut_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_left"):
		_step(-1)
	elif event.is_action_pressed("ui_right"):
		_step(1)


func _place_arrows(c: HBoxContainer) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = 0.66
	c.anchor_bottom = 0.78
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _place_info_panel(p: PanelContainer) -> void:
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.045
	p.anchor_bottom = 0.27
	p.offset_left = -340.0
	p.offset_right = 340.0


func _place_bottom_centre(b: Button) -> void:
	b.anchor_left = 0.5
	b.anchor_right = 0.5
	b.anchor_top = 0.9
	b.anchor_bottom = 0.985
	b.offset_left = -215.0
	b.offset_right = 215.0


func _place_top_right(b: Button) -> void:
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.anchor_top = 0.0
	b.anchor_bottom = 0.0
	b.offset_left = -100.0
	b.offset_right = -16.0
	b.offset_top = 16.0
	b.offset_bottom = 100.0


## ---- carousel -----------------------------------------------------------

func set_accent(color: Color) -> void:
	_accent = color
	if _info_panel != null:
		var sb := _info_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if sb != null:
			sb.border_color = color
	_refresh()


func hide_screen() -> void:
	visible = false


func _place_rect_top_right(btn: Button) -> void:
	btn.anchor_left = 1.0
	btn.anchor_right = 1.0
	btn.anchor_top = 0.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -100.0
	btn.offset_right = -16.0
	btn.offset_top = 16.0
	btn.offset_bottom = 100.0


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


func refresh() -> void:
	_refresh()


func _refresh() -> void:
	if _loco_defs.is_empty():
		return
	var def: Dictionary = _loco_defs[_index]
	var id := String(def.get("id", ""))
	var owned := id in _unlocked
	var chosen := id == _current_id
	preview_changed.emit(id)

	var power_label := {
		"steam": "Steam engine",
		"diesel": "Diesel shunter",
		"electric": "Electric tram-loco",
		"rocket": "Rocket express",
	}
	var kmh := int(round(float(def.get("max_speed", 9.0)) * 3.6))
	var lines: Array = [String(def.get("name", id))]
	lines.append("%s · top speed %d km/h" % [
		String(power_label.get(String(def.get("power", "steam")), "Steam engine")), kmh])
	lines.append("Grip ×%.1f · charm +%d coins per delivery" % [
		float(def.get("grip", 1.0)), int(def.get("charm", 0))])
	if not owned:
		lines.append("Locked · costs %d coins — earn them running the line" % int(def.get("cost", 0)))
	elif chosen:
		lines.append("Driving this one now")
	else:
		lines.append("Press TAKE to drive this engine")
	_info_label.text = "\n".join(lines)
	_info_label.add_theme_color_override("font_color", Color.WHITE if owned else Color(0.75, 0.75, 0.8))

	_take_btn.disabled = not owned or chosen
	_take_btn.text = "DRIVING" if chosen else ("LOCKED" if not owned else "TAKE")
	if _info_panel != null:
		var isb := _info_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if isb != null:
			isb.border_color = _accent if owned else Color(0.4, 0.42, 0.48)


var _take_btn: Button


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