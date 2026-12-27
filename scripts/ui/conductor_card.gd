## conductor_card.gd — the conductor's card in the top-left corner.
##
## Not a spreadsheet: coins big, two pictogram chips for what the train
## carries (they pulse and deepen when the count changes), one slim NEXT
## bar, and the docket — the current mission goal and active job — because
## kids forget a toast the moment it fades. Main pushes one payload dict;
## the card owns every label and bar inside it.
extends PanelContainer
class_name ConductorCard


var _coins_label: Label
var _bars := {}              # key -> {fill, track, label, caption} or chip dict
var _next_name: Label
var _rank_name: Label
var _mission_label: Label
var _job_row: HBoxContainer
var _job_icon: TextureRect
var _job_label: Label
var _job_key := ""
var _people_bar: Dictionary
var _cargo_bar: Dictionary
var _next_bar: Dictionary
var _panel_sb: StyleBoxFlat


func _init() -> void:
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
	add_theme_stylebox_override("panel", sb)
	_panel_sb = sb

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	add_child(box)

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
	_coins_label = _label(coin_row, "0", 30, Color(1.0, 0.85, 0.3))
	_rank_name = _label(coin_row, "", 15, Color(0.72, 0.78, 0.86))
	_rank_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 8)
	box.add_child(chip_row)
	_people_bar = _add_chip(chip_row, "person", Color(0.35, 0.75, 0.95))
	_cargo_bar = _add_chip(chip_row, "crate", Color(0.95, 0.6, 0.25))

	var next_row := HBoxContainer.new()
	next_row.add_theme_constant_override("separation", 6)
	box.add_child(next_row)
	_next_name = _label(next_row, "NEXT · —", 15, Color(0.62, 0.85, 0.7))
	_next_bar = _add_bar(next_row, "next", "", Color(0.45, 0.8, 0.55))

	# The docket: what am I meant to be doing right now?
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = Color(1, 1, 1, 0.14)
	box.add_child(rule)
	_mission_label = _label(box, "", 16, Color(1.0, 0.88, 0.55))
	_job_row = HBoxContainer.new()
	_job_row.add_theme_constant_override("separation", 6)
	box.add_child(_job_row)
	_job_icon = TextureRect.new()
	_job_icon.custom_minimum_size = Vector2(22, 22)
	_job_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_job_row.add_child(_job_icon)
	_job_label = _label(_job_row, "", 16, Color(0.88, 0.94, 1.0))

	_bars["rank"] = {"label": _rank_name, "caption": ""}
	# Anchored top-left with a 12 px margin; grows to fit its own content.
	anchor_left = 0.0
	anchor_top = 0.0
	offset_left = 12.0
	offset_top = 12.0
	var msz := get_combined_minimum_size()
	offset_right = 12.0 + msz.x
	offset_bottom = 12.0 + msz.y


## Follow the chosen train's livery on the bottom edge.
func set_accent(color: Color) -> void:
	if _panel_sb != null:
		_panel_sb.border_color = color


## Apply one HUD payload (coins, cargo/pax, next stop, docket, rank).
func apply(payload: Dictionary) -> void:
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
		_job_icon.texture = HudIcons.texture(jicon) if jicon != "" else null
		_job_icon.visible = jicon != ""
	_job_row.visible = _job_label.text != ""
	set_bar("rank", float(payload.get("rank_ratio", 0.0)))
	_rank_name.text = String(payload.get("rank", "Driver"))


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
	ic.texture = HudIcons.texture(icon_kind)
	ic.custom_minimum_size = Vector2(24, 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(ic)
	var lbl := _label(row, "0/0", 20, Color.WHITE)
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
		cap = _label(row, caption, 20, Color(0.8, 0.85, 0.9))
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


static func _label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l
