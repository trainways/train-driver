## rail_logic.gd — pure rules for signals, turnouts and yard behaviour.
##
## Everything gameplay-critical about the new signalling/points system lives
## here as plain functions so it stays headless-testable (AGENTS.md).
extends RefCounted
class_name RailLogic


## ---- signals ---------------------------------------------------------------

const SIGNAL_ZONE := 4.0        # metres either side of the signal line
const APPROACH_DISTANCE := 50.0  # how early a signal drops to red
const RUN_SPEED := 1.5          # above this through a red line = violation
const PENALTY_POINTS := 15


## Signal state: returns the aspect given the train's distance ahead (positive
## = approaching) and whether the driver whistled to clear it.
static func aspect(ahead_dist: float, cleared_by_whistle: bool) -> String:
	if cleared_by_whistle:
		return "green"
	if ahead_dist > 0.0 and ahead_dist <= APPROACH_DISTANCE:
		return "red"
	return "green"


## True when passing the signal line while it is red and moving too fast.
static func ran_red(aspect: String, speed: float) -> bool:
	return aspect == "red" and speed > RUN_SPEED


## ---- turnouts ----------------------------------------------------------------

## Decision when the train reaches the turnout at arc length `s`.
## Returns one of "divert" | "continue" | "blocked".
##   divert   : switch is aligned AND the train is slow enough to take it
##   continue : aligned or not, but train blew through / too fast for the spur
##   blocked  : aligned and slow but we chose to reject (never used yet)
static func turnout_decision(aligned: bool, speed: float, max_spur_speed: float = 4.0) -> String:
	if not aligned:
		return "continue"
	if speed > max_spur_speed:
		return "continue"
	return "divert"


## ---- yard ---------------------------------------------------------------------

const YARD_DWELL := 2.0         # seconds parked at the buffers before services
const SHUNT_DELAY := 1.0        # beat before the shunt-back teleport


## Where a train may swap engines: only the yard, parked at the buffers.
static func may_swap(mode: String, parked: bool) -> bool:
	return mode == "AT_YARD" and parked