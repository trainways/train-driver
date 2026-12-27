## hud_icons.gd — pixel-drawn pictograms for the HUD.
##
## Zero font/asset dependency: every icon is plotted pixel by pixel into a
## small RGBA image and cached as an ImageTexture. Two families live here:
## the 48px camera/power glyphs and the 44px station-task/job pictograms.
extends RefCounted
class_name HudIcons


## Icon cache shared by every caller: kind -> ImageTexture.
static var _cache := {}


## ---- little pixel pictograms ---------------------------------------------

static func pixel(kind: String) -> ImageTexture:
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


## Little pictograms beside station tasks so kids see WHAT a job is before
## anyone reads a word. Drawn pixel-by-pixel: zero font/asset dependency.
static func texture(kind: String) -> Texture2D:
	if _cache.has(kind):
		return _cache[kind]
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
	_cache[kind] = tex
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
