## economy.gd — coins, deliveries, unlocks and the save game.
##
## Owns all persistent player state. Everything validates its inputs: a
## corrupt or missing save file falls back to a fresh game, never a crash
## (offline-first, kid-proof rules from AGENTS.md).
extends Node
class_name Economy


signal changed

const SAVE_PATH := "user://train_driver_save.json"
## The project used to be called "Mini Trains": adopt its save once so coins,
## records and settings survive the rename.
const LEGACY_SAVES := ["user://mini_trains_save.json"]

var coins := 0
var deliveries := 0
var unlocked_liveries: Array = []
var unlocked_locos: Array = []
var livery := "classic"
var locomotive := "puffer"
var extra_carriages := 0
var extra_wagons := 0
## Persistent FSM memory per character id — what the crew remembers about
## you across sessions. Written by Main, saved with everything else.
var npc_memory := {}
## Best completed runs, highest first: [{score, coins, rank}] (top 5).
var records: Array = []
## User-tunable knobs, persisted like coins: volumes, campaign length,
## quality tier, tutorial hints.
var settings := {"master": 0.8, "engine": 1.0, "music": 0.6,
	"rounds": 5, "quality": "high", "hints": true}

var _fares: Dictionary = {}
var _liveries: Array = []
var _coach_costs: Dictionary = {}
var _max_extra_carriages := 2
var _max_extra_wagons := 1
var _starting_coins := 20
var _loco_defs: Array = []
var _dirty := false
var _save_timer := 0.0


func configure(econ_json: Dictionary, loco_json: Dictionary) -> void:
	_fares = econ_json.get("fares", {})
	_liveries = econ_json.get("liveries", [])
	_coach_costs = econ_json.get("coach_costs", {})
	_max_extra_carriages = int(econ_json.get("max_extra_carriages", 2))
	_max_extra_wagons = int(econ_json.get("max_extra_wagons", 1))
	_starting_coins = int(econ_json.get("starting_coins", 20))
	_loco_defs = loco_json.get("locomotives", [])
	if not load_game():
		reset_to_default()


func reset_to_default() -> void:
	coins = _starting_coins
	deliveries = 0
	unlocked_liveries = ["classic"]
	unlocked_locos = ["puffer"]
	livery = "classic"
	locomotive = "puffer"
	extra_carriages = 0
	extra_wagons = 0
	changed.emit()
	save_game()


## ---- queries ---------------------------------------------------------

func loco_def(id: String) -> Dictionary:
	for d in _loco_defs:
		if String(d.get("id", "")) == id:
			return d
	return {}


func livery_color(id: String) -> Color:
	for l in _liveries:
		if String(l.get("id", "")) == id:
			var c: Array = l.get("color", [1.0, 1.0, 1.0])
			if c.size() >= 3:
				return Color(float(c[0]), float(c[1]), float(c[2]))
	return Color.WHITE


func livery_cost(id: String) -> int:
	for l in _liveries:
		if String(l.get("id", "")) == id:
			return int(l.get("cost", 0))
	return -1


func carriage_cost() -> int:
	var arr: Array = _coach_costs.get("carriage", [80, 160])
	if extra_carriages < arr.size():
		return int(arr[extra_carriages])
	return -1


func wagon_cost() -> int:
	var arr: Array = _coach_costs.get("wagon", [100, 200])
	if extra_wagons < arr.size():
		return int(arr[extra_wagons])
	return -1


func can_buy_carriage() -> bool:
	return extra_carriages < _max_extra_carriages and carriage_cost() >= 0


func can_buy_wagon() -> bool:
	return extra_wagons < _max_extra_wagons and wagon_cost() >= 0


## The consist the player currently owns: locomotive first, then coaches.
func consist_plan() -> Dictionary:
	return {
		"locomotive": locomotive,
		"carriages": 1 + extra_carriages,
		"wagons": 1 + extra_wagons,
	}


## ---- mutations -------------------------------------------------------

func add_coins(n: int) -> void:
	coins += maxi(n, 0)
	_dirty = true
	changed.emit()


func add_delivery() -> void:
	deliveries += 1
	_dirty = true


## File a completed run on the leaderboard. Returns true when it made the
## board (highest first, five slots). Sanitised on the way in and out.
func add_record(run_score: int, run_coins: int, rank_name: String) -> bool:
	var entry := {
		"score": maxi(run_score, 0),
		"coins": maxi(run_coins, 0),
		"rank": String(rank_name),
	}
	var made: bool = records.size() < 5 or int(entry.score) > int(records[records.size() - 1].score)
	records.append(entry)
	records.sort_custom(func(a, b) -> bool: return int(a.score) > int(b.score))
	while records.size() > 5:
		records.pop_back()
	_dirty = true
	return made
	changed.emit()


func try_spend(n: int) -> bool:
	if n <= 0:
		return true
	if coins < n:
		return false
	coins -= n
	_dirty = true
	changed.emit()
	return true


func buy_livery(id: String) -> bool:
	if id in unlocked_liveries:
		livery = id
		_dirty = true
		changed.emit()
		return true
	if not try_spend(livery_cost(id)):
		return false
	unlocked_liveries.append(id)
	livery = id
	_dirty = true
	changed.emit()
	return true


func buy_locomotive(id: String) -> bool:
	if id in unlocked_locos:
		locomotive = id
		_dirty = true
		changed.emit()
		return true
	var def := loco_def(id)
	if def.is_empty():
		return false
	if not try_spend(int(def.get("cost", 0))):
		return false
	unlocked_locos.append(id)
	locomotive = id
	_dirty = true
	changed.emit()
	return true


func buy_carriage() -> bool:
	if not can_buy_carriage():
		return false
	if not try_spend(carriage_cost()):
		return false
	extra_carriages += 1
	_dirty = true
	changed.emit()
	return true


func buy_wagon() -> bool:
	if not can_buy_wagon():
		return false
	if not try_spend(wagon_cost()):
		return false
	extra_wagons += 1
	_dirty = true
	changed.emit()
	return true


## ---- persistence -----------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"version": 1,
		"coins": coins,
		"deliveries": deliveries,
		"unlocked_liveries": unlocked_liveries.duplicate(),
		"unlocked_locos": unlocked_locos.duplicate(),
		"livery": livery,
		"locomotive": locomotive,
		"extra_carriages": extra_carriages,
		"extra_wagons": extra_wagons,
		"npc_memory": npc_memory.duplicate(true),
		"settings": settings.duplicate(true),
		"records": records.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	coins = int(d.get("coins", _starting_coins))
	deliveries = int(d.get("deliveries", 0))
	unlocked_liveries = _string_array(d.get("unlocked_liveries", ["classic"]))
	unlocked_locos = _string_array(d.get("unlocked_locos", ["puffer"]))
	livery = String(d.get("livery", "classic"))
	locomotive = String(d.get("locomotive", "puffer"))
	extra_carriages = clampi(int(d.get("extra_carriages", 0)), 0, _max_extra_carriages)
	extra_wagons = clampi(int(d.get("extra_wagons", 0)), 0, _max_extra_wagons)
	var mem: Variant = d.get("npc_memory", {})
	npc_memory = mem if mem is Dictionary else {}
	settings = _clean_settings(d.get("settings", {}))
	records = _clean_records(d.get("records", []))
	# Sanitise: never allow an inconsistent state.
	if not (livery in unlocked_liveries):
		livery = "classic"
	if not (locomotive in unlocked_locos):
		locomotive = "puffer"
	if unlocked_liveries.is_empty():
		unlocked_liveries = ["classic"]
	if unlocked_locos.is_empty():
		unlocked_locos = ["puffer"]


## Leaderboard entries survive saves only as sane, ordered, capped rows.
## Clamp every knob back into sane territory on load: a value only lands if
## it is the right kind of thing; garbage keeps the default silently.
static func _clean_settings(raw: Variant) -> Dictionary:
	var d := {"master": 0.8, "engine": 1.0, "music": 0.6,
		"rounds": 5, "quality": "high", "hints": true}
	if not (raw is Dictionary):
		return d
	var numeric := [TYPE_INT, TYPE_FLOAT]
	if typeof(raw.get("master")) in numeric:
		d["master"] = clampf(float(raw["master"]), 0.0, 1.0)
	if typeof(raw.get("engine")) in numeric:
		d["engine"] = clampf(float(raw["engine"]), 0.0, 1.5)
	if typeof(raw.get("music")) in numeric:
		d["music"] = clampf(float(raw["music"]), 0.0, 1.0)
	if typeof(raw.get("rounds")) in numeric:
		d["rounds"] = clampi(int(raw["rounds"]), 3, 9)
	if raw.get("quality") != null and String(raw["quality"]) in ["high", "medium", "low"]:
		d["quality"] = String(raw["quality"])
	if typeof(raw.get("hints")) == TYPE_BOOL:
		d["hints"] = bool(raw["hints"])
	return d


static func _clean_records(raw: Variant) -> Array:
	if not (raw is Array):
		return []
	var out: Array = []
	for r in raw:
		if not (r is Dictionary):
			continue
		var sc: Variant = r.get("score", null)
		if not (sc is int or sc is float):
			continue  # a row without a real number is not a run
		out.append({
			"score": clampi(int(r.get("score", 0)), 0, 999999),
			"coins": clampi(int(r.get("coins", 0)), 0, 999999),
			"rank": String(r.get("rank", "Driver")),
		})
	out.sort_custom(func(a, b) -> bool: return int(a.score) > int(b.score))
	while out.size() > 5:
		out.pop_back()
	return out


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Economy: cannot open save file for writing")
		return
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	_dirty = false


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		_migrate_legacy_save()
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("Economy: save file corrupt, starting fresh")
		return false
	from_dict(parsed)
	_dirty = false
	return true


## Copy an old-location save into the renamed project's slot (first run only).
func _migrate_legacy_save() -> bool:
	var candidates: Array = LEGACY_SAVES.duplicate()
	var old_dir := ProjectSettings.globalize_path("user://").simplify_path() \
		.path_join("..").path_join("Mini Trains").path_join("mini_trains_save.json")
	candidates.append(old_dir)
	for path in candidates:
		if not FileAccess.file_exists(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		if text == "":
			continue
		var out := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if out == null:
			return false
		out.store_string(text)
		out.close()
		return true
	return false


## Called every frame by Main; saves a couple of seconds after changes.
func tick_save(dt: float) -> void:
	if not _dirty:
		return
	_save_timer += dt
	if _save_timer >= 2.0:
		_save_timer = 0.0
		save_game()


static func _string_array(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is String:
				out.append(e)
	return out