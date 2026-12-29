## splash_screen.gd — the opening card: "TRAIN DRIVER" in big warm letters
## over a little pixel-train crossing the sky, gone within a few seconds or
## at the first tap. Drawn entirely in code (pixel textures, tweens) so it
## works offline with zero assets beyond the music sting underneath.
extends CanvasLayer
class_name SplashScreen


const HOLD := 2.6          # seconds before it politely leaves on its own
const FADE := 0.7


var _root: Control


func play() -> void:
	layer = 60
	visible = true
	if _root == null:
		_build()
	_root.modulate.a = 1.0
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_interval(HOLD)
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(func() -> void:
		visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE)
	# The pixel train parades while we're here.
	var vw := get_viewport().get_visible_rect().size.x
	var ttw := create_tween().set_loops(1)
	ttw.tween_property(_train_icon_rect(), "position:x", vw + 60.0, HOLD + FADE) \
		.set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)


func _train_icon_rect() -> TextureRect:
	return _root.get_node_or_null("TrainParade") as TextureRect


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed:
		_leave_now()
		get_viewport().set_input_as_handled()


func _leave_now() -> void:
	visible = false
	if _root != null:
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.modulate.a = 0.0


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	# A tap anywhere waves the card away early.
	_root.gui_input.connect(func(ev: InputEvent) -> void:
		var mb := ev as InputEventMouseButton
		if mb != null and mb.pressed:
			_leave_now())

	# Sky: soft dawn blue with a deeper band at the horizon.
	var sky := ColorRect.new()
	sky.color = Color(0.62, 0.8, 0.92)
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(sky)
	var band := ColorRect.new()
	band.color = Color(0.78, 0.88, 0.95)
	band.anchor_top = 0.62
	band.anchor_bottom = 1.0
	_root.add_child(band)
	var ground := ColorRect.new()
	ground.color = Color(0.45, 0.66, 0.38)
	ground.anchor_top = 0.78
	ground.anchor_bottom = 1.0
	_root.add_child(ground)

	# Two lazy clouds drifting the other way.
	for i in range(2):
		var c := TextureRect.new()
		c.texture = _cloud_texture()
		c.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		c.custom_minimum_size = Vector2(260, 110)
		c.position = Vector2(180.0 + float(i) * 620.0, 120.0 + float(i) * 60.0)
		_root.add_child(c)
		var ct := create_tween().set_loops(3)
		ct.tween_property(c, "position:x", c.position.x - 140.0, 1.2)
		ct.tween_property(c, "position:x", c.position.x, 1.2)

	# The word itself: cream letters, chocolate outline, a little arc of joy.
	var title := Label.new()
	title.text = "TRAIN DRIVER"
	title.add_theme_font_size_override("font_size", 108)
	title.add_theme_color_override("font_color", Color(1.0, 0.96, 0.82))
	title.add_theme_color_override("font_outline_color", Color(0.28, 0.18, 0.1))
	title.add_theme_constant_override("outline_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.anchor_left = 0.0
	title.anchor_right = 1.0
	title.anchor_top = 0.30
	title.anchor_bottom = 0.30
	title.offset_top = -80.0
	title.offset_bottom = 80.0
	title.pivot_offset = Vector2(640.0, 80.0)
	title.scale = Vector2(0.5, 0.5)
	title.modulate.a = 0.0
	_root.add_child(title)
	var tt := create_tween()
	tt.tween_property(title, "modulate:a", 1.0, 0.35)
	tt.parallel().tween_property(title, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var tag := Label.new()
	tag.text = "all aboard — a little railway of friends"
	tag.add_theme_font_size_override("font_size", 30)
	tag.add_theme_color_override("font_color", Color(0.3, 0.25, 0.18))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.anchor_left = 0.0
	tag.anchor_right = 1.0
	tag.anchor_top = 0.46
	tag.offset_top = -20.0
	tag.offset_bottom = 24.0
	_root.add_child(tag)

	# Chunky pixel train parading along the grass line.
	var parade := TextureRect.new()
	parade.name = "TrainParade"
	parade.texture = _train_texture()
	parade.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parade.custom_minimum_size = Vector2(300, 120)
	parade.anchor_top = 0.70
	parade.anchor_bottom = 0.86
	parade.offset_right = 300.0
	parade.position = Vector2(-320.0, 0.0)
	_root.add_child(parade)


## A little side-on train: pink engine, green coach, black wheels.
static func _train_texture() -> ImageTexture:
	var img := Image.create(120, 44, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var pink := Color(0.95, 0.62, 0.72)
	var green := Color(0.3, 0.62, 0.38)
	var dark := Color(0.16, 0.14, 0.13)
	var gold := Color(0.95, 0.78, 0.25)
	# Engine block + cab.
	for y in range(14, 34):
		for x in range(6, 52):
			img.set_pixel(x, y, pink)
	for y in range(8, 34):
		for x in range(38, 52):
			img.set_pixel(x, y, pink if y < 20 else Color(0.9, 0.5, 0.62))
	# Chimney + dome.
	for y in range(4, 14):
		for x in range(12, 20):
			img.set_pixel(x, y, dark)
	for y in range(9, 14):
		for x in range(26, 32):
			img.set_pixel(x, y, gold)
	# Coach.
	for y in range(16, 34):
		for x in range(56, 96):
			img.set_pixel(x, y, green)
	for y in range(20, 28):
		for x in range(62, 90):
			if (x % 8) < 5:
				img.set_pixel(x, y, Color(0.75, 0.88, 0.95))
	# Wheels.
	for cx in [16, 30, 46, 64, 80, 92]:
		for y in range(32, 42):
			for x in range(cx - 5, cx + 6):
				if (x - cx) * (x - cx) + (y - 37) * (y - 37) <= 25:
					img.set_pixel(x, y, dark)
	# Coupling + nose lamp.
	img.set_pixel(52, 26, dark)
	img.set_pixel(53, 26, dark)
	img.set_pixel(54, 26, dark)
	img.set_pixel(6, 18, gold)
	img.set_pixel(7, 18, gold)
	return ImageTexture.create_from_image(img)


static func _cloud_texture() -> ImageTexture:
	var img := Image.create(64, 28, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for c in [[20, 16, 10], [34, 12, 12], [46, 17, 9]]:
		for y in range(28):
			for x in range(64):
				if (x - c[0]) * (x - c[0]) + ((y - c[1]) * 1.6) * ((y - c[1]) * 1.6) <= c[2] * c[2]:
					img.set_pixel(x, y, Color(1, 1, 1, 0.9))
	return ImageTexture.create_from_image(img)