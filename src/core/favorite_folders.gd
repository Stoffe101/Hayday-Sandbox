class_name FavoriteFolders
extends RefCounted
## Favourite folders: the user's own grouping of starred catalogue items
## ("Environment" → the bushes they like …). Pure functions on the two lists
## kept in the settings:
##   favorites: Array of item ids (every starred item, in starring order)
##   folders:   Array of {"id": "f1", "name": "Environment", "items": [item ids]}
## An item is in at most one folder; starred items in no folder are "Unsorted".
## Deleting a folder keeps its items starred (they become Unsorted).

const ALL := ""               ## view: every favourite
const UNSORTED := "_unsorted" ## view: favourites in no folder
const DEFAULT_NAME := "New folder"
const NAME_MAX := 40


static func normalize(favorites: Array, folders: Variant) -> Array:
	## A clean copy of `folders`: dictionaries with a unique id, a non-empty name,
	## and only starred items, each in one folder (the first one that lists it).
	var out: Array = []
	if not folders is Array:
		return out
	var starred := {}
	for f in favorites:
		starred[str(f)] = true
	var seen_ids := {}
	var placed := {}
	for e in folders:
		if not e is Dictionary:
			continue
		var id := str((e as Dictionary).get("id", "")).strip_edges()
		if id.is_empty() or seen_ids.has(id) or id == UNSORTED:
			id = _new_id(out, seen_ids)
		seen_ids[id] = true
		var items: Array = []
		var raw: Variant = (e as Dictionary).get("items", [])
		if raw is Array:
			for it in raw:
				var iid := str(it)
				if starred.has(iid) and not placed.has(iid):
					placed[iid] = true
					items.append(iid)
		out.append({"id": id, "name": clean_name(str((e as Dictionary).get("name", ""))), "items": items})
	return out


static func clean_name(name: String) -> String:
	var n := name.strip_edges().replace("\n", " ")
	if n.is_empty():
		n = DEFAULT_NAME
	return n.left(NAME_MAX)


static func _new_id(folders: Array, taken: Dictionary = {}) -> String:
	var used := taken.duplicate()
	for e in folders:
		used[str(e.get("id", ""))] = true
	var n := 1
	while used.has("f%d" % n):
		n += 1
	return "f%d" % n


static func index_of(folders: Array, folder_id: String) -> int:
	for i in folders.size():
		if str(folders[i].get("id", "")) == folder_id:
			return i
	return -1


static func add_folder(folders: Array, name: String) -> String:
	var id := _new_id(folders)
	folders.append({"id": id, "name": clean_name(name), "items": []})
	return id


static func rename_folder(folders: Array, folder_id: String, name: String) -> bool:
	var i := index_of(folders, folder_id)
	if i < 0:
		return false
	folders[i]["name"] = clean_name(name)
	return true


static func delete_folder(folders: Array, folder_id: String) -> bool:
	## Removes the folder; its items stay starred (Unsorted).
	var i := index_of(folders, folder_id)
	if i < 0:
		return false
	folders.remove_at(i)
	return true


static func move_folder(folders: Array, folder_id: String, delta: int) -> bool:
	var i := index_of(folders, folder_id)
	var j := i + delta
	if i < 0 or j < 0 or j >= folders.size() or delta == 0:
		return false
	var e: Dictionary = folders[i]
	folders.remove_at(i)
	folders.insert(j, e)
	return true


static func folder_of(folders: Array, item_id: String) -> String:
	## The folder holding the item; "" when it is in none.
	for e in folders:
		if item_id in (e["items"] as Array):
			return str(e["id"])
	return ""


static func set_folder(favorites: Array, folders: Array, item_id: String, folder_id: String) -> bool:
	## Stars the item (if needed) and files it in `folder_id` (UNSORTED / "" = no folder).
	## False when the folder doesn't exist.
	var target := index_of(folders, folder_id)
	if target < 0 and not (folder_id == UNSORTED or folder_id == ALL):
		return false
	if not item_id in favorites:
		favorites.append(item_id)
	for e in folders:
		(e["items"] as Array).erase(item_id)
	if target >= 0:
		(folders[target]["items"] as Array).append(item_id)
	return true


static func unstar(favorites: Array, folders: Array, item_id: String) -> void:
	favorites.erase(item_id)
	for e in folders:
		(e["items"] as Array).erase(item_id)


static func items_in(favorites: Array, folders: Array, view: String) -> Array:
	## The starred items a view shows: ALL, UNSORTED or one folder (its own order).
	if view == ALL:
		return favorites.duplicate()
	if view == UNSORTED:
		var filed := {}
		for e in folders:
			for it in e["items"]:
				filed[it] = true
		return favorites.filter(func(f): return not filed.has(f))
	var i := index_of(folders, view)
	if i < 0:
		return []
	return (folders[i]["items"] as Array).filter(func(f): return f in favorites)
