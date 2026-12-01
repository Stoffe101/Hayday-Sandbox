class_name Scatter
extends RefCounted
## Scatter brush: a random, natural-looking mix of items over an area — only on
## spots where they may stand, never on top of anything. The same seed gives the
## same arrangement, so a re-roll is just another seed.


static func plan(layout: FarmLayout, map: FarmMap, items: Array, area: Rect2i, density: float, seed: int,
		random_flip: bool = true) -> Array:
	## -> [{item: ItemDef, origin: Vector2i, flipped: bool}] for the area (tiles), each
	## tile tried in a seeded random order with probability `density` (0..1).
	var out: Array = []
	var pool: Array = items.filter(func(it): return it != null and it.can_place())
	if pool.is_empty() or area.size.x <= 0 or area.size.y <= 0:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var tiles: Array = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			tiles.append(Vector2i(x, y))
	for i in range(tiles.size() - 1, 0, -1):   # Fisher–Yates with the seeded generator
		var j := rng.randi_range(0, i)
		var tmp: Vector2i = tiles[i]
		tiles[i] = tiles[j]
		tiles[j] = tmp
	var taken: Array = []   # rects chosen so far
	var d := clampf(density, 0.0, 1.0)
	for t: Vector2i in tiles:
		if rng.randf() >= d:
			continue
		var it: ItemDef = pool[rng.randi_range(0, pool.size() - 1)]
		var flip := random_flip and it.flippable and rng.randf() < 0.5
		var r := Rect2i(t, it.size_for(flip))
		if not area.encloses(r):
			continue
		var ok := true
		for q: Rect2i in taken:
			if q.intersects(r):
				ok = false
				break
		if not ok or not PlacementRules.check_rect(layout, map, r, {}, true, PlacementRules.is_zone_item(it)).ok:
			continue
		taken.append(r)
		out.append({"item": it, "origin": t, "flipped": flip})
	return out
