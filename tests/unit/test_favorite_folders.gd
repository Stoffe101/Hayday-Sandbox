extends TestCase
## Favourite folders (FavoriteFolders): the user's own grouping of starred items.

const UNS := FavoriteFolders.UNSORTED
const ALL := FavoriteFolders.ALL


func test_existing_favourites_become_unsorted() -> void:
	## Settings from before folders existed: every favourite shows under Unsorted.
	var favs := ["bench", "apple_tree"]
	var folders := FavoriteFolders.normalize(favs, [])
	assert_eq(folders, [])
	assert_eq(FavoriteFolders.items_in(favs, folders, UNS), ["bench", "apple_tree"])
	assert_eq(FavoriteFolders.items_in(favs, folders, ALL), ["bench", "apple_tree"])
	assert_eq(FavoriteFolders.normalize(favs, "not a list"), [], "bad data is dropped, favourites stay")


func test_add_file_and_view() -> void:
	var favs := ["bench"]
	var folders: Array = []
	var env := FavoriteFolders.add_folder(folders, "  Environment ")
	assert_eq(folders[0]["name"], "Environment", "names are trimmed")
	assert_true(FavoriteFolders.set_folder(favs, folders, "raspberry_bush", env))
	assert_true("raspberry_bush" in favs, "filing an item stars it")
	assert_eq(FavoriteFolders.folder_of(folders, "raspberry_bush"), env)
	assert_eq(FavoriteFolders.items_in(favs, folders, env), ["raspberry_bush"])
	assert_eq(FavoriteFolders.items_in(favs, folders, UNS), ["bench"])
	var paths := FavoriteFolders.add_folder(folders, "")
	assert_eq(folders[1]["name"], FavoriteFolders.DEFAULT_NAME, "an empty name gets a default")
	assert_ne(paths, env, "ids are unique")
	FavoriteFolders.set_folder(favs, folders, "raspberry_bush", paths)
	assert_eq(FavoriteFolders.items_in(favs, folders, env), [], "an item is in one folder at a time")
	assert_eq(FavoriteFolders.items_in(favs, folders, paths), ["raspberry_bush"])
	FavoriteFolders.set_folder(favs, folders, "raspberry_bush", UNS)
	assert_eq(FavoriteFolders.folder_of(folders, "raspberry_bush"), "", "back to Unsorted")
	assert_true("raspberry_bush" in favs, "…still starred")
	assert_false(FavoriteFolders.set_folder(favs, folders, "bench", "no_such_folder"))


func test_rename_move_delete() -> void:
	var favs := ["a", "b", "c"]
	var folders: Array = []
	var f1 := FavoriteFolders.add_folder(folders, "One")
	var f2 := FavoriteFolders.add_folder(folders, "Two")
	FavoriteFolders.set_folder(favs, folders, "a", f1)
	FavoriteFolders.set_folder(favs, folders, "b", f2)
	assert_true(FavoriteFolders.rename_folder(folders, f1, "First"))
	assert_eq(folders[0]["name"], "First")
	assert_true(FavoriteFolders.move_folder(folders, f2, -1))
	assert_eq(folders[0]["id"], f2, "moved left")
	assert_false(FavoriteFolders.move_folder(folders, f2, -1), "can't move past the start")
	assert_true(FavoriteFolders.delete_folder(folders, f2))
	assert_eq(folders.size(), 1)
	assert_true("b" in favs, "deleting a folder keeps its items starred")
	assert_eq(FavoriteFolders.items_in(favs, folders, UNS), ["b", "c"], "…as Unsorted")
	FavoriteFolders.unstar(favs, folders, "a")
	assert_false("a" in favs)
	assert_eq(FavoriteFolders.items_in(favs, folders, f1), [], "unstarring removes it from its folder")


func test_normalize_repairs_bad_data() -> void:
	## Hand-edited or older settings: unknown items, duplicates, missing ids and names.
	var favs := ["a", "b"]
	var raw := [
		{"id": "f1", "name": "Trees", "items": ["a", "ghost", "a"]},
		{"id": "f1", "name": "", "items": ["a", "b"]},
		"junk",
		{"name": "No id", "items": "not a list"},
		{"id": FavoriteFolders.UNSORTED, "name": "Sneaky", "items": []},
	]
	var out := FavoriteFolders.normalize(favs, raw)
	assert_eq(out.size(), 4, "every dictionary is kept as a folder")
	var ids := {}
	for f in out:
		ids[f["id"]] = true
		assert_false(str(f["name"]).is_empty())
	assert_eq(ids.size(), 4, "ids are unique (and never the Unsorted view's)")
	assert_false(ids.has(FavoriteFolders.UNSORTED))
	assert_eq(out[0]["items"], ["a"], "unknown and repeated items are dropped")
	assert_eq(out[1]["items"], ["b"], "an item already filed stays in its first folder")
	assert_eq(out[1]["name"], FavoriteFolders.DEFAULT_NAME)


func test_folder_order_is_kept() -> void:
	var favs := ["c", "a", "b"]
	var folders: Array = []
	var f := FavoriteFolders.add_folder(folders, "Mine")
	for it in ["b", "c", "a"]:
		FavoriteFolders.set_folder(favs, folders, it, f)
	assert_eq(FavoriteFolders.items_in(favs, folders, f), ["b", "c", "a"], "a folder lists items in the order they were filed")
