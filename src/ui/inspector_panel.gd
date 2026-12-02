class_name InspectorPanel
extends PanelContainer
## Right-hand inspector: Selection / Farm planning / View tabs.

signal action(name: String, arg: Variant)
## The shown tab changed (user or code): main.gd shows / auto-hides the panel.
signal tab_switched(index: int)

## Research notes of an item open in place (per item id; view state only).
var _notes_open: Dictionary = {}
var _tabs: TabBar
var _scroll: ScrollContainer
var _body: VBoxContainer
var _tab := 0
var _refresh_timer: Timer
var report: RealisticAnalyzer.Report
var view_state: Dictionary = {}      ## filled by main: reference/compare state
var renderer: ObjectRenderer         ## set by main: landmark previews


func _ready() -> void:
	theme_type_variation = "FloatingPanel"
	var v := UI.vbox(10)
	add_child(v)
	_tabs = TabBar.new()
	_tabs.add_tab("Selection", Icons.get_icon("mouse-pointer-2", 16))
	_tabs.add_tab("Farm", Icons.get_icon("clipboard-check", 16))
	_tabs.add_tab("View", Icons.get_icon("layers", 16))
	_tabs.tab_changed.connect(func(i):
		_tab = i
		rebuild()
		tab_switched.emit(i))
	_tabs.focus_mode = Control.FOCUS_NONE
	_tabs.clip_tabs = false
	v.add_child(_tabs)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_body = UI.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	_refresh_timer.wait_time = 0.2
	_refresh_timer.timeout.connect(rebuild)
	add_child(_refresh_timer)
	# The cost card follows the budget mode (Design cost / Still to buy / Remaining cost).
	var last_mode := [""]
	if App.plan_ctx:
		App.plan_ctx.view_changed.connect(func():
			if App.plan_ctx.mode != last_mode[0]:
				last_mode[0] = App.plan_ctx.mode
				if _tab == 0:
					queue_rebuild())


func show_tab(i: int) -> void:
	if _tabs.current_tab == i:
		tab_switched.emit(i)
	_tabs.current_tab = i


func current_tab() -> int:
	return _tab


func queue_rebuild() -> void:
	_refresh_timer.start()


func rebuild() -> void:
	UI.clear(_body)
	var s := App.session
	if s == null:
		return
	report = s.analysis()
	match _tab:
		0: _build_selection(s)
		1: _build_farm(s)
		2: _build_view(s)


# ---------------------------------------------------------------------------
# Selection tab
# ---------------------------------------------------------------------------

func _build_selection(s: EditorSession) -> void:
	landmark_card_id = ""
	if not s.selected_landmark.is_empty() and s.selected_landmark_def() != null:
		_build_landmark(s, s.selected_landmark_def())
		return
	var objs := s.selected_objects()
	if objs.is_empty():
		var it := s.db.get_item(s.active_item) if s.tool == "place" else null
		if it:
			_body.add_child(UI.section("Placing"))
			_item_card(it, null)
			_cost_card(s, [], it.id)
			var row := UI.hbox(6)
			var flip := UI.button("Rotate", "rotate-cw", "Mirror the item (R)")
			flip.disabled = not it.flippable
			flip.toggle_mode = true
			flip.button_pressed = s.place_flipped
			flip.pressed.connect(func(): action.emit("place_flip", null))
			row.add_child(flip)
			var plan := UI.button("Planned", "map-pin", "Place as a future-planning ghost (P)")
			plan.toggle_mode = true
			plan.button_pressed = s.place_planned
			plan.pressed.connect(func(): action.emit("place_planned", null))
			row.add_child(plan)
			var fit := UI.button("Where it fits", "scan", "Show every spot where this item can go (W)")
			fit.toggle_mode = true
			fit.button_pressed = fit_shown
			fit.pressed.connect(func(): action.emit("fit_toggle", null))
			row.add_child(fit)
			_body.add_child(row)
			_crop_picker(s, [], it)
			_body.add_child(_brush_row(s))
			if s.brush == "scatter":
				_scatter_card(s)
			_data_card(it)
			_body.add_child(UI.label("Click to place · drag to paint · Shift-drag line · Ctrl-drag fill · right-click or Esc to stop.", "Faint", true))
			return
		_empty_state()
		return
	if objs.size() == 1:
		var o: PlacedObject = objs[0]
		var it := s.db.get_item(o.item_id)
		_body.add_child(UI.section("Selected object"))
		_item_card(it, o)
		_issue_list(o)
		_cost_card(s, [o], o.item_id)
		_variant_picker(s, [o])
		_object_actions(s, [o])
		_similar_items(it)
		_plan_hooks(s, [o])
		_note_editor(s, o)
		if it:
			_data_card(it)
		return
	# Multi-selection summary
	_body.add_child(UI.section("%d objects selected" % objs.size()))
	var counts := {}
	for o: PlacedObject in objs:
		counts[o.item_id] = counts.get(o.item_id, 0) + 1
	var ids := counts.keys()
	ids.sort_custom(func(a, b): return counts[a] > counts[b])
	var card := UI.card()
	var list := UI.vbox(4)
	card.add_child(list)
	for i in mini(ids.size(), 12):
		var it := s.db.get_item(ids[i])
		list.add_child(UI.kv("%d ×" % counts[ids[i]], it.name if it else ids[i]))
	if ids.size() > 12:
		list.add_child(UI.label("+ %d more types" % (ids.size() - 12), "Faint"))
	_body.add_child(card)
	var r := s.layout.bounds_of(s.selection)
	if s.selection_region != null:
		var rb := s.selection_region.bounds()
		var area_txt := ("%d × %d tiles" % [rb.size.x, rb.size.y]) if s.selection_region.is_rect() else ("%s tiles" % UI.fmt_int(s.selection_region.size()))
		_body.add_child(UI.label("Selected area: %s · objects span %d × %d" % [area_txt, r.size.x, r.size.y], "Dim", true))
	else:
		_body.add_child(UI.label("Spans %d × %d tiles" % [r.size.x, r.size.y], "Dim"))
	var blockers := s.move_blockers()
	if not blockers.is_empty():
		# All or nothing: say why the selection won't move, and offer the explicit way out.
		var wl := UI.label(s.move_block_text(blockers), "", true)
		wl.add_theme_color_override("font_color", UiTheme.c("warn"))
		_body.add_child(wl)
		var lo := UI.button("Leave out %d locked / fixed" % blockers.size(), "lock", "Remove them from the selection (they stay where they are); the rest can then be moved", "Ghost")
		lo.alignment = HORIZONTAL_ALIGNMENT_LEFT
		lo.pressed.connect(func(): action.emit("deselect_unmovable", null))
		_body.add_child(lo)
	elif s.selection_region != null:
		_body.add_child(UI.label("Drag anywhere on the selected ground to move everything together.", "Faint", true))
	_cost_card(s, objs, "")
	_variant_picker(s, objs)
	_object_actions(s, objs)
	_plan_hooks(s, objs)


var cost_card_totals: BudgetEngine.Totals   ## what the cost card shows for a multi-selection (tests)


func _cost_card(s: EditorSession, objs: Array, item_id: String) -> void:
	## What the selection (or the item being placed) costs, from the shared
	## BudgetEngine / PriceBook: amounts large, then what they mean.
	cost_card_totals = null
	if App.prices == null:
		return
	var ctx := App.plan_ctx
	var mode := ctx.mode if ctx else BudgetEngine.MODE_TO_BUY
	_body.add_child(UI.section("Cost" if objs.size() <= 1 else "Cost of selection"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	if objs.size() <= 1:
		var counts := s.layout.item_counts(true)
		var n := int(counts.get(item_id, 0))
		var cost: Variant = null
		var caption := ""
		if objs.size() == 1 and s.budget != null:
			cost = s.budget.object_cost(int(objs[0].uid), BudgetEngine.MODE_DESIGN)
			caption = "This copy"
		else:
			var tag := PlanScope.next_copy_tag(App.prices, item_id, n)
			cost = tag["cost"] if str(tag["state"]) in ["price", "free"] else null
			caption = ("Next copy (#%d)" % int(tag["copy"])) if n > 0 else "Price"
		v.add_child(_amount_row(caption, cost, item_id))
		if not App.prices.is_constant(item_id) and App.prices.is_buyable(item_id):
			var nxt: Variant = App.prices.copy_price(item_id, n + 1)
			if objs.size() == 1 and nxt != null:
				v.add_child(UI.kv("Next copy", Currency.format_line(nxt)))
			v.add_child(UI.label("Rises with every copy: " + PlanUiModels.price_summary(App.prices, item_id), "Faint", true))
		var owned := -1
		if s.layout.profile.get("owned") is Dictionary:
			owned = int((s.layout.profile["owned"] as Dictionary).get(item_id, -1))
		var own_txt := "%d in this design" % n
		if owned >= 0:
			own_txt += " · you own %d" % owned
		v.add_child(UI.kv("Copies", own_txt))
		var ob := PlanScope.origin_badge(App.prices, item_id)
		var orow := UI.hbox(6)
		var ok := UI.label("Source", "Dim")
		ok.custom_minimum_size.x = 96
		orow.add_child(ok)
		var badge := UI.badge(str(ob[0]), UiTheme.c(str(ob[1])))
		badge.tooltip_text = str(ob[2])
		badge.mouse_filter = Control.MOUSE_FILTER_STOP
		orow.add_child(badge)
		v.add_child(orow)
	elif s.budget != null:
		var t := s.budget.totals(s.selection, mode)
		cost_card_totals = t
		v.add_child(_amount_row(str(PlanScope.MODE_LABELS.get(mode, mode)), t.cost, "", t.is_exact()))
		if mode != BudgetEngine.MODE_DESIGN:
			var d := s.budget.totals(s.selection, BudgetEngine.MODE_DESIGN)
			v.add_child(UI.kv("Design cost", Currency.format_line(d.cost, "nothing", "no known price")))
			v.add_child(UI.kv("Owned", "%d owned · %d to buy" % [t.owned_objects, t.charged_objects]))
		if t.unknown_price_objects > 0:
			v.add_child(_warn_label("%d with unknown price — not in the total" % t.unknown_price_objects))
		if t.not_buyable_objects > 0:
			v.add_child(_warn_label("%d can't be bought (rewards, not in the shop)" % t.not_buyable_objects))
		var src := PlanScope.price_sources_text(PlanScope.price_sources(s.budget, App.prices, s.selection, mode))
		if not src.is_empty():
			v.add_child(UI.label("Prices: " + src, "Faint", true))
	_body.add_child(card)


func _amount_row(caption: String, cost: Variant, item_id: String, exact: bool = true) -> Control:
	## Caption, then the amounts large (glyph + bold number); unknown or unbuyable
	## prices are said in words, never shown as 0.
	var box := UI.vbox(2)
	box.add_child(UI.label(caption, "Dim"))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 14)
	row.add_theme_constant_override("v_separation", 4)
	if cost is Dictionary and not (cost as Dictionary).is_empty():
		for c: String in Currency.sorted_ids((cost as Dictionary).keys()):
			row.add_child(BudgetWidget.big_chip(c, int(cost[c])))
		if not exact:
			var unk := _warn_label("+ unknown")
			unk.autowrap_mode = TextServer.AUTOWRAP_OFF   # a chip in the flow row, never wrapped per letter
			row.add_child(unk)
	elif cost is Dictionary:
		var free := item_id.is_empty() or App.prices.method(item_id) == PriceBook.METHOD_FREE
		var l := UI.label("Free" if free else "Nothing to pay")
		l.add_theme_font_size_override("font_size", 17)
		row.add_child(l)
	else:
		# A sentence, not chips: straight in the column (a wrapping label inside the
		# flow row got no width and wrapped after every letter).
		var why := App.prices.method_text(item_id) if not item_id.is_empty() else "No known price"
		var l2 := _warn_label(why)
		l2.add_theme_font_size_override("font_size", 15)
		box.add_child(l2)
		return box
	box.add_child(row)
	return box


func _warn_label(text: String) -> Label:
	var l := UI.label(text, "", true)
	l.add_theme_color_override("font_color", UiTheme.c("warn"))
	return l


func _plan_hooks(s: EditorSession, objs: Array) -> void:
	## For one item type: enter the price the user knows (price dialog).
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	var items := {}
	for o: PlacedObject in objs:
		items[o.item_id] = true
	if items.size() == 1:
		var item: String = items.keys()[0]
		var price := UI.button("Edit price…", "pencil", "Enter the price you know for this item (kept on this PC)", "Ghost")
		price.pressed.connect(func(): action.emit("edit_price", item))
		row.add_child(price)
	if row.get_child_count() > 0:
		_body.add_child(row)


var variant_option: OptionButton    ## exposed for tests
## Landmark card (exposed for tests): id shown ("" = none) and its pickers.
var landmark_card_id := ""
var landmark_state_option: OptionButton
var landmark_skin_option: OptionButton
var landmark_visible_check: CheckButton
var theme_option: OptionButton


# ---------------------------------------------------------------------------
# Fixed landmark card
# ---------------------------------------------------------------------------

func _build_landmark(s: EditorSession, lm: Landmark) -> void:
	## A fixed landmark (farmhouse, truck, …): what it is, where its position
	## comes from, and how it looks in this design (state, skin, visibility).
	## Moving / rotating / removing it is impossible — it's part of the farm.
	landmark_card_id = lm.id
	landmark_state_option = null
	landmark_skin_option = null
	landmark_visible_check = null
	_body.add_child(UI.section("Fixed landmark"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var top := UI.hbox(10)
	var tex := TextureRect.new()
	var key := LandmarkView.key_of(lm.id)
	var spr: AssetLibrary.SpriteInfo = null
	if renderer:
		spr = renderer.world_sprite_of(key)
	tex.texture = spr.texture if spr else Icons.get_icon("landmark", 48)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size = Vector2(96, 84)
	top.add_child(tex)
	var info := UI.vbox(3)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(lm.name, "Heading", true))
	info.add_child(UI.label(LandmarkView.area_name(lm.area), "Dim"))
	var badges := HFlowContainer.new()
	badges.add_theme_constant_override("h_separation", 4)
	badges.add_theme_constant_override("v_separation", 4)
	badges.add_child(UI.badge("Fixed", UiTheme.c("text_dim")))
	var conf_col := UiTheme.c("accent") if lm.confidence == "verified-in-data" else (UiTheme.c("info") if lm.confidence in ["strong", "plausible"] else UiTheme.c("warn"))
	badges.add_child(UI.badge(LandmarkView.confidence_name(lm.confidence), conf_col))
	if not LandmarkView.is_visible(lm, s.layout):
		badges.add_child(UI.badge("Hidden", UiTheme.c("warn")))
	info.add_child(badges)
	top.add_child(info)
	v.add_child(top)
	var fixed := UI.label("Fixed in place in Hay Day", "", true)
	fixed.add_theme_color_override("font_color", UiTheme.c("text"))
	v.add_child(fixed)
	v.add_child(UI.label("It is part of every farm: it can't be moved, rotated, copied or removed. Its look in this design can change below.", "Faint", true))
	v.add_child(UI.kv("Footprint", "%d × %d tiles" % [lm.footprint.x, lm.footprint.y]))
	v.add_child(UI.kv("Position", "%d, %d" % [lm.origin.x, lm.origin.y]))
	if lm.unlock_level > 0:
		v.add_child(UI.kv("Unlocks", "Level %d" % lm.unlock_level))
	var src_row := UI.hbox(6)
	var sk := UI.label("World data", "Dim")
	sk.custom_minimum_size.x = 96
	src_row.add_child(sk)
	src_row.add_child(world_badge(s.map))
	v.add_child(src_row)
	var src := UI.label(LandmarkView.source_label(s.map, lm), "Faint", true)
	v.add_child(src)
	if not lm.note.is_empty():
		v.add_child(UI.label(lm.note, "Faint", true))
	if not lm.evidence.is_empty():
		v.add_child(_fold("lm:" + lm.id, "Why this position?", _research_lines(lm.evidence)))
	_body.add_child(card)
	_landmark_look(s, lm)


func _landmark_look(s: EditorSession, lm: Landmark) -> void:
	var rows := UI.vbox(8)
	var state := LandmarkView.state_of(lm, s.layout)
	if lm.states.size() > 1:
		var row := UI.hbox(8)
		row.add_child(UI.label("State", "Dim"))
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.focus_mode = Control.FOCUS_NONE
		ob.fit_to_longest_item = false
		ob.clip_text = true
		ob.tooltip_text = "How it looks in this design (Ctrl+Z undoes)"
		for st in lm.states:
			ob.add_item(LandmarkView.state_name(st) + (" (default)" if st == lm.default_state else ""))
			ob.set_item_metadata(ob.item_count - 1, st)
			if st == state:
				ob.selected = ob.item_count - 1
		ob.item_selected.connect(func(i): action.emit("landmark_state", [lm.id, str(ob.get_item_metadata(i))]))
		row.add_child(ob)
		rows.add_child(row)
		landmark_state_option = ob
	if lm.is_customizable():
		var row2 := UI.hbox(8)
		row2.add_child(UI.label("Skin", "Dim"))
		var sk := OptionButton.new()
		sk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sk.focus_mode = Control.FOCUS_NONE
		sk.fit_to_longest_item = false
		sk.clip_text = true
		var cur := LandmarkView.skin_of(lm, s.layout)
		for c in LandmarkView.skin_choices(lm):
			sk.add_item(str(c["name"]))
			sk.set_item_metadata(sk.item_count - 1, str(c["id"]))
			if str(c["id"]) == cur:
				sk.selected = sk.item_count - 1
		if sk.item_count <= 1:
			sk.disabled = true
			sk.tooltip_text = "Skin presets come with your private game-art pack"
		else:
			sk.tooltip_text = "Skin preset (Ctrl+Z undoes)"
		sk.item_selected.connect(func(i): action.emit("landmark_skin", [lm.id, str(sk.get_item_metadata(i))]))
		row2.add_child(sk)
		rows.add_child(row2)
		landmark_skin_option = sk
		var sc := skin_cost_text(lm, cur)
		if not sc.is_empty():
			rows.add_child(UI.label(sc, "Faint", true))
		if lm.states.size() > 1 and state != lm.default_state:
			rows.add_child(UI.label("Skins show on the “%s” look." % LandmarkView.state_name(lm.default_state), "Faint", true))
	if lm.hidden_by_default or lm.transient:
		var vis := CheckButton.new()
		vis.text = "Show on the farm"
		vis.button_pressed = LandmarkView.is_visible(lm, s.layout)
		vis.tooltip_text = "Only there sometimes in the game (hidden by default)" if lm.transient else "Hidden by default"
		vis.toggled.connect(func(on): action.emit("landmark_visible", [lm.id, on]))
		rows.add_child(vis)
		landmark_visible_check = vis
	if rows.get_child_count() == 0:
		return
	_body.add_child(UI.section("Look in this design"))
	var card := UI.card()
	card.add_child(rows)
	_body.add_child(card)


func _variant_picker(s: EditorSession, objs: Array) -> void:
	## Shown when the selected objects share art that has variants. Changing it
	## is one undoable command (EditCommands.SetProperty "variant").
	variant_option = null
	if objs.is_empty():
		return
	var it0 := s.db.get_item((objs[0] as PlacedObject).item_id)
	if it0 == null:
		return
	var mixed := false
	for o: PlacedObject in objs:
		var it := s.db.get_item(o.item_id)
		if it == null or it.art_key != it0.art_key:
			return
		mixed = mixed or o.variant != (objs[0] as PlacedObject).variant
	_crop_picker(s, objs, it0)
	var ventries := App.assets.variant_entries(it0.art_key)
	var vars := App.assets.variants_of(it0.art_key).filter(func(v): return not CropVariants.is_crop_variant(ventries, v))
	if vars.is_empty():
		return
	_body.add_child(UI.section("Appearance"))
	var row := UI.hbox(8)
	row.add_child(UI.label("Variant", "Dim"))
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.tooltip_text = "Art variant from the installed asset pack (Ctrl+Z undoes)"
	ob.focus_mode = Control.FOCUS_NONE
	var def := App.assets.default_variant_of(it0.art_key)
	ob.add_item("Default" + (" (%s)" % _variant_name(it0, def) if not def.is_empty() else ""))
	ob.set_item_metadata(0, "")
	var cur := (objs[0] as PlacedObject).variant
	ob.selected = 0
	if not def.is_empty():
		ob.add_item("Base image")
		ob.set_item_metadata(1, AssetLibrary.BASE_VARIANT)
		if cur == AssetLibrary.BASE_VARIANT:
			ob.selected = 1
	for v in vars:
		ob.add_item(_variant_name(it0, v))
		ob.set_item_metadata(ob.item_count - 1, v)
		if v == cur:
			ob.selected = ob.item_count - 1
	if mixed:
		ob.selected = -1
		ob.text = "Mixed"
	ob.item_selected.connect(func(i): action.emit("variant", ob.get_item_metadata(i)))
	row.add_child(ob)
	_body.add_child(row)
	variant_option = ob


var crop_option: OptionButton        ## exposed for tests
var stage_bar: PanelContainer        ## exposed for tests


func _crop_picker(s: EditorSession, objs: Array, it: ItemDef) -> void:
	## Fields: the crop growing on them and its growth stage, from the installed pack's
	## field art (your client's crops; none without that pack). For the selected fields
	## (one undo step for all) or, while placing, for the fields about to be placed.
	crop_option = null
	stage_bar = null
	if it == null:
		return
	var vars := App.assets.variant_entries(it.art_key)
	var crops := CropVariants.table(vars)
	if crops.is_empty():
		return
	var place := objs.is_empty()
	var crop := ""
	var stage := ""
	var mixed_crop := false
	var mixed_stage := false
	var cur_vars: Array = [s.place_variant] if place else objs.map(func(o): return (o as PlacedObject).variant)
	for i in cur_vars.size():
		var p := CropVariants.parse(vars, str(cur_vars[i]))
		var c := str(p.get("crop", ""))
		var st := str(p.get("stage", ""))
		if i == 0:
			crop = c
			stage = st
		else:
			mixed_crop = mixed_crop or c != crop
			mixed_stage = mixed_stage or st != stage
	_body.add_child(UI.section("Crop"))
	var row := UI.hbox(8)
	var cl := UI.label("Crop", "Dim")
	cl.custom_minimum_size.x = 64
	row.add_child(cl)
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.focus_mode = Control.FOCUS_NONE
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.tooltip_text = ("What grows on the fields you place" if place else "What grows on the selected field%s (Ctrl+Z undoes)" % ("" if objs.size() == 1 else "s")) + \
		" — crops from your game files (installed pack)"
	ob.add_item("None (empty field)")
	ob.set_item_metadata(0, "")
	var lvl := RealisticAnalyzer.farm_level(s.layout)
	var real := s.layout.mode == FarmLayout.MODE_REALISTIC
	for e: Dictionary in crops:
		var ul := int(e["unlock_level"])
		var txt := str(e["name"]) + (" · Lv %d" % ul if ul > 0 else "")
		if real and ul > lvl:
			txt += " (locked)"
		ob.add_item(txt)
		ob.set_item_metadata(ob.item_count - 1, str(e["crop"]))
		if str(e["crop"]) == crop:
			ob.selected = ob.item_count - 1
	if crop.is_empty():
		ob.selected = 0
	if mixed_crop:
		ob.selected = -1
		ob.text = "Mixed"
	ob.item_selected.connect(func(i): action.emit("crop", {"crop": str(ob.get_item_metadata(i)), "place": place}))
	row.add_child(ob)
	_body.add_child(row)
	crop_option = ob
	var srow := UI.hbox(8)
	var sl := UI.label("Stage", "Dim")
	sl.custom_minimum_size.x = 64
	srow.add_child(sl)
	var bar := PlanUiKit.segmented(CropVariants.STAGES, "" if mixed_stage else stage,
		func(id: String): action.emit("crop", {"stage": id, "place": place}))
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for b in bar.get_child(0).get_children():
		(b as Button).disabled = crop.is_empty() and not mixed_crop
	srow.add_child(bar)
	_body.add_child(srow)
	stage_bar = bar


static func _variant_name(it: ItemDef, vid: String) -> String:
	for v in it.variants:
		if str(v.get("id", "")) == vid:
			return str(v.get("name", vid))
	return vid.replace("_", " ").capitalize()


var fit_shown := false   ## main.gd: the "where it fits" highlight is on


func _scatter_card(s: EditorSession) -> void:
	## Scatter brush: the mix (add the picked item, remove with ×), density, re-roll.
	_body.add_child(UI.section("Scatter"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	v.add_child(UI.label("Drag an area on the farm: it is filled at random with the items below, only where they may stand.", "Dim", true))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	var mix: Array = s.scatter_items()
	for it2: ItemDef in mix:
		var chip := UI.button("%s  ×" % it2.name, "", "Remove from the mix", "Segment")
		chip.icon = App.assets.get_thumbnail(it2.art_key, "", UI.preview_mask(it2))
		chip.expand_icon = false
		chip.add_theme_constant_override("icon_max_width", 22)
		var rid := it2.id
		chip.pressed.connect(func(): action.emit("scatter_remove", rid))
		chip.set_meta("scatter_item", rid)
		flow.add_child(chip)
	v.add_child(flow)
	var a := s.db.get_item(s.active_item)
	if a and not a in mix:
		var add := UI.button("Add %s to the mix" % a.name, "plus", "Pick other items in the catalogue and add them here")
		add.pressed.connect(func(): action.emit("scatter_add", a.id))
		v.add_child(add)
	else:
		v.add_child(UI.label("Pick another item in the catalogue to add it to the mix.", "Faint", true))
	var drow := UI.hbox(8)
	drow.add_child(UI.label("Density", "Dim"))
	var sl := HSlider.new()
	sl.min_value = 0.05
	sl.max_value = 0.9
	sl.step = 0.05
	sl.value = s.scatter_density
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.tooltip_text = "How much of the area gets an item"
	sl.value_changed.connect(func(val: float): action.emit("scatter_density", val))
	drow.add_child(sl)
	v.add_child(drow)
	var rr := UI.button("Re-roll", "rotate-cw", "Replace the last scatter with another arrangement (one undo step)")
	rr.disabled = not s.can_reroll()
	rr.pressed.connect(func(): action.emit("scatter_reroll", null))
	v.add_child(rr)
	_body.add_child(card)


func _brush_row(s: EditorSession) -> HBoxContainer:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "SegmentBar"
	var row := UI.hbox(2)
	bar.add_child(row)
	for b in [["single", "Single", "paintbrush"], ["line", "Line", "minus"], ["rect", "Fill", "square-dashed"], ["outline", "Outline", "fence"], ["scatter", "Scatter", "sprout"]]:
		var btn := UI.button(b[1], b[2], "", "Segment")
		btn.toggle_mode = true
		btn.button_pressed = s.brush == b[0]
		btn.pressed.connect(func(): action.emit("brush", b[0]))
		row.add_child(btn)
	var h := UI.hbox(0)
	h.add_child(bar)
	return h


func _empty_state() -> void:
	var card := UI.card()
	var v := UI.vbox(8)
	card.add_child(v)
	v.add_child(UI.icon_rect("mouse-pointer-2", 28, UiTheme.c("accent")))
	v.add_child(UI.label("Nothing selected", "Heading"))
	v.add_child(UI.label("Click an object to inspect it, or drag across empty ground to select the tiles and everything standing on them (Shift adds, Ctrl removes, Alt selects ground under trees and buildings). Pick something from the catalogue to start placing.", "Dim", true))
	_body.add_child(card)
	var s := App.session
	_body.add_child(UI.section("This farm"))
	var stats := UI.card()
	var sv := UI.vbox(4)
	stats.add_child(sv)
	var land := s.map.buildable_tile_count(s.layout.unlocked_plots)
	var used := 0
	for o: PlacedObject in s.layout.objects.values():
		used += o.size.x * o.size.y
	sv.add_child(UI.kv("Objects", UI.fmt_int(s.layout.count())))
	sv.add_child(UI.kv("Land", "%s tiles (%d plots unlocked)" % [UI.fmt_int(land), s.layout.unlocked_plots.size()]))
	sv.add_child(UI.kv("Used", "%s tiles (%d%%)" % [UI.fmt_int(used), int(100.0 * used / maxi(1, land))]))
	sv.add_child(UI.kv("Mode", s.layout.mode.capitalize()))
	_body.add_child(stats)
	_issues_card()
	var hint := UI.label("Tip: press F1 for all keyboard shortcuts.", "Faint", true)
	_body.add_child(hint)


func issue_groups() -> Array:
	## Grouped problems of the design (filled by main.gd): [{label, severity, uids}].
	return view_state.get("issues", [])


func _issues_card() -> void:
	## Problems grouped by reason, each row selecting (and showing) its objects —
	## instead of outlining every problem object on the farm in red.
	var groups := issue_groups()
	if groups.is_empty():
		return
	var total := 0
	for g: Dictionary in groups:
		total += (g["uids"] as Array).size()
	_body.add_child(UI.section("Issues (%s)" % UI.fmt_int(total)))
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	if bool(view_state.get("issues_condensed", false)):
		v.add_child(UI.label("Many objects have problems, so they aren't all outlined on the farm. Pick a group to select and outline it.", "Faint", true))
	for g: Dictionary in groups:
		var uids: Array = g["uids"]
		var row := UI.hbox(6)
		row.add_child(UI.icon_rect("circle-x" if int(g["severity"]) >= 2 else "info", 16, UiTheme.c("danger") if int(g["severity"]) >= 2 else UiTheme.c("warn")))
		var b := UI.button("%s × %s" % [UI.fmt_int(uids.size()), str(g["label"])], "", "Select these and show them (F)", "Ghost")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): action.emit("select_uids", uids))
		row.add_child(b)
		v.add_child(row)
	# Objects on fixed ground (road, water, landmarks): offer the explicit repair.
	var s := App.session
	if s != null:
		var fit := s.world_fit_plan(s.conflicts().keys())
		if not WorldFit.is_empty(fit):
			var fb := UI.button("Fit to this farm…", "wand-sparkles", "Move buildings off the road / landmarks to a free spot nearby and remove fence and path pieces standing there (%s). One undo step." % WorldFit.summary(fit), "Ghost")
			fb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			fb.pressed.connect(func(): action.emit("fit_world", null))
			v.add_child(fb)
	_body.add_child(card)


func _item_card(it: ItemDef, o: PlacedObject) -> void:
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var top := UI.hbox(10)
	var tex := TextureRect.new()
	var key := it.art_key if it else ""
	var s := App.session
	# Same art as on the farm: the season's theme variant and hand-drawn mirror art.
	var flipped := o.flipped if o else (it != null and it.flippable and s != null and s.place_flipped)
	var variant := o.variant if o else (s.place_variant if s else "")
	var look := UI.resolve_sprite(App.assets, it, variant, flipped, s.layout.theme() if s else "")
	tex.texture = look["texture"] if look["texture"] else Icons.get_icon("box", 48)
	tex.flip_h = bool(look["flip"])
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size = Vector2(96, 84)
	top.add_child(tex)
	var info := UI.vbox(3)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(it.name if it else (o.item_id + " (unknown item)"), "Heading", true))
	if it:
		info.add_child(UI.label(App.db.category(it.category)["name"], "Dim"))
		var badges := HFlowContainer.new()
		badges.add_theme_constant_override("h_separation", 4)
		badges.add_child(UI.badge(UI.status_text(it.footprint_status), UI.status_color(it.footprint_status)))
		if o and o.planned:
			badges.add_child(UI.badge("Planned", UiTheme.c("planned")))
		if o and o.locked:
			badges.add_child(UI.badge("Locked", UiTheme.c("text_dim")))
		badges.add_child(UI.art_badge(App.assets.art_status(key)))
		var nv := App.assets.variants_of(key).size()
		if nv > 0:
			badges.add_child(UI.badge("%d variant%s" % [nv, "" if nv == 1 else "s"], UiTheme.c("info")))
		info.add_child(badges)
	top.add_child(info)
	v.add_child(top)
	if it == null:
		v.add_child(UI.label("This item type isn't in the current catalogue. It is kept with its saved size so nothing is lost.", "Dim", true))
		return
	var size := o.size if o else it.footprint
	v.add_child(UI.kv("Footprint", "%d × %d tiles%s" % [size.x, size.y, " (rotated)" if o and o.flipped else ""]))
	if o:
		v.add_child(UI.kv("Position", "%d, %d" % [o.origin.x, o.origin.y]))
	v.add_child(UI.kv("Unlocks", "Level %d" % it.unlock_level if it.unlock_level > 0 else "Unknown"))
	if o == null and s != null and s.tool != "place":
		v.add_child(UI.kv("Cost", PlanUiModels.price_summary(App.prices, it.id)))
	var mx := int(App.prices.resolved(it.id).get("max_count", -1)) if App.prices != null else it.max_count
	if mx > 0:
		v.add_child(UI.kv("Max", "%d per farm" % mx))
	v.add_child(UI.kv("Rotate", "Yes (mirror)" if it.flippable else "No"))
	if not it.movable:
		v.add_child(UI.label("Fixed in place in the game.", "Faint", true))
	_body.add_child(card)


func _data_card(it: ItemDef) -> void:
	## Where the item's facts come from: size confidence, sources as links, and
	## the research notes folded away as a list (never one raw string).
	_body.add_child(UI.section("Data"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var row := UI.hbox(6)
	var k := UI.label("Size", "Dim")
	k.custom_minimum_size.x = 96
	row.add_child(k)
	row.add_child(UI.badge(UI.status_text(it.footprint_status), UI.status_color(it.footprint_status)))
	v.add_child(row)
	v.add_child(UI.label(UI.status_explain(it.footprint_status, not it.footprint_source.is_empty()), "Faint", true))
	if not it.sources.is_empty():
		var links := HFlowContainer.new()
		links.add_theme_constant_override("h_separation", 10)
		links.add_theme_constant_override("v_separation", 2)
		for src: String in it.sources.slice(0, 4):
			var lb := LinkButton.new()
			lb.text = UI.source_name(src)
			lb.uri = src
			lb.tooltip_text = src
			lb.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
			lb.add_theme_color_override("font_color", UiTheme.c("info"))
			lb.add_theme_font_size_override("font_size", 13)
			links.add_child(lb)
		var srow := UI.hbox(6)
		var sk := UI.label("Sources", "Dim")
		sk.custom_minimum_size.x = 96
		srow.add_child(sk)
		links.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		srow.add_child(links)
		v.add_child(srow)
	var notes := _research_lines(it.notes)
	if not notes.is_empty():
		v.add_child(_fold("item:" + it.id, "Research notes (%d)" % notes.size(), notes))
	_body.add_child(card)


static func _research_lines(text: String) -> PackedStringArray:
	## "a; b; c" research text → readable lines (first letter capitalised).
	var out := PackedStringArray()
	for part in text.split(";", false):
		var p := part.strip_edges()
		if p.is_empty():
			continue
		out.append(p.left(1).to_upper() + p.substr(1))
	return out


func _fold(key: String, title: String, lines: PackedStringArray) -> Control:
	## A collapsed "▸ title" row that opens a bulleted list in place.
	var box := UI.vbox(4)
	var open := bool(_notes_open.get(key, false))
	var b := UI.button(title, "list-checks", "Show or hide", "Ghost")
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 13)
	b.toggle_mode = true
	b.button_pressed = open
	box.add_child(b)
	var list := UI.vbox(3)
	list.visible = open
	for ln in lines:
		list.add_child(UI.label("•  " + ln, "Faint", true))
	box.add_child(list)
	b.toggled.connect(func(on: bool):
		_notes_open[key] = on
		list.visible = on)
	return box


static func world_badge(map: FarmMap) -> Control:
	## Which world data the farm uses: game data from a private pack, or the
	## public approximation shipped with the app.
	var game := map != null and map.is_game_data()
	var b := UI.badge("Game data" if game else "Public approximation", UiTheme.c("accent") if game else UiTheme.c("warn"))
	b.tooltip_text = (map.provenance_label() + " — positions and plot shapes read from your own game files.") if game \
		else "Public approximation — plot shapes and landmark positions are estimates, not read from the game."
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


func _issue_list(o: PlacedObject) -> void:
	var codes: Array = report.issues.get(o.uid, []) if report else []
	var place := PlacementRules.check_object(App.session.layout, App.session.map, o)
	if codes.is_empty() and place.ok:
		return
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	if not place.ok:
		var l := UI.label("⚠ " + place.message(App.session.layout, App.session.db, App.session.map), "", true)
		l.add_theme_color_override("font_color", UiTheme.c("danger"))
		v.add_child(l)
	if App.session.layout.mode == FarmLayout.MODE_REALISTIC:
		for c in codes:
			if c == RealisticAnalyzer.PLACEMENT:
				continue
			var l2 := UI.label("• " + RealisticAnalyzer.issue_text(c), "", true)
			l2.add_theme_color_override("font_color", UiTheme.c("warn") if RealisticAnalyzer.SEVERITY.get(c, 0) < 2 else UiTheme.c("danger"))
			v.add_child(l2)
	if v.get_child_count() > 0:
		_body.add_child(card)


func _similar_items(it: ItemDef) -> void:
	## A row of items like the selected one (same size, category, colours, kind);
	## a click picks that item to place instead.
	if it == null:
		return
	var sim := App.db.similar_items(it, 8)
	if sim.is_empty():
		return
	_body.add_child(UI.section("Similar items"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	for o: ItemDef in sim:
		var b := Button.new()
		b.icon = App.assets.get_thumbnail(o.art_key, "", UI.preview_mask(o))
		b.expand_icon = true
		b.custom_minimum_size = Vector2(54, 54)
		b.tooltip_text = "%s · %d×%d — click to place this one instead" % [o.name, o.footprint.x, o.footprint.y]
		b.focus_mode = Control.FOCUS_NONE
		b.set_meta("item_id", o.id)
		var id := o.id
		b.pressed.connect(func(): action.emit("pick_item", id))
		flow.add_child(b)
	_body.add_child(flow)


func _group_card(s: EditorSession, objs: Array) -> void:
	## The selection is one group, or one member of a group: its name (editable),
	## how to pick a single member, and the way back to the whole group.
	var gid := 0
	for o: PlacedObject in objs:
		if o.group_id == 0 or (gid != 0 and o.group_id != gid):
			return
		gid = o.group_id
	if gid == 0:
		return
	var members := s.layout.expand_to_groups([objs[0].uid])
	_body.add_child(UI.section("Group"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var name_edit := LineEdit.new()
	name_edit.text = s.group_name(gid)
	name_edit.placeholder_text = "Group name"
	name_edit.tooltip_text = "Name this group (Enter); the Farm tab lists groups by name"
	name_edit.select_all_on_focus = true
	name_edit.text_submitted.connect(func(t: String):
		action.emit("group_rename", [gid, t])
		name_edit.release_focus())
	name_edit.focus_exited.connect(func():
		if name_edit.text.strip_edges() != s.group_name(gid):
			action.emit("group_rename", [gid, name_edit.text]))
	v.add_child(name_edit)
	if objs.size() == members.size():
		v.add_child(UI.label("%d objects. Click one of them again to pick just that one (move, rotate or delete it on its own)." % members.size(), "Faint", true))
	else:
		v.add_child(UI.label("One of %d objects in this group." % members.size(), "Dim", true))
		var whole := UI.button("Select whole group", "group", "Select every object of this group")
		whole.pressed.connect(func(): action.emit("select_group", gid))
		v.add_child(whole)
	_body.add_child(card)


func _object_actions(s: EditorSession, objs: Array) -> void:
	_group_card(s, objs)
	_body.add_child(UI.section("Actions"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	var any_locked := false
	var any_planned := false
	var any_group := false
	for o: PlacedObject in objs:
		any_locked = any_locked or o.locked
		any_planned = any_planned or o.planned
		any_group = any_group or o.group_id != 0
	var favs: Array = App.settings.get_v("favorites")
	var all_fav := true
	var all_hidden := true
	for o: PlacedObject in objs:
		all_fav = all_fav and o.item_id in favs
		all_hidden = all_hidden and o.hidden
	var acts := [
		["Rotate", "rotate-cw", "R", "flip"], ["Duplicate", "copy-plus", "Ctrl+D", "duplicate"],
		["★ Favourite" if all_fav else "Favourite", "star", "add to a favourites folder", "favorite"],
		["Show" if all_hidden else "Hide", "eye" if all_hidden else "eye-off", "Ctrl+H", "hide"],
		["Unlock" if any_locked else "Lock", "lock-open" if any_locked else "lock", "L", "lock"],
		["Make real" if any_planned else "Planned", "map-pin", "P", "planned"],
		["Ungroup" if any_group else "Group", "ungroup" if any_group else "group", "Ctrl+G", "group"],
		["Delete", "trash", "Del", "delete"],
	]
	for a in acts:
		var b := UI.button(a[0], a[1], "%s (%s)" % [a[0], a[2]])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): action.emit(a[3], null))
		if a[3] == "delete":
			b.add_theme_color_override("icon_normal_color", UiTheme.c("danger"))
		grid.add_child(b)
	_body.add_child(grid)


func _note_editor(s: EditorSession, o: PlacedObject) -> void:
	_body.add_child(UI.section("Note"))
	var le := LineEdit.new()
	le.placeholder_text = "Add a note to this object…"
	le.text = o.note
	le.text_submitted.connect(func(t): action.emit("note", t))
	le.focus_exited.connect(func():
		if le.text != o.note:
			action.emit("note", le.text))
	_body.add_child(le)


# ---------------------------------------------------------------------------
# Farm tab: mode, land, realistic plan
# ---------------------------------------------------------------------------

func _build_farm(s: EditorSession) -> void:
	var l := s.layout
	_body.add_child(UI.section("Planning mode"))
	var mode_card := UI.card()
	var mv := UI.vbox(6)
	mode_card.add_child(mv)
	var lvl_now := RealisticAnalyzer.farm_level(l)
	if l.mode == FarmLayout.MODE_CREATIVE:
		mv.add_child(UI.label("Creative — sandbox", "Heading", true))
		mv.add_child(UI.label("Everything is unlocked: every item at any level. Switch to Realistic to check this design against your farm level, inventory and land. Nothing in the layout is changed by switching.", "Dim", true))
	else:
		mv.add_child(UI.label("Realistic — my farm at level %d" % lvl_now, "Heading", true))
		mv.add_child(UI.label("The catalogue lists what your farm has unlocked at level %d (items with an unknown unlock level stay visible, marked “Lv ?”). Objects you can't build yet are highlighted. Set your level and what you own below." % lvl_now, "Dim", true))
	var mbtn := UI.button("Switch to Realistic" if l.mode == FarmLayout.MODE_CREATIVE else "Switch to Creative", "wand-sparkles", "Ctrl+M")
	mbtn.pressed.connect(func(): action.emit("toggle_mode", null))
	mv.add_child(mbtn)
	_body.add_child(mode_card)
	_issues_card()
	var nh := s.hidden_uids().size()
	if nh > 0:
		_body.add_child(UI.section("Hidden objects"))
		var hc := UI.card()
		var hv := UI.vbox(6)
		hc.add_child(hv)
		hv.add_child(UI.label("%d object%s hidden — shown as dashed outlines on the ground (click one to select it)." % [nh, "" if nh == 1 else "s"], "Dim", true))
		var sa := UI.button("Show all hidden", "eye", "Show every hidden object again")
		sa.pressed.connect(func(): action.emit("show_all_hidden", null))
		hv.add_child(sa)
		_body.add_child(hc)
	_groups_section(s)
	# Land
	_body.add_child(UI.section("Land"))
	var land := UI.card()
	var lv := UI.vbox(6)
	land.add_child(lv)
	var total := s.map.plots.size()
	lv.add_child(UI.kv("Unlocked", "%d of %d mapped plots" % [l.unlocked_plots.size(), total]))
	lv.add_child(UI.kv("Buildable", "%s tiles" % UI.fmt_int(s.map.buildable_tile_count(l.unlocked_plots))))
	var lrow := UI.hbox(6)
	var pick := UI.button("Pick plots", "map", "Land tool: click plots to lock/unlock (M)")
	pick.pressed.connect(func(): action.emit("tool", "land"))
	lrow.add_child(pick)
	var all := UI.button("All", "", "Unlock every mapped plot")
	all.pressed.connect(func(): action.emit("land_all", true))
	lrow.add_child(all)
	var none := UI.button("Start only", "", "Lock every expansion plot")
	none.pressed.connect(func(): action.emit("land_all", false))
	lrow.add_child(none)
	lv.add_child(lrow)
	var wrow := UI.hbox(6)
	var wk := UI.label("World data", "Dim")
	wk.custom_minimum_size.x = 96
	wrow.add_child(wk)
	wrow.add_child(world_badge(s.map))
	lv.add_child(wrow)
	var note_txt := "%s: plot shapes and positions come from your game data." % s.map.name if s.map.is_game_data() \
		else "%s: plot shapes are approximate; %d further sections across the road aren't mapped yet." % [s.map.name, s.map.unmapped_sections.size()]
	var mapnote := UI.label(note_txt, "Faint", true)
	lv.add_child(mapnote)
	_body.add_child(land)
	# Realistic profile
	_body.add_child(UI.section("My farm"))
	var prof := UI.card()
	var pv := UI.vbox(8)
	prof.add_child(pv)
	var lvl_row := UI.hbox(8)
	lvl_row.add_child(UI.label("Farm level", "Dim"))
	lvl_row.add_child(UI.spacer())
	var lvl := SpinBox.new()
	lvl.min_value = AppSettings.LEVEL_MIN
	lvl.max_value = AppSettings.LEVEL_MAX
	lvl.rounded = true
	lvl.value = lvl_now
	lvl.tooltip_text = "Realistic mode: what your farm has unlocked at this level (undoable; placed objects don't change)"
	lvl.value_changed.connect(func(v): action.emit("profile", {"level": int(v)}))
	lvl_row.add_child(lvl)
	pv.add_child(lvl_row)
	var lf := RealisticAnalyzer.filter_by_level(s.db.search("", {}), FarmLayout.MODE_REALISTIC, lvl_now, true)
	var avail := "%s of %s catalogue items unlocked at level %d" % [UI.fmt_int(lf["unlocked"]), UI.fmt_int(lf["total"]), lvl_now]
	if int(lf["unknown"]) > 0:
		avail += " · %s with unknown level" % UI.fmt_int(lf["unknown"])
	pv.add_child(UI.label(avail, "Faint", true))
	for b in [["budget_coins", "Coin budget"], ["budget_diamonds", "Diamond budget"]]:
		var row := UI.hbox(8)
		row.add_child(UI.label(b[1], "Dim"))
		row.add_child(UI.spacer())
		var sb := SpinBox.new()
		sb.min_value = -1
		sb.max_value = 999999999
		sb.step = 1
		sb.value = int(l.profile.get(b[0], -1))
		sb.tooltip_text = "-1 = no budget"
		sb.value_changed.connect(func(v): action.emit("profile", {b[0]: int(v)}))
		row.add_child(sb)
		pv.add_child(row)
	var own := CheckBox.new()
	own.text = "Assume I own items I haven't listed"
	own.button_pressed = bool(l.profile.get("treat_unknown_as_owned", true))
	own.toggled.connect(func(on): action.emit("profile", {"treat_unknown_as_owned": on}))
	pv.add_child(own)
	var snap := UI.button("I own everything placed now", "clipboard-check", "Record current non-planned objects as your inventory")
	snap.pressed.connect(func(): action.emit("own_all", null))
	pv.add_child(snap)
	var owned: Dictionary = l.profile.get("owned", {})
	var owned_n := 0
	for k in owned:
		owned_n += int(owned[k])
	pv.add_child(UI.label("Inventory: %d objects of %d types recorded." % [owned_n, owned.size()], "Faint", true))
	_body.add_child(prof)
	_report_card(s)


func _groups_section(s: EditorSession) -> void:
	## Every group of the layout by name (A–Z) with its size; click one to select it.
	var groups := s.groups_list()
	if groups.is_empty():
		return
	_body.add_child(UI.section("Groups (%d)" % groups.size()))
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	for g in groups:
		var row := UI.hbox(4)
		var b := UI.button("%s  ·  %d" % [g["name"], g["count"]], "group", "Select the group “%s”" % g["name"])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gid: int = g["id"]
		b.pressed.connect(func(): action.emit("select_group", gid))
		row.add_child(b)
		var hid: bool = int(g.get("hidden", 0)) == int(g["count"])
		var eye := UI.icon_button("eye-off" if hid else "eye", ("Show" if hid else "Hide") + " the group “%s” (its outline stays on the ground)" % g["name"], "Ghost", 18)
		eye.set_meta("group_eye", gid)
		eye.pressed.connect(func(): action.emit("group_hidden", [gid, not hid]))
		row.add_child(eye)
		v.add_child(row)
	_body.add_child(card)


func _build_world_section(s: EditorSession) -> void:
	## Season (theme), the world data in use, hidden landmarks and a jump list.
	theme_option = null
	_body.add_child(UI.section("World"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var wrow := UI.hbox(6)
	var wk := UI.label("World data", "Dim")
	wk.custom_minimum_size.x = 96
	wrow.add_child(wk)
	wrow.add_child(world_badge(s.map))
	v.add_child(wrow)
	if s.map.is_game_data() and s.map.provenance_label() != "Game data (private pack)":
		v.add_child(UI.label(s.map.provenance_label(), "Faint", true))
	var row := UI.hbox(8)
	row.add_child(UI.label("Season", "Dim"))
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.focus_mode = Control.FOCUS_NONE
	ob.fit_to_longest_item = false
	ob.clip_text = true
	var themes := LandmarkView.themes_with_art(s.map, App.assets)
	var cur := s.layout.theme()
	for t in themes:
		ob.add_item(LandmarkView.theme_name(t))
		ob.set_item_metadata(ob.item_count - 1, t)
		if t == cur:
			ob.selected = ob.item_count - 1
	if not cur in themes:
		ob.add_item("%s (no art installed)" % LandmarkView.theme_name(cur))
		ob.set_item_metadata(ob.item_count - 1, cur)
		ob.selected = ob.item_count - 1
	ob.disabled = ob.item_count <= 1
	ob.tooltip_text = "Seasonal look of the landmarks (Ctrl+Z undoes)" if not ob.disabled else "Seasonal art comes with your private game-art pack"
	ob.item_selected.connect(func(i): action.emit("theme", str(ob.get_item_metadata(i))))
	row.add_child(ob)
	v.add_child(row)
	theme_option = ob
	if not s.map.landmarks.is_empty():
		var jr := UI.hbox(8)
		jr.add_child(UI.label("Landmarks", "Dim"))
		var jump := OptionButton.new()
		jump.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		jump.focus_mode = Control.FOCUS_NONE
		jump.fit_to_longest_item = false
		jump.clip_text = true
		jump.add_item("Go to… (%d)" % s.map.landmarks.size())
		jump.set_item_metadata(0, "")
		var lms := s.map.landmarks.duplicate()
		lms.sort_custom(func(a: Landmark, b: Landmark): return a.name.naturalnocasecmp_to(b.name) < 0)
		for lm: Landmark in lms:
			jump.add_item(lm.name + ("" if LandmarkView.is_visible(lm, s.layout) else " (hidden)"))
			jump.set_item_metadata(jump.item_count - 1, lm.id)
		jump.item_selected.connect(func(i):
			var lid := str(jump.get_item_metadata(i))
			if not lid.is_empty():
				action.emit("landmark_focus", lid))
		jr.add_child(jump)
		v.add_child(jr)
		for lm: Landmark in lms:
			if not (lm.hidden_by_default or lm.transient):
				continue
			var cb := CheckButton.new()
			cb.text = "Show %s" % lm.name
			cb.clip_text = true
			cb.button_pressed = LandmarkView.is_visible(lm, s.layout)
			cb.tooltip_text = "Only there sometimes in the game (hidden by default)"
			cb.toggled.connect(func(on): action.emit("landmark_visible", [lm.id, on]))
			v.add_child(cb)
	var home := UI.button("Home", "house", "Centre the farmhouse (Home / Shift+H)")
	home.pressed.connect(func(): action.emit("home", null))
	v.add_child(home)
	_body.add_child(card)


func _report_card(s: EditorSession) -> void:
	var r := report
	_body.add_child(UI.section("Can I build this?"))
	var card := UI.card()
	var v := UI.vbox(6)
	card.add_child(v)
	var ok := r.can_recreate()
	var lvl := RealisticAnalyzer.farm_level(s.layout)
	var head := UI.hbox(8)
	head.add_child(UI.icon_rect("check" if ok else "circle-x", 22, UiTheme.c("accent") if ok else UiTheme.c("danger")))
	var verdict := "Ready to build"
	if r.blocking_count > 0:
		verdict = "%d object(s) can't be built yet" % r.blocking_count
	elif not r.land_level_locked.is_empty():
		verdict = "Some land needs a higher farm level"
	elif not ok:
		verdict = "Over budget"
	var hl := UI.label(verdict, "Heading", true)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hl)
	v.add_child(head)
	if r.required_level > 0:
		var kvl := UI.kv("Needs level", "%d (your farm: %d)" % [r.required_level, lvl])
		if r.required_level > lvl:
			(kvl.get_child(1) as Label).add_theme_color_override("font_color", UiTheme.c("danger"))
		v.add_child(kvl)
	if not r.plots_needed.is_empty():
		var names := PackedStringArray()
		for p in r.plots_needed:
			names.append(str(s.map.plot(p).get("number", p)))
		v.add_child(UI.kv("Needs land", "Plots " + ", ".join(names)))
	if not r.land_level_locked.is_empty():
		# Grouped by level ("9 plots need level 22"); plot numbers in the tooltip.
		var by_level := {}
		var tip := PackedStringArray()
		for e in r.land_level_locked:
			var ml: int = e["min_level"]
			by_level[ml] = int(by_level.get(ml, 0)) + 1
			tip.append("%s: level %d" % [str(e["name"]), ml])
		var parts := PackedStringArray()
		for ml in by_level:
			parts.append("%d plot%s need%s level %d" % [by_level[ml], "" if by_level[ml] == 1 else "s", "s" if by_level[ml] == 1 else "", ml])
		var kvland := UI.kv("Land level", ", ".join(parts))
		var lvl_label := kvland.get_child(1) as Label
		lvl_label.add_theme_color_override("font_color", UiTheme.c("danger"))
		lvl_label.tooltip_text = "\n".join(tip.slice(0, 30))
		lvl_label.mouse_filter = Control.MOUSE_FILTER_STOP
		v.add_child(kvland)
	if not r.land_level_unknown.is_empty():
		v.add_child(UI.label("%d plot(s) have an unknown level requirement — not checked." % r.land_level_unknown.size(), "Faint", true))
	if not r.level_unknown_items.is_empty():
		var nu := 0
		for k in r.level_unknown_items:
			nu += int(r.level_unknown_items[k])
		v.add_child(UI.label("%d object(s) have an unknown unlock level — not checked." % nu, "Faint", true))
	if r.coins_needed > 0 or r.diamonds_needed > 0:
		var c := PackedStringArray()
		if r.coins_needed > 0:
			c.append("%s coins" % UI.fmt_int(r.coins_needed))
		if r.diamonds_needed > 0:
			c.append("%s diamonds" % UI.fmt_int(r.diamonds_needed))
		var kvc := UI.kv("To buy" if r.cost_source == "budget" else "Est. cost", " + ".join(c))
		if r.cost_source == "budget":
			kvc.tooltip_text = "The budget's To-buy total (same as the budget chip): researched prices, your overrides and rising prices per copy."
		if r.over_budget_coins or r.over_budget_diamonds:
			(kvc.get_child(1) as Label).add_theme_color_override("font_color", UiTheme.c("danger"))
		v.add_child(kvc)
	if not r.unknown_cost_items.is_empty():
		v.add_child(UI.label("%d item type(s) have no known price and are not included." % r.unknown_cost_items.size(), "Faint", true))
	if not r.unknown_ownership_types.is_empty():
		v.add_child(UI.label("%d item type(s) without a recorded inventory are counted as to buy (as in the budget)." % r.unknown_ownership_types.size(), "Faint", true))
	if r.unverified > 0:
		v.add_child(UI.label("%d object(s) use unverified footprints." % r.unverified, "Faint", true))
	if r.planned_count > 0:
		v.add_child(UI.label("%d planned object(s) excluded." % r.planned_count, "Faint", true))
	_body.add_child(card)
	if not r.shortages.is_empty() or not r.level_locked.is_empty() or not r.over_max.is_empty():
		_body.add_child(UI.section("Missing"))
		var mc := UI.card()
		var mv := UI.vbox(4)
		mc.add_child(mv)
		for e in r.level_locked.slice(0, 8):
			var b := UI.button("Lv %d · %s ×%d" % [e["level"], e["name"], e["count"]], "", "Select these", "Ghost")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func(): action.emit("select_item", e["item"]))
			mv.add_child(b)
		for e in r.over_max:
			var b2 := UI.button("%s: %d placed, max %d" % [e["name"], e["placed"], e["max"]], "", "Select these", "Ghost")
			b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b2.pressed.connect(func(): action.emit("select_item", e["item"]))
			mv.add_child(b2)
		for e in r.shortages.slice(0, 20):
			var cost := ""
			if int(e["coins"]) > 0:
				cost = " · %s c" % UI.fmt_int(e["coins"])
			if int(e["diamonds"]) > 0:
				cost += " · %d 💎" % e["diamonds"]
			var b3 := UI.button("Need %d × %s%s" % [e["missing"], e["name"], cost], "", "Select these", "Ghost")
			b3.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b3.pressed.connect(func(): action.emit("select_item", e["item"]))
			mv.add_child(b3)
		if r.shortages.size() > 20:
			mv.add_child(UI.label("+ %d more" % (r.shortages.size() - 20), "Faint"))
		_body.add_child(mc)


# ---------------------------------------------------------------------------
# View tab: layers, reference image, compare
# ---------------------------------------------------------------------------

func _build_reference_section(rv: VBoxContainer) -> void:
	var rows: Array = view_state.get("ref_images", [])
	if rows.is_empty():
		rv.add_child(UI.label("Trace your real farm: import a screenshot, line it up with the grid, then rebuild it on top.", "Dim", true))
		var imp := UI.button("Import screenshot…", "image", "PNG / JPG / WebP")
		imp.pressed.connect(func(): action.emit("ref_import", null))
		rv.add_child(imp)
		return
	# Top of the stack first, as they appear on the farm.
	var active: Dictionary = {}
	for i in range(rows.size() - 1, -1, -1):
		var r: Dictionary = rows[i]
		if bool(r["active"]):
			active = r
		var row := UI.hbox(2)
		var title := str(r["name"]) + (" (missing)" if bool(r["missing"]) else "")
		var pick := UI.button(title, "", "Edit this image", "Accent" if bool(r["active"]) else "Ghost")
		pick.clip_text = true
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.pressed.connect(func(): action.emit("ref_select", r["id"]))
		row.add_child(pick)
		var eye := UI.icon_button("eye" if bool(r["visible"]) else "eye-off", "Show or hide this image")
		eye.pressed.connect(func(): action.emit("ref", {"id": r["id"], "visible": not bool(r["visible"])}))
		row.add_child(eye)
		var lk := UI.icon_button("lock" if bool(r["locked"]) else "lock-open", "Lock this image")
		lk.pressed.connect(func(): action.emit("ref", {"id": r["id"], "locked": not bool(r["locked"])}))
		row.add_child(lk)
		rv.add_child(row)
	var add := UI.button("Add screenshot…", "plus", "PNG / JPG / WebP")
	add.pressed.connect(func(): action.emit("ref_import", null))
	rv.add_child(add)
	if active.is_empty():
		return
	var id := str(active["id"])
	var locked := bool(active["locked"])
	var order := UI.hbox(6)
	for o in [["Up", 1, "Draw above the next image"], ["Down", -1, "Draw below the next image"]]:
		var b := UI.button(o[0], "", o[2])
		b.disabled = (o[1] > 0 and id == str(rows[-1]["id"])) or (o[1] < 0 and id == str(rows[0]["id"]))
		b.pressed.connect(func(): action.emit("ref_order", [id, o[1]]))
		order.add_child(b)
	var rm := UI.button("Remove", "trash", "Remove this image")
	rm.pressed.connect(func(): action.emit("ref_remove", id))
	order.add_child(rm)
	rv.add_child(order)
	var mv := CheckButton.new()
	mv.text = "Move image by dragging"
	mv.disabled = locked
	mv.button_pressed = bool(view_state.get("ref_move", false)) and not locked
	mv.toggled.connect(func(on): action.emit("ref_move", on))
	rv.add_child(mv)
	var above := CheckButton.new()
	above.text = "Show above objects"
	above.button_pressed = bool(view_state.get("ref_above", false))
	above.toggled.connect(func(on): action.emit("ref", {"above": on}))
	rv.add_child(above)
	rv.add_child(UI.label("Opacity", "Dim"))
	var op := HSlider.new()
	op.min_value = 0.05
	op.max_value = 1.0
	op.step = 0.01
	op.value = float(view_state.get("ref_opacity", 0.5))
	op.value_changed.connect(func(x): action.emit("ref", {"opacity": x}))
	rv.add_child(op)
	for f in [["Scale", "ref_scale", 0.05, 8.0, 0.01, "scale"], ["Rotation°", "ref_rotation", -45.0, 45.0, 0.1, "rotation"]]:
		var hr := UI.hbox(6)
		hr.add_child(UI.label(f[0], "Dim"))
		hr.add_child(UI.spacer())
		var sb := SpinBox.new()
		sb.min_value = f[2]
		sb.max_value = f[3]
		sb.step = f[4]
		sb.value = float(view_state.get(f[1], 1.0 if f[5] == "scale" else 0.0))
		sb.value_changed.connect(func(x): action.emit("ref", {f[5]: x}))
		hr.add_child(sb)
		rv.add_child(hr)
	var grid := CheckButton.new()
	grid.text = "Tile grid over this screenshot"
	grid.button_pressed = bool(view_state.get("ref_grid", false))
	grid.toggled.connect(func(on): action.emit("ref", {"id": id, "grid": on}))
	rv.add_child(grid)
	_build_calibration_section(rv, locked)


func _build_calibration_section(rv: VBoxContainer, locked: bool) -> void:
	## Calibration of the active image: start (2-4 points), add / remove points,
	## per-point errors, quality verdict and the 2:1 isometric check.
	rv.add_child(UI.label("Calibrate: click points on the screenshot, then the same tile corners on the grid, in the same order. A corner or centre of a landmark snaps to it. Two points set position, rotation and scale; three or more also fix a stretched image, and four or more measure the error.", "Faint", true))
	var row2 := UI.hbox(6)
	for n in [2, 3, 4]:
		var cal := UI.button("%d points" % n, "crosshair", "Calibrate from %d new points (replaces this image's points)" % n)
		cal.disabled = locked
		cal.pressed.connect(func(): action.emit("ref_calibrate", n))
		row2.add_child(cal)
	rv.add_child(row2)
	var cal_v: Dictionary = view_state.get("ref_cal", {})
	if bool(cal_v.get("calibrated", false)):
		var verdict := str(cal_v.get("verdict", ""))
		var style := "Faint"
		if verdict == "good":
			style = "Dim"
		rv.add_child(UI.label(str(cal_v.get("text", "")), style, true))
		if not str(cal_v.get("iso_text", "")).is_empty():
			rv.add_child(UI.label(str(cal_v.get("iso_text", "")), "Faint", true))
		var rows: Array = cal_v.get("rows", [])
		for r: Dictionary in rows:
			var pr := UI.hbox(4)
			var t := "#%d" % (int(r["index"]) + 1)
			if float(r["tiles"]) >= 0.0:
				t += "  %.2f tile · %.1f px" % [float(r["tiles"]), float(r["px"])]
			if not str(r["landmark"]).is_empty():
				t += "  · %s %s%s" % [str(r["landmark"]), str(r["spot"]), " (approximate)" if bool(r["approximate"]) else ""]
			var lb := UI.label(t, "Dim")
			lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pr.add_child(lb)
			var rm := UI.icon_button("x", "Remove this point and refit")
			rm.disabled = locked or rows.size() <= 2
			rm.pressed.connect(func(): action.emit("ref_cal_remove", int(r["index"])))
			pr.add_child(rm)
			rv.add_child(pr)
		var row3 := UI.hbox(6)
		var add := UI.button("Add point", "plus", "Click one more point on the screenshot, then its tile corner")
		add.disabled = locked
		add.pressed.connect(func(): action.emit("ref_cal_add", null))
		row3.add_child(add)
		if not bool(cal_v.get("applied", true)):
			var re := UI.button("Re-apply", "undo-2", "Put the image back where its points say")
			re.disabled = locked
			re.pressed.connect(func(): action.emit("ref_cal_refit", null))
			row3.add_child(re)
		rv.add_child(row3)
		var show := CheckButton.new()
		show.text = "Show points and errors on the farm"
		show.button_pressed = bool(view_state.get("ref_cal_show", true))
		show.toggled.connect(func(on): action.emit("ref_cal_show", on))
		rv.add_child(show)
	elif str(cal_v.get("verdict", "")) == "legacy":
		rv.add_child(UI.label(str(cal_v.get("text", "")), "Faint", true))
	var status := str(view_state.get("ref_status", ""))
	if not status.is_empty():
		rv.add_child(UI.label(status, "Faint", true))


func _build_object_layers(s: EditorSession) -> void:
	## Show / dim / hide objects by category group: a way of looking only
	## (remembered in the settings; the layout and its file never change).
	var states := ObjectLayers.normalize(App.settings.get_v("object_layers"))
	var head := UI.hbox(6)
	var sec := UI.section("Object layers")
	sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sec)
	if not states.is_empty():
		var reset := UI.button("Show all", "eye", "Show every object again", "Ghost")
		reset.add_theme_font_size_override("font_size", 12)
		reset.pressed.connect(func(): action.emit("object_layers_reset", null))
		head.add_child(reset)
	_body.add_child(head)
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	var counts := ObjectLayers.counts(s.layout, s.db)
	for g in ObjectLayers.GROUPS:
		var gid: String = g[0]
		var row := UI.hbox(6)
		row.add_child(UI.icon_rect(str(g[2]), 16, UiTheme.c("text_dim")))
		var l := UI.label("%s  %s" % [g[1], UI.fmt_int(int(counts.get(gid, 0)))], "Dim")
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.custom_minimum_size.x = 60
		l.tooltip_text = "%s: %d object%s" % [g[1], int(counts.get(gid, 0)), "" if int(counts.get(gid, 0)) == 1 else "s"]
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(l)
		var seg := PlanUiKit.segmented([[ObjectLayers.SHOW, "Show", "Draw them normally"], [ObjectLayers.DIM, "Dim", "Draw them faded"],
			[ObjectLayers.HIDE, "Hide", "Don't draw them; they can't be clicked or selected"]], ObjectLayers.state_of(states, gid),
			func(st: String): action.emit("object_layer", [gid, st]))
		seg.set_meta("layer_group", gid)
		var pad := Vector4(7, 2, 7, 2)
		for b in seg.get_child(0).get_children():
			var btn := b as Button
			btn.add_theme_font_size_override("font_size", 12)
			btn.custom_minimum_size.x = 0
			btn.add_theme_stylebox_override("normal", UiTheme.box(Color.TRANSPARENT, 999, Color.TRANSPARENT, 0, pad))
			btn.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.c("elevated_hover"), 999, Color.TRANSPARENT, 0, pad))
			btn.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.c("accent") if btn.get_meta("id") == ObjectLayers.SHOW else (UiTheme.c("warn") if btn.get_meta("id") == ObjectLayers.DIM else UiTheme.c("danger")), 999, Color.TRANSPARENT, 0, pad))
			btn.add_theme_stylebox_override("hover_pressed", UiTheme.box(UiTheme.c("accent_hover") if btn.get_meta("id") == ObjectLayers.SHOW else (UiTheme.c("warn") if btn.get_meta("id") == ObjectLayers.DIM else UiTheme.c("danger")), 999, Color.TRANSPARENT, 0, pad))
		row.add_child(seg)
		v.add_child(row)
	v.add_child(UI.label("Only changes what you see: nothing is moved, deleted or saved differently.", "Faint", true))
	_body.add_child(card)


func _build_compare_mine() -> void:
	## Before / after with the real farm (plan.baseline): tints, arrows, ghosts.
	var ctx: PlanContext = App.plan_ctx
	_body.add_child(UI.section("Compare with my farm"))
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	if not ctx.has_baseline():
		v.add_child(UI.label("Take a snapshot of your real farm first (“My real farm”): then the farm shows what stays, what moves (arrows from the old spot), what is new and what goes.", "Dim", true))
		var b := UI.button("My real farm…", "house", "Snapshot of your farm as it is in Hay Day now (from this or another saved layout)")
		b.pressed.connect(func(): action.emit("baseline", null))
		v.add_child(b)
	else:
		var cb := CheckButton.new()
		cb.text = "Compare with my farm"
		cb.tooltip_text = "Tint unchanged, moved and new objects; ghosts where removed ones stood"
		cb.button_pressed = ctx.compare
		cb.toggled.connect(func(on): action.emit("compare_mine", on))
		v.add_child(cb)
		var c := ctx.compare_counts()
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 12)
		for k: Array in CompareLegend.KEYS:
			var h := UI.hbox(6)
			h.add_child(PlanUiKit.color_dot(k[2], 10))
			h.add_child(UI.label("%s %s" % [UI.fmt_int(int(c.get(k[0], 0))), k[1]], "Dim"))
			grid.add_child(h)
		v.add_child(grid)
		var b2 := UI.button("My real farm…", "house", "Retake or remove the snapshot", "Ghost")
		b2.pressed.connect(func(): action.emit("baseline", null))
		v.add_child(b2)
	_body.add_child(card)


func _build_view(s: EditorSession) -> void:
	_build_world_section(s)
	_body.add_child(UI.section("Layers"))
	var card := UI.card()
	var v := UI.vbox(2)
	card.add_child(v)
	for t in [["show_grid", "Tile grid", "G"], ["show_shadows", "Shadows", ""], ["show_labels", "Item names", "N"],
			["show_occupancy", "Occupied tiles", "O"], ["show_annotations", "Notes & zones", ""], ["hide_locked", "Hide locked land", ""],
			["edge_pan", "Edge scrolling", ""]]:
		var cb := CheckButton.new()
		cb.text = t[1] + ("   " + t[2] if not t[2].is_empty() else "")
		cb.button_pressed = bool(App.settings.get_v(t[0])) if App.settings.values.has(t[0]) else bool(view_state.get(t[0], false))
		cb.toggled.connect(func(on): action.emit("view", [t[0], on]))
		v.add_child(cb)
	_body.add_child(card)
	_build_object_layers(s)
	_body.add_child(UI.section("Planning layers"))
	var pc := UI.card()
	var pv := UI.vbox(2)
	pc.add_child(pv)
	for t in [["plan_show_areas", "Planning areas", "Area outlines, fills and names"],
			["plan_show_progress", "Progress marks", "A check on objects marked placed in Hay Day"],
			["plan_show_heatmap", "Cost heatmap", "Objects coloured by what they cost (legend in Plan › Budget)"],
			["plan_show_guide", "Guide step numbers", "The current guide step(s) and their numbers"],
			["budget_visible", "Budget card", "What the selection, area, phase or farm costs, in a corner of the canvas"]]:
		var cb := CheckButton.new()
		cb.text = t[1]
		cb.tooltip_text = t[2] + ". Never in exported pictures unless the export asks for it."
		cb.button_pressed = bool(App.settings.get_v(t[0]))
		cb.toggled.connect(func(on): action.emit("view", [t[0], on]))
		pv.add_child(cb)
	var mm := CheckButton.new()
	mm.text = "Overview map   Shift+M"
	mm.tooltip_text = "A small map of the farm in a canvas corner: click or drag on it to move the view"
	mm.button_pressed = bool(App.settings.get_v("minimap_visible"))
	mm.toggled.connect(func(on): action.emit("view", ["minimap_visible", on]))
	pv.add_child(mm)
	if bool(App.settings.get_v("minimap_visible")) and bool(view_state.get("minimap_no_room", false)):
		pv.add_child(UI.label("Hidden for now: the canvas is too small (close a side panel or lower the UI scale).", "Faint", true))
	var open := UI.button("Open the plan", "layers", "Budget, areas, phases, shopping list, checklist and guide (J)", "Ghost")
	open.pressed.connect(func(): action.emit("plan", "budget"))
	pv.add_child(open)
	_body.add_child(pc)
	_build_compare_mine()
	_body.add_child(UI.section("Screenshot references"))
	var rc := UI.card()
	var rv := UI.vbox(6)
	rc.add_child(rv)
	_build_reference_section(rv)
	_body.add_child(rc)
	_body.add_child(UI.section("Compare with another design"))
	var cc := UI.card()
	var cv := UI.vbox(6)
	cc.add_child(cv)
	var diff_txt := str(view_state.get("diff_summary", ""))
	if diff_txt.is_empty():
		cv.add_child(UI.label("Compare this layout with another saved design: additions, removals and moved objects are highlighted on the farm.", "Dim", true))
		var pick := UI.button("Compare with…", "git-compare")
		pick.pressed.connect(func(): action.emit("compare", null))
		cv.add_child(pick)
	else:
		cv.add_child(UI.label("vs. “%s”" % str(view_state.get("diff_name", "")), "Heading", true))
		cv.add_child(UI.label(diff_txt, "Dim", true))
		var legend := UI.label("Green = new here · red dashed = removed · blue = moved", "Faint", true)
		cv.add_child(legend)
		var delta: Dictionary = view_state.get("diff_delta", {})
		var keys := delta.keys()
		keys.sort_custom(func(a, b): return absi(delta[a]) > absi(delta[b]))
		for k in keys.slice(0, 10):
			var it := App.db.get_item(k)
			cv.add_child(UI.kv("%+d" % delta[k], it.name if it else k))
		var clr := UI.button("Stop comparing", "x")
		clr.pressed.connect(func(): action.emit("compare_clear", null))
		cv.add_child(clr)
	_body.add_child(cc)


static func skin_cost_text(lm: Landmark, skin_id: String) -> String:
	## "Appearance parts: 250,000 coins (from your game files)" for the chosen skin
	## preset; "" when no client data covers this kind or the skin has no parts.
	## Cosmetic only: never a second building, never part of the object budget.
	if App.prices == null or lm.skin_kind.is_empty() or App.prices.components(lm.skin_kind).is_empty():
		return ""
	var parts := {}
	for sk in lm.skins:
		if str(sk.get("id", "")) == skin_id and sk.get("parts") is Dictionary:
			parts = sk["parts"]
	if parts.is_empty():
		return ""
	var c := App.prices.skin_cost(lm.skin_kind, parts)
	var t := "Appearance parts: %s" % Currency.format_line(c["cost"], "nothing to buy (original parts)")
	if not (c["unknown"] as Array).is_empty():
		t += " + %d part%s without a price" % [(c["unknown"] as Array).size(), "" if (c["unknown"] as Array).size() == 1 else "s"]
	return t + " (from your game files; cosmetic: in the farm budget only when Plan › Budget › Design customization includes it)"
