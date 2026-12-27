## job_shelf.gd — the "Pick a job:" shelf in the top-right corner.
##
## Two contract cards built from Main's offer dicts: destination pictogram,
## who rides (people/crates counts as icons), the purse, and an honest
## verdict on whether THIS train can carry it — with a star on the best
## suited one. Emits `chosen(index)`; the HUD decides when it may show.
extends PanelContainer
class_name JobShelf


signal chosen(index: int)

const CARD_SIZE := Vector2(430, 92)
const SHELF_LEFT := -556.0      # anchored from the right edge
const SHELF_RIGHT := -92.0      # gutter for the settings gear
const SHELF_TOP := 12.0
const SHELF_HEIGHT := 262.0

var _box: VBoxContainer = null
var _title: Label = null


func _init() -> void:
	visible = false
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
	add_theme_stylebox_override("panel", sb)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	add_child(_box)
	_title = _label(_box, "Pick a job:", 24, Color(1.0, 0.9, 0.5))
	anchor_left = 1.0
	anchor_right = 1.0
	_anchor_shelf()


## Build the two cards. An empty offer list (or hidden play UI) hides the shelf.
func set_offers(offered: Array, play_ui_on := true) -> void:
	var show := offered.size() >= 2 and play_ui_on
	visible = show
	for child in _box.get_children():
		if child is Button:
			child.queue_free()
	if not show:
		return
	for i in range(2):
		_box.add_child(_card(offered[i], i))
	# Pin an honest size: title + two cards. Measuring mid-queue-free used to
	# inherit the ghosts' heights and grow the shelf into a dark monolith.
	_anchor_shelf()


func _anchor_shelf() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = SHELF_LEFT
	offset_right = SHELF_RIGHT
	offset_top = SHELF_TOP
	offset_bottom = SHELF_TOP + SHELF_HEIGHT


func _card(o: Dictionary, idx: int) -> Button:
	var badge := String(o.get("badge", ""))
	var b := Button.new()
	b.custom_minimum_size = CARD_SIZE
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.19, 0.25)
	csb.corner_radius_top_left = 14
	csb.corner_radius_top_right = 14
	csb.corner_radius_bottom_left = 14
	csb.corner_radius_bottom_right = 14
	csb.border_width_bottom = 5
	csb.border_color = badge_color(badge)
	csb.content_margin_left = 12.0
	csb.content_margin_top = 8.0
	b.add_theme_stylebox_override("normal", csb)
	var hb := csb.duplicate()
	hb.bg_color = Color(0.22, 0.27, 0.34)
	b.add_theme_stylebox_override("hover", hb)
	b.pressed.connect(func() -> void: chosen.emit(idx))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	b.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ic := TextureRect.new()
	ic.texture = HudIcons.texture(String(o.get("icon", "passenger")))
	ic.custom_minimum_size = Vector2(46, 46)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(ic)
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 2)
	row.add_child(mid)
	_label(mid, String(o.get("title", "?")), 24, Color.WHITE)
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
	_label(right, "+%dc" % int(o.get("coins", 0)), 26, Color(1.0, 0.85, 0.3))
	var badge_l := _label(right, badge, 15, badge_color(badge))
	badge_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return b


static func badge_color(badge: String) -> Color:
	match badge:
		"BEST FIT ★":
			return Color(1.0, 0.85, 0.25)
		"FITS YOUR TRAIN!":
			return Color(0.55, 0.95, 0.55)
		_:
			return Color(1.0, 0.6, 0.45)


## Tiny icon + number pair used inside job cards.
static func _mini_count(icon_kind: String, n: int, color: Color) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var ic := TextureRect.new()
	ic.texture = HudIcons.texture(icon_kind)
	ic.custom_minimum_size = Vector2(20, 20)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(ic)
	var l := _label(box, str(n), 19, color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return box


static func _label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l
