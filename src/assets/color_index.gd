class_name ColorIndex
extends RefCounted
## Measures each catalogue item's main colours from its installed art (the
## pack's small thumbnail, ItemKeywords.colors_of) so "yellow" or the yellow
## swatch finds items that LOOK yellow, whatever their name says.
##
## Runs on a worker thread at start-up and after a pack change; results are
## kept in user://cache/item_colors.json, keyed by pack id + version + file, so
## later starts are instant and a new pack version is measured again. Nothing
## leaves the user's computer; the cache holds colour words only.

signal finished(measured: int)

const CACHE_PATH := "user://cache/item_colors.json"
const CACHE_FORMAT := "hayday-sandbox-item-colors"
const CACHE_VERSION := 2   ## v2: shares per colour (v1 had colour lists only: measured again)

var running := false
var last_ms := 0.0          ## how long the last measurement took (0 when all came from the cache)
var last_measured := 0      ## files measured by the last run (not from the cache)
var _db: ItemDatabase
var _gen := 0
var _task := -1
var _cache: Dictionary = {}       ## cache key -> {family: share}
var _arts_by_key: Dictionary = {} ## cache key -> [art keys]
var _items_by_art: Dictionary = {} ## art key -> [ItemDef]


func start(db: ItemDatabase, assets: AssetLibrary) -> void:
	## (Re)measures for the current packs: cached results are applied at once, the
	## rest on a worker thread (finished is emitted on the main thread when done).
	_db = db
	_gen += 1
	_load_cache()
	_arts_by_key.clear()
	_items_by_art.clear()
	for it: ItemDef in db.ordered:
		if it.category == "planning":
			continue   # editor-only markers: not things to find by colour
		if not _items_by_art.has(it.art_key):
			_items_by_art[it.art_key] = []
		(_items_by_art[it.art_key] as Array).append(it)
	var by_art := _items_by_art
	var jobs: Array = []
	var queued := {}
	for art in by_art:
		var src: Dictionary = assets.preview_source(str(art))
		if src.is_empty():
			_apply_art(str(art), {})
			continue
		if src.get("colors") is Dictionary:
			var given := {}
			for c in src["colors"]:
				if ItemKeywords.COLORS.has(str(c)):
					given[str(c)] = clampf(float(src["colors"][c]), 0.0, 1.0)
			_apply_art(str(art), given)
			continue
		var key := str(src["key"])
		if not _arts_by_key.has(key):
			_arts_by_key[key] = []
		(_arts_by_key[key] as Array).append(str(art))
		if _cache.has(key):
			_apply_art(str(art), _cache[key])
		elif not queued.has(key):
			queued[key] = true
			jobs.append({"key": key, "path": str(src["path"])})
	last_measured = jobs.size()
	if jobs.is_empty():
		running = false
		last_ms = 0.0
		finished.emit(0)
		return
	running = true
	var gen := _gen
	var t0 := Time.get_ticks_usec()
	_task = WorkerThreadPool.add_task(_work.bind(jobs, gen, t0), true, "measure item colours")


func wait() -> void:
	## Blocks until a running measurement is done (tests, quitting).
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _work(jobs: Array, gen: int, t0: int) -> void:
	## Worker thread: Image work only, no scene tree access.
	var out := {}
	for j in jobs:
		var path := str(j["path"])
		var img: Image = Image.load_from_file(path) if FileAccess.file_exists(path) else null
		# Unreadable: remembered as "no colour" so it isn't retried at every start.
		out[str(j["key"])] = ItemKeywords.color_shares(img) if img != null and not img.is_empty() else {}
	_apply_results.call_deferred(out, gen, (Time.get_ticks_usec() - t0) / 1000.0)


func _apply_results(out: Dictionary, gen: int, ms: float) -> void:
	if gen != _gen:
		return   # a newer start() replaced this run
	_task = -1
	for key in out:
		_cache[key] = out[key]
		for art in _arts_by_key.get(key, []):
			_apply_art(str(art), out[key])
	_save_cache()
	running = false
	last_ms = ms
	finished.emit(out.size())


func _apply_art(art: String, shares: Dictionary) -> void:
	var fams := shares.keys()
	fams.sort_custom(func(a, b): return float(shares[a]) > float(shares[b]))
	var colors := PackedStringArray(fams)
	for it: ItemDef in _items_by_art.get(art, []):
		if it.colors != colors or it.color_share != shares:
			it.colors = colors
			it.color_share = shares
			it.rebuild_search_text()


func _load_cache() -> void:
	_cache.clear()
	var d: Variant = JsonUtil.read_json(CACHE_PATH)
	if d is Dictionary and str(d.get("format", "")) == CACHE_FORMAT and int(d.get("version", 0)) == CACHE_VERSION and d.get("colors") is Dictionary:
		for k in d["colors"]:
			var v: Variant = d["colors"][k]
			if v is Dictionary:
				var sh := {}
				for c in v:
					if ItemKeywords.COLORS.has(str(c)) and (v[c] is float or v[c] is int):
						sh[str(c)] = clampf(float(v[c]), 0.0, 1.0)
				_cache[str(k)] = sh
	elif FileAccess.file_exists(CACHE_PATH):
		push_warning("Item colour cache unreadable; measuring again")


func _save_cache() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_PATH.get_base_dir())
	JsonUtil.write_atomic(CACHE_PATH, JsonUtil.stringify({"format": CACHE_FORMAT, "version": CACHE_VERSION, "colors": _cache}, false), false)
