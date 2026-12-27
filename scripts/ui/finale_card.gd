## finale_card.gd — the warm end-of-run card ("THE LINE IS COMPLETE!").
##
## Its own top-most CanvasLayer (70: above intros, briefings and the bench)
## so it can land over anything. Lives outside the HUD's play UI and never
## touches gameplay: Main pushes a stats dictionary, KEEP RUNNING closes it.
extends CanvasLayer
class_name FinaleCard


const BTN_GREEN := Color(0.25, 0.62, 0.3)

var _dim: ColorRect = null
var _panel: PanelContainer = null


func _init() -> void:
	layer = 70
	visible = false


## stats: {sub?: String, lines?: Array[String]}
func show_stats(stats: Dictionary) -> void:
	_ensure_built()
	for ch in _panel.get_children():
		ch.queue_free()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)
	box.add_child(_centered("THE LINE IS COMPLETE!", 44, Color(1.0, 0.86, 0.4), false))
	box.add_child(_centered(String(stats.get("sub", "Every mission, every friend, every stop.")),
		22, Color(0.85, 0.9, 0.96), true))
	for line in stats.get("lines", []):
		box.add_child(_centered(String(line), 26, Color(0.95, 0.95, 0.9), false))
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
	btn.pressed.connect(_close)
	box.add_child(btn)
	visible = true
	_dim.modulate.a = 0.0
	_panel.modulate.a = 0.0
	_panel.scale = Vector2(0.6, 0.6)
	var tw := create_tween()
	tw.tween_property(_dim, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_panel, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_panel, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _close() -> void:
	visible = false


func _ensure_built() -> void:
	if _panel != null:
		return
	_dim = ColorRect.new()
	_dim.color = Color(0.04, 0.05, 0.08, 0.6)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	_panel = PanelContainer.new()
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
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -330.0
	_panel.offset_right = 330.0
	_panel.offset_top = -230.0
	_panel.offset_bottom = 230.0
	_panel.pivot_offset = Vector2(330.0, 230.0)


static func _centered(text: String, font_size: int, color: Color, wrap: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
