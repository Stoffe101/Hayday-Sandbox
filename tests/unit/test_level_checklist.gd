extends TestCase
## Level checklist (LevelChecklist): what can still be placed at the farm level —
## per-level copy counts only from data (game files > research > a single-copy
## limit), unknown counts never guessed, decorations left out.

var db: ItemDatabase
var pb: PriceBook


func _item(id: String, cat: String, unlock: int, max_count: int = -1) -> ItemDef:
	var d := {"id": id, "name": id.capitalize(), "category": cat, "footprint": [2, 2], "unlock_level": unlock}
	if max_count > 0:
		d["max_count"] = max_count
	return ItemDef.from_dict(d, [])


func before_each() -> void:
	db = ItemDatabase.new()
	db.load_categories("res://data/items/categories.json")
	for it in [_item("mill", "production", 2, 2), _item("oven", "production", 5, 1), _item("dairy", "production", 9, 1),
			_item("mystery_press", "production", 3, 3), _item("coop", "animal_home", 1, 3), _item("pen", "animal_home", 20, 2),
			_item("field", "field", 1), _item("apple_tree", "fruit_tree", 4), _item("berry_bush", "bush", 30),
			_item("statue", "decoration", 1), _item("odd_shop", "production", -1)]:
		db.add_item(it)
	db.finalize()
	pb = PriceBook.new()
	pb.set_catalogue(db)
	pb.load_data({"format": PriceBook.FORMAT, "schema_version": 1, "items": {
		"mill": {"method": "shop", "price": {"coins": 5}, "max_count": 2, "copy_levels": [2, 12]},
		"coop": {"method": "shop", "price": {"coins": 5}, "max_count": 3, "copy_levels": [1, 12, 23]},
		"pen": {"method": "shop", "price": {"coins": 5}, "max_count": 2, "copy_levels": [20, 30]},
	}})


func _layout(objs: Array) -> FarmLayout:
	## objs: [[item id, planned?], ...]
	var l := FarmLayout.new()
	var x := 0
	var list: Array = []
	for e: Array in objs:
		var o := make_obj(db.get_item(e[0]), Vector2i(x, 0))
		o.planned = bool(e[1]) if e.size() > 1 else false
		list.append(o)
		x += 3
	l.add_objects(list)
	return l


func _row(res: Dictionary, id: String) -> Dictionary:
	for g: Dictionary in res["groups"]:
		for r: Dictionary in g["rows"]:
			if r["item"] == id:
				return r
	return {}


func test_copies_by_level_from_data() -> void:
	assert_eq(LevelChecklist.allowed_at([1, 12, 23], 11), 1)
	assert_eq(LevelChecklist.allowed_at([1, 12, 23], 12), 2, "a copy unlocks AT its level")
	assert_eq(LevelChecklist.allowed_at([1, 12, 23], 99), 3)
	assert_eq(LevelChecklist.next_copy_level([1, 12, 23], 12), 23)
	assert_eq(LevelChecklist.next_copy_level([1, 12, 23], 23), -1, "nothing more to unlock")
	var res := LevelChecklist.build(_layout([["coop"], ["mill"]]), db, pb, 12)
	var coop := _row(res, "coop")
	assert_eq([coop["allowed"], coop["placed"], coop["left"], coop["status"]], [2, 1, 1, LevelChecklist.LEFT],
		"level 12: 2 coops allowed, 1 placed, 1 left")
	assert_eq([coop["next_level"], coop["next_copy"], coop["source"]], [23, 3, "research"], "the 3rd coop comes at level 23")
	var mill := _row(res, "mill")
	assert_eq([mill["allowed"], mill["left"]], [2, 1])
	var oven := _row(res, "oven")
	assert_eq([oven["allowed"], oven["left"], oven["source"]], [1, 1, "catalogue"], "a one-copy item: that copy unlocks with the item")


func test_unknown_counts_are_not_guessed() -> void:
	var res := LevelChecklist.build(_layout([]), db, pb, 10)
	var press := _row(res, "mystery_press")
	assert_eq([press["status"], press["allowed"], press["left"], press["max_total"]], [LevelChecklist.UNKNOWN, -1, -1, 3],
		"a limit of 3 without per-level data: unknown, 'up to 3'")
	assert_eq(_row(res, "field")["status"], LevelChecklist.UNKNOWN, "fields without level data: unknown")
	assert_eq(_row(res, "apple_tree")["status"], LevelChecklist.NO_LIMIT, "trees: no copy limit in the data")
	assert_eq(_row(res, "odd_shop")["status"], LevelChecklist.LEVEL_UNKNOWN, "unknown unlock level: said so")
	assert_true(res["unknown"].size() >= 3, "unknown rows are listed (%d)" % res["unknown"].size())
	assert_false(str(res["summary"]).contains("Mystery"), "never counted in 'you can still place'")


func test_groups_skip_decorations_and_locked() -> void:
	var res := LevelChecklist.build(_layout([["statue"]]), db, pb, 10)
	var ids: Array = []
	for g: Dictionary in res["groups"]:
		for r: Dictionary in g["rows"]:
			ids.append(r["item"])
	assert_false("statue" in ids, "decorations are not on the checklist")
	assert_false("pen" in ids or "berry_bush" in ids, "items above the level aren't on the list…")
	var up: Array = res["upcoming"].map(func(r): return [r["item"], r["next_level"]])
	assert_true(["pen", 20] in up and ["berry_bush", 30] in up and ["coop", 12] in up,
		"…they (and the next copy of an unlocked item) are coming up (%s)" % str(up))
	assert_eq(str(res["groups"].map(func(g): return g["id"])), str(["production", "animal_home", "field", "tree"]))


func test_planned_over_and_full() -> void:
	var res := LevelChecklist.build(_layout([["oven"], ["coop"], ["coop"], ["coop", true], ["mill"], ["mill"], ["mill"]]), db, pb, 12)
	var coop := _row(res, "coop")
	assert_eq([coop["placed"], coop["planned"], coop["status"]], [2, 1, LevelChecklist.FULL], "planned copies are not counted as placed")
	assert_eq(_row(res, "oven")["status"], LevelChecklist.FULL)
	var mill := _row(res, "mill")
	assert_eq([mill["left"], mill["status"]], [-1, LevelChecklist.OVER], "3 mills where level 12 allows 2: over")
	assert_eq(res["over"].size(), 1)
	var pres := LevelChecklist.build(_layout([["pen"]]), db, pb, 10)
	var pen := _row(pres, "pen")
	assert_eq(pen["status"], LevelChecklist.LOCKED, "a placed copy of a locked item stays visible")


func test_game_data_wins_and_fields_count() -> void:
	pb.load_client_data({"format": PriceBook.CLIENT_FORMAT, "schema_version": 1, "game_version": "9.9.9", "items": {
		"field": {"client_status": "priced", "method": "shop", "price": {"coins": 1}, "max_count": 6,
			"copy_levels": [1, 1, 1, 3, 3, 5], "client": {"limit_column": "MaxFields"}},
		"coop": {"client_status": "priced", "method": "shop", "price": {"coins": 5}, "max_count": 3,
			"copy_levels": [1, 10, 20], "client": {"limit_column": "MaxChickenHabitats"}},
	}, "components": {}})
	var res := LevelChecklist.build(_layout([["field"], ["field"]]), db, pb, 4)
	var field := _row(res, "field")
	assert_eq([field["allowed"], field["left"], field["source"], field["next_level"]], [5, 3, "game_data", 5],
		"fields from your game files: 5 at level 4, 3 left, the 6th at level 5")
	var coop := _row(res, "coop")
	assert_eq([coop["allowed"], coop["next_level"]], [1, 10], "your game files beat research (copy 2 at 10, not 12)")


func test_summary_sentence() -> void:
	var res := LevelChecklist.build(_layout([["mill"]]), db, pb, 12)
	var s := str(res["summary"])
	assert_true(s.begins_with("You can still place "), s)
	assert_true(s.contains("1 more Mill") and s.contains("an Oven") and s.contains("2 more Coops"), s)
	assert_eq(res["left_total"], 5, "1 mill + an oven + a dairy + 2 coops")
	assert_eq(LevelChecklist.plural("Dairy"), "Dairies")
	assert_eq(LevelChecklist.plural("Juice Press"), "Juice Presses")
	assert_eq(LevelChecklist.plural("Goat Yard"), "Goat Yards")
	assert_eq(LevelChecklist.amount_text("Popcorn Pot", 1, false), "a Popcorn Pot")
	assert_eq(LevelChecklist.ordinal(3) + LevelChecklist.ordinal(11) + LevelChecklist.ordinal(22), "3rd11th22nd")
	assert_eq(LevelChecklist.build(_layout([]), db, pb, 1)["summary"] != "", true, "level 1: a coop and fields… (%s)" % LevelChecklist.build(_layout([]), db, pb, 1)["summary"])
