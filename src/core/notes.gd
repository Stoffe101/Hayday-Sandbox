class_name Notes
extends RefCounted
## Notes on the farm (layout.annotations, kind "label"), pure. A note placed on an
## object, or on a member of a group, is pinned to it: "attach" = {"uid": u} or
## {"group": g} plus "dx"/"dy", the note's tile offset from the object's origin /
## the group's bounds. Its position is then derived from where that object or group
## is now, so every move, nudge, rotation, undo and redo carries it along without
## touching the note. "rect" stays the note's last known rectangle: refresh_rects()
## updates it after each edit, so a note whose object is deleted stays where it was.

const KIND := "label"


static func is_note(a: Dictionary) -> bool:
	return str(a.get("kind", "zone")) == KIND


static func stored_rect(a: Dictionary) -> Rect2i:
	var r: Array = a.get("rect", [0, 0, 1, 1])
	return Rect2i(int(r[0]), int(r[1]), maxi(1, int(r[2])), maxi(1, int(r[3])))


static func anchor_origin(layout: FarmLayout, attach: Dictionary) -> Variant:
	## Where the pinned object / group is now (Vector2i), or null when it is gone.
	if attach.has("uid"):
		var o := layout.get_obj(int(attach["uid"]))
		return o.origin if o != null else null
	if attach.has("group"):
		var m := layout.group_members(int(attach["group"]))
		if m.is_empty():
			return null
		return layout.bounds_of(m).position
	return null


static func rect_of(layout: FarmLayout, a: Dictionary) -> Rect2i:
	## The note's rectangle now: following its object / group, else where it was left.
	var r := stored_rect(a)
	var at: Variant = a.get("attach")
	if at is Dictionary and layout != null:
		var o: Variant = anchor_origin(layout, at)
		if o != null:
			return Rect2i((o as Vector2i) + Vector2i(int(at.get("dx", 0)), int(at.get("dy", 0))), r.size)
	return r


static func is_pinned(layout: FarmLayout, a: Dictionary) -> bool:
	## Pinned to an object / group that is still on the farm.
	var at: Variant = a.get("attach")
	return at is Dictionary and layout != null and anchor_origin(layout, at) != null


static func anchor_at(layout: FarmLayout, t: Vector2i) -> Dictionary:
	## What a note placed on tile t pins to: the object there — its whole group when it
	## belongs to one — as {"uid": u} / {"group": g}; {} on bare ground.
	var o := layout.object_at(t)
	if o == null:
		return {}
	if o.group_id != 0 and not layout.group_members(o.group_id).is_empty():
		return {"group": o.group_id}
	return {"uid": o.uid}


static func make(layout: FarmLayout, id: int, rect: Rect2i, text: String, color: String) -> Dictionary:
	## A new note at `rect`, pinned to whatever stands on its first tile.
	var a := {"id": id, "kind": KIND, "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"text": text, "color": color}
	var at := anchor_at(layout, rect.position)
	if not at.is_empty():
		var o: Vector2i = anchor_origin(layout, at)
		at["dx"] = rect.position.x - o.x
		at["dy"] = rect.position.y - o.y
		a["attach"] = at
	return a


static func refresh_rects(layout: FarmLayout) -> bool:
	## Stores every pinned note's current rectangle as its last known one (not an edit:
	## the position is derived anyway). True when something changed.
	var changed := false
	for a: Dictionary in layout.annotations:
		if not a.get("attach") is Dictionary:
			continue
		var r := rect_of(layout, a)
		var st := stored_rect(a)
		if r != st:
			a["rect"] = [r.position.x, r.position.y, r.size.x, r.size.y]
			changed = true
	return changed


static func index_at(layout: FarmLayout, t: Vector2i) -> int:
	## Index of the topmost annotation covering tile t, or -1.
	for i in range(layout.annotations.size() - 1, -1, -1):
		if rect_of(layout, layout.annotations[i]).has_point(t):
			return i
	return -1


static func without(list: Array, idx: int) -> Array:
	## A copy of the annotation list without entry idx.
	var out := list.duplicate(true)
	if idx >= 0 and idx < out.size():
		out.remove_at(idx)
	return out


static func unpinned(layout: FarmLayout, list: Array, idx: int) -> Array:
	## A copy with note idx no longer pinned (it stays where it is now).
	var out := list.duplicate(true)
	if idx >= 0 and idx < out.size():
		var a: Dictionary = out[idx]
		var r := rect_of(layout, a)
		a["rect"] = [r.position.x, r.position.y, r.size.x, r.size.y]
		a.erase("attach")
	return out


static func describe_anchor(layout: FarmLayout, db: ItemDatabase, a: Dictionary) -> String:
	## "Bakery" / "group “Front garden”" / "" for what a note is pinned to.
	var at: Variant = a.get("attach")
	if not at is Dictionary or anchor_origin(layout, at) == null:
		return ""
	if at.has("uid"):
		var o := layout.get_obj(int(at["uid"]))
		var it := db.get_item(o.item_id) if db != null else null
		return it.name if it != null else o.item_id
	var gid := int(at["group"])
	var g: Variant = layout.groups.get(gid, {})
	var nm := str((g as Dictionary).get("name", "")).strip_edges() if g is Dictionary else ""
	return "group “%s”" % (nm if not nm.is_empty() else "Group %d" % gid)
