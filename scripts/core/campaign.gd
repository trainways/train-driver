## campaign.gd — the ordered list of destinations that make up a run.
##
## Each mission names a destination (a station id, or "yard" for the final
## shunt job). The circuit repeats until the driver reaches each goal; later
## goals sit behind points, so switching matters. Pure logic, testable.
extends RefCounted
class_name Campaign


const YARD_GOAL := "yard"

var missions: Array = []      # [{goal: String, brief: String}]
var index := 0


func setup(mission_list: Array, limit := -1, extra_pool: Array = []) -> void:
	missions = mission_list.duplicate(true)
	if limit > missions.size() and not extra_pool.is_empty():
		# Marathon runs: keep asking for friends' favourite stops until the
		# requested length is reached.
		var rng := RandomNumberGenerator.new()
		rng.seed = 20261225
		while missions.size() < limit:
			var pick: Dictionary = extra_pool[rng.randi_range(0, extra_pool.size() - 1)]
			missions.append({"goal": String(pick.get("id", "")), "brief": "One more journey: reach %s." % String(pick.get("name", "the next stop"))})
	elif limit > 0:
		missions.resize(mini(limit, missions.size()))
	index = 0


func done() -> bool:
	return index >= missions.size()


func current() -> Dictionary:
	if done():
		return {}
	return missions[index]


func current_goal() -> String:
	return String(current().get("goal", ""))


func current_brief() -> String:
	return String(current().get("brief", ""))


func mission_number() -> int:
	return index + 1


func total() -> int:
	return missions.size()


## Feed an arrival (station id or "yard"); advances when it matches.
## Returns true when this arrival completed the current mission.
func arrive(goal_id: String) -> bool:
	if done():
		return false
	if goal_id != current_goal():
		return false
	index += 1
	return true


func goal_display_name(station_name_for: Callable) -> String:
	var g := current_goal()
	if g == YARD_GOAL:
		return "The Yard"
	return String(station_name_for.call(g))