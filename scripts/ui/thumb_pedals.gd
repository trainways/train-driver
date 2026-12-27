## thumb_pedals.gd — the two big thumb pedals, bottom-right.
##
## Green power pedal (label follows the engine's power type) and red brake,
## styled as chunky pill buttons with a brass rim and pictogram. Buttons are
## polled each frame so a lost focus or a sliding thumb can never stick a
## pedal down; the panel only reports state changes.
extends HBoxContainer
class_name ThumbPedals


signal gas_changed(down: bool)
signal brake_changed(down: bool)

var _gas_btn: Button
var _brake_btn: Button
var _last_gas := false
var _last_brake := false


func _init() -> void:
	add_theme_constant_override("separation", 18)
	_gas_btn = _stylised_button(self, "STEAM", "steam", Color(0.16, 0.42, 0.2), Vector2(210, 170))
	_brake_btn = _stylised_button(self, "BRAKE", "brake", Color(0.45, 0.14, 0.12), Vector2(190, 170))
	# Anchored bottom-right with an 18 px margin; sizes are measured in
	# _ready once the HUD theme's font metrics apply to the buttons.
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0


func _ready() -> void:
	var msz := get_combined_minimum_size()
	offset_left = -(msz.x + 18.0)
	offset_right = -18.0
	offset_top = -(msz.y + 18.0)
	offset_bottom = -18.0


func set_power_label(text: String) -> void:
	if _gas_btn != null:
		_gas_btn.text = text


func _process(_delta: float) -> void:
	var g := _gas_btn != null and _gas_btn.is_pressed()
	var b := _brake_btn != null and _brake_btn.is_pressed()
	if g != _last_gas:
		_last_gas = g
		gas_changed.emit(g)
	if b != _last_brake:
		_last_brake = b
		brake_changed.emit(b)


## Stylised pedal: pill body, brass rim, pictogram icon, chunky press feel.
static func _stylised_button(parent: Node, text: String, icon_kind: String, base: Color, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 32)
	b.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
	b.icon = HudIcons.pixel(icon_kind)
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
