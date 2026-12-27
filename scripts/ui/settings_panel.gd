## settings_panel.gd — the gear button + settings card (volumes, rounds,
## quality tier, tutorial hints), available at any time in the top-right.
##
## Its own CanvasLayer (35: above briefings and intros, below the bench and
## finale). Main only ever sees HUD.settings_changed with the full dict.
extends CanvasLayer
class_name SettingsPanel


signal settings_changed(changes: Dictionary)

const BTN_GREEN := Color(0.25, 0.62, 0.3)
const ROUND_CHOICES := [3, 5, 9]
const ROUND_LABELS := ["Short (3)", "Standard (5)", "Marathon (9)"]
const QUALITY_CYCLE := ["high", "medium", "low"]

var _gear_btn: Button = null
var _panel: PanelContainer = null
var _sl_master: HSlider
var _sl_engine: HSlider
var _sl_music: HSlider
var _btn_rounds: Button
var _btn_quality: Button
var _btn_hints: Button
## Last settings pushed in from the save (so opening the card reflects them).
var _saved_st := {}


func _init() -> void:
	layer = 35   # above briefings and intros, below benches


func ensure() -> void:
	_ensure_built()


## Push saved settings into the widgets without firing changes back.
func apply_settings(st: Dictionary) -> void:
	_saved_st = st.duplicate(true)
	_ensure_built()
	_reflect(true)


func _ensure_built() -> void:
	if _gear_btn != null:
		return
	_gear_btn = Button.new()
	_gear_btn.custom_minimum_size = Vector2(64, 64)
	_gear_btn.focus_mode = Control.FOCUS_NONE
	_gear_btn.icon = HudIcons.texture("gears")
	_gear_btn.expand_icon = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.14, 0.18, 0.85)
	sb.corner_radius_top_left = 18
	sb.corner_radius_top_right = 18
	sb.corner_radius_bottom_left = 18
	sb.corner_radius_bottom_right = 18
	_gear_btn.add_theme_stylebox_override("normal", sb)
	_gear_btn.pressed.connect(_on_gear_pressed)
	add_child(_gear_btn)
	_gear_btn.anchor_left = 1.0
	_gear_btn.anchor_top = 0.0
	_gear_btn.offset_left = -78.0
	_gear_btn.offset_right = -14.0
	_gear_btn.offset_top = 14.0
	_gear_btn.offset_bottom = 78.0
	_build_panel()


func _on_gear_pressed() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_reflect(true)


func _build_panel() -> void:
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.12, 0.16, 0.97)
	sb.corner_radius_top_left = 20
	sb.corner_radius_top_right = 20
	sb.corner_radius_bottom_left = 20
	sb.corner_radius_bottom_right = 20
	sb.border_width_bottom = 5
	sb.border_color = Color(0.55, 0.75, 0.95)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	sb.content_margin_top = 18.0
	sb.content_margin_bottom = 18.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -300.0
	_panel.offset_right = 300.0
	_panel.offset_top = -260.0
	_panel.offset_bottom = 260.0
	_panel.visible = false

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_panel.add_child(box)
	var title := Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_sl_master = _slider_row(box, "Master volume")
	_sl_engine = _slider_row(box, "Engine voice")
	_sl_engine.max_value = 1.5   # headroom above the designed house level
	_sl_music = _slider_row(box, "Music")
	_btn_rounds = _choice_row(box, "Rounds", "Standard (5)")
	_btn_quality = _choice_row(box, "Quality", "High")
	_btn_hints = _choice_row(box, "Hints", "On")
	_btn_rounds.pressed.connect(_cycle_rounds)
	_btn_quality.pressed.connect(_cycle_quality)
	_btn_hints.pressed.connect(_cycle_hints)
	var close := Button.new()
	close.text = "DONE"
	close.custom_minimum_size = Vector2(200, 60)
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_size_override("font_size", 24)
	var cb := StyleBoxFlat.new()
	cb.bg_color = BTN_GREEN
	cb.corner_radius_top_left = 16
	cb.corner_radius_top_right = 16
	cb.corner_radius_bottom_left = 16
	cb.corner_radius_bottom_right = 16
	close.add_theme_stylebox_override("normal", cb)
	close.pressed.connect(func() -> void: _panel.visible = false)
	box.add_child(close)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if not _saved_st.is_empty():
		_reflect(true)


## Copy `_saved_st` into the widgets. `silent` blocks the sliders' signals.
func _reflect(silent: bool) -> void:
	if _sl_master == null or _saved_st.is_empty():
		return
	if silent:
		_sl_master.set_block_signals(true)
		_sl_engine.set_block_signals(true)
		_sl_music.set_block_signals(true)
	_sl_master.value = clampf(float(_saved_st.get("master", 0.8)), 0.0, 1.0)
	_sl_engine.value = clampf(float(_saved_st.get("engine", 1.0)), 0.0, 1.5)
	_sl_music.value = clampf(float(_saved_st.get("music", 0.6)), 0.0, 1.0)
	if silent:
		_sl_master.set_block_signals(false)
		_sl_engine.set_block_signals(false)
		_sl_music.set_block_signals(false)
	var rounds := int(_saved_st.get("rounds", 5))
	var ri := ROUND_CHOICES.find(rounds)
	_btn_rounds.text = ROUND_LABELS[ri] if ri >= 0 else "Standard (5)"
	_btn_quality.text = String(_saved_st.get("quality", "high")).capitalize()
	_btn_hints.text = "On" if bool(_saved_st.get("hints", true)) else "Off"


func _slider_row(parent: Node, caption: String) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var l := Label.new()
	l.text = caption
	l.add_theme_font_size_override("font_size", 22)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.01
	sl.custom_minimum_size = Vector2(280, 28)
	sl.value_changed.connect(func(_v: float) -> void: _emit_settings())
	row.add_child(sl)
	return sl


func _choice_row(parent: Node, caption: String, initial: String) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var l := Label.new()
	l.text = caption
	l.add_theme_font_size_override("font_size", 22)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var b := Button.new()
	b.text = initial
	b.custom_minimum_size = Vector2(280, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0.2, 0.24, 0.3)
	bs.corner_radius_top_left = 12
	bs.corner_radius_top_right = 12
	bs.corner_radius_bottom_left = 12
	bs.corner_radius_bottom_right = 12
	b.add_theme_stylebox_override("normal", bs)
	row.add_child(b)
	return b


func _cycle_rounds() -> void:
	var i := ROUND_LABELS.find(_btn_rounds.text)
	_btn_rounds.text = ROUND_LABELS[(i + 1) % ROUND_LABELS.size()]
	_emit_settings()


func _cycle_quality() -> void:
	var cur := String(_btn_quality.text).to_lower()
	var i := QUALITY_CYCLE.find(cur)
	_btn_quality.text = QUALITY_CYCLE[(i + 1) % QUALITY_CYCLE.size()].capitalize()
	_emit_settings()


func _cycle_hints() -> void:
	_btn_hints.text = "Off" if _btn_hints.text == "On" else "On"
	_emit_settings()


func _emit_settings() -> void:
	if _sl_master == null:
		return
	var rounds := 5
	for i in range(ROUND_CHOICES.size()):
		if ROUND_LABELS[i] == _btn_rounds.text:
			rounds = ROUND_CHOICES[i]
	settings_changed.emit({
		"master": _sl_master.value,
		"engine": _sl_engine.value,
		"music": _sl_music.value,
		"rounds": rounds,
		"quality": String(_btn_quality.text).to_lower(),
		"hints": _btn_hints.text == "On",
	})
