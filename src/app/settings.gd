class_name AppSettings
extends RefCounted
## Persistent user preferences (user://settings.cfg).

signal changed(key: String)

const PATH := "user://settings.cfg"
## Farm level range accepted for "default_farm_level" / layout profile.level.
const LEVEL_MIN := 1
const LEVEL_MAX := 9999
const DEFAULTS := {
	"theme": "dark",            ## dark | light
	"ui_scale": 0.0,            ## 0 = automatic from screen DPI
	"show_grid": true,
	"show_shadows": true,
	"show_labels": false,
	"show_occupancy": false,
	"show_annotations": true,
	"edge_pan": false,          ## the view scrolls with the pointer at the edge of the farm view
	"autosave_minutes": 2,
	"map_id": "hayday_farm",
	"favorites": [],
	"favorite_folders": [],     ## [{id, name, items}] — FavoriteFolders; starred items in none = Unsorted
	"fav_folders_open": false,  ## Favourites tab: your folders' chips shown (else only All, Unsorted and the open one)
	"recent_items": [],
	"recent_layouts": [],
	"last_layout": "",
	"onboarding_done": false,
	"left_panel": true,         ## catalogue expanded (false = collapsed to its category rail)
	"right_panel": true,        ## inspector shown (when it doesn't auto-hide)
	"catalog_width": 0.0,       ## remembered panel widths in logical px (0 = automatic)
	"inspector_width": 0.0,
	"inspector_auto_hide": true, ## the inspector only appears when something needs it
	"smooth_zoom": true,
	"wheel_zoom_factor": 1.15,  ## zoom per mouse-wheel notch
	"drag_snap_valid": false,   ## dragged objects jump to the nearest free spot
	## Select tool, drag on empty ground: "tiles" = the ground tiles the drag covers
	## (objects standing on them are selected), "marquee" = the old screen rectangle.
	"select_style": "tiles",
	"catalog_icon_size": 76,
	"catalog_sort": "relevance",
	"show_unplaceable": false,
	## Farm level given to new layouts (profile.level). Realistic mode treats the
	## layout as "my farm at this level"; Creative mode is the full sandbox.
	"default_farm_level": 1,
	## "off" | "reduced" | "full", or "auto" = from the OS reduce-motion preference.
	"ambient_animation": "auto",
	## Planning (docs/PLANNING.md): budget widget on the canvas and the Plan panel.
	"budget_visible": true,
	"budget_corner": "bl",      ## bl | br | tl | tr
	"budget_collapsed": false,  ## one line only
	"budget_expanded": false,   ## breakdown card open
	"budget_mode": "to_buy",    ## design | to_buy | remaining
	"budget_scope": "auto",     ## auto (selection → area → phase → farm) | farm
	"plan_tab": "budget",       ## last Plan panel tab
	"plan_width": 0.0,          ## Plan panel width in logical px (0 = automatic)
	"plan_show_areas": true,    ## planning layers on the canvas
	"plan_show_progress": true,
	"plan_show_heatmap": false,
	"plan_show_guide": true,
	## Object layers by category (ObjectLayers): {group: "dim" | "hide"}; {} = all shown.
	"object_layers": {},
	"minimap_visible": true,    ## overview map in a canvas corner (only where the canvas has room)
	"minimap_collapsed": false,
}
## Stored values of "ambient_animation", in the order the settings dialog lists them.
const AMBIENT_CHOICES := ["off", "reduced", "full"]

var values: Dictionary = {}
var _path := PATH


func _init(path: String = PATH) -> void:
	_path = path
	values = DEFAULTS.duplicate(true)


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(_path) != OK:
		return
	for k in DEFAULTS:
		if cf.has_section_key("app", k):
			var v: Variant = cf.get_value("app", k)
			if typeof(v) == typeof(DEFAULTS[k]) or (DEFAULTS[k] is float and v is int):
				values[k] = v
	values["default_farm_level"] = clampi(int(values["default_farm_level"]), LEVEL_MIN, LEVEL_MAX)
	values["favorite_folders"] = FavoriteFolders.normalize(values["favorites"], values["favorite_folders"])


func save_settings() -> void:
	var cf := ConfigFile.new()
	for k in values:
		cf.set_value("app", k, values[k])
	var tmp := _path + ".tmp"
	if cf.save(tmp) == OK:
		if FileAccess.file_exists(_path):
			DirAccess.remove_absolute(_path)
		DirAccess.rename_absolute(tmp, _path)


func get_v(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func set_v(key: String, v: Variant, persist: bool = true) -> void:
	if values.get(key) == v:
		return
	values[key] = v
	if persist:
		save_settings()
	changed.emit(key)


static func os_reduce_motion() -> int:
	## The OS "reduce motion" preference: 1 on, 0 off, -1 unknown.
	if DisplayServer.has_method("accessibility_should_reduce_animation"):
		return int(DisplayServer.call("accessibility_should_reduce_animation"))
	return -1


static func ambient_default(reduce_motion: int) -> String:
	return "reduced" if reduce_motion == 1 else "full"


func ambient_animation() -> String:
	## The effective choice: "off" | "reduced" | "full".
	var v := str(get_v("ambient_animation"))
	return v if v in AMBIENT_CHOICES else ambient_default(os_reduce_motion())


func toggle_favorite(item_id: String) -> bool:
	var f: Array = values["favorites"]
	var on := not item_id in f
	if on:
		f.append(item_id)
	else:
		FavoriteFolders.unstar(f, values["favorite_folders"], item_id)
	save_settings()
	changed.emit("favorites")
	return on


# --- favourite folders (FavoriteFolders) -----------------------------------------

func fav_folders() -> Array:
	return values["favorite_folders"]


func favorite_folder_of(item_id: String) -> String:
	return FavoriteFolders.folder_of(values["favorite_folders"], item_id)


func favorites_in(view: String) -> Array:
	return FavoriteFolders.items_in(values["favorites"], values["favorite_folders"], view)


func set_favorite_folder(item_id: String, folder_id: String) -> bool:
	## Stars the item and files it ("" / FavoriteFolders.UNSORTED = no folder).
	var ok := FavoriteFolders.set_folder(values["favorites"], values["favorite_folders"], item_id, folder_id)
	if ok:
		_favorites_changed()
	return ok


func unstar(item_id: String) -> void:
	FavoriteFolders.unstar(values["favorites"], values["favorite_folders"], item_id)
	_favorites_changed()


func add_fav_folder(name: String) -> String:
	var id := FavoriteFolders.add_folder(values["favorite_folders"], name)
	_favorites_changed()
	return id


func rename_fav_folder(folder_id: String, name: String) -> void:
	if FavoriteFolders.rename_folder(values["favorite_folders"], folder_id, name):
		_favorites_changed()


func delete_fav_folder(folder_id: String) -> void:
	if FavoriteFolders.delete_folder(values["favorite_folders"], folder_id):
		_favorites_changed()


func move_fav_folder(folder_id: String, delta: int) -> void:
	if FavoriteFolders.move_folder(values["favorite_folders"], folder_id, delta):
		_favorites_changed()


func _favorites_changed() -> void:
	save_settings()
	changed.emit("favorites")


func push_recent(key: String, value: String, limit: int = 24) -> void:
	var r: Array = values[key]
	r.erase(value)
	r.push_front(value)
	while r.size() > limit:
		r.pop_back()
	values[key] = r
	save_settings()
	changed.emit(key)
