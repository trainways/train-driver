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


const BTN_GREEN := Color(0.25, 0.62, 0.3)
const BTN_RED := Color(0.7, 0.22, 0.2)
const BTN_STEEL := Color(0.3, 0.34, 0.42)
## The Yard has its own workshop palette so it never reads as part of the
## bright outdoor game screen.
const YARD_WOOD := Color(0.17, 0.13, 0.09)
const YARD_AMBER := Color(0.78, 0.52, 0.16)
const YARD_GOLD := Color(1.0, 0.78, 0.35)
const TICKER_TIME := 2.4

var _coins_label: Label
var _bars := {}              # key -> {fill: Panel, value: Label}
var _next_name: Label
var _rank_name: Label
var _speed_fill: Panel
var _speed_label: Label
var _hint_panel: PanelContainer
var _hint_label: Label
var _ticker: Label
var _gas_btn: Button
var _brake_btn: Button
var _shop_panel: PanelContainer
var _shop_rows: VBoxContainer
var _shop_title: Label
var _task_btn: Button
var _contract_panel: PanelContainer
var _contract_buttons: Array = []
var _overlay: ColorRect

var _last_gas := false
var _last_brake := false
var _ticker_queue: Array = []   # [{text: String, color: Color}]
var _ticker_t := 0.0
var _ticker_active := false
var _ticker_fading := false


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
	var panel := PanelContainer.new()
	root.add_child(panel)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.19, 0.85)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	sb.border_width_bottom = 5
	sb.border_color = Color.WHITE
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	panel.add_theme_stylebox_override("panel", sb)
	_panel_sb = sb

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var coin_row := HBoxContainer.new()
	coin_row.add_theme_constant_override("separation", 10)
	box.add_child(coin_row)
	var coin_dot := Panel.new()
	coin_dot.custom_minimum_size = Vector2(26, 26)
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(1.0, 0.8, 0.25)
	dsb.corner_radius_top_left = 13
	dsb.corner_radius_top_right = 13
	dsb.corner_radius_bottom_left = 13
	dsb.corner_radius_bottom_right = 13
	coin_dot.add_theme_stylebox_override("panel", dsb)
	coin_row.add_child(coin_dot)
	_coins_label = _make_label(coin_row, "0", 34, Color(1.0, 0.85, 0.3))

	_people_bar = _add_bar(box, "people", "People", Color(0.35, 0.75, 0.95))
	_cargo_bar = _add_bar(box, "cargo", "Cargo", Color(0.95, 0.6, 0.25))
	_next_bar = _add_bar(box, "next", "", Color(0.45, 0.8, 0.55))
	_next_name = _bars["next"].label
	_rank_bar = _add_bar(box, "rank", "", Color(0.75, 0.55, 0.95))
	_rank_name = _bars["rank"].label

	_place_rect(panel, Vector2(0, 0), panel.get_combined_minimum_size(), Vector2(14, 14))


func _add_bar(parent: Node, key: String, caption: String, color: Color) -> Dictionary:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	parent.add_child(row)
	var cap := _make_label(row, caption, 20, Color(0.8, 0.85, 0.9))
	var track := Panel.new()
	track.custom_minimum_size = Vector2(240, 16)
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.08, 0.09, 0.12, 0.9)
	tsb.corner_radius_top_left = 8
	tsb.corner_radius_top_right = 8
	tsb.corner_radius_bottom_left = 8
	tsb.corner_radius_bottom_right = 8
	track.add_theme_stylebox_override("panel", tsb)
	row.add_child(track)
	var fill := Panel.new()
	fill.anchor_top = 0.0
	fill.anchor_bottom = 1.0
	fill.offset_top = 2.0
	fill.offset_bottom = -2.0
	fill.offset_left = 2.0
	fill.offset_right = 2.0
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = color
	fsb.corner_radius_top_left = 6
	fsb.corner_radius_top_right = 6
	fsb.corner_radius_bottom_left = 6
	fsb.corner_radius_bottom_right = 6
	fill.add_theme_stylebox_override("panel", fsb)
	track.add_child(fill)
	_bars[key] = {"fill": fill, "track": track, "label": cap, "caption": caption}
	return _bars[key]


var _people_bar: Dictionary
var _cargo_bar: Dictionary
var _next_bar: Dictionary
var _rank_bar: Dictionary
var _panel_sb: StyleBoxFlat


## ratio 0..1 fills the bar; value_text shows a tiny number at the right.
func set_bar(key: String, ratio: float, value_text: String = "") -> void:
	var b: Dictionary = _bars.get(key, {})
	if b.is_empty():
		return
	var track: Panel = b.track
	var fill: Panel = b.fill
	var w := maxf(track.size.x - 4.0, 1.0)
	fill.offset_right = 2.0 + w * clampf(ratio, 0.0, 1.0)
	if value_text != "":
		b.label.text = "%s %s" % [String(b.caption), value_text] if String(b.caption) != "" else value_text
	else:
		b.label.text = String(b.caption)


## ---- thumb zones --------------------------------------------------------

func _build_pedals(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	root.add_child(box)
	_gas_btn = _make_button(box, "STEAM", BTN_GREEN, Vector2(200, 170), 34)
	_gas_btn.button_down.connect(func() -> void: gas_down.emit())
	_gas_btn.button_up.connect(func() -> void: gas_up.emit())
	_brake_btn = _make_button(box, "BRAKE", BTN_RED, Vector2(170, 170), 34)
	_brake_btn.button_down.connect(func() -> void: brake_down.emit())
	_brake_btn.button_up.connect(func() -> void: brake_up.emit())
	_place_rect(box, Vector2(1, 1), box.get_combined_minimum_size(), Vector2(18, 18))


func _build_side_buttons(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	var whistle := _make_button(box, "TOOT", BTN_STEEL, Vector2(110, 110), 26)
	whistle.pressed.connect(func() -> void: whistle_pressed.emit())
	var cam := _make_button(box, "CAM", BTN_STEEL, Vector2(110, 110), 26)
	cam.pressed.connect(func() -> void: camera_pressed.emit())
	var shop := _make_button(box, "YARD", BTN_STEEL, Vector2(110, 110), 24)
	shop.pressed.connect(func() -> void: shop_toggled.emit())
	_place_rect(box, Vector2(0, 1), box.get_combined_minimum_size(), Vector2(18, 18))


func _build_centre_column(root: Control) -> void:
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 10)
	root.add_child(col)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_task_btn = _make_button(root, "TASK", BTN_STEEL, Vector2(320, 70), 26)
	_task_btn.visible = false
	_task_btn.pressed.connect(func() -> void: station_task_pressed.emit())
	_place_rect(_task_btn, Vector2(0.5, 1), Vector2(320, 70), Vector2(0, 150))

	_hint_panel = PanelContainer.new()
	col.add_child(_hint_panel)
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.1, 0.12, 0.16, 0.75)
	hsb.corner_radius_top_left = 14
	hsb.corner_radius_top_right = 14
	hsb.corner_radius_bottom_left = 14
	hsb.corner_radius_bottom_right = 14
	hsb.content_margin_left = 18.0
	hsb.content_margin_right = 18.0
	hsb.content_margin_top = 10.0
	hsb.content_margin_bottom = 10.0
	_hint_panel.add_theme_stylebox_override("panel", hsb)
	_hint_label = _make_label(_hint_panel, "", 26, Color(1.0, 0.98, 0.85))
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.custom_minimum_size = Vector2(430, 0)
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
	_ticker = Label.new()
	_ticker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ticker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ticker.add_theme_font_size_override("font_size", 30)
	_ticker.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_ticker.add_theme_constant_override("outline_size", 8)
	_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker.modulate.a = 0.0
	root.add_child(_ticker)
	_ticker.anchor_left = 0.5
	_ticker.anchor_right = 0.5
	_ticker.offset_left = -330.0
	_ticker.offset_right = 330.0
	_ticker.offset_top = 14.0
	_ticker.offset_bottom = 96.0


func _build_contract_card(root: Control) -> void:
	_contract_panel = PanelContainer.new()
	root.add_child(_contract_panel)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.19, 0.92)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	_contract_panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_contract_panel.add_child(box)
	var title := _make_label(box, "Pick a job:", 24, Color(1.0, 0.9, 0.5))
	for i in range(2):
		var b := _make_button(box, "", BTN_STEEL, Vector2(400, 60), 22)
		var idx := i
		b.pressed.connect(func() -> void: contract_chosen.emit(idx))
		_contract_buttons.append(b)
	_contract_panel.visible = false
	_place_rect(_contract_panel, Vector2(1, 0), _contract_panel.get_combined_minimum_size(), Vector2(14, 14))


func _build_shop(root: Control) -> void:
	_shop_panel = PanelContainer.new()
	_shop_panel.custom_minimum_size = Vector2(720, 600)
	_shop_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(YARD_WOOD, 0.97)
	sb.corner_radius_top_left = 20
	sb.corner_radius_top_right = 20
	sb.corner_radius_bottom_left = 20
	sb.corner_radius_bottom_right = 20
	sb.border_width_bottom = 8
	sb.border_color = YARD_AMBER
	sb.content_margin_left = 24.0
	sb.content_margin_right = 24.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	_shop_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_shop_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_shop_panel.add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_shop_title = _make_label(header, "The Yard", 34, YARD_GOLD)
	_shop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := _make_button(header, "X", BTN_RED, Vector2(64, 64), 28)
	close.pressed.connect(func() -> void: shop_close_requested.emit())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_shop_rows = VBoxContainer.new()
	_shop_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_shop_rows)
	var msz := _shop_panel.get_combined_minimum_size()
	_shop_panel.anchor_left = 0.5
	_shop_panel.anchor_right = 0.5
	_shop_panel.anchor_top = 0.5
	_shop_panel.anchor_bottom = 0.5
	_shop_panel.offset_left = -msz.x * 0.5
	_shop_panel.offset_right = msz.x * 0.5
	_shop_panel.offset_top = -msz.y * 0.5
	_shop_panel.offset_bottom = msz.y * 0.5


## ---- public API ---------------------------------------------------------

func refresh_shop(rows: Array) -> void:
	for c in _shop_rows.get_children():
		c.queue_free()
	for row_data in rows:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		_shop_rows.add_child(row)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		row.add_child(top)
		var label := _make_label(top, String(row_data.get("label", "")), 26, Color.WHITE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var enabled := bool(row_data.get("enabled", true))
		var btn := _make_button(
			top, String(row_data.get("button", "OK")),
			YARD_AMBER if enabled else Color(0.24, 0.2, 0.16),
			Vector2(180, 60), 24
		)
		btn.disabled = not enabled
		if enabled:
			var action := String(row_data.get("action", ""))
			btn.pressed.connect(func() -> void: shop_action.emit(action))
		var sub := String(row_data.get("sub", ""))
		if sub != "":
			var sub_label := _make_label(row, sub, 20, Color(0.75, 0.8, 0.85))
			sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func toggle_shop() -> void:
	_shop_panel.visible = not _shop_panel.visible
	set_modal(_shop_panel.visible)


func close_shop() -> void:
	_shop_panel.visible = false
	set_modal(false)


func is_shop_open() -> bool:
	return _shop_panel.visible


## Fade (and visually mute) the world while a modal is up.
func set_modal(open: bool) -> void:
	_overlay.visible = true
	var target_a := 0.55 if open else 0.0
	var tween := create_tween()
	tween.tween_property(_overlay, "color:a", target_a, 0.35)
	if not open:
		tween.tween_callback(func() -> void: _overlay.visible = false)


func set_hint(text: String) -> void:
	_hint_label.text = text
	_hint_panel.visible = text != ""


## One-line queued ticker: results and events share a single calm lane.
func toast(text: String, color := Color.WHITE) -> void:
	_ticker_queue.append({"text": text, "color": color})


func set_pedal_label(text: String) -> void:
	if _gas_btn != null:
		_gas_btn.text = text


func set_station_task(text: String) -> void:
	if _task_btn == null:
		return
	_task_btn.visible = text != ""
	if text != "":
		_task_btn.text = text


func set_contracts(a: String, b: String) -> void:
	if _contract_panel == null:
		return
	var show := a != "" and b != ""
	_contract_panel.visible = show
	if show:
		(_contract_buttons[0] as Button).text = a
		(_contract_buttons[1] as Button).text = b


## UI accent follows the chosen train's livery.
func set_accent(color: Color) -> void:
	if _panel_sb != null:
		_panel_sb.border_color = color
	if _shop_title != null:
		_shop_title.add_theme_color_override("font_color", color.lightened(0.3))


func update(payload: Dictionary) -> void:
	_coins_label.text = str(int(payload.get("coins", 0)))
	set_bar("people", float(payload.get("pax_ratio", 0.0)), "%d/%d" % [
		int(payload.get("pax", 0)), int(payload.get("pax_cap", 0))])
	set_bar("cargo", float(payload.get("cargo_ratio", 0.0)), "%d/%d" % [
		int(payload.get("cargo", 0)), int(payload.get("cargo_cap", 0))])
	set_bar("next", float(payload.get("approach_ratio", 0.0)))
	_next_name.text = String(payload.get("next_name", "—"))
	set_bar("rank", float(payload.get("rank_ratio", 0.0)))
	_rank_name.text = String(payload.get("rank", "Driver"))
	var kmh := int(payload.get("kmh", 0))
	_speed_label.text = str(kmh)
	var fill_ratio := clampf(float(kmh) / 50.0, 0.0, 1.0)
	_speed_fill.offset_right = 2.0 + (_speed_track_width - 4.0) * fill_ratio


## Poll pedal buttons every frame so a lost focus never sticks a pedal down.
func _process(delta: float) -> void:
	var g := _gas_btn != null and _gas_btn.is_pressed()
	var b := _brake_btn != null and _brake_btn.is_pressed()
	if g != _last_gas:
		_last_gas = g
		if g:
			gas_down.emit()
		else:
			gas_up.emit()
	if b != _last_brake:
		_last_brake = b
		if b:
			brake_down.emit()
		else:
			brake_up.emit()
	_tick_ticker(delta)


func _tick_ticker(delta: float) -> void:
	if _ticker_active:
		_ticker_t -= delta
		if _ticker_t <= 0.35 and not _ticker_fading:
			_ticker_fading = true
			var tw := create_tween()
			tw.tween_property(_ticker, "modulate:a", 0.0, 0.35)
		if _ticker_t <= 0.0:
			_ticker_active = false
			_ticker_fading = false
			_ticker.text = ""
			_ticker.modulate.a = 0.0
		return
	if _ticker_queue.is_empty():
		return
	var item: Dictionary = _ticker_queue.pop_front()
	_ticker.text = String(item.text)
	_ticker.add_theme_color_override("font_color", item.color)
	_ticker.modulate.a = 1.0
	_ticker_active = true
	_ticker_fading = false
	_ticker_t = TICKER_TIME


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