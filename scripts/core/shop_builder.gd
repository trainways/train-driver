## shop_builder.gd — turns economy state into shop row descriptors.
##
## Keeps the shop's knowledge (prices, ownership, caps) out of Main and the
## HUD: Main just feeds the result to hud.refresh_shop().
extends RefCounted
class_name ShopBuilder


static func build(economy: Economy, loco_json: Dictionary, econ_json: Dictionary) -> Array:
	var rows: Array = []
	for l in econ_json.get("liveries", []):
		var lid := String(l.get("id", ""))
		if lid == "classic":
			continue
		var owned := lid in economy.unlocked_liveries
		var equipped := economy.livery == lid
		var cost := int(l.get("cost", 0))
		rows.append({
			"label": "%s paintjob" % String(l.get("name", lid)),
			"sub": "" if owned else "%d coins" % cost,
			"button": "ON" if equipped else ("WEAR" if owned else "BUY"),
			"enabled": equipped or owned or economy.coins >= cost,
			"action": "livery:" + lid,
		})
	for def in loco_json.get("locomotives", []):
		var cost2 := int(def.get("cost", 0))
		if cost2 <= 0:
			continue
		var did := String(def.get("id", ""))
		var owned2 := did in economy.unlocked_locos
		var driving := economy.locomotive == did
		var power := String(def.get("power", "steam"))
		rows.append({
			"label": "%s (%s)" % [String(def.get("name", did)), power],
			"sub": "" if owned2 else String(def.get("description", "")),
			"button": "DRIVING" if driving else ("SELECT" if owned2 else "BUY %d" % cost2),
			"enabled": driving or owned2 or economy.coins >= cost2,
			"action": "loco:" + did,
		})
	if economy.can_buy_carriage():
		rows.append({
			"label": "Extra passenger coach",
			"sub": "+8 seats",
			"button": "BUY %d" % economy.carriage_cost(),
			"enabled": economy.coins >= economy.carriage_cost(),
			"action": "carriage",
		})
	if economy.can_buy_wagon():
		rows.append({
			"label": "Extra freight wagon",
			"sub": "+6 cargo slots",
			"button": "BUY %d" % economy.wagon_cost(),
			"enabled": economy.coins >= economy.wagon_cost(),
			"action": "wagon",
		})
	return rows