## scoring.gd — points, stop streaks and driver ranks.
##
## Points make the driving decisions matter: precise stops are worth more
## than safe ones, and a streak multiplies them. Ranks are a long-term
## bragging row in the HUD. Pure logic, headless-testable.
extends RefCounted
class_name Scoring


const RANKS := [
	["Driver", 0],
	["Conductor", 150],
	["Station Master", 400],
	["Railway Hero", 800],
]

var score := 0
var streak := 0


func stop_points(grade: String) -> int:
	match grade:
		"perfect":
			return 10
		"good":
			return 6
	return 3


## Register a stop; returns the points awarded (streak-multiplied).
func register_stop(grade: String) -> int:
	if grade == "ok":
		streak = 0
	else:
		streak += 1
	var mult := 1.0 + minf(float(streak - 1), 4.0) * 0.5
	var pts := int(round(float(stop_points(grade)) * mult))
	score += pts
	return pts


func register_miss() -> void:
	streak = 0


func add_task_points() -> void:
	score += 5


func add_contract_points(pts: int) -> void:
	score += pts


## Add (or subtract, floored at zero) raw points — penalties live here.
func adjust(delta: int) -> void:
	score = maxi(0, score + delta)


func rank_name() -> String:
	var name := "Driver"
	for entry in RANKS:
		if score >= int(entry[1]):
			name = String(entry[0])
	return name


func rank_index() -> int:
	var idx := 0
	for i in range(RANKS.size()):
		if score >= int(RANKS[i][1]):
			idx = i
	return idx