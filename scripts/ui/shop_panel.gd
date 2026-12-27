## shop_panel.gd — "The Yard": livery & rolling-stock shop overlay.
##
## A warm wooden card centred on screen with a scrolling list of rows
## (label, optional sub-line, action button). It knows nothing about coins:
## Main (via Hud) pushes row data and answers the `action`/`close_requested`
## signals. The HUD dims the world behind it while it is open.
extends PanelContainer
class_name ShopPanel


signal action(action_id: String)
signal close_requested

const YARD_WOOD := Color(0.17, 0.13, 0.09)
const YARD_AMBER := Color(0.78, 0.52, 0.16)
const YARD_GOLD := Color(1.0, 0.78, 0.35)
const BTN_RED := Color(0.7, 0.22, 0.2)
const PANEL_SIZE := Vector2(720, 600)

var _rows: VBoxContainer = null
var _title: Label = null


func _init() -> void:
	custom_minimum_size = PANEL_SIZE
	visible = false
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
	add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_title = _label(header, "The Yard", 34, YARD_GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := _button(header, "X", BTN_RED, Vector2(64, 64), 28)
	close.pressed.connect(func() -> void: close_requested.emit())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows)


func _ready() -> void:
	# Centre once the tree knows the font/theme metrics behind the min size.
	var msz := get_combined_minimum_size()
	msz = Vector2(maxf(msz.x, PANEL_SIZE.x), maxf(msz.y, PANEL_SIZE.y))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -msz.x * 0.5
	offset_right = msz.x * 0.5
	offset_top = -msz.y * 0.5
	offset_bottom = msz.y * 0.5


## Rebuild the list from Main's rows: {label, sub?, button, enabled, action}.
func refresh(rows: Array) -> void:
	for c in _rows.get_children():
		c.queue_free()
	for row_data in rows:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		_rows.add_child(row)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		row.add_child(top)
		var label := _label(top, String(row_data.get("label", "")), 26, Color.WHITE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var enabled := bool(row_data.get("enabled", true))
		var btn := _button(
			top, String(row_data.get("button", "OK")),
			YARD_AMBER if enabled else Color(0.24, 0.2, 0.16),
			Vector2(180, 60), 24
		)
		btn.disabled = not enabled
		if enabled:
			var id := String(row_data.get("action", ""))
			btn.pressed.connect(func() -> void: action.emit(id))
		var sub := String(row_data.get("sub", ""))
		if sub != "":
			var sub_label := _label(row, sub, 20, Color(0.75, 0.8, 0.85))
			sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Flip the panel and report whether it is now open.
func toggle_open() -> bool:
	visible = not visible
	return visible


## Follow the chosen train's livery for the title glow.
func set_accent(color: Color) -> void:
	if _title != null:
		_title.add_theme_color_override("font_color", color.lightened(0.3))


static func _label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


static func _button(parent: Node, text: String, color: Color, min_size: Vector2, font_size: int) -> Button:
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
