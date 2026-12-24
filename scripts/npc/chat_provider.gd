## chat_provider.gd — where NPC words come from. One seam, two futures.
##
## Today an offline pool of kid-friendly lines per mood (data/chat.json).
## Tomorrow an LLM-backed provider can implement the same shape — a callable
## returning a String for (kind, context) — without touching a single caller:
## Character only ever asks "what would you say right now?". Offline stays
## the shipped default; AGENTS.md keeps the game network-free by default.
extends RefCounted
class_name ChatProvider


var pools: Dictionary = {}


func configure(json: Dictionary) -> void:
	pools = json.get("pools", {})


## Mood keys understood today: greet / train_near / parked; old_friend when
## the machine remembers enough arrivals to know your engine; else generic.
func line_for(kind: String, ctx: Dictionary, rng: RandomNumberGenerator) -> String:
	var mood := "generic"
	if bool(ctx.get("train_near", false)):
		mood = "train_near"
	elif bool(ctx.get("parked", false)):
		mood = "parked"
	elif int(ctx.get("hellos", 0)) >= 4:
		mood = "old_friend"
	elif bool(ctx.get("greet", false)):
		mood = "greet"
	var arr: Array = pools.get(mood, [])
	if arr.is_empty():
		arr = pools.get(String(kind), [])
	if arr.is_empty():
		return "…"
	return String(arr[rng.randi_range(0, arr.size() - 1)])