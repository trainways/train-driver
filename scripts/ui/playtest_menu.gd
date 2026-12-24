## playtest_menu.gd — the removable feature bench.
##
## One tap per discrete feature: every station task, the driving feel bits,
## the traveller journeys, crew reactions, world dressing and the score
## plumbing. Built for whoever is holding the project, not for the player —
## delete this file and its hook when the polish ship sails.
extends CanvasLayer
class_name PlaytestMenu


signal feature_requested(id: String)


## {id, title, sub, group} — order is presentation order.
const FEATURES := [
	{"id": "task_passenger", "title": "PUNCH TICKETS", "sub": "hop to a passenger platform", "group": "STATIONS & TASKS"},
	{"id": "task_quarry", "title": "LOAD STONE", "sub": "quarry taps ×3", "group": "STATIONS & TASKS"},
	{"id": "task_market", "title": "SET UP STALLS", "sub": "market taps ×2", "group": "STATIONS & TASKS"},
	{"id": "task_depot", "title": "COAL & POLISH", "sub": "depot taps ×2", "group": "STATIONS & TASKS"},
	{"id": "task_vista", "title": "ENJOY THE VIEW", "sub": "vista stop, one tap", "group": "STATIONS & TASKS"},
	{"id": "task_freight", "title": "SECURE CRATES", "sub": "freight stop, load-based", "group": "STATIONS & TASKS"},
	{"id": "stop_clean", "title": "CLEAN STOP", "sub": "land inside the white band", "group": "DRIVING FEEL"},
	{"id": "stop_off", "title": "OFF THE MARK", "sub": "skid wide — fine demo", "group": "DRIVING FEEL"},
	{"id": "whistle", "title": "WHISTLE WAVE", "sub": "folk, signals & stationmaster react", "group": "DRIVING FEEL"},
	{"id": "cameras", "title": "CAMERA MODES", "sub": "chase → close → top → first person", "group": "DRIVING FEEL"},
	{"id": "pip_ride", "title": "PIP BOARDS", "sub": "park at Minehead, parrot hops aboard", "group": "PEOPLE & LIVES"},
	{"id": "pip_deliver", "title": "PIP ARRIVES", "sub": "Central delivery + thanks", "group": "PEOPLE & LIVES"},
	{"id": "puppy_deliver", "title": "PUPPY REUNION", "sub": "Market Square happy tears", "group": "PEOPLE & LIVES"},
	{"id": "crew_cheer", "title": "CREW CHEER", "sub": "every machine reacts at once", "group": "PEOPLE & LIVES"},
	{"id": "turntable", "title": "TURNTABLE SPIN", "sub": "pit swings the engine round", "group": "PEOPLE & LIVES"},
	{"id": "contract", "title": "CONTRACT PAYOUT", "sub": "synthetic delivery, coins + banner", "group": "WORLD & SCORES"},
	{"id": "record", "title": "FILE A RECORD", "sub": "chalkboard leaderboard entry", "group": "WORLD & SCORES"},
	{"id": "celebrate", "title": "CELEBRATIONS", "sub": "banner + fanfare samples", "group": "WORLD & SCORES"},
	{"id": "coins", "title": "COINS +25", "sub": "economy pulse check", "group": "WORLD & SCORES"},
	{"id": "shop", "title": "OPEN THE SHOP", "sub": "livery & rolling stock bench", "group": "WORLD & SCORES"},
	{"id": "map", "title": "NETWORK MAP", "sub": "hover dots, click for the story", "group": "WORLD & SCORES"},
]


var _root: Control
var _cards: Dictionary = {}   # id -> Button (for hover glow bookkeeping)


func _ready() -> void:
	layer = 40
	visible = false
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.08, 0.9)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)

	var title := Label.new()
	title.text = "PLAY TEST BENCH"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.95, 0.9, 0.6))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(title)
	title.anchor_left = 0.0
	title.anchor_right = 1.0
	title.offset_top = 18.0
	title.offset_bottom = 70.0

	var sub := Label.new()
	sub.text = "Every discrete feature, one tap away. Temporary QA door — removed before ship."
	sub.add_theme_font_size_override("font_size", 19)
	sub.add_theme_color_override("font_color", Color(0.75, 0.8, 0.88))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(sub)
	sub.anchor_left = 0.0
	sub.anchor_right = 1.0
	sub.offset_top = 66.0
	sub.offset_bottom = 96.0

	var scroll := ScrollContainer.new()
	scroll.anchor_left = 0.5
	scroll.anchor_right = 0.5
	scroll.anchor_top = 0.0
	scroll.anchor_bottom = 1.0
	scroll.offset_left = -520.0
	scroll.offset_right = 520.0
	scroll.offset_top = 104.0
	scroll.offset_bottom = -70.0
	_root.add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	var group := ""
	for f in FEATURES:
		var g := String(f.group)
		if g != group:
			group = g
			var head := Label.new()
			head.text = "— %s —" % g
			head.add_theme_font_size_override("font_size", 21)
			head.add_theme_color_override("font_color", Color(0.55, 0.75, 0.95))
			head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(head)
			head.position.y += 4.0
		var b := Button.new()
		b.text = "%s\n%s" % [String(f.title), String(f.sub)]
		b.custom_minimum_size = Vector2(1000, 74)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.2, 0.27)
		sb.corner_radius_top_left = 14
		sb.corner_radius_top_right = 14
		sb.corner_radius_bottom_left = 14
		sb.corner_radius_bottom_right = 14
		sb.content_margin_left = 24.0
		sb.content_margin_top = 8.0
		sb.content_margin_bottom = 8.0
		b.add_theme_stylebox_override("normal", sb)
		var hb := sb.duplicate()
		hb.bg_color = Color(0.24, 0.32, 0.42)
		b.add_theme_stylebox_override("hover", hb)
		var fid := String(f.id)
		b.pressed.connect(func() -> void: feature_requested.emit(fid))
		col.add_child(b)
		_cards[fid] = b

	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(220, 56)
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_size_override("font_size", 26)
	var cb := StyleBoxFlat.new()
	cb.bg_color = Color(0.55, 0.25, 0.22)
	cb.corner_radius_top_left = 16
	cb.corner_radius_top_right = 16
	cb.corner_radius_bottom_left = 16
	cb.corner_radius_bottom_right = 16
	close.add_theme_stylebox_override("normal", cb)
	close.pressed.connect(hide_menu)
	_root.add_child(close)
	close.anchor_left = 0.5
	close.anchor_right = 0.5
	close.anchor_top = 1.0
	close.anchor_bottom = 1.0
	close.offset_left = -110.0
	close.offset_right = 110.0
	close.offset_top = -64.0
	close.offset_bottom = -8.0


func show_menu() -> void:
	visible = true


func hide_menu() -> void:
	visible = false