extends TestCase
## Scatter brush planning (Scatter.plan): random but reproducible, only legal spots,
## never overlapping anything.

var db: ItemDatabase
var map: FarmMap


func before_each() -> void:
	db = fixture_db()
	map = fixture_map()


func _rects(plan: Array) -> Array:
	return plan.map(func(e): return Rect2i(e["origin"], (e["item"] as ItemDef).size_for(bool(e["flipped"]))))


func test_same_seed_same_arrangement() -> void:
	var l := FarmLayout.new()
	var items := [db.get_item("t_lamp"), db.get_item("t_mystery")]
	var area := Rect2i(2, 2, 8, 6)
	var a := Scatter.plan(l, map, items, area, 0.5, 7)
	var b := Scatter.plan(l, map, items, area, 0.5, 7)
	var c := Scatter.plan(l, map, items, area, 0.5, 8)
	assert_true(a.size() > 5, "something is scattered (%d)" % a.size())
	assert_eq(str(_rects(a)), str(_rects(b)), "the same seed gives the same arrangement")
	assert_ne(str(_rects(a)), str(_rects(c)), "another seed (re-roll) gives another one")


func test_only_free_spots_inside_the_area() -> void:
	var l := FarmLayout.new()
	var block := make_obj(db.get_item("t_bakery"), Vector2i(3, 3))
	l.add_objects([block])
	var area := Rect2i(2, 2, 8, 6)
	var plan := Scatter.plan(l, map, [db.get_item("t_lamp"), db.get_item("t_bakery")], area, 0.9, 3)
	var rects := _rects(plan)
	for i in rects.size():
		var r: Rect2i = rects[i]
		assert_true(area.encloses(r), "inside the dragged area: %s" % r)
		assert_false(r.intersects(block.rect()), "never on an existing object: %s" % r)
		for j in range(i + 1, rects.size()):
			assert_false(r.intersects(rects[j]), "never on each other: %s / %s" % [r, rects[j]])
		assert_true(PlacementRules.check_rect(l, map, r).ok, "a legal spot: %s" % r)


func test_density_and_empty_mix() -> void:
	var l := FarmLayout.new()
	var area := Rect2i(2, 2, 10, 10)
	var lamp := db.get_item("t_lamp")
	assert_true(Scatter.plan(l, map, [lamp], area, 0.0, 1).is_empty(), "density 0: nothing")
	var low := Scatter.plan(l, map, [lamp], area, 0.15, 1).size()
	var high := Scatter.plan(l, map, [lamp], area, 0.8, 1).size()
	assert_true(high > low, "more density, more items (%d > %d)" % [high, low])
	assert_true(Scatter.plan(l, map, [], area, 0.5, 1).is_empty(), "no items: nothing")
