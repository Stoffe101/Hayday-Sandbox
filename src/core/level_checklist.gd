class_name LevelChecklist
extends RefCounted
## "What can I still place at my level?" (pure): production buildings, animal
## homes, fields and fruit trees / bushes — no decorations. For each item, the
## copies the farm level allows minus the real (not planned) copies in the layout.
##
## The per-level copy counts come only from data, never from a guess:
##   * copy_levels of the resolved price record (copy k unlocks at copy_levels[k-1]):
##     your game files (exp_levels.csv, via the client-price supplement) when
##     imported, else community research (data/prices);
##   * an item with a limit of one copy: that copy unlocks with the item;
##   * otherwise the count is unknown (the row says so; for a known total limit,
##     "up to N").
## Trees and bushes have no copy limit in the data ("no limit known").

const GROUPS := [
	["production", "Production buildings", ["production"]],
	["animal_home", "Animal homes", ["animal_home"]],
	["field", "Fields", ["field"]],
	["tree", "Fruit trees & bushes", ["fruit_tree", "bush"]],
]

## Row status.
const LEFT := "left"            ## `left` more copies can be placed now
const FULL := "full"            ## every copy the level allows is placed
const OVER := "over"            ## more real copies than the level allows
const UNKNOWN := "unknown"      ## unlocked, but how many the level allows isn't known
const NO_LIMIT := "no_limit"    ## unlocked; no copy limit in the data (trees, bushes)
const LOCKED := "locked"        ## unlocks at a higher level
const LEVEL_UNKNOWN := "level_unknown"   ## its unlock level isn't known

const SUMMARY_NAMES := 6        ## items named in the summary sentence


static func allowed_at(copy_levels: Array, level: int) -> int:
	## Copies a farm at `level` may own (copy k unlocks at copy_levels[k-1]).
	var n := 0
	for l in copy_levels:
		if int(l) <= level:
			n += 1
	return n


static func next_copy_level(copy_levels: Array, level: int) -> int:
	## The level at which the next copy unlocks (-1: none above `level`).
	var best := -1
	for l in copy_levels:
		if int(l) > level and (best < 0 or int(l) < best):
			best = int(l)
	return best


static func count_objects(layout: FarmLayout) -> Dictionary:
	## item id -> {"placed": real copies, "planned": planned (future) copies}.
	var out := {}
	if layout == null:
		return out
	for o: PlacedObject in layout.objects.values():
		var e: Dictionary = out.get(o.item_id, {"placed": 0, "planned": 0})
		e["planned" if o.planned else "placed"] = int(e["planned" if o.planned else "placed"]) + 1
		out[o.item_id] = e
	return out


static func row_for(it: ItemDef, rec: Dictionary, level: int, placed: int, planned: int = 0) -> Dictionary:
	## One checklist row. `rec` is the resolved price record ({} without a price book).
	## {item, name, category, placed, planned, allowed (-1 unknown), max_total (-1 unknown),
	##  left (-1 unknown), status, next_level (-1 none / unknown), next_copy (1-based),
	##  source ("game_data" | "research" | "catalogue" | "")}
	var cl: Array = []
	if rec.get("copy_levels") is Array:
		for x in rec["copy_levels"]:
			if (x is int or x is float) and int(x) > 0:
				cl.append(int(x))
	cl.sort()
	var max_total := int(rec.get("max_count", -1)) if int(rec.get("max_count", -1)) > 0 else it.max_count
	var row := {"item": it.id, "name": it.name, "category": it.category, "placed": placed, "planned": planned,
		"allowed": -1, "max_total": max_total if max_total > 0 else -1, "left": -1, "status": UNKNOWN,
		"next_level": -1, "next_copy": -1, "source": ""}
	if it.unlock_level <= 0 and cl.is_empty():
		row["status"] = LEVEL_UNKNOWN
		return row
	var unlock := it.unlock_level if it.unlock_level > 0 else int(cl[0])
	var src := ""
	var allowed := -1
	if not cl.is_empty():
		allowed = allowed_at(cl, level)
		# Copy levels from your game files carry the client's limit column (exp_levels.csv).
		var cl_prov: Variant = rec.get("client")
		src = "game_data" if cl_prov is Dictionary and not str((cl_prov as Dictionary).get("limit_column", "")).is_empty() else "research"
		var nl := next_copy_level(cl, level)
		if nl > 0:
			row["next_level"] = nl
			row["next_copy"] = allowed + 1
	elif max_total == 1:
		allowed = 1 if unlock <= level else 0   # a single copy unlocks with the item
		src = "catalogue"
		if unlock > level:
			row["next_level"] = unlock
			row["next_copy"] = 1
	elif unlock > level:
		row["next_level"] = unlock
		row["next_copy"] = 1
	row["source"] = src
	if unlock > level:
		# Locked items: nothing to place yet (the analyzer flags any copies already placed).
		row["status"] = LOCKED
		row["allowed"] = 0
		row["left"] = 0
		return row
	if allowed < 0:
		row["status"] = NO_LIMIT if (it.category in ["fruit_tree", "bush"] and max_total <= 0) else UNKNOWN
		return row
	row["allowed"] = allowed
	row["left"] = allowed - placed
	row["status"] = LEFT if allowed > placed else (FULL if allowed == placed else OVER)
	return row


static func build(layout: FarmLayout, db: ItemDatabase, prices: PriceBook, level: int) -> Dictionary:
	## {level, groups: [{id, title, rows: [row]}], left_total, left_kinds, over: [row],
	##  unknown: [row], upcoming: [row] (sorted by next_level), summary: String}
	## Rows of locked items are left out of `groups` unless copies are placed; they
	## feed `upcoming`. Items no farm can place (not placeable, planning) are skipped.
	var counts := count_objects(layout)
	var groups: Array = []
	var left_rows: Array = []
	var over: Array = []
	var unknown: Array = []
	var upcoming: Array = []
	var left_total := 0
	for g: Array in GROUPS:
		var rows: Array = []
		for it: ItemDef in db.ordered:
			if not (it.category in g[2]) or not it.can_place():
				continue
			var c: Dictionary = counts.get(it.id, {})
			var rec: Dictionary = prices.resolved(it.id) if prices != null else {}
			if str(rec.get("availability", "")) == "seasonal" and c.is_empty():
				continue   # a seasonal building comes and goes; listed only while placed
			var row := row_for(it, rec, level, int(c.get("placed", 0)), int(c.get("planned", 0)))
			if int(row["next_level"]) > 0:
				upcoming.append(row)
			if row["status"] == LOCKED and int(row["placed"]) == 0 and int(row["planned"]) == 0:
				continue
			rows.append(row)
			match str(row["status"]):
				LEFT:
					left_rows.append(row)
					left_total += int(row["left"])
				OVER:
					over.append(row)
				UNKNOWN, LEVEL_UNKNOWN:
					unknown.append(row)
		rows.sort_custom(_row_before)
		groups.append({"id": g[0], "title": g[1], "rows": rows})
	upcoming.sort_custom(func(a, b): return int(a["next_level"]) < int(b["next_level"]) \
		or (int(a["next_level"]) == int(b["next_level"]) and str(a["name"]) < str(b["name"])))
	return {"level": level, "groups": groups, "left_total": left_total, "left_kinds": left_rows.size(),
		"over": over, "unknown": unknown, "upcoming": upcoming, "summary": summary(left_rows)}


static func _row_before(a: Dictionary, b: Dictionary) -> bool:
	## Still to place first (most left first), then the rest; names break ties.
	var oa := _order(a)
	var ob := _order(b)
	if oa != ob:
		return oa < ob
	if str(a["status"]) == LEFT and int(a["left"]) != int(b["left"]):
		return int(a["left"]) > int(b["left"])
	return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0


static func _order(r: Dictionary) -> int:
	return {OVER: 0, LEFT: 1, UNKNOWN: 2, LEVEL_UNKNOWN: 2, NO_LIMIT: 3, FULL: 4, LOCKED: 5}.get(str(r["status"]), 6)


static func summary(left_rows: Array) -> String:
	## "You can still place 2 more Smelters, a Popcorn Pot and 12 more Fields."
	if left_rows.is_empty():
		return ""
	var rows := left_rows.duplicate()
	rows.sort_custom(func(a, b): return int(a["left"]) > int(b["left"]) \
		or (int(a["left"]) == int(b["left"]) and str(a["name"]) < str(b["name"])))
	var parts: PackedStringArray = []
	for r: Dictionary in rows.slice(0, SUMMARY_NAMES):
		parts.append(amount_text(str(r["name"]), int(r["left"]), int(r["placed"]) > 0))
	var rest := rows.size() - parts.size()
	if rest > 0:
		parts.append("%d more kind%s" % [rest, "" if rest == 1 else "s"])
	var text := parts[0]
	if parts.size() > 1:
		text = ", ".join(parts.slice(0, parts.size() - 1)) + " and " + parts[parts.size() - 1]
	return "You can still place %s." % text


static func amount_text(name: String, n: int, more: bool) -> String:
	## "a Popcorn Pot", "an Ice Cream Maker", "2 more Smelters", "1 more Feed Mill".
	if n == 1 and not more:
		return "%s %s" % ["an" if name.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a", name]
	return "%d more %s" % [n, name if n == 1 else plural(name)]


static func plural(name: String) -> String:
	## Simple English plural of the last word ("Dairy" -> "Dairies", "Juice Press" ->
	## "Juice Presses", "Field" -> "Fields").
	var low := name.to_lower()
	if low.ends_with("s") or low.ends_with("x") or low.ends_with("ch") or low.ends_with("sh"):
		return name + "es"
	if low.ends_with("y") and low.length() > 1 and not (low[low.length() - 2] in ["a", "e", "i", "o", "u"]):
		return name.left(name.length() - 1) + "ies"
	return name + "s"


static func ordinal(n: int) -> String:
	## 1 -> "1st", 2 -> "2nd", 11 -> "11th", 23 -> "23rd".
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]
