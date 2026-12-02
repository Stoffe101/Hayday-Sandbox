extends TestCase
## Notes pinned to objects / groups (Notes): a note made on an object follows it,
## a group note follows the group, a deleted object's note stays where it was.

var db: ItemDatabase


func before_each() -> void:
	db = fixture_db()


func _layout_with(objs: Array) -> FarmLayout:
	var l := FarmLayout.new()
	l.add_objects(objs)
	return l


func test_note_on_an_object_follows_it() -> void:
	var o := make_obj(db.get_item("t_bakery"), Vector2i(4, 4))
	var l := _layout_with([o])
	var a := Notes.make(l, 1, Rect2i(5, 5, 1, 1), "Upgrade", "#4b7fc4")
	assert_eq(a["attach"], {"uid": o.uid, "dx": 1, "dy": 1}, "pinned to the bakery, one tile in")
	l.annotations.append(a)
	l.move_objects([o.uid], Vector2i(3, -2))
	assert_eq(Notes.rect_of(l, a), Rect2i(8, 3, 1, 1), "moves with it")
	assert_true(Notes.refresh_rects(l), "its last known spot is updated")
	assert_eq(a["rect"], [8, 3, 1, 1])
	l.remove_objects([o.uid])
	assert_eq(Notes.rect_of(l, a), Rect2i(8, 3, 1, 1), "object deleted: the note stays where it was")
	assert_false(Notes.is_pinned(l, a))


func test_note_on_bare_ground_is_free() -> void:
	var l := _layout_with([make_obj(db.get_item("t_lamp"), Vector2i(1, 1))])
	var a := Notes.make(l, 1, Rect2i(9, 9, 1, 1), "Pond here?", "#e0853a")
	assert_false(a.has("attach"), "nothing there: a free note")
	assert_eq(Notes.rect_of(l, a), Rect2i(9, 9, 1, 1))


func test_note_on_a_group_member_follows_the_group() -> void:
	var a1 := make_obj(db.get_item("t_lamp"), Vector2i(2, 2))
	var a2 := make_obj(db.get_item("t_lamp"), Vector2i(5, 2))
	a1.group_id = 7
	a2.group_id = 7
	var l := _layout_with([a1, a2])
	var n := Notes.make(l, 1, Rect2i(5, 2, 1, 1), "Lamp row", "#8a62b5")
	assert_eq(n["attach"], {"group": 7, "dx": 3, "dy": 0}, "pinned to the group, from its bounds")
	l.annotations.append(n)
	l.move_objects([a1.uid, a2.uid], Vector2i(0, 4))
	assert_eq(Notes.rect_of(l, n), Rect2i(5, 6, 1, 1), "moves with the group")
	assert_eq(Notes.index_at(l, Vector2i(5, 6)), 0, "found where it is now")
	assert_eq(Notes.index_at(l, Vector2i(5, 2)), -1, "…not where it was made")


func test_unpin_and_delete() -> void:
	var o := make_obj(db.get_item("t_bakery"), Vector2i(4, 4))
	var l := _layout_with([o])
	l.annotations.append(Notes.make(l, 1, Rect2i(4, 4, 1, 1), "A", "#4b7fc4"))
	l.annotations.append(Notes.make(l, 2, Rect2i(0, 0, 1, 1), "B", "#4b7fc4"))
	l.move_objects([o.uid], Vector2i(2, 0))
	var un := Notes.unpinned(l, l.annotations, 0)
	assert_false((un[0] as Dictionary).has("attach"), "unpinned")
	assert_eq(Notes.rect_of(l, un[0]), Rect2i(6, 4, 1, 1), "…and stays where it is now")
	assert_true((l.annotations[0] as Dictionary).has("attach"), "the layout's list is untouched (a command applies it)")
	var less := Notes.without(l.annotations, 0)
	assert_eq(less.size(), 1)
	assert_eq(str(less[0]["text"]), "B")
