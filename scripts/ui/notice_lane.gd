## notice_lane.gd — the pure rules behind the HUD's single announcement lane.
##
## Toasts queue up to MAX_PENDING deep (de-duplicated, newest kept when
## flooded); big celebrations clear routine chatter, jump the queue and
## preempt whatever is on the plate. All timing lives here so it can be
## tested headless; the HUD only draws whatever `current` holds.
extends RefCounted
class_name NoticeLane


const TICKER_TIME := 2.4          # a single routine notice
const BUSY_TIME := 1.5            # shorter beat while more are waiting
const BANNER_TIME := 1.7          # a solo celebration
const BANNER_BUSY_TIME := 1.1     # celebration with toasts queued behind it
const FADE_LEAD := 0.35           # start fading the plate this long before end
const MAX_PENDING := 3            # queued notices beyond the one on screen

var pending: Array = []           # [{text, color, big}] oldest first
var current: Dictionary = {}      # {} when the plate is empty
var time_left := 0.0
var fading := false


## Queue a notice. `big` celebrations preempt; routine toasts are bounded.
func push(text: String, color: Color, big := false) -> void:
	if text == "":
		return
	if not current.is_empty() and String(current.get("text", "")) == text:
		return
	for i in range(pending.size() - 1, -1, -1):
		if String((pending[i] as Dictionary).get("text", "")) == text:
			pending.remove_at(i)
	if big:
		# Clear routine chatter, jump the queue. A toast on screen gets a
		# blink to leave; a running banner is swapped on the next tick.
		for i in range(pending.size() - 1, -1, -1):
			if not bool((pending[i] as Dictionary).get("big", false)):
				pending.remove_at(i)
		pending.push_front({"text": text, "color": color, "big": true})
		if not current.is_empty():
			time_left = minf(time_left, 0.02 if bool(current.get("big", false)) else 0.14)
		return
	while pending.size() >= MAX_PENDING:
		pending.pop_front()
	pending.append({"text": text, "color": color, "big": false})


func clear() -> void:
	pending.clear()
	current = {}
	time_left = 0.0
	fading = false


## Advance by dt. Returns what the HUD should do this tick:
## "fade" (start fading the plate), "end" (hide it), "show" (a new item
## became current — draw `current`), or "none".
func advance(dt: float) -> String:
	if not current.is_empty():
		time_left -= dt
		if time_left <= FADE_LEAD and not fading:
			fading = true
			if time_left > 0.0:
				return "fade"
		if time_left <= 0.0:
			current = {}
			time_left = 0.0
			fading = false
			return "end"
		return "none"
	if pending.is_empty():
		return "none"
	current = pending.pop_front()
	var busy := not pending.is_empty()
	if bool(current.get("big", false)):
		time_left = BANNER_BUSY_TIME if busy else BANNER_TIME
	else:
		time_left = BUSY_TIME if busy else TICKER_TIME
	fading = false
	return "show"
