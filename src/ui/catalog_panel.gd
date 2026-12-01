class_name CatalogPanel
extends PanelContainer
## Searchable, filterable item catalogue: a category rail on the left, the
## thumbnail grid with footprint / level / source badges on the right.
## Realistic mode = "my farm at level N": only items unlocked at that level are
## listed (unknown unlock levels stay visible, marked "?"); "Show locked"
## adds the rest greyed out, and they can't become the brush. Creative mode is
## the full sandbox: everything is listed and placeable.
## Collapsed (main.gd), only the rail is shown; picking a category expands it.

signal item_chosen(id: String)
signal open_assets(id: String)      ## open the Asset Manager on this item
signal farm_level_requested(level: int)   ## "Set level to N" on a locked item
signal mode_requested(mode: String)       ## "Creative" on a locked item
signal expand_requested(expand: bool)     ## rail button / collapse button

## Rail: one 36 px button column; the grid keeps at least this tile width.
const RAIL_W := 40.0
const TILE_MIN := 76.0
const TILE_MAX := 104.0
## Room between the tiles and the list's scroll bar, and how far the bar sits out in
## the panel's padding: a click on the right edge of a tile must not hit the bar.
const SCROLL_GAP := 10.0
const SCROLL_OUT := 8.0
const SCROLL_W := 12          ## the list's scroll bar width (was the theme's thin 6–8 px)
const SWATCH := 18            ## colour swatch diameter (largest)
const SWATCH_MIN := 12        ## smallest diameter before the swatches wrap onto a second row
const SWATCH_GAP := 4
const NAME_LINES := 2

var _search: LineEdit
var _list: ItemList
var _rail: VBoxContainer
var _rail_scroll: ScrollContainer
var _main: VBoxContainer
var _collapse_btn: Button
var _count: Label
var _scope_label: Label
var _detail: VBoxContainer
var _detail_card: PanelContainer
var _sort_btn: MenuButton
var _filter_btn: MenuButton
var _scope := "all"            ## all | favorites | recent
var _category := ""
var _sort := "relevance"
var _filters := {"trusted_only": false, "placeable_only": true, "with_art": false}
var _show_locked := false      ## Realistic: also list items above the farm level (greyed)
var _level_ctx := ""           ## "<mode>:<level>" the list was built for
var _level_box: VBoxContainer
var _level_icon: TextureRect
var _level_text: Label
var _locked_btn: Button
var _unknown_text: Label
var _ids: Array[String] = []
var _icon_queue: Array = []
var _debounce: Timer
var _rail_btns: Dictionary = {}    ## "scope:<id>" / "cat:<id>" -> Button
var _selected_id := ""
var _collapsed := false
var _col_w := 0                    ## current tile width (names are wrapped to it)
var _cols := 1                     ## current number of tile columns
var _wrap_cache: Dictionary = {}   ## name -> wrapped text at _col_w
var _states: Array[String] = []    ## per row: RealisticAnalyzer level state
var _favs: Dictionary = {}
var _color := ""                       ## colour swatch filter ("" = any colour)
var _swatches: HFlowContainer
var _fav_view := FavoriteFolders.ALL   ## favourites scope: all, unsorted or one folder id
var _fav_bar: HFlowContainer           ## folder chips above the grid (favourites scope only)
## Where dialogs open (main.gd sets its modal layer; the panel itself when unset).
var modal_parent: Control
var _empty: Label                  ## "No items match …" over the empty grid
var _detail_is_hint := true        ## the detail card shows only the placing hint
## Height of the badge row above each thumbnail (_draw_icon draws the thumbnail below it).
const BADGE_ROW_H := 18.0
var _chip_boxes: Dictionary = {}   ## Color -> StyleBoxFlat for the tile badges
## Copies of each item in the open design, for the price of the next copy on the
## tiles (rebuilt when the layout's history moves on).
var _counts: Dictionary = {}
var _counts_key := ""
var show_prices := true


func _ready() -> void:
	theme_type_variation = "FloatingPanel"
	var row := UI.hbox(8)
	add_child(row)
	_build_rail(row)
	_main = UI.vbox(8)
	_main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_main)
	var v := _main
	var head := UI.hbox(6)
	head.add_child(UI.icon_rect("package-open", 20, UiTheme.c("accent")))
	var title := UI.label("Catalogue", "Heading")
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_count = UI.label("", "Faint")
	head.add_child(_count)
	var am := UI.icon_button("image", "Asset manager — art, anchors, review (Ctrl+Shift+A)", "Ghost", 18)
	am.pressed.connect(func(): open_assets.emit(_selected_id))
	head.add_child(am)
	v.add_child(head)
	_search = LineEdit.new()
	_search.placeholder_text = "Search: name, kind, colour…  (Ctrl+F)"
	_search.tooltip_text = "Search 1,900+ items by name, what they are (bench, light, water, tree…), season or event (christmas, halloween…) or colour (yellow, pink…); several words narrow it down (Ctrl+F)"
	_search.right_icon = Icons.get_icon("search", 18)
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _debounce.start())
	_search.gui_input.connect(_on_search_input)
	v.add_child(_search)
	_build_swatches(v)
	var bar := UI.hbox(4)
	_scope_label = UI.label("All items", "Dim")
	_scope_label.clip_text = true
	_scope_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_scope_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_scope_label)
	_sort_btn = MenuButton.new()
	_sort_btn.icon = Icons.get_icon("arrow-up-down", 18)
	_sort_btn.tooltip_text = "Sort"
	_sort_btn.flat = true
	var sp := _sort_btn.get_popup()
	for i in [["Best match", "relevance"], ["Name", "name"], ["Unlock level", "level"], ["Size (largest first)", "size"]]:
		sp.add_radio_check_item(i[0])
		sp.set_item_metadata(sp.item_count - 1, i[1])
	sp.index_pressed.connect(func(idx):
		_sort = sp.get_item_metadata(idx)
		for k in sp.item_count:
			sp.set_item_checked(k, k == idx)
		App.settings.set_v("catalog_sort", _sort)
		refresh())
	bar.add_child(_sort_btn)
	_filter_btn = MenuButton.new()
	_filter_btn.icon = Icons.get_icon("sparkles", 18)
	_filter_btn.tooltip_text = "Filters"
	_filter_btn.flat = true
	var fp := _filter_btn.get_popup()
	fp.hide_on_checkable_item_selection = false
	for f in [["Only verified/community sizes", "trusted_only"],
			["Hide reference-only items", "placeable_only"], ["Only items with their own art", "with_art"]]:
		fp.add_check_item(f[0])
		fp.set_item_metadata(fp.item_count - 1, f[1])
		fp.set_item_checked(fp.item_count - 1, _filters[f[1]])
	fp.index_pressed.connect(func(idx):
		var key: String = fp.get_item_metadata(idx)
		_filters[key] = not _filters[key]
		fp.set_item_checked(idx, _filters[key])
		refresh())
	bar.add_child(_filter_btn)
	v.add_child(bar)
	_build_level_strip(v)
	_list = ItemList.new()
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.same_column_width = true
	_list.fixed_column_width = 88
	_list.fixed_icon_size = Vector2i(72, 60)
	_list.max_text_lines = NAME_LINES
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.clip_contents = true
	_list.item_selected.connect(_on_selected)
	_list.item_clicked.connect(_on_clicked)
	_list.focus_mode = Control.FOCUS_CLICK
	# No type-to-jump: with the list focused, R (rotate) used to pick the next item whose
	# name starts with "R" instead of rotating the one being placed.
	_list.allow_search = false
	_list.allow_rmb_select = true
	_list.draw.connect(_draw_badges)
	_list.resized.connect(_on_list_resized)
	_list.set_drag_forwarding(_fav_drag_data, Callable(), Callable())
	_list.gui_input.connect(_on_list_gui_input)
	_style_list_scroll_bar()
	_fav_bar = HFlowContainer.new()
	_fav_bar.add_theme_constant_override("h_separation", 4)
	_fav_bar.add_theme_constant_override("v_separation", 4)
	_fav_bar.visible = false
	v.add_child(_fav_bar)
	# The list reaches into the panel's right padding, so the scroll bar sits at the
	# panel's edge, away from the tiles.
	var list_box := MarginContainer.new()
	list_box.add_theme_constant_override("margin_right", -int(SCROLL_OUT))
	list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_box.add_child(_list)
	v.add_child(list_box)
	_empty = UI.label("", "Dim", true)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_empty.offset_left = 12
	_empty.offset_right = -12
	_empty.offset_top = 24
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(_empty)
	_detail_card = UI.card()
	_detail = UI.vbox(4)
	_detail_card.add_child(_detail)
	v.add_child(_detail_card)
	_debounce = Timer.new()
	_debounce.one_shot = true
	_debounce.wait_time = 0.12
	_debounce.timeout.connect(refresh)
	add_child(_debounce)
	_sort = str(App.settings.get_v("catalog_sort"))
	App.settings.changed.connect(func(k):
		if k == "favorites":
			if _scope == "favorites":
				refresh()
			else:
				_favs_changed())
	_sync_rail()
	refresh()
	_show_detail("")


func focus_search() -> void:
	if _collapsed:
		expand_requested.emit(true)
	_search.grab_focus()
	_search.select_all()


func _on_search_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		_search.release_focus()
		accept_event()
	elif e is InputEventKey and e.pressed and e.keycode == KEY_ENTER and _list.item_count > 0:
		_list.select(0)
		_on_selected(0)
		_search.release_focus()


# ---------------------------------------------------------------------------
# Category rail + collapsed state
# ---------------------------------------------------------------------------

func _build_rail(parent: Container) -> void:
	var col := UI.vbox(6)
	col.custom_minimum_size.x = RAIL_W
	parent.add_child(col)
	_collapse_btn = UI.icon_button("panel-left", "Collapse the catalogue to this rail ([)", "Rail", 18)
	_collapse_btn.custom_minimum_size = Vector2(RAIL_W, 34)
	_collapse_btn.pressed.connect(func(): expand_requested.emit(_collapsed))
	col.add_child(_collapse_btn)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 2)
	col.add_child(sep)
	_rail_scroll = ScrollContainer.new()
	_rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_rail_scroll)
	_rail = UI.vbox(3)
	_rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_scroll.add_child(_rail)
	_rail_button("scope:all", "layout-grid", "All items")
	_rail_button("scope:favorites", "star", "Favourites (right-click an item to star it)")
	_rail_button("scope:recent", "clock", "Recently placed")
	var sep2 := HSeparator.new()
	sep2.add_theme_constant_override("separation", 6)
	_rail.add_child(sep2)
	for cat in App.db.categories:
		var n := 0
		for it: ItemDef in App.db.ordered:
			if it.category == cat["id"]:
				n += 1
		if n == 0:
			continue
		_rail_button("cat:" + str(cat["id"]), str(cat["icon"]), "%s (%s)" % [cat["name"], UI.fmt_int(n)])
	_sync_rail()


func _rail_button(key: String, icon: String, tip: String) -> void:
	var b := UI.icon_button(icon, tip, "Rail", 18)
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(RAIL_W, 34)
	b.pressed.connect(_on_rail.bind(key))
	_rail_btns[key] = b
	_rail.add_child(b)


func _on_rail(key: String) -> void:
	var kind := key.get_slice(":", 0)
	var id := key.get_slice(":", 1)
	if kind == "scope":
		_scope = id
		_category = ""
	else:
		# A category tab shows that whole category: it leaves Favourites / Recent
		# (narrowing them read as a mislabelled tab, "Favourites · Structures").
		_category = "" if _category == id and _scope == "all" and not _collapsed else id
		_scope = "all"
	_sync_rail()
	refresh()
	if _collapsed:
		expand_requested.emit(true)


func _sync_rail() -> void:
	for k: String in _rail_btns:
		var on := false
		if k.begins_with("scope:"):
			# "All" lights up only while no category narrows it.
			on = k == "scope:" + _scope and not (_scope == "all" and not _category.is_empty())
		else:
			on = k == "cat:" + _category
		(_rail_btns[k] as Button).set_pressed_no_signal(on)
	if _scope_label:
		var txt: String = {"all": "All items", "favorites": "Favourites", "recent": "Recent"}.get(_scope, "All items")
		if not _category.is_empty():
			var cname := str(App.db.category(_category)["name"])
			txt = cname if _scope == "all" else "%s · %s" % [txt, cname]
		_scope_label.text = txt
		_scope_label.tooltip_text = txt


func set_collapsed(on: bool) -> void:
	## Collapsed: only the rail (main.gd sizes the panel to rail_width()).
	if on == _collapsed and _main.visible != on:
		return
	_collapsed = on
	_main.visible = not on
	_collapse_btn.icon = Icons.get_icon("panel-left", 18)
	_collapse_btn.tooltip_text = "Expand the catalogue ([)" if on else "Collapse the catalogue to this rail ([)"
	_collapse_btn.set_pressed_no_signal(false)
	if not on:
		_fit_columns.call_deferred()


func is_collapsed() -> bool:
	return _collapsed


func rail_width() -> float:
	## Panel width when collapsed: the rail plus the panel's own padding.
	var sb := get_theme_stylebox("panel")
	var pad := sb.get_minimum_size().x if sb else 24.0
	return RAIL_W + pad


# ---------------------------------------------------------------------------
# Level strip
# ---------------------------------------------------------------------------

func _build_level_strip(parent: Container) -> void:
	## "1,169 of 1,949 available at level 60" + "Show locked" (Realistic), or
	## the sandbox note (Creative).
	_level_box = UI.vbox(4)
	var row := UI.hbox(6)
	_level_icon = UI.icon_rect("sprout", 16, UiTheme.c("accent"))
	row.add_child(_level_icon)
	_level_text = UI.label("", "Faint", true)
	_level_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_text.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_level_text)
	_level_box.add_child(row)
	# Wraps instead of widening the panel on narrow catalogues.
	var row2 := HFlowContainer.new()
	row2.add_theme_constant_override("h_separation", 8)
	row2.add_theme_constant_override("v_separation", 4)
	_locked_btn = UI.button("Show locked", "lock", "Also list items your farm level hasn't unlocked yet (greyed; they can't be placed in Realistic mode)", "Chip")
	_locked_btn.toggle_mode = true
	_locked_btn.button_pressed = _show_locked
	_locked_btn.toggled.connect(func(on: bool):
		_show_locked = on
		refresh())
	row2.add_child(_locked_btn)
	_unknown_text = UI.label("", "Faint")
	_unknown_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_unknown_text.mouse_filter = Control.MOUSE_FILTER_STOP
	_unknown_text.tooltip_text = "Items whose unlock level isn't known stay visible, marked “?”. They are never guessed — check them in the game."
	row2.add_child(_unknown_text)
	_level_box.add_child(row2)
	parent.add_child(_level_box)


func _mode() -> String:
	return App.session.layout.mode if App.session else FarmLayout.MODE_CREATIVE


func _level() -> int:
	return RealisticAnalyzer.farm_level(App.session.layout) if App.session else 1


func _realistic() -> bool:
	return _mode() == FarmLayout.MODE_REALISTIC


func on_level_context_changed() -> void:
	## Mode or farm level changed (also on undo/redo): rebuild the list when the
	## level view differs, and drop a brush that the new level can't place.
	var key := "%s:%d" % [_mode(), _level()]
	if key != _level_ctx:
		refresh()
		_show_detail(_selected_id)
	_drop_locked_brush()


func _drop_locked_brush() -> void:
	var s := App.session
	if s == null or s.active_item.is_empty():
		return
	var why := RealisticAnalyzer.item_level_block(s.db.get_item(s.active_item), s.layout.mode, _level())
	if why.is_empty():
		return
	var keep := _selected_id
	_disarm(s)
	_reselect(keep)
	App.toast(why, "warn")


func _disarm(s: EditorSession) -> void:
	## Drop the brush (and the place tool's ghost) without touching the layout.
	if s == null:
		return
	if not s.active_item.is_empty():
		s.set_active_item("")
	if s.tool == "place":
		s.set_tool("select")


func _reselect(id: String) -> void:
	## Keep showing an item in the list/detail without arming the brush.
	_selected_id = id
	for i in _ids.size():
		if _ids[i] == id and not id.is_empty():
			_list.select(i)
	_show_detail(id)


# ---------------------------------------------------------------------------
# List
# ---------------------------------------------------------------------------

func refresh() -> void:
	var filters := {}
	if not _category.is_empty():
		filters["category"] = _category
	if _filters["trusted_only"]:
		filters["status"] = "trusted"
	if not _color.is_empty():
		filters["color"] = _color
	if _scope == "favorites":
		if _fav_view != FavoriteFolders.ALL and _fav_view != FavoriteFolders.UNSORTED \
				and FavoriteFolders.index_of(App.settings.fav_folders(), _fav_view) < 0:
			_fav_view = FavoriteFolders.ALL   # the folder was deleted
		var d := {}
		for f in App.settings.favorites_in(_fav_view):
			d[f] = true
		filters["ids"] = d
	elif _scope == "recent":
		var d2 := {}
		for f in App.settings.get_v("recent_items"):
			d2[f] = true
		filters["ids"] = d2
	_rebuild_fav_bar()
	var results := App.db.search(_search.text, filters, _sort)
	if _scope == "favorites" and _fav_view != FavoriteFolders.ALL and _search.text.is_empty() and _sort == "relevance":
		var forder: Array = App.settings.favorites_in(_fav_view)   # a folder keeps the user's order
		results.sort_custom(func(a, b): return forder.find(a.id) < forder.find(b.id))
	if _scope == "recent" and _search.text.is_empty():
		var order: Array = App.settings.get_v("recent_items")
		results.sort_custom(func(a, b): return order.find(a.id) < order.find(b.id))
	_list.clear()
	_ids.clear()
	_states.clear()
	_icon_queue.clear()
	var matching: Array[ItemDef] = []
	for it: ItemDef in results:
		if _filters["placeable_only"] and not it.placeable:
			continue
		if _filters["with_art"] and not App.assets.has_art(it.art_key):
			continue
		matching.append(it)
	var mode := _mode()
	var level := _level()
	_level_ctx = "%s:%d" % [mode, level]
	var lf := RealisticAnalyzer.filter_by_level(matching, mode, level, _show_locked)
	_favs.clear()
	for f in App.settings.get_v("favorites"):
		_favs[f] = true
	if _col_w <= 0:
		_col_w = _list.fixed_column_width
	for it: ItemDef in lf["items"]:
		var st := RealisticAnalyzer.mode_level_state(it, mode, level)
		var idx := _list.add_item(_wrapped(it.name), null)
		_list.set_item_tooltip(idx, _tooltip(it, st))
		if not it.placeable or st == RealisticAnalyzer.ABOVE_LEVEL:
			_list.set_item_custom_fg_color(idx, UiTheme.c("text_faint"))
		# The ItemList keeps the icon for its layout but doesn't show it: _draw_badges draws
		# it below the badge row, so the badges never cover a thumbnail's top corners.
		_list.set_item_icon_modulate(idx, Color(1, 1, 1, 0))
		_ids.append(it.id)
		_states.append(st)
		_icon_queue.append(idx)
		if it.id == _selected_id:
			_list.select(idx)
	var total := App.db.count()
	_count.text = UI.fmt_int(_ids.size()) if _ids.size() != total else UI.fmt_int(total)
	_count.tooltip_text = "%s of %s items shown" % [UI.fmt_int(_ids.size()), UI.fmt_int(total)]
	_count.mouse_filter = Control.MOUSE_FILTER_STOP
	_update_level_strip(lf, mode, level)
	_empty.visible = _ids.is_empty()
	if _ids.is_empty():
		var fav_msg := "No favourites yet — right-click an item (or use ☆ Favourite in the inspector) to star it."
		if _fav_view != FavoriteFolders.ALL and not (App.settings.get_v("favorites") as Array).is_empty():
			fav_msg = "This folder is empty — drag a tile onto its chip, or right-click a tile › Move to folder."
		if not _color.is_empty() and App.colors != null and App.colors.running:
			fav_msg = "Measuring colours from the art… one moment."
		var msg := fav_msg if _scope == "favorites" else ("Nothing placed recently." if _scope == "recent" else "No items match “%s”." % _search.text)
		if mode == FarmLayout.MODE_REALISTIC and not _show_locked and int(lf["locked"]) > 0:
			msg = "Nothing here is unlocked at level %d yet — %s locked item%s hidden. Use “Show locked” to see them." % [level, UI.fmt_int(lf["locked"]), "" if int(lf["locked"]) == 1 else "s"]
		_empty.text = msg
	_list.queue_redraw()


func _on_list_resized() -> void:
	_fit_columns()
	# A selection scrolled into view before the grid shrank (detail card, the
	# level note wrapping at larger UI scales) would end up half hidden.
	if _list.is_anything_selected():
		_list.ensure_current_is_visible()


func _fit_columns() -> void:
	## Tiles fill the list's width exactly (2+ columns); names are re-wrapped to
	## the new tile width, so they never break inside a word.
	if _list == null or _list.size.x <= 0.0:
		return
	# ItemList wraps a row once (column width + h_separation) * n exceeds its
	# width minus the panel margins and the scroll bar. SCROLL_GAP stays free in
	# front of the bar (a click there still picks the last column's tile).
	var sb := _list.get_theme_stylebox("panel")
	var hsep := float(_list.get_theme_constant("h_separation"))
	var fit := _list.size.x - (sb.get_minimum_size().x if sb else 4.0) - _list.get_v_scroll_bar().get_combined_minimum_size().x - 1.0 - SCROLL_GAP
	var cols := maxi(1, int(floor(fit / (TILE_MIN + hsep))))
	_cols = cols
	var w := int(floor(fit / cols - hsep))
	w = clampi(w, int(TILE_MIN) - 16, int(TILE_MAX))
	if w == _col_w and _list.fixed_column_width == w:
		return
	_col_w = w
	_wrap_cache.clear()
	_list.fixed_column_width = w
	_list.fixed_icon_size = Vector2i(w - 16, int((w - 16) * 0.84))
	for i in _ids.size():
		if not _ids[i].is_empty():
			var it := App.db.get_item(_ids[i])
			if it:
				_list.set_item_text(i, _wrapped(it.name))


func _style_list_scroll_bar() -> void:
	## A wider scroll bar with a visible track (the theme's thin bar was easy to miss
	## and to hit by accident). Neutral greys: readable in the dark and light themes.
	var bar := _list.get_v_scroll_bar()
	var p := SCROLL_W / 2.0
	var pad := Vector4(p, p, p, p)
	var track := UiTheme.box(Color(0.5, 0.5, 0.5, 0.14), 999, Color.TRANSPARENT, 0, pad)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)
	bar.add_theme_stylebox_override("grabber", UiTheme.box(Color(0.62, 0.62, 0.62, 0.55), 999, Color.TRANSPARENT, 0, pad))
	bar.add_theme_stylebox_override("grabber_highlight", UiTheme.box(Color(0.72, 0.72, 0.72, 0.8), 999, Color.TRANSPARENT, 0, pad))
	bar.add_theme_stylebox_override("grabber_pressed", UiTheme.box(UiTheme.c("accent"), 999, Color.TRANSPARENT, 0, pad))


func tiles_right() -> float:
	## Right edge (list coordinates) of the last column's tile box, as drawn: the first
	## row's item rects plus half the column gap (the hover / selection box).
	var hsep := float(_list.get_theme_constant("h_separation"))
	var right := 0.0
	for i in mini(_list.item_count, _cols + 1):
		right = maxf(right, _list.get_item_rect(i, false).end.x)
	return right + hsep * 0.5 if right > 0.0 else _list.size.x


func _on_list_gui_input(e: InputEvent) -> void:
	## Right of the last column's tiles (the gap before the scroll bar) is no tile, but
	## ItemList counts it as the last column: a click there picked an item and the hover
	## lit it up. Pointer input there is dropped (the wheel still scrolls).
	if not e is InputEventMouse or (e as InputEventMouse).position.x <= tiles_right():
		return
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP,
			MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		return
	if e is InputEventMouseMotion:
		# The list still sees the move (and so un-hovers its tiles), but off every tile.
		(e as InputEventMouseMotion).position.x = -1000.0
		return
	_list.accept_event()


func _wrapped(text: String) -> String:
	if _wrap_cache.has(text):
		return _wrap_cache[text]
	var out := _wrap_text(text, float(_col_w) - 10.0, NAME_LINES)
	_wrap_cache[text] = out
	return out


func _wrap_text(text: String, width: float, max_lines: int) -> String:
	## Word wrap with explicit line breaks: ItemList would otherwise break inside
	## words ("Döner Kebab Sta|nd"). A word wider than the tile is shortened
	## with an ellipsis instead of split; extra lines end in an ellipsis.
	var font := _list.get_theme_font("font")
	var fs := _list.get_theme_font_size("font_size")
	var lines := PackedStringArray()
	var cur := ""
	for word in text.split(" ", false):
		var cand := word if cur.is_empty() else cur + " " + word
		if cur.is_empty() or font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
			cur = cand
		else:
			lines.append(cur)
			cur = word
	if not cur.is_empty():
		lines.append(cur)
	if lines.size() > max_lines:
		var rest := " ".join(lines.slice(max_lines - 1))
		lines = lines.slice(0, max_lines - 1)
		lines.append(_ellipsize(rest, width, font, fs, true))
	for i in lines.size():
		if font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
			lines[i] = _ellipsize(lines[i], width, font, fs, false)
	return "\n".join(lines)


static func _ellipsize(s: String, width: float, font: Font, fs: int, force: bool) -> String:
	var t := s
	if not force and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
		return t
	while t.length() > 1 and font.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "…"


func _draw_badges() -> void:
	## Footprint (top left), unlock level (top right), size-source dot and
	## favourite star on every visible tile, drawn over the ItemList.
	if _ids.is_empty() or _ids[0].is_empty():
		return
	var font: Font = UiTheme.font_bold if UiTheme.font_bold else _list.get_theme_font("font")
	var fs := 11
	var vis := Rect2(Vector2.ZERO, _list.size)
	var scroll := _list.get_v_scroll_bar().value
	var real := _realistic()
	var star := Icons.get_icon("star", 12)
	for i in _ids.size():
		var r := _list.get_item_rect(i, false)
		r.position.y -= scroll
		if not vis.intersects(r) or _ids[i].is_empty():
			continue
		var it := App.db.get_item(_ids[i])
		if it == null:
			continue
		var dim := 0.45 if _states[i] == RealisticAnalyzer.ABOVE_LEVEL else 1.0
		_draw_icon(i, r, 0.4 if _states[i] == RealisticAnalyzer.ABOVE_LEVEL else 1.0)
		var tl := r.position + Vector2(3, 3)
		var fw := _chip(font, fs, tl, "%d×%d" % [it.footprint.x, it.footprint.y], Color(0, 0, 0, 0.55 * dim), Color(1, 1, 1, 0.95 * dim), false)
		var lv := ""
		var lcol := Color(0, 0, 0, 0.55 * dim)
		if it.unlock_level > 0:
			lv = "Lv%d" % it.unlock_level
		elif real:
			lv = "Lv?"
		if real and _states[i] == RealisticAnalyzer.ABOVE_LEVEL:
			lcol = Color(UiTheme.c("danger"), 0.85)
		elif real and _states[i] == RealisticAnalyzer.LEVEL_UNKNOWN:
			lcol = Color(UiTheme.c("warn"), 0.85)
		var lw := 0.0
		if not lv.is_empty():
			lw = _chip(font, fs, Vector2(r.end.x - 3, r.position.y + 3), lv, lcol, Color(1, 1, 1, 0.95), true)
		# Size source: a dot coloured like the footprint badge in the details, right of that badge.
		var dot := Vector2(tl.x + fw + 6.0, tl.y + 7.5)
		_list.draw_circle(dot, 4.5, Color(0, 0, 0, 0.5 * dim))
		_list.draw_circle(dot, 3.2, Color(UI.status_color(it.footprint_status), dim))
		if _favs.has(it.id) and star:
			_list.draw_texture_rect(star, Rect2(Vector2(r.end.x - 3.0 - lw - 15.0, r.position.y + 4), Vector2(13, 13)), false, UiTheme.c("warn"))
		if show_prices:
			_draw_price(i, it, r, font, dim)


func _design_counts() -> Dictionary:
	var s := App.session
	if s == null:
		return {}
	var key := "%d/%d" % [s.get_instance_id(), s.stack.version]
	if key != _counts_key:
		_counts_key = key
		_counts = s.layout.item_counts(true)
	return _counts


func redraw_prices() -> void:
	## The design changed: next-copy prices on the tiles may have moved.
	if _list:
		_list.queue_redraw()


func price_tag(item_id: String) -> Dictionary:
	## The next copy's price in the open design (PlanScope.next_copy_tag).
	return PlanScope.next_copy_tag(App.prices, item_id, int(_design_counts().get(item_id, 0)))


func _draw_price(i: int, it: ItemDef, r: Rect2, font: Font, dim: float) -> void:
	## Bottom-left of the thumbnail: the next copy's price (first currency, "+" when
	## it costs more than one), "Not sold" or "?" — the full price is in the details.
	var tag := price_tag(it.id)
	var box := icon_rect(r)
	var fs := 11
	var h := font.get_height(fs) + 2.0
	var at := Vector2(r.position.x + 3.0, box.end.y - h - 1.0)
	match str(tag["state"]):
		"price":
			var cost: Dictionary = tag["cost"]
			var ids := Currency.sorted_ids(cost.keys())
			var cur: String = ids[0]
			var txt := PlanScope.abbreviate(int(cost[cur])) + ("+" if ids.size() > 1 else "") + ("↑" if bool(tag["rising"]) else "")
			var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 8.0 + h
			if not _chip_boxes.has("price"):
				_chip_boxes["price"] = UiTheme.box(Color(0, 0, 0, 0.62), 6, Color.TRANSPARENT, 0, Vector4.ZERO)
			_list.draw_style_box(_chip_boxes["price"], Rect2(at, Vector2(w, h)))
			BudgetWidget.Glyph.paint(_list, cur, Rect2(at + Vector2(3, 2), Vector2(h - 4.0, h - 4.0)))
			_list.draw_string(font, at + Vector2(h + 1.0, 1.0 + font.get_ascent(fs)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.97 * dim))
		"free":
			_chip(font, fs, at, "Free", Color(0, 0, 0, 0.55 * dim), Color(1, 1, 1, 0.95 * dim), false)
		"not_sold":
			_chip(font, fs, at, "Not sold", Color(0, 0, 0, 0.32 * dim), Color(1, 1, 1, 0.62 * dim), false)
		_:
			_chip(font, fs, at, "? price", Color(0, 0, 0, 0.45 * dim), Color(1, 0.85, 0.5, 0.85 * dim), false)


func icon_rect(item_rect: Rect2) -> Rect2:
	## Where a tile's thumbnail is drawn: the ItemList's icon box minus the badge row on top.
	var box := Vector2(_list.fixed_icon_size)
	var top := float(_list.get_theme_constant("icon_margin"))
	return Rect2(item_rect.position + Vector2(floorf((item_rect.size.x - box.x) * 0.5), BADGE_ROW_H),
		Vector2(box.x, maxf(8.0, box.y + top - BADGE_ROW_H)))


func _draw_icon(i: int, r: Rect2, alpha: float) -> void:
	var tex := _list.get_item_icon(i)
	if tex == null:
		return
	var box := icon_rect(r)
	var ts := tex.get_size()
	var k := minf(box.size.x / maxf(1.0, ts.x), box.size.y / maxf(1.0, ts.y))
	var sz := ts * k
	_list.draw_texture_rect(tex, Rect2(box.position + (box.size - sz) * 0.5, sz), false, Color(1, 1, 1, alpha))


func _chip(font: Font, fs: int, at: Vector2, text: String, bg: Color, fg: Color, right: bool) -> float:
	## Draws one badge; returns its width.
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 8.0
	var h := font.get_height(fs) + 2.0
	var p := at - Vector2(w, 0) if right else at
	if not _chip_boxes.has(bg):
		_chip_boxes[bg] = UiTheme.box(bg, 6, Color.TRANSPARENT, 0, Vector4.ZERO)
	_list.draw_style_box(_chip_boxes[bg], Rect2(p, Vector2(w, h)))
	_list.draw_string(font, p + Vector2(4, 1 + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)
	return w


func _favs_changed() -> void:
	_favs.clear()
	for f in App.settings.get_v("favorites"):
		_favs[f] = true
	_list.queue_redraw()


func _update_level_strip(lf: Dictionary, mode: String, level: int) -> void:
	if _level_box == null:
		return
	var real := mode == FarmLayout.MODE_REALISTIC
	_level_icon.texture = Icons.get_icon("sprout" if real else "wand-sparkles", 16)
	_locked_btn.get_parent().visible = real
	if not real:
		_level_text.text = "Sandbox — every item unlocked"
		_level_text.tooltip_text = "Creative mode places anything, whatever its unlock level. Switch to Realistic to see only what your farm has unlocked."
		return
	var unlocked: int = lf["unlocked"]
	var total: int = lf["total"]
	_level_text.text = "%s of %s available at level %d" % [UI.fmt_int(unlocked), UI.fmt_int(total), level]
	_level_text.tooltip_text = "Realistic mode: your farm is level %d (change it in the top bar). Items above it are hidden unless “Show locked” is on, and can't be placed." % level
	_locked_btn.text = "Show locked (%s)" % UI.fmt_int(lf["locked"])
	_locked_btn.set_pressed_no_signal(_show_locked)
	var unknown: int = lf["unknown"]
	_unknown_text.visible = unknown > 0
	_unknown_text.text = "%s level unknown" % UI.fmt_int(unknown)


func _process(_dt: float) -> void:
	# Progressive thumbnail loading keeps search/filter instant.
	var budget := 24
	while budget > 0 and not _icon_queue.is_empty():
		var idx: int = _icon_queue.pop_front()
		if idx < _ids.size() and not _ids[idx].is_empty():
			var it := App.db.get_item(_ids[idx])
			# Thumbnails only: never forces full-size art of large packs to load.
			var th := App.assets.get_thumbnail(it.art_key, "", UI.preview_mask(it))
			_list.set_item_icon(idx, th if th else Icons.get_icon("box", 48))
		budget -= 1


func refresh_art(art_keys: Array) -> void:
	## Re-queue thumbnails of items whose art changed (override edits).
	var ks := {}
	for k in art_keys:
		ks[str(k)] = true
	for i in _ids.size():
		if _ids[i].is_empty():
			continue
		var it := App.db.get_item(_ids[i])
		if it and ks.has(it.art_key) and not i in _icon_queue:
			_icon_queue.append(i)
	if ks.has(_art_key_of(_selected_id)):
		_show_detail(_selected_id)


func _art_key_of(id: String) -> String:
	var it := App.db.get_item(id)
	return it.art_key if it else ""


func _tooltip(it: ItemDef, state: String = RealisticAnalyzer.AVAILABLE) -> String:
	var lines := PackedStringArray([it.name, "%d×%d tiles · %s" % [it.footprint.x, it.footprint.y, UI.status_text(it.footprint_status)]])
	if it.unlock_level > 0:
		lines.append("Unlocks at level %d" % it.unlock_level)
	if _realistic():
		if state == RealisticAnalyzer.ABOVE_LEVEL:
			lines.append("Locked — your farm is level %d" % _level())
		elif state == RealisticAnalyzer.LEVEL_UNKNOWN:
			lines.append("Unlock level unknown — not checked against your level")
	if not it.placeable:
		lines.append("Reference only — fixed scenery in the game")
	if App.prices != null:
		lines.append("Price: " + PlanUiModels.price_summary(App.prices, it.id))
	if _favs.has(it.id):
		lines.append("★ Favourite")
	return "\n".join(lines)


func _on_selected(idx: int) -> void:
	if idx >= _ids.size() or _ids[idx].is_empty():
		return
	var id := _ids[idx]
	var why := RealisticAnalyzer.item_level_block(App.db.get_item(id), _mode(), _level())
	if not why.is_empty():
		# Realistic mode: a locked item can be inspected but not placed.
		_disarm(App.session)
		_reselect(id)
		App.toast(why, "warn")
		return
	_selected_id = id
	_show_detail(_selected_id)
	item_chosen.emit(_selected_id)
	# The keyboard goes back to the farm (R rotates, arrows pan), not to the list.
	_list.release_focus()


func _on_clicked(idx: int, _at: Vector2, button: int) -> void:
	if idx >= _ids.size() or _ids[idx].is_empty():
		return
	if button == MOUSE_BUTTON_LEFT:
		# A click on the tile that is already selected (after leaving place mode) picks
		# it again: the list only reports clicks that change the selection.
		var cur := _ids[idx]
		var s := App.session
		if cur == _selected_id and s != null and not (s.tool == "place" and s.active_item == cur):
			_on_selected(idx)
		return
	if button != MOUSE_BUTTON_RIGHT:
		return
	var id := _ids[idx]
	var pm := PopupMenu.new()
	var fav: bool = id in App.settings.get_v("favorites")
	pm.add_item("Remove from favourites" if fav else "Add to favourites", 0)
	var sub := folder_menu([id])
	add_child(pm)
	pm.add_child(sub)
	pm.add_submenu_node_item("Move to folder" if fav else "Add to folder", sub)
	pm.add_item("Select all placed", 1)
	pm.add_item("Show details", 2)
	pm.id_pressed.connect(_on_menu.bind(id))
	pm.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i.ZERO))
	pm.popup_hide.connect(pm.queue_free)


func _on_menu(pid: int, id: String) -> void:
	match pid:
		0:
			App.settings.toggle_favorite(id)
			if _scope == "favorites":
				refresh()
		1:
			if App.session:
				var uids: Array = []
				for o: PlacedObject in App.session.layout.objects.values():
					if o.item_id == id:
						uids.append(o.uid)
				App.session.select(uids, false, false)
		2:
			_show_detail(id)


# ---------------------------------------------------------------------------
# Colour swatches (ItemKeywords.COLORS; colours measured by App.colors)
# ---------------------------------------------------------------------------

func _build_swatches(parent: Container) -> void:
	# Circles in one row that shrink to fit the panel (18 px down to 12 px) and wrap only
	# below that (stretched, they turned into ovals; a fixed row kept the panel wide).
	_swatches = HFlowContainer.new()
	_swatches.add_theme_constant_override("h_separation", SWATCH_GAP)
	_swatches.add_theme_constant_override("v_separation", 4)
	for fam in ItemKeywords.COLORS:
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(SWATCH, SWATCH)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.tooltip_text = "Only %s items (measured from the art; click again for any colour)" % fam
		b.set_meta("color", fam)
		var col: Color = ItemKeywords.COLORS[fam]
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = col if st in ["normal", "focus"] else col.lightened(0.15)
			sb.set_corner_radius_all(SWATCH / 2)
			sb.border_color = UiTheme.c("accent") if st.contains("pressed") else Color(0, 0, 0, 0.35)
			sb.set_border_width_all(3 if st.contains("pressed") else 1)
			b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func(): set_color_filter("" if _color == fam else fam))
		_swatches.add_child(b)
	parent.add_child(_swatches)
	_swatches.resized.connect(_fit_swatches)


var swatch_size := SWATCH   ## current diameter (tests)


func _fit_swatches() -> void:
	## One row of circles as large as fits (SWATCH_MIN..SWATCH); square buttons, round corners.
	var n := _swatches.get_child_count()
	if n == 0 or _swatches.size.x <= 0.0:
		return
	var d := clampi(int(floor((_swatches.size.x - SWATCH_GAP * (n - 1)) / n)), SWATCH_MIN, SWATCH)
	if d == swatch_size and (_swatches.get_child(0) as Control).custom_minimum_size.x == d:
		return
	swatch_size = d
	for b: Button in _swatches.get_children():
		b.custom_minimum_size = Vector2(d, d)
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var sb := b.get_theme_stylebox(st) as StyleBoxFlat
			if sb:
				sb.set_corner_radius_all(int(ceil(d / 2.0)))
				sb.set_border_width_all((3 if d >= 16 else 2) if st.contains("pressed") else 1)


func set_color_filter(fam: String) -> void:
	_color = fam if ItemKeywords.COLORS.has(fam) else ""
	for b in _swatches.get_children():
		(b as Button).set_pressed_no_signal(str(b.get_meta("color")) == _color)
	refresh()


func color_filter() -> String:
	return _color


func on_colors_measured() -> void:
	## App.colors finished: results that depend on colours may change.
	if not _color.is_empty() or not _search.text.is_empty():
		refresh()


# ---------------------------------------------------------------------------
# Favourite folders (FavoriteFolders; stored in the settings)
# ---------------------------------------------------------------------------

func folder_menu(item_ids: Array) -> PopupMenu:
	## "Unsorted / <folders> / New folder…": stars `item_ids` and files them there.
	## Also used by the inspector's ☆ button and the farm's right-click menu.
	var pm := PopupMenu.new()
	var cur := App.settings.favorite_folder_of(str(item_ids[0])) if item_ids.size() == 1 else "?"
	var starred: bool = item_ids.size() == 1 and str(item_ids[0]) in App.settings.get_v("favorites")
	pm.add_radio_check_item("Unsorted", 0)
	pm.set_item_checked(0, starred and cur == "")
	var folders := App.settings.fav_folders()
	for i in folders.size():
		pm.add_radio_check_item(str(folders[i]["name"]), 1 + i)
		pm.set_item_checked(pm.item_count - 1, cur == str(folders[i]["id"]))
	pm.add_separator()
	pm.add_item("New folder…", 999)
	pm.id_pressed.connect(func(fid: int):
		if fid == 999:
			new_folder_dialog(item_ids)
		elif fid == 0:
			for it in item_ids:
				App.settings.set_favorite_folder(str(it), FavoriteFolders.UNSORTED)
		elif fid - 1 < folders.size():
			for it in item_ids:
				App.settings.set_favorite_folder(str(it), str(folders[fid - 1]["id"])))
	return pm


func new_folder_dialog(item_ids: Array = []) -> void:
	## Asks for a name; files `item_ids` in the new folder.
	Modal.prompt(modal_parent if modal_parent else self, "New favourites folder", "", func(t: String):
		var fid := App.settings.add_fav_folder(t)
		for it in item_ids:
			App.settings.set_favorite_folder(str(it), fid)
		if _scope == "favorites":
			_fav_view = fid
			refresh(), "e.g. Environment, Paths, Lights")


func set_fav_view(view: String) -> void:
	_fav_view = view
	refresh()


func fav_view() -> String:
	return _fav_view


func _rebuild_fav_bar() -> void:
	if _fav_bar == null:
		return
	_fav_bar.visible = _scope == "favorites"
	UI.clear(_fav_bar)
	if not _fav_bar.visible:
		return
	var folders := App.settings.fav_folders()
	var views := [[FavoriteFolders.ALL, "All", App.settings.favorites_in(FavoriteFolders.ALL).size()],
		[FavoriteFolders.UNSORTED, "Unsorted", App.settings.favorites_in(FavoriteFolders.UNSORTED).size()]]
	# Your folders fold away behind an arrow chip (the folder being viewed stays visible).
	var open := bool(App.settings.get_v("fav_folders_open"))
	for f in folders:
		if open or str(f["id"]) == _fav_view:
			views.append([str(f["id"]), str(f["name"]), App.settings.favorites_in(str(f["id"])).size()])
	for v in views:
		var b := Button.new()
		b.text = "%s  %d" % [v[1], v[2]]
		b.toggle_mode = true
		b.button_pressed = _fav_view == v[0]
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "Show %s" % ("every favourite" if v[0] == FavoriteFolders.ALL else ("favourites in no folder" if v[0] == FavoriteFolders.UNSORTED else "the folder “%s” — right-click to rename, move or delete; drop a tile here to file it" % v[1]))
		b.set_meta("fav_view", v[0])
		var fid: String = v[0]
		b.pressed.connect(func(): set_fav_view(fid))
		if fid != FavoriteFolders.ALL:
			b.set_drag_forwarding(Callable(), _fav_can_drop, _fav_drop.bind(fid))
		if fid != FavoriteFolders.ALL and fid != FavoriteFolders.UNSORTED:
			b.gui_input.connect(_on_folder_chip_input.bind(fid))
		_fav_bar.add_child(b)
		if v[0] == FavoriteFolders.UNSORTED and not folders.is_empty():
			_fav_bar.add_child(_folders_toggle(open, folders.size()))
	var add := UI.icon_button("plus", "New folder", "Ghost", 16)
	add.focus_mode = Control.FOCUS_NONE
	add.pressed.connect(func(): new_folder_dialog())
	_fav_bar.add_child(add)


func _folders_toggle(open: bool, n: int) -> Button:
	## The arrow chip that shows / hides your folders (remembered in the settings).
	var t := UI.button("" if open else "%d" % n, "chevron-up" if open else "chevron-down",
		"Hide your folders" if open else "Show your %d folder%s" % [n, "" if n == 1 else "s"], "Ghost")
	t.set_meta("fav_toggle", true)
	t.pressed.connect(func():
		App.settings.set_v("fav_folders_open", not open)
		_rebuild_fav_bar())
	return t


func set_folders_open(on: bool) -> void:
	App.settings.set_v("fav_folders_open", on)
	_rebuild_fav_bar()


func _on_folder_chip_input(e: InputEvent, fid: String) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT):
		return
	var folders := App.settings.fav_folders()
	var i := FavoriteFolders.index_of(folders, fid)
	if i < 0:
		return
	var pm := PopupMenu.new()
	pm.add_item("Rename…", 0)
	pm.add_item("Move left", 1)
	pm.set_item_disabled(1, i == 0)
	pm.add_item("Move right", 2)
	pm.set_item_disabled(2, i == folders.size() - 1)
	pm.add_separator()
	pm.add_item("Delete folder (items stay favourites)", 3)
	pm.id_pressed.connect(_on_folder_menu.bind(fid, str(folders[i]["name"])))
	add_child(pm)
	pm.popup_hide.connect(pm.queue_free)
	pm.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i.ZERO))


func _on_folder_menu(act: int, fid: String, fname: String) -> void:
	match act:
		0:
			Modal.prompt(modal_parent if modal_parent else self, "Rename folder", fname,
				func(t: String): App.settings.rename_fav_folder(fid, t))
		1:
			App.settings.move_fav_folder(fid, -1)
		2:
			App.settings.move_fav_folder(fid, 1)
		3:
			App.settings.delete_fav_folder(fid)


func _fav_drag_data(at: Vector2) -> Variant:
	## Dragging a tile (favourites scope): drop it on a folder chip to file it.
	if _scope != "favorites":
		return null
	var idx := _list.get_item_at_position(at, true)
	if idx < 0 or idx >= _ids.size():
		return null
	var l := UI.label(App.db.get_item(_ids[idx]).name if App.db.get_item(_ids[idx]) else _ids[idx])
	set_drag_preview(l)
	return {"fav_item": _ids[idx]}


func _fav_can_drop(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and (data as Dictionary).has("fav_item")


func _fav_drop(_at: Vector2, data: Variant, fid: String) -> void:
	if _fav_can_drop(_at, data):
		App.settings.set_favorite_folder(str(data["fav_item"]), fid)


func select_item(id: String) -> void:
	_selected_id = id
	for i in _ids.size():
		if _ids[i] == id:
			_list.select(i)
	# The detail card grows below the grid, so the grid shrinks after this; the
	# list re-scrolls on resize (_on_list_resized) to keep the whole tile in view.
	_show_detail(id)
	_list.ensure_current_is_visible()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _detail_card:
		_sync_detail_card()


func _sync_detail_card() -> void:
	## The "how to place" hint gives its room to the grid on short panels.
	_detail_card.visible = not _detail_is_hint or size.y >= 640.0


func _show_detail(id: String) -> void:
	UI.clear(_detail)
	var it := App.db.get_item(id)
	_detail_is_hint = it == null
	_sync_detail_card()
	if it == null:
		_detail.add_child(UI.label("Pick an item, then click the farm to place it. Drag to paint · Shift-drag line · Ctrl-drag fill.", "Faint", true))
		return
	var top := UI.hbox(10)
	var tex := TextureRect.new()
	var th := App.assets.get_thumbnail(it.art_key, "", UI.preview_mask(it))
	tex.texture = th if th else Icons.get_icon("box", 48)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size = Vector2(56, 48)
	top.add_child(tex)
	var info := UI.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := UI.label(it.name, "Heading", true)
	info.add_child(nm)
	var meta := PackedStringArray(["%d×%d tiles" % [it.footprint.x, it.footprint.y]])
	if it.unlock_level > 0:
		meta.append("Lv %d" % it.unlock_level)
	meta.append(PlanUiModels.price_summary(App.prices, it.id))
	info.add_child(UI.label(" · ".join(meta), "Dim", true))
	var badges := HFlowContainer.new()
	badges.add_theme_constant_override("h_separation", 4)
	badges.add_theme_constant_override("v_separation", 4)
	badges.add_child(UI.badge(UI.status_text(it.footprint_status), UI.status_color(it.footprint_status)))
	badges.add_child(UI.art_badge(App.assets.art_status(it.art_key)))
	var nv := App.assets.variants_of(it.art_key).size()
	if nv > 0:
		badges.add_child(UI.badge("%d variant%s" % [nv, "" if nv == 1 else "s"], UiTheme.c("info")))
	if it.flippable:
		badges.add_child(UI.badge("Rotatable", UiTheme.c("text_dim")))
	var st := RealisticAnalyzer.mode_level_state(it, _mode(), _level())
	if st == RealisticAnalyzer.ABOVE_LEVEL:
		badges.add_child(UI.badge("Locked · Lv %d" % it.unlock_level, UiTheme.c("danger")))
	elif st == RealisticAnalyzer.LEVEL_UNKNOWN:
		var ub := UI.badge("Level unknown", UiTheme.c("warn"))
		ub.tooltip_text = "This item's unlock level isn't known, so it isn't checked against your farm level."
		badges.add_child(ub)
	info.add_child(badges)
	top.add_child(info)
	_detail.add_child(top)
	if st == RealisticAnalyzer.ABOVE_LEVEL:
		_detail.add_child(UI.label("Unlocks at level %d — your farm is level %d, so it can't be placed in Realistic mode." % [it.unlock_level, _level()], "Dim", true))
		var acts := HFlowContainer.new()
		acts.add_theme_constant_override("h_separation", 6)
		acts.add_theme_constant_override("v_separation", 6)
		var up := UI.button("Set level to %d" % it.unlock_level, "sprout", "Raise this farm's level (undoable; placed objects don't change)", "Ghost")
		up.pressed.connect(func():
			farm_level_requested.emit(it.unlock_level)
			_arm_if_allowed(it.id))
		acts.add_child(up)
		var cr := UI.button("Creative", "wand-sparkles", "Sandbox: everything unlocked", "Ghost")
		cr.pressed.connect(func():
			mode_requested.emit(FarmLayout.MODE_CREATIVE)
			_arm_if_allowed(it.id))
		acts.add_child(cr)
		_detail.add_child(acts)


func _arm_if_allowed(id: String) -> void:
	## After "Set level" / "Creative" on a locked item: pick it up as the brush
	## once the new level or mode allows it.
	if not RealisticAnalyzer.item_level_block(App.db.get_item(id), _mode(), _level()).is_empty():
		return
	_reselect(id)
	item_chosen.emit(id)
