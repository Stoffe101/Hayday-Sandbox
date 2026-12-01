extends TestCase
## Keyword and colour search (ItemKeywords, ItemDatabase.search): items are found by
## what they are, their season and their colour, not only by their exact name.


func _img(cols: Array, w: int = 20, h: int = 20) -> Image:
	## Made-up art: horizontal bands of the given colours (Color(0,0,0,0) = transparent).
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var c: Color = cols[mini(y * cols.size() / h, cols.size() - 1)]
		for x in w:
			img.set_pixel(x, y, c)
	return img


func test_words_from_names() -> void:
	var db := fixture_db()
	var lamp := db.get_item("t_lamp")
	assert_true("light" in lamp.keywords, "a lamp is a light (%s)" % str(lamp.keywords))
	var fence := db.get_item("t_fence")
	assert_true("brown" in fence.keywords and "border" in fence.keywords, "a wood fence is brown and a border (%s)" % str(fence.keywords))
	var path := db.get_item("t_path")
	assert_true("rock" in path.keywords and "ground" in path.keywords, "a stone path: rock, ground (%s)" % str(path.keywords))


func test_query_alternatives() -> void:
	assert_true("flower" in ItemKeywords.alternatives("flowers"))
	assert_true("bench" in ItemKeywords.alternatives("benches"))
	assert_true("daisy" in ItemKeywords.alternatives("daisies"))
	assert_true("grey" in ItemKeywords.alternatives("gray") and "gray" in ItemKeywords.alternatives("grey"))
	assert_false("glas" in ItemKeywords.alternatives("glass"), "words ending in -ss keep their s")


func test_pixel_colour_families() -> void:
	var cases := {"red": Color("#d32f2f"), "orange": Color("#f5891f"), "yellow": Color("#f6d33c"),
		"green": Color("#4caf50"), "turquoise": Color("#26b5a7"), "blue": Color("#2f6fd6"),
		"purple": Color("#8e44ad"), "pink": Color("#f48fb1"), "brown": Color("#7b4a26"),
		"white": Color("#f7f5ef"), "grey": Color("#8f8f8f"), "black": Color("#1c1c1c")}
	for fam in cases:
		assert_eq(ItemKeywords.color_of_pixel(cases[fam]), fam, "%s pixel" % fam)


func test_colours_of_art() -> void:
	var clear := Color(0, 0, 0, 0)
	assert_eq(ItemKeywords.colors_of(_img([Color("#f6d33c"), clear])), PackedStringArray(["yellow"]), "transparent pixels don't count")
	var mixed := ItemKeywords.colors_of(_img([Color("#d32f2f"), Color("#d32f2f"), Color("#f7f5ef"), Color("#4caf50")]))
	assert_eq(mixed[0], "red", "most common colour first (%s)" % str(mixed))
	assert_true("white" in mixed, "a quarter white counts")
	assert_false("green" in mixed, "a little green (grass, leaves) doesn't (%s)" % str(mixed))
	assert_eq(ItemKeywords.colors_of(_img([clear])), PackedStringArray(), "fully transparent: no colour")
	assert_eq(ItemKeywords.colors_of(null), PackedStringArray())


func test_search_by_kind_colour_and_words() -> void:
	var db := fixture_db()
	var mystery := db.get_item("t_mystery")
	mystery.colors = PackedStringArray(["pink"])   # as measured from its art
	mystery.rebuild_search_text()
	var ids := func(q: String, f: Dictionary = {}) -> Array:
		return db.search(q, f).map(func(it): return it.id)
	assert_true("t_lamp" in ids.call("light"), "a lamp is found as a light")
	assert_true("t_lamp" in ids.call("lights"), "…plural too")
	assert_eq(ids.call("pink"), ["t_mystery"], "colour measured from the art, not in the name")
	assert_true("t_fence" in ids.call("brown border"), "several words narrow it down (all must match)")
	assert_false("t_fence_stone" in ids.call("brown border"))
	assert_eq(ids.call("", {"color": "pink"}), ["t_mystery"], "the colour swatch filter")
	assert_true(ids.call("red").is_empty(), "colour words match whole words only")
	assert_true("t_bakery" in ids.call("bake"), "partial names still work")


func test_similar_items() -> void:
	var db := fixture_db()
	var sim := db.similar_items(db.get_item("t_fence"))
	assert_true(sim.size() >= 1 and sim[0].id == "t_fence_stone", "another 1×1 fence comes first (%s)" % str(sim.map(func(i): return i.id)))
	assert_false(sim.any(func(i): return i.id == "t_fence"), "never the item itself")
	assert_false(sim.any(func(i): return i.connect_style != "fence"), "a fence gets fences, not paths or decorations")
	assert_true(db.similar_items(null).is_empty())
