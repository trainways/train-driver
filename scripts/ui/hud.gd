## hud.gd — the whole interface, built in code (touch-first, big targets).
##
## Deliberately dumb: Main pushes display payloads and receives intent via
## signals. The shop is fed pre-built row descriptors so this script never
## touches game state directly.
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

var _coins_label: Label
var _stats_label: Label
var _next_label: Label
var _mission_label: Label
var _manifest_label: Label
var _panel_sb: StyleBoxFlat
var _speed_label: Label
var _hint_label: Label
var _toast_box: VBoxContainer
var _gas_btn: Button
var _brake_btn: Button
var _shop_panel: PanelContainer
var _shop_rows: VBoxContainer
var _shop_title: Label
var _task_btn: Button
var _contract_box: VBoxContainer
var _contract_buttons: Array = []
var _score_label: Label

var _last_gas := false
var _last_brake := false


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var theme := Theme.new()
	theme.default_font_size = 26
	root.theme = theme

	_build_top_left(root)
	_build_pedals(root)
	_build_side_buttons(root)
	_build_context_controls(root)
	_build_speed_and_hint(root)
	_build_toasts(root)
	_build_shop(root)


func _build_top_left(root: Control) -> void:
	var panel := PanelContainer.new()
	root.add_child(panel)
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.15, 0.17, 0.21, 0.88)
	panel_sb.corner_radius_top_left = 14
	panel_sb.corner_radius_top_right = 14
	panel_sb.corner_radius_bottom_left = 14
	panel_sb.corner_radius_bottom_right = 14
	panel_sb.border_width_bottom = 6
	panel_sb.border_color = Color.WHITE
	panel_sb.content_margin_left = 18.0
	panel_sb.content_margin_right = 18.0
	panel_sb.content_margin_top = 12.0
	panel_sb.content_margin_bottom = 12.0
	panel.add_theme_stylebox_override("panel", panel_sb)
	_panel_sb = panel_sb
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	_coins_label = _make_label(box, "Coins: 0", 34, Color(1.0, 0.85, 0.3))
	_score_label = _make_label(box, "Score 0 · Driver", 26, Color(0.9, 0.92, 1.0))
	_mission_label = _make_label(box, "", 24, Color(0.85, 0.95, 0.8))
	_stats_label = _make_label(box, "Deliveries: 0", 26, Color.WHITE)
	_manifest_label = _make_label(box, "", 22, Color(0.75, 0.85, 0.95))
	_next_label = _make_label(box, "Next: —", 26, Color(0.8, 0.95, 1.0))
	_place_rect(panel, Vector2(0, 0), panel.get_combined_minimum_size(), Vector2(16, 16))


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
	_place_rect(box, Vector2(1, 1), box.get_combined_minimum_size(), Vector2(20, 20))


func _build_side_buttons(root: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	var whistle := _make_button(box, "TOOT", BTN_STEEL, Vector2(110, 110), 26)
	whistle.pressed.connect(func() -> void: whistle_pressed.emit())
	var cam := _make_button(box, "CAM", BTN_STEEL, Vector2(110, 110), 26)
	cam.pressed.connect(func() -> void: camera_pressed.emit())
	var shop := _make_button(box, "SHOP", BTN_STEEL, Vector2(110, 110), 26)
	shop.pressed.connect(func() -> void: shop_toggled.emit())
	_place_rect(box, Vector2(0, 1), box.get_combined_minimum_size(), Vector2(20, 20))


func _build_context_controls(root: Control) -> void:
	# Contextual station-task button, above the side buttons.
	_task_btn = _make_button(root, "TASK", BTN_STEEL, Vector2(340, 72), 26)
	_task_btn.visible = false
	_task_btn.pressed.connect(func() -> void: station_task_pressed.emit())
	_place_rect(_task_btn, Vector2(0, 1), Vector2(340, 72), Vector2(20, 150))

	# Contract picker, top-right (hidden until a pair is offered).
	_contract_box = VBoxContainer.new()
	_contract_box.add_theme_constant_override("separation", 8)
	_contract_box.visible = false
	root.add_child(_contract_box)
	var title := _make_label(_contract_box, "Contracts — pick one:", 24, Color(1.0, 0.9, 0.5))
	for i in range(2):
		var b := _make_button(_contract_box, "", BTN_STEEL, Vector2(430, 64), 22)
		var idx := i
		b.pressed.connect(func() -> void: contract_chosen.emit(idx))
		_contract_buttons.append(b)
	_place_rect(_contract_box, Vector2(1, 0), _contract_box.get_combined_minimum_size(), Vector2(16, 16))


## Pedal label follows the chosen engine's power type.
func set_pedal_label(text: String) -> void:
	if _gas_btn != null:
		_gas_btn.text = text


## Show (non-empty) or hide the contextual station-task button.
func set_station_task(text: String) -> void:
	if _task_btn == null:
		return
	_task_btn.visible = text != ""
	if text != "":
		_task_btn.text = text


## Show (non-empty) or hide the two contract choice buttons.
func set_contracts(a: String, b: String) -> void:
	if _contract_box == null:
		return
	var show := a != "" and b != ""
	_contract_box.visible = show
	if show:
		(_contract_buttons[0] as Button).text = a
		(_contract_buttons[1] as Button).text = b


func _build_speed_and_hint(root: Control) -> void:
	_speed_label = _make_label(root, "0 km/h", 40, Color.WHITE)
	# Centred band above the pedals (manual anchors; no CENTER_BOTTOM preset).
	_speed_label.anchor_left = 0.0
	_speed_label.anchor_right = 1.0
	_speed_label.anchor_top = 1.0
	_speed_label.anchor_bottom = 1.0
	_speed_label.offset_top = -215
	_speed_label.offset_bottom = -165
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_hint_label = _make_label(root, "", 30, Color(1.0, 0.98, 0.85))
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_top = -150
	_hint_label.offset_bottom = -45
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.visible = false


func _build_toasts(root: Control) -> void:
	_toast_box = VBoxContainer.new()
	# Top-centre band (no preset exists for this; set anchors manually).
	_toast_box.anchor_left = 0.5
	_toast_box.anchor_right = 0.5
	_toast_box.anchor_top = 0.0
	_toast_box.anchor_bottom = 0.0
	_toast_box.offset_left = -320
	_toast_box.offset_right = 320
	_toast_box.offset_top = 320
	_toast_box.offset_bottom = 650
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_box)


func _build_shop(root: Control) -> void:
	_shop_panel = PanelContainer.new()
	_shop_panel.custom_minimum_size = Vector2(760, 620)
	_shop_panel.visible = false
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.11, 0.12, 0.16, 0.96)
	panel_sb.corner_radius_top_left = 20
	panel_sb.corner_radius_top_right = 20
	panel_sb.corner_radius_bottom_left = 20
	panel_sb.corner_radius_bottom_right = 20
	panel_sb.content_margin_left = 24.0
	panel_sb.content_margin_right = 24.0
	panel_sb.content_margin_top = 20.0
	panel_sb.content_margin_bottom = 20.0
	_shop_panel.add_theme_stylebox_override("panel", panel_sb)
	root.add_child(_shop_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_shop_panel.add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	_shop_title = _make_label(header, "Shop", 36, Color(1.0, 0.9, 0.5))
	_shop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := _make_button(header, "X", BTN_RED, Vector2(70, 70), 30)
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


## Places `ctrl` as a fixed-size rect anchored to a corner (0 or 1 per axis),
## inset by `margin` from that corner. Avoids preset-collapse surprises.
func _place_rect(ctrl: Control, anchor: Vector2, size: Vector2, margin: Vector2) -> void:
	ctrl.anchor_left = anchor.x
	ctrl.anchor_right = anchor.x
	ctrl.anchor_top = anchor.y
	ctrl.anchor_bottom = anchor.y
	var ox := margin.x if anchor.x < 0.5 else -(size.x + margin.x)
	var oy := margin.y if anchor.y < 0.5 else -(size.y + margin.y)
	ctrl.offset_left = ox
	ctrl.offset_right = ox + size.x
	ctrl.offset_top = oy
	ctrl.offset_bottom = oy + size.y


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
		var label := _make_label(top, String(row_data.get("label", "")), 28, Color.WHITE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var enabled := bool(row_data.get("enabled", true))
		var btn := _make_button(
			top, String(row_data.get("button", "OK")),
			BTN_STEEL if enabled else Color(0.25, 0.25, 0.28),
			Vector2(190, 64), 24
		)
		btn.disabled = not enabled
		if enabled:
			var action := String(row_data.get("action", ""))
			btn.pressed.connect(func() -> void: shop_action.emit(action))
		var sub := String(row_data.get("sub", ""))
		if sub != "":
			var sub_label := _make_label(row, sub, 22, Color(0.75, 0.8, 0.85))
			sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func toggle_shop() -> void:
	_shop_panel.visible = not _shop_panel.visible


func close_shop() -> void:
	_shop_panel.visible = false


func is_shop_open() -> bool:
	return _shop_panel.visible


func set_hint(text: String) -> void:
	_hint_label.text = text
	_hint_label.visible = text != ""


func toast(text: String, color := Color.WHITE) -> void:
	var label := _make_label(_toast_box, text, 30, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(label, "modulate:a", 1.0, 0.15)
	tween.tween_interval(2.2)
	tween.tween_property(label, "modulate:a", 0.0, 0.4)
	tween.tween_callback(label.queue_free)
	# Keep at most four toasts on screen.
	while _toast_box.get_child_count() > 4:
		(_toast_box.get_child(0) as Node).queue_free()


func update(payload: Dictionary) -> void:
	_coins_label.text = "Coins: %d" % int(payload.get("coins", 0))
	_score_label.text = "Score %d · %s" % [int(payload.get("score", 0)), String(payload.get("rank", "Driver"))]
	_mission_label.text = String(payload.get("mission", ""))
	_stats_label.text = "Deliveries: %d    On board: %d/%d people, %d/%d cargo" % [
		int(payload.get("deliveries", 0)),
		int(payload.get("pax", 0)), int(payload.get("pax_cap", 0)),
		int(payload.get("cargo", 0)), int(payload.get("cargo_cap", 0)),
	]
	_manifest_label.text = String(payload.get("manifest", ""))
	_next_label.text = "Next: %s — %d m" % [String(payload.get("next_name", "—")), int(payload.get("next_dist", 0))]
	_speed_label.text = "%d km/h" % int(payload.get("kmh", 0))


## UI accent follows the chosen train's livery so paintjobs feel everywhere.
func set_accent(color: Color) -> void:
	if _panel_sb != null:
		_panel_sb.border_color = color
	if _shop_title != null:
		_shop_title.add_theme_color_override("font_color", color.lightened(0.3))


## Poll pedal buttons every frame so a lost focus never sticks a pedal down.
func _process(_delta: float) -> void:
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