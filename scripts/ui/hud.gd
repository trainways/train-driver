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
var _mission_label: Label
var _job_row: HBoxContainer
var _job_icon: TextureRect
var _job_label: Label
var _job_key := ""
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
## True while gameplay screens own the view (false during intro/briefings).
var _play_ui_on := true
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
	# A conductor's card, not a spreadsheet: coins big, two pictogram chips
	# for what the train carries, one slim line for where we're headed.
	var panel := PanelContainer.new()
	root.add_child(panel)
	_stats_panel = panel
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.13, 0.17, 0.9)
	sb.corner_radius_top_left = 14
	sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14
	sb.corner_radius_bottom_right = 14
	sb.border_width_bottom = 4
	sb.border_color = Color.WHITE
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", sb)
	_panel_sb = sb

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)

	var coin_row := HBoxContainer.new()
	coin_row.add_theme_constant_override("separation", 8)
	box.add_child(coin_row)
	var coin_dot := Panel.new()
	coin_dot.custom_minimum_size = Vector2(22, 22)
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(1.0, 0.8, 0.25)
	dsb.corner_radius_top_left = 11
	dsb.corner_radius_top_right = 11
	dsb.corner_radius_bottom_left = 11
	dsb.corner_radius_bottom_right = 11
	coin_dot.add_theme_stylebox_override("panel", dsb)
	coin_row.add_child(coin_dot)
	_coins_label = _make_label(coin_row, "0", 30, Color(1.0, 0.85, 0.3))
	_rank_name = _make_label(coin_row, "", 15, Color(0.72, 0.78, 0.86))
	_rank_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 8)
	box.add_child(chip_row)
	_people_bar = _add_chip(chip_row, "person", Color(0.35, 0.75, 0.95))
	_cargo_bar = _add_chip(chip_row, "crate", Color(0.95, 0.6, 0.25))

	var next_row := HBoxContainer.new()
	next_row.add_theme_constant_override("separation", 6)
	box.add_child(next_row)
	_next_name = _make_label(next_row, "NEXT · —", 15, Color(0.62, 0.85, 0.7))
	_next_bar = _add_bar(next_row, "next", "", Color(0.45, 0.8, 0.55))

	# The docket: what am I meant to be doing right now? Kids forget a toast
	# the moment it fades, so the mission goal and active job stay on screen.
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = Color(1, 1, 1, 0.14)
	box.add_child(rule)
	_mission_label = _make_label(box, "", 16, Color(1.0, 0.88, 0.55))
	_job_row = HBoxContainer.new()
	_job_row.add_theme_constant_override("separation", 6)
	box.add_child(_job_row)
	_job_icon = TextureRect.new()
	_job_icon.custom_minimum_size = Vector2(22, 22)
	_job_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_job_row.add_child(_job_icon)
	_job_label = _make_label(_job_row, "", 16, Color(0.88, 0.94, 1.0))

	_bars["rank"] = {"label": _rank_name, "caption": ""}
	_place_rect(panel, Vector2(0, 0), panel.get_combined_minimum_size(), Vector2(12, 12))


## One pictogram chip: icon + "3/12", tinted by how full the train is.
func _add_chip(parent: Node, icon_kind: String, color: Color) -> Dictionary:
	var chip := Panel.new()
	chip.custom_minimum_size = Vector2(96, 34)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.08, 0.09, 0.12, 0.9)
	csb.corner_radius_top_left = 10
	csb.corner_radius_top_right = 10
	csb.corner_radius_bottom_left = 10
	csb.corner_radius_bottom_right = 10
	csb.content_margin_left = 6.0
	csb.content_margin_right = 8.0
	chip.add_theme_stylebox_override("panel", csb)
	parent.add_child(chip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	chip.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ic := TextureRect.new()
	ic.texture = _icon_texture(icon_kind)
	ic.custom_minimum_size = Vector2(24, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(ic)
	var lbl := _make_label(row, "0/0", 20, Color.WHITE)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var entry := {"chip": chip, "sb": csb, "label": lbl, "base": color, "last": ""}
	_bars[_chip_key(icon_kind)] = entry
	return entry


static func _chip_key(icon_kind: String) -> String:
	return "people" if icon_kind == "person" else "cargo"


func _add_bar(parent: Node, key: String, caption: String, color: Color) -> Dictionary:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	parent.add_child(row)
	var cap: Label = null
	if caption != "":
		cap = _make_label(row, caption, 20, Color(0.8, 0.85, 0.9))
	var track := Panel.new()
	track.custom_minimum_size = Vector2(150, 10)
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.08, 0.09, 0.12, 0.9)
	tsb.corner_radius_top_left = 5
	tsb.corner_radius_top_right = 5
	tsb.corner_radius_bottom_left = 5
	tsb.corner_radius_bottom_right = 5
	track.add_theme_stylebox_override("panel", tsb)
	row.add_child(track)
	var fill := Panel.new()
	fill.anchor_top = 0.0
	fill.anchor_bottom = 1.0
	fill.offset_top = 1.0
	fill.offset_bottom = -1.0
	fill.offset_left = 1.0
	fill.offset_right = 1.0
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = color
	fsb.corner_radius_top_left = 4
	fsb.corner_radius_top_right = 4
	fsb.corner_radius_bottom_left = 4
	fsb.corner_radius_bottom_right = 4
	fill.add_theme_stylebox_override("panel", fsb)
	track.add_child(fill)
	_bars[key] = {"fill": fill, "track": track, "label": cap, "caption": caption}
	return _bars[key]


var _people_bar: Dictionary
var _cargo_bar: Dictionary
var _next_bar: Dictionary
var _panel_sb: StyleBoxFlat


## Fills bars and chips. Chips pulse and deepen colour whenever their count
## changes, so loading a wagon feels like something happening.
func set_bar(key: String, ratio: float, value_text: String = "") -> void:
	var b: Dictionary = _bars.get(key, {})
	if b.is_empty():
		return
	if b.has("chip"):
		var r := clampf(ratio, 0.0, 1.0)
		var sb: StyleBoxFlat = b.sb
		sb.bg_color = Color(0.08, 0.09, 0.12, 0.92).lerp((b.base as Color).darkened(0.5), 0.25 + 0.55 * r)
		var txt := value_text if value_text != "" else String(b.label.text)
		if txt != String(b.label.text):
			b.label.text = txt
			var chip: Panel = b.chip
			chip.pivot_offset = chip.size * 0.5
			chip.scale = Vector2(1.14, 1.14)
			var tw := create_tween()
			tw.tween_property(chip, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		return
	var track: Panel = b.get("track", null)
	var fill: Panel = b.get("fill", null)
	if track != null and fill != null:
		var w := maxf(track.size.x - 4.0, 1.0)
		fill.offset_right = 2.0 + w * clampf(ratio, 0.0, 1.0)
	var lbl: Label = b.get("label", null)
	if lbl != null:
		if String(b.caption) != "" and value_text != "":
			lbl.text = "%s %s" % [String(b.caption), value_text]
		elif value_text != "":
			lbl.text = value_text
		else:
			lbl.text = String(b.caption)


## ---- thumb zones --------------------------------------------------------

func _build_pedals(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	root.add_child(box)
	_pedals_box = box
	_gas_btn = _stylised_button(box, "STEAM", "steam", Color(0.16, 0.42, 0.2), Vector2(210, 170))
	_gas_btn.button_down.connect(func() -> void: gas_down.emit())
	_gas_btn.button_up.connect(func() -> void: gas_up.emit())
	_brake_btn = _stylised_button(box, "BRAKE", "brake", Color(0.45, 0.14, 0.12), Vector2(190, 170))
	_brake_btn.button_down.connect(func() -> void: brake_down.emit())
	_brake_btn.button_up.connect(func() -> void: brake_up.emit())
	_place_rect(box, Vector2(1, 1), box.get_combined_minimum_size(), Vector2(18, 18))


var _pedals_box: HBoxContainer


## Stylised pedal: pill body, brass rim, pictogram icon, chunky press feel.
func _stylised_button(parent: Node, text: String, icon_kind: String, base: Color, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 32)
	b.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
	b.icon = _pixel_icon(icon_kind)
	b.expand_icon = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = base
	sb.corner_radius_top_left = 40
	sb.corner_radius_top_right = 40
	sb.corner_radius_bottom_left = 40
	sb.corner_radius_bottom_right = 40
	sb.border_width_left = 5
	sb.border_width_right = 5
	sb.border_width_top = 5
	sb.border_width_bottom = 7
	sb.border_color = Color(0.82, 0.66, 0.32) if base.g > 0.3 else Color(0.75, 0.72, 0.66)
	sb.content_margin_left = 34.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	b.add_theme_stylebox_override("normal", sb)
	var sb_pressed := sb.duplicate() as StyleBoxFlat
	sb_pressed.bg_color = base.darkened(0.3)
	sb_pressed.border_width_bottom = 4
	b.add_theme_stylebox_override("pressed", sb_pressed)
	parent.add_child(b)
	return b


## Hide or show every play control (intro / modal screens take these away).
func set_play_ui(visible: bool) -> void:
	_play_ui_on = visible
	for n in [_stats_panel, _pedals_box, _side_box, _centre_col, _ticker_panel, _contract_panel, _hint_panel]:
		if n != null:
			(n as CanvasItem).visible = visible


var _stats_panel: PanelContainer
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
	_cam_btn.icon = _pixel_icon(kind)


## ---- little pixel pictograms ---------------------------------------------

func _pixel_icon(kind: String) -> ImageTexture:
	var n := 48
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Color(0.93, 0.92, 0.86)
	var dark := Color(0.12, 0.13, 0.16)
	match kind:
		"chase":
			_fill_rect(img, n, 14, 14, 34, 34, ink)     # body from behind
			_fill_rect(img, n, 10, 10, 42, 16, dark)    # roof
			_fill_circle(img, n, 18, 38, 5, dark)       # wheels
			_fill_circle(img, n, 30, 38, 5, dark)
		"close":
			_fill_rect(img, n, 12, 18, 26, 34, ink)
			_fill_rect(img, n, 16, 22, 22, 30, dark)    # window
			_fill_rect(img, n, 26, 26, 40, 38, ink)     # hood ahead
		"top":
			_fill_circle(img, n, 24, 24, 12, ink)
			_fill_rect(img, n, 22, 6, 26, 14, ink)      # nose
			_fill_rect(img, n, 14, 34, 20, 40, dark)    # bogie marks
			_fill_rect(img, n, 28, 34, 34, 40, dark)
		"fp":
			_outline_rect(img, n, 8, 10, 40, 38, ink)   # windscreen frame
			_fill_rect(img, n, 12, 26, 36, 30, ink)     # horizon
			_fill_rect(img, n, 20, 34, 28, 40, dark)    # desk
		"steam":
			_fill_circle(img, n, 20, 14, 6, ink)        # puffs
			_fill_circle(img, n, 28, 20, 7, ink)
			_fill_circle(img, n, 22, 28, 8, ink)
			_fill_rect(img, n, 16, 34, 32, 40, dark)    # funnel
		"brake":
			_ring(img, n, 24, 24, 14, 3, ink)           # handbrake wheel
			_line(img, n, 24, 10, 24, 38, ink)
			_line(img, n, 10, 24, 38, 24, ink)
	return ImageTexture.create_from_image(img)


static func _fill_rect(img: Image, n: int, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	for y in range(maxi(y0, 0), mini(y1, n)):
		for x in range(maxi(x0, 0), mini(x1, n)):
			img.set_pixel(x, y, c)


static func _outline_rect(img: Image, n: int, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	for x in range(x0, x1):
		img.set_pixel(clampi(x, 0, n - 1), y0, c)
		img.set_pixel(clampi(x, 0, n - 1), y1 - 1, c)
	for y in range(y0, y1):
		img.set_pixel(x0, clampi(y, 0, n - 1), c)
		img.set_pixel(x1 - 1, clampi(y, 0, n - 1), c)


static func _fill_circle(img: Image, n: int, cx: int, cy: int, r: int, c: Color) -> void:
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if x < 0 or y < 0 or x >= n or y >= n:
				continue
			if Vector2(x - cx, y - cy).length() <= r:
				img.set_pixel(x, y, c)


static func _ring(img: Image, n: int, cx: int, cy: int, r: int, t: int, c: Color) -> void:
	for y in range(cy - r - 1, cy + r + 2):
		for x in range(cx - r - 1, cx + r + 2):
			if x < 0 or y < 0 or x >= n or y >= n:
				continue
			var d := Vector2(x - cx, y - cy).length()
			if absf(d - r) <= t * 0.5:
				img.set_pixel(x, y, c)


static func _line(img: Image, n: int, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	var steps := maxi(absi(x1 - x0), absi(y1 - y0))
	for i in range(steps + 1):
		var t := float(i) / float(maxi(steps, 1))
		var x := int(round(lerpf(float(x0), float(x1), t)))
		var y := int(round(lerpf(float(y0), float(y1), t)))
		if x >= 0 and y >= 0 and x < n and y < n:
			img.set_pixel(x, y, c)


func _build_side_buttons(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	_side_box = box
	var whistle := _make_button(box, "TOOT", BTN_STEEL, Vector2(110, 110), 26)
	whistle.pressed.connect(func() -> void: whistle_pressed.emit())
	_cam_btn = _make_button(box, "", BTN_STEEL, Vector2(110, 110), 26)
	_cam_btn.icon = _pixel_icon("chase")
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
	_hint_label.custom_minimum_size = Vector2(400, 0)
	# Calm lane under the coins bar: instructions never collide with the
	# task pill (bottom centre), contracts (top right) or the map screens.
	_hint_panel.anchor_left = 0.0
	_hint_panel.anchor_right = 0.0
	_hint_panel.anchor_top = 0.40
	_hint_panel.anchor_bottom = 0.40
	_hint_panel.offset_left = 14.0
	_hint_panel.offset_right = 470.0
	_hint_panel.offset_top = 0.0
	_hint_panel.offset_bottom = 116.0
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


func _build_contract_card(root: Control) -> void:
	_contract_panel = PanelContainer.new()
	root.add_child(_contract_panel)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.13, 0.17, 0.92)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	_contract_panel.add_theme_stylebox_override("panel", sb)
	_contract_box = VBoxContainer.new()
	_contract_box.add_theme_constant_override("separation", 8)
	_contract_panel.add_child(_contract_box)
	var title := _make_label(_contract_box, "Pick a job:", 24, Color(1.0, 0.9, 0.5))
	_contract_title = title
	_contract_panel.visible = false
	_place_rect(_contract_panel, Vector2(1, 0), _contract_panel.get_combined_minimum_size(), Vector2(12, 12))


var _contract_box: VBoxContainer
var _contract_title: Label


## Job cards built from Main's offer dicts: destination pictogram, who rides
## (people/crates counts as icons), the purse, and an honest verdict on
## whether THIS train can carry it — with a star on the best suited one.
func set_contracts(offered: Array) -> void:
	if _contract_box == null:
		return
	var show := offered.size() >= 2 and _play_ui_on
	_contract_panel.visible = show
	if not show:
		return
	for child in _contract_box.get_children():
		if child is Button:
			child.queue_free()
	for i in range(2):
		var o: Dictionary = offered[i]
		var idx := i
		var b := Button.new()
		b.custom_minimum_size = Vector2(430, 92)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 20)
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.16, 0.19, 0.25)
		csb.corner_radius_top_left = 14
		csb.corner_radius_top_right = 14
		csb.corner_radius_bottom_left = 14
		csb.corner_radius_bottom_right = 14
		csb.border_width_bottom = 5
		csb.border_color = _badge_color(String(o.get("badge", "")))
		csb.content_margin_left = 12.0
		csb.content_margin_top = 8.0
		b.add_theme_stylebox_override("normal", csb)
		var hb := csb.duplicate()
		hb.bg_color = Color(0.22, 0.27, 0.34)
		b.add_theme_stylebox_override("hover", hb)
		b.pressed.connect(func() -> void: contract_chosen.emit(idx))
		_contract_box.add_child(b)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		b.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var ic := TextureRect.new()
		ic.texture = _icon_texture(String(o.get("icon", "passenger")))
		ic.custom_minimum_size = Vector2(46, 46)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
		var mid := VBoxContainer.new()
		mid.add_theme_constant_override("separation", 2)
		row.add_child(mid)
		var dest := _make_label(mid, String(o.get("title", "?")), 24, Color.WHITE)
		var sub := HBoxContainer.new()
		sub.add_theme_constant_override("separation", 12)
		mid.add_child(sub)
		var pax_n := int(o.get("pax", 0))
		var cargo_n := int(o.get("cargo", 0))
		if pax_n > 0:
			sub.add_child(_mini_count("person", pax_n, Color(0.55, 0.85, 1.0)))
		if cargo_n > 0:
			sub.add_child(_mini_count("crate", cargo_n, Color(1.0, 0.72, 0.35)))
		var right := VBoxContainer.new()
		right.add_theme_constant_override("separation", 2)
		right.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(right)
		_make_label(right, "+%dc" % int(o.get("coins", 0)), 26, Color(1.0, 0.85, 0.3))
		var badge := _make_label(right, String(o.get("badge", "")), 15, _badge_color(String(o.get("badge", ""))))
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Pin an honest size: title + two cards. Measuring mid-queue-free used to
	# inherit the ghosts' heights and grow the shelf into a dark monolith.
	_contract_panel.anchor_left = 1.0
	_contract_panel.anchor_right = 1.0
	_contract_panel.offset_left = -556.0
	_contract_panel.offset_right = -92.0   # gutter for the settings gear
	_contract_panel.offset_top = 12.0
	_contract_panel.offset_bottom = 12.0 + 262.0


static func _badge_color(badge: String) -> Color:
	match badge:
		"BEST FIT ★":
			return Color(1.0, 0.85, 0.25)
		"FITS YOUR TRAIN!":
			return Color(0.55, 0.95, 0.55)
		_:
			return Color(1.0, 0.6, 0.45)


## Tiny icon + number pair used inside job cards ("👤4 📦3" without emoji).
func _mini_count(icon_kind: String, n: int, color: Color) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var ic := TextureRect.new()
	ic.texture = _icon_texture(icon_kind)
	ic.custom_minimum_size = Vector2(20, 20)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(ic)
	var l := _make_label(box, str(n), 19, color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return box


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


## ---- finale: the line is complete ------------------------------------------

var _finale_panel: PanelContainer = null
var _finale_layer: CanvasLayer = null


## One proud card when all five missions land: who they became, what it
## earned, and where the Yard chalkboard remembers it. Temporary by choice —
## a game for small hands should end warm, not mid-sentence.
func show_finale(stats: Dictionary) -> void:
	if _finale_layer == null:
		_finale_layer = CanvasLayer.new()
		_finale_layer.layer = 70   # above intros, briefings and benches alike
		add_child(_finale_layer)
	if _finale_panel == null:
		_finale_panel = PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.12, 0.16, 0.96)
		sb.corner_radius_top_left = 22
		sb.corner_radius_top_right = 22
		sb.corner_radius_bottom_left = 22
		sb.corner_radius_bottom_right = 22
		sb.border_width_bottom = 6
		sb.border_color = Color(1.0, 0.82, 0.3)
		sb.content_margin_left = 34.0
		sb.content_margin_right = 34.0
		sb.content_margin_top = 24.0
		sb.content_margin_bottom = 24.0
		_finale_panel.add_theme_stylebox_override("panel", sb)
		_finale_layer.add_child(_finale_panel)
		_finale_panel.anchor_left = 0.5
		_finale_panel.anchor_right = 0.5
		_finale_panel.anchor_top = 0.5
		_finale_panel.anchor_bottom = 0.5
		_finale_panel.offset_left = -330.0
		_finale_panel.offset_right = 330.0
		_finale_panel.offset_top = -230.0
		_finale_panel.offset_bottom = 230.0
	_finale_panel.visible = true
	for ch in _finale_panel.get_children():
		ch.queue_free()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	_finale_panel.add_child(box)
	var title := Label.new()
	title.text = "THE LINE IS COMPLETE!"
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := Label.new()
	sub.text = String(stats.get("sub", "Every mission, every friend, every stop."))
	sub.add_theme_font_size_override("font_size", 22)
	sub.add_theme_color_override("font_color", Color(0.85, 0.9, 0.96))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sub)
	for line in stats.get("lines", []):
		var l := Label.new()
		l.text = String(line)
		l.add_theme_font_size_override("font_size", 26)
		l.add_theme_color_override("font_color", Color(0.95, 0.95, 0.9))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var btn := Button.new()
	btn.text = "KEEP RUNNING"
	btn.custom_minimum_size = Vector2(320, 74)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 28)
	var bb := StyleBoxFlat.new()
	bb.bg_color = BTN_GREEN
	bb.corner_radius_top_left = 18
	bb.corner_radius_top_right = 18
	bb.corner_radius_bottom_left = 18
	bb.corner_radius_bottom_right = 18
	btn.add_theme_stylebox_override("normal", bb)
	btn.pressed.connect(func() -> void:
		if _finale_panel != null:
			_finale_panel.visible = false)
	box.add_child(btn)
	_finale_panel.pivot_offset = Vector2(330.0, 230.0)
	_finale_panel.scale = Vector2(0.6, 0.6)
	_finale_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_finale_panel, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_finale_panel, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## ---- settings: the gear, any time, top-right -------------------------------

var _gear_layer: CanvasLayer = null
var _gear_btn: Button = null
var _settings_panel: PanelContainer = null
var _sl_master: HSlider
var _sl_engine: HSlider
var _sl_music: HSlider
var _btn_rounds: Button
var _btn_quality: Button
var _btn_hints: Button
var _hints_on := true
const ROUND_CHOICES := [3, 5, 9]
const ROUND_LABELS := ["Short (3)", "Standard (5)", "Marathon (9)"]
const QUALITY_CYCLE := ["high", "medium", "low"]


func ensure_settings_ui() -> void:
	if _gear_layer != null:
		return
	_gear_layer = CanvasLayer.new()
	_gear_layer.layer = 35   # above briefings and intros, below benches
	add_child(_gear_layer)
	_gear_btn = Button.new()
	_gear_btn.custom_minimum_size = Vector2(64, 64)
	_gear_btn.focus_mode = Control.FOCUS_NONE
	_gear_btn.icon = _icon_texture("gears")
	_gear_btn.expand_icon = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.14, 0.18, 0.85)
	sb.corner_radius_top_left = 18
	sb.corner_radius_top_right = 18
	sb.corner_radius_bottom_left = 18
	sb.corner_radius_bottom_right = 18
	_gear_btn.add_theme_stylebox_override("normal", sb)
	_gear_btn.pressed.connect(func() -> void:
		if _settings_panel == null:
			_build_settings_panel()
			_settings_panel.visible = true
			_reflect_saved()
		else:
			_settings_panel.visible = not _settings_panel.visible)
	_gear_layer.add_child(_gear_btn)
	_gear_btn.anchor_left = 1.0
	_gear_btn.anchor_top = 0.0
	_gear_btn.offset_left = -78.0
	_gear_btn.offset_right = -14.0
	_gear_btn.offset_top = 14.0
	_gear_btn.offset_bottom = 78.0


func _build_settings_panel() -> void:
	_settings_panel = PanelContainer.new()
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
	_settings_panel.add_theme_stylebox_override("panel", sb)
	_gear_layer.add_child(_settings_panel)
	_settings_panel.anchor_left = 0.5
	_settings_panel.anchor_right = 0.5
	_settings_panel.anchor_top = 0.5
	_settings_panel.anchor_bottom = 0.5
	_settings_panel.offset_left = -300.0
	_settings_panel.offset_right = 300.0
	_settings_panel.offset_top = -260.0
	_settings_panel.offset_bottom = 260.0

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_settings_panel.add_child(box)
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
	close.pressed.connect(func() -> void: _settings_panel.visible = false)
	box.add_child(close)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _reflect_saved() -> void:
	if _saved_st.is_empty():
		return
	_sl_master.value = clampf(float(_saved_st.get("master", 0.8)), 0.0, 1.0)
	_sl_engine.value = clampf(float(_saved_st.get("engine", 1.0)), 0.0, 1.5)
	_sl_music.value = clampf(float(_saved_st.get("music", 0.6)), 0.0, 1.0)
	var rounds := int(_saved_st.get("rounds", 5))
	var ri := ROUND_CHOICES.find(rounds)
	_btn_rounds.text = ROUND_LABELS[ri] if ri >= 0 else "Standard (5)"
	_btn_quality.text = String(_saved_st.get("quality", "high")).capitalize()
	_btn_hints.text = "On" if bool(_saved_st.get("hints", true)) else "Off"
	_wire_choice_buttons()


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
	step_1(sl)
	sl.custom_minimum_size = Vector2(280, 28)
	sl.value_changed.connect(func(_v: float) -> void: _emit_settings())
	row.add_child(sl)
	return sl


static func step_1(sl: HSlider) -> void:
	sl.step = 0.01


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


## Push saved settings into the widgets without firing changes back.
var _saved_st := {}


func apply_settings(st: Dictionary) -> void:
	_saved_st = st.duplicate(true)
	if _sl_master == null:
		return
	_sl_master.block_signals = true
	_sl_engine.block_signals = true
	_sl_music.block_signals = true
	_sl_master.value = clampf(float(st.get("master", 0.8)), 0.0, 1.0)
	_sl_engine.value = clampf(float(st.get("engine", 1.0)), 0.0, 1.5)
	_sl_music.value = clampf(float(st.get("music", 0.6)), 0.0, 1.0)
	_sl_master.block_signals = false
	_sl_engine.block_signals = false
	_sl_music.block_signals = false
	var rounds := int(st.get("rounds", 5))
	var ri := ROUND_CHOICES.find(rounds)
	_btn_rounds.text = ROUND_LABELS[ri] if ri >= 0 else "Standard (5)"
	_btn_quality.text = String(st.get("quality", "high")).capitalize()
	_btn_hints.text = "On" if bool(st.get("hints", true)) else "Off"
	_wire_choice_buttons()


func _wire_choice_buttons() -> void:
	if _btn_rounds.pressed.is_connected(_cycle_rounds):
		return
	_btn_rounds.pressed.connect(_cycle_rounds)
	_btn_quality.pressed.connect(_cycle_quality)
	_btn_hints.pressed.connect(_cycle_hints)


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


## Tutorial-hint switch lives here so Main never has to know about panels.
func set_hints_enabled(on: bool) -> void:
	_hints_on = on
	if not on and _hint_panel != null:
		_hint_panel.visible = false


func set_hint(text: String) -> void:
	if not _hints_on:
		_hint_panel.visible = false
		return
	_hint_label.text = text
	_hint_panel.visible = text != ""
	if _hint_tw != null and _hint_tw.is_valid():
		_hint_tw.kill()
	if text == "":
		return
	# Hints are hand-holding, not furniture: they melt away after a moment
	# so the world (and the job cards) get the stage back.
	_hint_panel.modulate.a = 1.0
	_hint_tw = create_tween()
	_hint_tw.tween_interval(7.5)
	_hint_tw.tween_property(_hint_panel, "modulate:a", 0.0, 0.9)
	_hint_tw.tween_callback(func() -> void: _hint_panel.visible = false)


var _hint_tw: Tween = null


## One-line queued ticker: results and events share a single calm lane.
func toast(text: String, color := Color.WHITE) -> void:
	_ticker_queue.append({"text": text, "color": color})


## Big centred flourish that pops in, holds, then sweeps off the top —
## reserved for things worth celebrating (missions, contracts, bullseyes).
func celebrate(text: String, color := Color(1.0, 0.9, 0.4)) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 50)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.anchor_left = 0.5
	l.anchor_right = 0.5
	l.anchor_top = 0.30
	l.anchor_bottom = 0.30
	l.offset_left = -450.0
	l.offset_right = 450.0
	l.offset_top = -46.0
	l.offset_bottom = 46.0
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.pivot_offset = Vector2(450.0, 46.0)
	l.scale = Vector2(0.4, 0.4)
	l.modulate.a = 0.0
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.15)
	tw.parallel().tween_property(l, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.85)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(l, "offset_top", -298.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(l, "offset_bottom", -206.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)


func set_pedal_label(text: String) -> void:
	if _gas_btn != null:
		_gas_btn.text = text


func set_station_task(text: String, icon := "") -> void:
	if _task_btn == null:
		return
	_task_btn.visible = text != ""
	if text != "":
		_task_btn.text = text
	_task_btn.icon = _icon_texture(icon) if icon != "" else null


## Little pictograms beside station tasks so kids see WHAT a job is before
## anyone reads a word. Drawn pixel-by-pixel: zero font/asset dependency.
var _icon_cache := {}


func _icon_texture(kind: String) -> Texture2D:
	if _icon_cache.has(kind):
		return _icon_cache[kind]
	var img := Image.create(44, 44, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	match kind:
		"passenger":
			_icon_ticket(img)
		"person":
			_icon_person(img)
		"crate":
			_icon_crate(img)
		"quarry":
			_icon_stone(img)
		"market":
			_icon_stall(img)
		"depot":
			_icon_coal(img)
		"vista":
			_icon_view(img)
		"freight":
			_icon_crate(img)
		"points":
			_icon_points(img)
		"yard":
			_icon_yard(img)
		"gears":
			_icon_gears(img)
		_:
			_icon_star(img)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[kind] = tex
	return tex


static func _icon_person(img: Image) -> void:
	var skin := Color(0.55, 0.85, 1.0)
	var dark := Color(0.2, 0.4, 0.6)
	# Head + shoulders silhouette, kid-simple.
	for y in range(8, 20):
		for x in range(16, 28):
			if (x - 22) * (x - 22) + (y - 14) * (y - 14) < 36:
				img.set_pixel(x, y, skin)
	for y in range(22, 38):
		for x in range(10, 34):
			if absi(x - 22) <= (y - 22) + 4 and (y - 22) < 14:
				img.set_pixel(x, y, dark if (x + y) % 2 == 0 else skin)


static func _icon_ticket(img: Image) -> void:
	var gold := Color(0.95, 0.8, 0.3)
	var dark := Color(0.25, 0.2, 0.1)
	for y in range(13, 31):
		for x in range(6, 38):
			# Notches bitten out of both short edges.
			if absi(y - 22) > 6 and (x < 10 or x > 33):
				continue
			img.set_pixel(x, y, gold)
	for hx in [14, 22, 30]:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				img.set_pixel(hx + dx, 22 + dy, dark)


static func _icon_stone(img: Image) -> void:
	var grey := Color(0.62, 0.62, 0.66)
	var dark := Color(0.4, 0.4, 0.44)
	for y in range(8, 36):
		for x in range(8, 36):
			var d := absi(x - 22) + absi(y - 22)
			if d < 14:
				img.set_pixel(x, y, grey if d < 11 else dark)


static func _icon_stall(img: Image) -> void:
	var red := Color(0.85, 0.35, 0.4)
	var white := Color(0.95, 0.95, 0.92)
	for y in range(10, 20):
		for x in range(6, 38):
			img.set_pixel(x, y, white if ((x / 4) % 2 == 0) else red)
	for lx in [9, 33]:
		for y in range(20, 36):
			img.set_pixel(lx, y, Color(0.5, 0.35, 0.2))
			img.set_pixel(lx + 1, y, Color(0.5, 0.35, 0.2))


static func _icon_coal(img: Image) -> void:
	var black := Color(0.16, 0.16, 0.18)
	for c in [[16, 28, 7], [28, 28, 7], [22, 18, 7]]:
		for y in range(c[1] - c[2], c[1] + c[2]):
			for x in range(c[0] - c[2], c[0] + c[2]):
				if (x - c[0]) * (x - c[0]) + (y - c[1]) * (y - c[1]) <= c[2] * c[2]:
					img.set_pixel(x, y, black)
	img.set_pixel(22, 16, Color.WHITE)
	img.set_pixel(21, 16, Color.WHITE)
	img.set_pixel(23, 16, Color.WHITE)


static func _icon_view(img: Image) -> void:
	var green := Color(0.4, 0.72, 0.4)
	var sun := Color(0.98, 0.85, 0.35)
	for y in range(24, 34):
		for x in range(6, 38):
			if (x - 15) * (x - 15) + (y - 40) * (y - 40) < 26 * 26 or (x - 30) * (x - 30) + (y - 42) * (y - 42) < 24 * 24:
				img.set_pixel(x, y, green)
	for y in range(8, 16):
		for x in range(8, 16):
			if (x - 12) * (x - 12) + (y - 12) * (y - 12) < 16:
				img.set_pixel(x, y, sun)


static func _icon_crate(img: Image) -> void:
	var tan := Color(0.72, 0.52, 0.3)
	var dark := Color(0.45, 0.3, 0.16)
	for y in range(8, 36):
		for x in range(8, 36):
			img.set_pixel(x, y, tan)
	for t in range(0, 28):
		img.set_pixel(8 + t, 8 + t, dark)
		img.set_pixel(35 - t, 8 + t, dark)
		img.set_pixel(8 + t, 35 - t, dark)
		img.set_pixel(35 - t, 35 - t, dark)


static func _icon_points(img: Image) -> void:
	var steel := Color(0.55, 0.57, 0.6)
	var red := Color(0.8, 0.2, 0.15)
	for y in range(10, 34):
		for x in range(20, 25):
			img.set_pixel(x, y, steel)
	for y in range(6, 14):
		for x in range(18, 27):
			if (x - 22) * (x - 22) + (y - 10) * (y - 10) < 20:
				img.set_pixel(x, y, red)
	for x in range(14, 31):
		img.set_pixel(x, 34, steel)
		img.set_pixel(x, 35, steel)


static func _icon_yard(img: Image) -> void:
	var gold := Color(0.95, 0.8, 0.3)
	for y in range(8, 36):
		for x in range(8, 36):
			var d := sqrt(float((x - 22) * (x - 22) + (y - 22) * (y - 22)))
			if d > 10.0 and d < 14.0:
				img.set_pixel(x, y, gold)
	for y in range(20, 34):
		img.set_pixel(22, y, gold)
		img.set_pixel(23, y, gold)
	img.set_pixel(24, 30, gold)
	img.set_pixel(25, 30, gold)


static func _icon_gears(img: Image) -> void:
	var steel := Color(0.75, 0.79, 0.85)
	_ring(img, 44, 22, 22, 11, 4, steel)
	_fill_circle(img, 44, 22, 22, 4, Color(0.12, 0.14, 0.18))
	for a in range(8):
		var ang := float(a) / 8.0 * TAU
		var tx := int(22 + cos(ang) * 16.0)
		var ty := int(22 + sin(ang) * 16.0)
		_fill_rect(img, 44, tx - 3, ty - 3, tx + 4, ty + 4, steel)


static func _icon_star(img: Image) -> void:
	var white := Color(0.95, 0.95, 0.9)
	for y in range(6, 38):
		for x in range(6, 38):
			if absi(x - 22) + absi(y - 22) < 16:
				img.set_pixel(x, y, white)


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
	_next_name.text = "NEXT · %s" % String(payload.get("next_name", "—"))
	var mission_txt := String(payload.get("mission", ""))
	_mission_label.text = mission_txt
	_mission_label.visible = mission_txt != ""
	_job_label.text = String(payload.get("job_text", ""))
	var job_key := String(payload.get("job_text", "")) + "|" + String(payload.get("job_icon", ""))
	if job_key != _job_key:
		_job_key = job_key
		var jicon := String(payload.get("job_icon", ""))
		_job_icon.texture = _icon_texture(jicon) if jicon != "" else null
		_job_icon.visible = jicon != ""
	_job_row.visible = _job_label.text != ""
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
		if _ticker_t <= 0.4 and not _ticker_fading:
			_ticker_fading = true
			var tw := create_tween()
			tw.tween_property(_ticker_panel, "modulate:a", 0.0, 0.4)
		if _ticker_t <= 0.0:
			_ticker_active = false
			_ticker_fading = false
			_ticker.text = ""
			_ticker_panel.modulate.a = 0.0
		return
	if _ticker_queue.is_empty():
		return
	var item: Dictionary = _ticker_queue.pop_front()
	_ticker.text = String(item.text)
	_ticker.add_theme_color_override("font_color", item.color)
	_ticker_sb.border_color = item.color
	# Job cards own the top-right shelf: announcements slide under them
	# instead of fighting for the same pixels. Otherwise the plate lives in
	# the lane between the conductor card and the gear — whatever the
	# logical canvas width (1280 on a desktop run, ~960 in remote scaling).
	var under := _contract_panel != null and _contract_panel.visible
	var vp_w := get_viewport().get_visible_rect().size.x
	if under:
		var half := minf(310.0, (vp_w - 24.0) * 0.5)
		_ticker_panel.offset_left = -half
		_ticker_panel.offset_right = half
		_ticker_panel.offset_top = 284.0
		_ticker_panel.offset_bottom = 380.0
		_ticker_panel.pivot_offset = Vector2(half, 48.0)
	else:
		var stats_w := 0.0
		if _stats_panel != null:
			stats_w = _stats_panel.size.x
		var left := 12.0 + stats_w + 10.0
		var right := vp_w - 86.0
		if right - left < 200.0:
			left = 12.0
			right = vp_w - 86.0
		_ticker_panel.offset_left = left - vp_w * 0.5
		_ticker_panel.offset_right = right - vp_w * 0.5
		_ticker_panel.offset_top = 12.0
		_ticker_panel.offset_bottom = 108.0
		_ticker_panel.pivot_offset = Vector2((right - left) * 0.5, 48.0)
	_ticker_panel.modulate.a = 1.0
	_ticker_panel.scale = Vector2(0.92, 0.92)
	var pop := create_tween()
	pop.tween_property(_ticker_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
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