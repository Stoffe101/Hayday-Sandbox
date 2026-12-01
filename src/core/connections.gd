class_name Connections
extends RefCounted
## Auto-connection (autotiling) for fences, hedges and paths.
##
## Connections are *derived* from the layout at render time, never stored, so
## they can't go stale. Only items sharing the same `connect_group` join, and
## an asset pack decides which of the 16 shapes it actually has art for —
## missing shapes degrade to the closest available one (see best_variant()).

const NE := 1   ## -y  (screen up-right)
const SE := 2   ## +x  (screen down-right)
const SW := 4   ## +y  (screen down-left)
const NW := 8   ## -x  (screen up-left)

const DIRS := {NE: Vector2i(0, -1), SE: Vector2i(1, 0), SW: Vector2i(0, 1), NW: Vector2i(-1, 0)}


static func mask_for(layout: FarmLayout, db: ItemDatabase, o: PlacedObject) -> int:
	var it := db.get_item(o.item_id)
	if it == null or it.connect_group.is_empty():
		return 0
	var mask := 0
	for bit in DIRS:
		if _edge_connected(layout, db, o, it.connect_group, bit):
			mask |= bit
	return mask


static func _edge_connected(layout: FarmLayout, db: ItemDatabase, o: PlacedObject, group: String, bit: int) -> bool:
	for t in edge_tiles(o.rect(), bit):
		var n := layout.object_at(t)
		if n and n.uid != o.uid:
			var nit := db.get_item(n.item_id)
			if nit and nit.connect_group == group:
				return true
	return false


static func edge_tiles(r: Rect2i, bit: int) -> Array[Vector2i]:
	## The tiles just outside one edge of `r` (where a neighbour joins it).
	var tiles: Array[Vector2i] = []
	match bit:
		NE:
			for x in range(r.position.x, r.end.x): tiles.append(Vector2i(x, r.position.y - 1))
		SW:
			for x in range(r.position.x, r.end.x): tiles.append(Vector2i(x, r.end.y))
		NW:
			for y in range(r.position.y, r.end.y): tiles.append(Vector2i(r.position.x - 1, y))
		SE:
			for y in range(r.position.y, r.end.y): tiles.append(Vector2i(r.end.x, y))
	return tiles


# --- previews (paste ghosts, dragged pieces) -------------------------------------
# The shapes pieces WILL have, without touching the layout: `extra` maps tiles to
# the connect group of pieces that are only drawn there (ghosts, dragged pieces at
# their prospective spot); objects in `moving` count as gone from where they stand.

static func preview_mask(layout: FarmLayout, db: ItemDatabase, group: String, r: Rect2i, self_uid: int,
		moving: Dictionary, extra: Dictionary) -> int:
	if group.is_empty():
		return 0
	var mask := 0
	for bit in DIRS:
		for t in edge_tiles(r, bit):
			var g := ""
			if extra.has(t):
				g = extra[t]
			else:
				var n := layout.object_at(t)
				if n and n.uid != self_uid and not moving.has(n.uid):
					var nit := db.get_item(n.item_id)
					if nit:
						g = nit.connect_group
			if g == group:
				mask |= bit
				break
	return mask


static func ghost_masks(layout: FarmLayout, db: ItemDatabase, ghosts: Array, moving: Dictionary = {}) -> void:
	## Sets "mask" on every connecting ghost ({item, origin, flipped}): joined to the
	## farm's pieces and to the other ghosts of the same paste / move.
	var extra := {}
	for g: Dictionary in ghosts:
		var it: ItemDef = g.get("item")
		if it != null and not it.connect_group.is_empty():
			var r := Rect2i(g["origin"], it.size_for(bool(g.get("flipped", false))))
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					extra[Vector2i(x, y)] = it.connect_group
	if extra.is_empty():
		return
	for g: Dictionary in ghosts:
		var it: ItemDef = g.get("item")
		if it != null and not it.connect_group.is_empty():
			g["mask"] = preview_mask(layout, db, it.connect_group,
				Rect2i(g["origin"], it.size_for(bool(g.get("flipped", false)))), 0, moving, extra)


static func move_preview_masks(layout: FarmLayout, db: ItemDatabase, uids: Array, delta: Vector2i, base: Dictionary = {}) -> Dictionary:
	## uid -> shape while `uids` are dragged by `delta`: the dragged pieces at their
	## new spot and the pieces they would leave or join. {} if nothing connects.
	## `base` (uid -> current shape of the dragged pieces): only shapes that differ
	## from what is drawn now are returned (so nothing is redrawn needlessly).
	var moving := {}
	var extra := {}
	var conn: Array = []
	for u in uids:
		moving[u] = true
		var o := layout.get_obj(u)
		var it := db.get_item(o.item_id) if o else null
		if it == null or it.connect_group.is_empty():
			continue
		conn.append(o)
		var r := Rect2i(o.origin + delta, o.size)
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				extra[Vector2i(x, y)] = it.connect_group
	if conn.is_empty():
		return {}
	var out := {}
	var rects: Array = []
	for o: PlacedObject in conn:
		var it := db.get_item(o.item_id)
		var m := preview_mask(layout, db, it.connect_group, Rect2i(o.origin + delta, o.size), o.uid, moving, extra)
		if not base.has(o.uid) or int(base[o.uid]) != m:
			out[o.uid] = m
		rects.append(o.rect())
		rects.append(Rect2i(o.origin + delta, o.size))
	for u in neighbours_of_rects(layout, rects):
		if moving.has(u):
			continue
		var n := layout.get_obj(u)
		var nit := db.get_item(n.item_id) if n else null
		if nit and not nit.connect_group.is_empty():
			var m := preview_mask(layout, db, nit.connect_group, n.rect(), u, moving, extra)
			if m != mask_for(layout, db, n):
				out[u] = m
	return out


static func mirror_mask(mask: int) -> int:
	## The shape to pick for a piece drawn mirrored (Hay Day's rotate): mirroring swaps
	## the +x / +y sides (SE ↔ SW) and NE ↔ NW, so the mirrored picture of the piece for
	## mirror_mask(m) joins the neighbours of m. A rotated fence otherwise pointed its
	## joins the wrong way until rotated back.
	if mask < 0:
		return mask
	return ((mask & NE) << 3) | ((mask & NW) >> 3) | ((mask & SE) << 1) | ((mask & SW) >> 1)


static func neighbours_of_rects(layout: FarmLayout, rects: Array) -> Array:
	## uids of objects touching any of the rects' edges (they may need a new
	## connection shape after an edit).
	var seen := {}
	for r: Rect2i in rects:
		for x in range(r.position.x, r.end.x):
			_add(layout, Vector2i(x, r.position.y - 1), seen)
			_add(layout, Vector2i(x, r.end.y), seen)
		for y in range(r.position.y, r.end.y):
			_add(layout, Vector2i(r.position.x - 1, y), seen)
			_add(layout, Vector2i(r.end.x, y), seen)
	return seen.keys()


static func _add(layout: FarmLayout, t: Vector2i, seen: Dictionary) -> void:
	var u := layout.occupancy.at(t)
	if u != 0:
		seen[u] = true


static func best_variant(mask: int, available: Dictionary) -> int:
	## Picks the mask to render given which masks have art. Prefers the exact
	## shape, then shapes that drop connections (never invents connections),
	## then the isolated piece (0). Returns -1 when nothing is available.
	if available.has(mask):
		return mask
	var best := -1
	var best_bits := -1
	for m in available:
		if (m & mask) == m:
			var bits := _popcount(m)
			if bits > best_bits:
				best = m
				best_bits = bits
	return best


static func _popcount(v: int) -> int:
	var c := 0
	while v:
		c += v & 1
		v >>= 1
	return c


static func shape_name(mask: int) -> String:
	match _popcount(mask):
		0: return "isolated"
		1: return "end"
		2:
			if mask == (NE | SW) or mask == (SE | NW):
				return "straight"
			return "corner"
		3: return "t_junction"
		_: return "cross"
