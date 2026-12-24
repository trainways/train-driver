## places.gd — shared vocabulary for the kinds of places on the line.
##
## Keeps station behaviour, mission targets and task definitions agreeing
## on what each kind means, in one testable place.
extends RefCounted
class_name Places


## Kinds whose trains carry cargo to / load from them.
const CARGO_KINDS := ["freight", "quarry", "market"]
## Kinds where people board and alight.
const PAX_KINDS := ["passenger"]
## Every kind the line may contain.
const ALL_KINDS := ["passenger", "quarry", "market", "vista", "depot", "freight"]


static func receives_cargo(kind: String) -> bool:
	return kind in CARGO_KINDS


static func takes_passengers(kind: String) -> bool:
	return kind in PAX_KINDS