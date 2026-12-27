## hud.gd — the interface, built in code (touch-first, big targets).
##
## Kid-first layout rules:
##   - stats are BARS, not walls of numbers (people / cargo / next-stop / rank)
##   - one notification lane (a queued ticker), never a stack of toasts
##   - stop results pop in the WORLD above the train, not over the HUD
##   - modals fade the world behind them instead of covering it with panels
##   - bottom-centre column (task / hint / speed) lives between the two
##     thumb zones so nothing overlaps
extends CanvasLayer
class_name HUD


signal gas_down
signal gas_up
signal brake_down
signal brake_up
signal whistle_pressed
signal camera_pressed
signal shop_toggled
signal shop_action(action_id: String)
signal shop_close_requested
signal station_task_pressed
signal contract_chosen(index: int)
signal settings_changed(changes: Dictionary)


const BTN_STEEL := Color(0.3, 0.34, 0.42)
## The Yard has its own workshop palette so it never reads as part of the
## bright outdoor game screen.

var _speed_fill: Panel
var _speed_label: Label
var _hint_panel: PanelContainer
var _hint_label: Label
var _ticker: Label
var _shop: ShopPanel = null
var _task_btn: Button
var _job_shelf: JobShelf = null
## True while gameplay screens own the view (false during intro/briefings).
var _play_ui_on := true
var _overlay: ColorRect

var _notices := NoticeLane.new()
var _ticker_fade_tw: Tween = null


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var theme := Theme.new()
	theme.default_font_size = 24
	root.theme = theme

	# Modal dim sits first so every panel draws above it.
	_overlay = ColorRect.new()
	_overlay.color = Color(0.02, 0.03, 0.05, 0.0)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	root.add_child(_overlay)

	_build_stats(root)
	_build_pedals(root)
	_build_side_buttons(root)
	_build_centre_column(root)
	_build_ticker(root)
	_build_contract_card(root)
	_build_shop(root)


## ---- stats panel: bars, not paragraphs --------------------------------

func _build_stats(root: Control) -> void:
	_stats_panel = ConductorCard.new()
	_stats_panel.name = "ConductorCard"
	root.add_child(_stats_panel)


## Fills bars and chips on the conductor card (kept as a HUD convenience).
func set_bar(key: String, ratio: float, value_text: String = "") -> void:
	if _stats_panel != null:
		_stats_panel.set_bar(key, ratio, value_text)


## ---- thumb zones --------------------------------------------------------

func _build_pedals(root: Control) -> void:
	_pedals_box = ThumbPedals.new()
	_pedals_box.name = "ThumbPedals"
	root.add_child(_pedals_box)
	_pedals_box.gas_changed.connect(func(down: bool) -> void:
		if down:
			gas_down.emit()
		else:
			gas_up.emit())
	_pedals_box.brake_changed.connect(func(down: bool) -> void:
		if down:
			brake_down.emit()
		else:
			brake_up.emit())


## Hide or show every play control (intro / modal screens take these away).
func set_play_ui(visible: bool) -> void:
	_play_ui_on = visible
	for n in [_stats_panel, _pedals_box, _side_box, _centre_col, _ticker_panel, _job_shelf]:
		if n != null:
			(n as CanvasItem).visible = visible
	if not visible:
		# Menus get a clean slate: no stale toasts draining behind a map.
		_reset_notices()
		if _hint_tw != null and _hint_tw.is_valid():
			_hint_tw.kill()
		_hint_panel.visible = false
	else:
		if _ticker_panel != null:
			_ticker_panel.visible = not _notices.current.is_empty()
		if _hint_on and _hints_on and _hint_label.text != "":
			_layout_hint(_hint_label.text)
			_hint_panel.visible = true
			_hint_panel.modulate.a = 1.0
			_arm_hint_timer()
		elif _hint_panel != null:
			_hint_panel.visible = false


var _stats_panel: ConductorCard = null
var _pedals_box: ThumbPedals = null
var _side_box: HBoxContainer
var _centre_col: VBoxContainer


## Swap the camera button's pictogram when the view changes.
func set_cam_mode(mode_name: String) -> void:
	if _cam_btn == null:
		return
	var kind := "chase"
	match mode_name:
		"First person":
			kind = "fp"
		"Close":
			kind = "close"
		"Top":
			kind = "top"
		_:
			kind = "chase"
	_cam_btn.icon = HudIcons.pixel(kind)

func _build_side_buttons(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	_side_box = box
	var whistle := _make_button(box, "TOOT", BTN_STEEL, Vector2(110, 110), 26)
	whistle.pressed.connect(func() -> void: whistle_pressed.emit())
	_cam_btn = _make_button(box, "", BTN_STEEL, Vector2(110, 110), 26)
	_cam_btn.icon = HudIcons.pixel("chase")
	_cam_btn.expand_icon = true
	_cam_btn.pressed.connect(func() -> void: camera_pressed.emit())
	_place_rect(box, Vector2(0, 1), box.get_combined_minimum_size(), Vector2(18, 18))


var _cam_btn: Button


func _build_centre_column(root: Control) -> void:
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 10)
	root.add_child(col)
	_centre_col = col
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_task_btn = _make_button(root, "TASK", BTN_STEEL, Vector2(320, 70), 26)
	_task_btn.visible = false
	_task_btn.pressed.connect(func() -> void: station_task_pressed.emit())
	_place_rect(_task_btn, Vector2(0.5, 1), Vector2(320, 70), Vector2(0, 150))

	_hint_panel = PanelContainer.new()
	root.add_child(_hint_panel)
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.09, 0.11, 0.15, 0.9)
	hsb.corner_radius_top_left = 14
	hsb.corner_radius_top_right = 14
	hsb.corner_radius_bottom_left = 14
	hsb.corner_radius_bottom_right = 14
	hsb.content_margin_left = 18.0
	hsb.content_margin_right = 18.0
	hsb.content_margin_top = 10.0
	hsb.content_margin_bottom = 10.0
	_hint_panel.add_theme_stylebox_override("panel", hsb)
	_hint_label = _make_label(_hint_panel, "", 24, Color(1.0, 0.98, 0.85))
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.custom_minimum_size = Vector2(324, 0)
	# The hint card docks under the conductor card, exactly as wide as it:
	# instructions stay in the left column and never collide with the job
	# shelf, the announcement lane, the task pill or the map screens.
	_hint_panel.anchor_left = 0.0
	_hint_panel.anchor_right = 0.0
	_hint_panel.anchor_top = 0.0
	_hint_panel.anchor_bottom = 0.0
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.visible = false

	var speed_row := HBoxContainer.new()
	speed_row.alignment = BoxContainer.ALIGNMENT_CENTER
	speed_row.add_theme_constant_override("separation", 10)
	col.add_child(speed_row)
	var speed_track := Panel.new()
	speed_track.custom_minimum_size = Vector2(220, 12)
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.08, 0.09, 0.12, 0.8)
	ssb.corner_radius_top_left = 6
	ssb.corner_radius_top_right = 6
	ssb.corner_radius_bottom_left = 6
	ssb.corner_radius_bottom_right = 6
	speed_track.add_theme_stylebox_override("panel", ssb)
	speed_row.add_child(speed_track)
	_speed_fill = Panel.new()
	_speed_fill.anchor_top = 0.0
	_speed_fill.anchor_bottom = 1.0
	_speed_fill.offset_top = 2.0
	_speed_fill.offset_bottom = -2.0
	_speed_fill.offset_left = 2.0
	_speed_fill.offset_right = 2.0
	var sf := StyleBoxFlat.new()
	sf.bg_color = Color(0.55, 0.9, 0.55)
	_speed_fill.add_theme_stylebox_override("panel", sf)
	speed_track.add_child(_speed_fill)
	_speed_track_width = 220.0
	_speed_label = _make_label(speed_row, "0", 26, Color.WHITE)

	# Centre the column between the thumb zones.
	col.anchor_left = 0.0
	col.anchor_right = 1.0
	col.anchor_top = 1.0
	col.anchor_bottom = 1.0
	col.offset_left = 380.0
	col.offset_right = -420.0
	col.offset_top = -330.0
	col.offset_bottom = -24.0


var _speed_track_width := 220.0


func _build_ticker(root: Control) -> void:
	# Announcements live on their own dark plate with a coloured underline
	# per mood: readable over any backdrop, sky, platform or crane.
	_ticker_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.13, 0.93)
	sb.corner_radius_top_left = 14
	sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14
	sb.corner_radius_bottom_right = 14
	sb.border_width_bottom = 5
	sb.border_color = Color(1.0, 0.85, 0.3)
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 12.0
	_ticker_panel.add_theme_stylebox_override("panel", sb)
	_ticker_sb = sb
	root.add_child(_ticker_panel)
	_ticker = Label.new()
	_ticker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ticker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ticker.add_theme_font_size_override("font_size", 24)
	_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_panel.add_child(_ticker)
	_ticker_panel.anchor_left = 0.5
	_ticker_panel.anchor_right = 0.5
	# Sits clear of the conductor card on the left and the gear on the right.
	_ticker_panel.offset_left = -252.0
	_ticker_panel.offset_right = 252.0
	_ticker_panel.offset_top = 12.0
	_ticker_panel.offset_bottom = 108.0
	_ticker_panel.pivot_offset = Vector2(252.0, 48.0)
	_ticker_panel.modulate.a = 0.0


var _ticker_panel: PanelContainer
var _ticker_sb: StyleBoxFlat


## The top-right job shelf; it owns its cards and emits the picked index.
func _build_contract_card(root: Control) -> void:
	_job_shelf = JobShelf.new()
	_job_shelf.name = "JobShelf"
	root.add_child(_job_shelf)
	_job_shelf.chosen.connect(func(idx: int) -> void: contract_chosen.emit(idx))


func set_contracts(offered: Array) -> void:
	if _job_shelf != null:
		_job_shelf.set_offers(offered, _play_ui_on)


## "The Yard" panel; it owns its rows and emits picked actions.
func _build_shop(root: Control) -> void:
	_shop = ShopPanel.new()
	_shop.name = "ShopPanel"
	root.add_child(_shop)
	_shop.action.connect(func(id: String) -> void: shop_action.emit(id))
	_shop.close_requested.connect(func() -> void: shop_close_requested.emit())


## ---- public API ---------------------------------------------------------

func refresh_shop(rows: Array) -> void:
	if _shop != null:
		_shop.refresh(rows)


func toggle_shop() -> void:
	if _shop == null:
		return
	set_modal(_shop.toggle_open())


func close_shop() -> void:
	if _shop != null:
		_shop.visible = false
	set_modal(false)


func is_shop_open() -> bool:
	return _shop != null and _shop.visible


## Fade (and visually mute) the world while a modal is up.
func set_modal(open: bool) -> void:
	_overlay.visible = true
	var target_a := 0.55 if open else 0.0
	var tween := create_tween()
	tween.tween_property(_overlay, "color:a", target_a, 0.35)
	if not open:
		tween.tween_callback(func() -> void: _overlay.visible = false)


## ---- finale: the line is complete ------------------------------------------

var _finale: FinaleCard = null


func show_finale(stats: Dictionary) -> void:
	if _finale == null:
		_finale = FinaleCard.new()
		_finale.name = "FinaleCard"
		add_child(_finale)
	_finale.show_stats(stats)


## ---- settings: the gear, any time, top-right -------------------------------

## The gear + card live in their own CanvasLayer class; the HUD re-emits its
## changes and keeps the tutorial-hint switch because it owns the hint panel.
var _hints_on := true
var _settings: SettingsPanel = null


func ensure_settings_ui() -> void:
	if _settings == null:
		_settings = SettingsPanel.new()
		_settings.name = "SettingsPanel"
		add_child(_settings)
		_settings.settings_changed.connect(func(changes: Dictionary) -> void:
			settings_changed.emit(changes))
	_settings.ensure()


func apply_settings(st: Dictionary) -> void:
	ensure_settings_ui()
	_settings.apply_settings(st)


## Tutorial-hint switch lives here so Main never has to know about panels.
func set_hints_enabled(on: bool) -> void:
	_hints_on = on
	if not on and _hint_panel != null:
		_hint_panel.visible = false
		_hint_on = false


func set_hint(text: String) -> void:
	if _hint_tw != null and _hint_tw.is_valid():
		_hint_tw.kill()
	_hint_label.text = text
	if not _hints_on or text == "":
		_hint_panel.visible = false
		_hint_on = false
		return
	_layout_hint(text)
	_hint_on = true
	if not _play_ui_on:
		# Recorded now (e.g. while the briefing map is up), shown when the
		# run begins.
		_hint_panel.visible = false
		return
	_hint_panel.visible = true
	_hint_panel.modulate.a = 1.0
	# Hints are hand-holding, not furniture: they melt away after a moment
	# so the world gets the stage back.
	_arm_hint_timer()


func _arm_hint_timer() -> void:
	if _hint_tw != null and _hint_tw.is_valid():
		_hint_tw.kill()
	_hint_tw = create_tween()
	_hint_tw.tween_interval(7.5)
	_hint_tw.tween_property(_hint_panel, "modulate:a", 0.0, 0.9)
	_hint_tw.tween_callback(func() -> void:
		_hint_panel.visible = false
		_hint_on = false)


## Size the hint card to sit just under the conductor card, same width.
func _layout_hint(text: String) -> void:
	if _stats_panel == null:
		return
	var x := _stats_panel.position.x
	var w := _stats_panel.size.x if _stats_panel.size.x > 120.0 else 360.0
	var top := _stats_panel.position.y + _stats_panel.size.y + 8.0
	if _stats_panel.size.y < 20.0:
		top = 12.0 + 190.0 + 8.0
	_hint_label.custom_minimum_size = Vector2(w - 36.0, 0.0)
	var per_line := maxi(int((w - 36.0) / 12.0), 12)
	var lines := clampi(int(ceil(float(text.length()) / float(per_line))), 1, 5)
	_hint_panel.position = Vector2.ZERO
	_hint_panel.offset_left = x
	_hint_panel.offset_right = x + w
	_hint_panel.offset_top = top
	_hint_panel.offset_bottom = top + 24.0 + float(lines) * 31.0


var _hint_tw: Tween = null
var _hint_on := false


## ---- one calm announcement lane -------------------------------------------
## Toasts and big celebrations share ONE plate (the ticker); the queue and
## timing rules live in NoticeLane so they can be tested headless. Nothing
## accumulates while a menu covers the play UI.

## Routine one-line notice; queued, de-duplicated and bounded.
func toast(text: String, color := Color.WHITE) -> void:
	if _play_ui_on:
		_notices.push(text, color, false)


## Big flourish for missions, contracts and bullseyes: same lane, bigger type.
func celebrate(text: String, color := Color(1.0, 0.9, 0.4)) -> void:
	if _play_ui_on:
		_notices.push(text, color, true)


func _reset_notices() -> void:
	_notices.clear()
	if _ticker_fade_tw != null and _ticker_fade_tw.is_valid():
		_ticker_fade_tw.kill()
	if _ticker_panel != null:
		_ticker.text = ""
		_ticker_panel.modulate.a = 0.0


func set_pedal_label(text: String) -> void:
	if _pedals_box != null:
		_pedals_box.set_power_label(text)


func set_station_task(text: String, icon := "") -> void:
	if _task_btn == null:
		return
	_task_btn.visible = text != ""
	if text != "":
		_task_btn.text = text
	_task_btn.icon = HudIcons.texture(icon) if icon != "" else null


## UI accent follows the chosen train's livery.
func set_accent(color: Color) -> void:
	if _stats_panel != null:
		_stats_panel.set_accent(color)
	if _shop != null:
		_shop.set_accent(color)


func update(payload: Dictionary) -> void:
	_stats_panel.apply(payload)
	var kmh := int(payload.get("kmh", 0))
	_speed_label.text = str(kmh)
	var fill_ratio := clampf(float(kmh) / 50.0, 0.0, 1.0)
	_speed_fill.offset_right = 2.0 + (_speed_track_width - 4.0) * fill_ratio
	# Keep the hint card exactly as wide as the conductor card, even if the
	# card settles a frame after the hint was first shown.
	if _hint_on and _hint_panel != null and _hint_panel.visible:
		_layout_hint(_hint_label.text)


## Drive the announcement lane every frame; the pedals poll themselves.
func _process(delta: float) -> void:
	_tick_ticker(delta)


func _tick_ticker(delta: float) -> void:
	if not _play_ui_on:
		return
	var ev := _notices.advance(delta)
	match ev:
		"fade":
			_ticker_fade_tw = create_tween()
			_ticker_fade_tw.tween_property(_ticker_panel, "modulate:a", 0.0, NoticeLane.FADE_LEAD)
		"end":
			_ticker.text = ""
			_ticker_panel.modulate.a = 0.0
		"show":
			_show_notice(_notices.current)


## Draw whatever NoticeLane made current: fonts, colours, lane position,
## and a little pop (bigger for celebrations).
func _show_notice(item: Dictionary) -> void:
	if _ticker_fade_tw != null and _ticker_fade_tw.is_valid():
		_ticker_fade_tw.kill()
	var big: bool = bool(item.get("big", false))
	var col: Color = item.get("color", Color.WHITE)
	_ticker.text = String(item.get("text", ""))
	_ticker.add_theme_color_override("font_color", col)
	_ticker.add_theme_font_size_override("font_size", 36 if big else 24)
	_ticker_sb.border_color = col
	_ticker_sb.bg_color = Color(0.07, 0.09, 0.13, 0.95) if big else Color(0.07, 0.09, 0.13, 0.93)
	_position_ticker()
	_ticker_panel.visible = true
	_ticker_panel.modulate.a = 1.0
	var pop := create_tween()
	if big:
		_ticker_panel.scale = Vector2(0.72, 0.72)
		pop.tween_property(_ticker_panel, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_ticker_panel.scale = Vector2(0.92, 0.92)
		pop.tween_property(_ticker_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Park the announcement plate where it cannot collide with anything:
## in the free lane between the conductor card and the gear, or — while the
## job shelf is open — in the shelf's own column, directly beneath it.
func _position_ticker() -> void:
	var vp_w := get_viewport().get_visible_rect().size.x
	var under := _job_shelf != null and _job_shelf.visible
	if under:
		var right := vp_w - 92.0
		var left := right - 464.0
		if left < 12.0:
			left = 12.0
			right = minf(vp_w - 12.0, left + 464.0)
		_ticker_panel.offset_left = left - vp_w * 0.5
		_ticker_panel.offset_right = right - vp_w * 0.5
		_ticker_panel.offset_top = 284.0
		_ticker_panel.offset_bottom = 380.0
		_ticker_panel.pivot_offset = Vector2((right - left) * 0.5, 48.0)
		return
	var stats_w := _stats_panel.size.x if _stats_panel != null else 0.0
	var left2 := 12.0 + stats_w + 10.0
	var right2 := vp_w - 86.0
	if right2 - left2 < 200.0:
		left2 = 12.0
		right2 = vp_w - 86.0
	_ticker_panel.offset_left = left2 - vp_w * 0.5
	_ticker_panel.offset_right = right2 - vp_w * 0.5
	_ticker_panel.offset_top = 12.0
	_ticker_panel.offset_bottom = 108.0
	_ticker_panel.pivot_offset = Vector2((right2 - left2) * 0.5, 48.0)


func _place_rect(ctrl: Control, anchor: Vector2, size: Vector2, margin: Vector2) -> void:
	ctrl.anchor_left = anchor.x
	ctrl.anchor_right = anchor.x
	ctrl.anchor_top = anchor.y
	ctrl.anchor_bottom = anchor.y
	var ox := margin.x if anchor.x < 0.5 else -(size.x + margin.x)
	var oy := margin.y if anchor.y < 0.5 else -(size.y + margin.y)
	if anchor.x >= 0.4 and anchor.x <= 0.6:
		ox = -size.x * 0.5
	if anchor.y >= 0.4 and anchor.y <= 0.6:
		oy = -size.y * 0.5
	ctrl.offset_left = ox
	ctrl.offset_right = ox + size.x
	ctrl.offset_top = oy
	ctrl.offset_bottom = oy + size.y


func _make_label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _make_button(parent: Node, text: String, color: Color, min_size: Vector2, font_size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = 18
	sb.corner_radius_top_right = 18
	sb.corner_radius_bottom_left = 18
	sb.corner_radius_bottom_right = 18
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	b.add_theme_stylebox_override("normal", sb)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = color.lightened(0.12)
	b.add_theme_stylebox_override("hover", sb_hover)
	var sb_pressed := sb.duplicate() as StyleBoxFlat
	sb_pressed.bg_color = color.darkened(0.25)
	b.add_theme_stylebox_override("pressed", sb_pressed)
	parent.add_child(b)
	return b