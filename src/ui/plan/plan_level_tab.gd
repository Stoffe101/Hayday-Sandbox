class_name PlanLevelTab
extends PlanTab
## Level checklist (LevelChecklist): what can still be placed at the farm level —
## production buildings, animal homes, fields, fruit trees and bushes (no
## decorations). A headline sentence ("You can still place 2 more Smelters and a
## Popcorn Pot."), one card per group with a row per item (how many are left, all
## placed, over the limit, or not known), what unlocks next, and where the
## per-level counts come from. "+" picks the item for placing; a name with copies
## on the farm shows them. Opened with K, the top bar's checklist button or the
## Plan rail.

## Show rows whose copies are all placed (and trees without a limit); remembered
## while the app runs.
static var show_done := true

var _level_spin: SpinBox
var _headline: Label
var _note: Label
var _groups: VBoxContainer
var _upcoming: VBoxContainer
var _source: Label
var _done_chk: CheckBox
var _key := ""

## Current checklist (LevelChecklist.build), read by tests / the self-test.
var data: Dictionary = {}


func _init() -> void:
	tab_id = "level"
	title = "Level"
	icon = "clipboard-check"


func _build() -> void:
	var head := UI.card()
	var hv := UI.vbox(6)
	head.add_child(hv)
	var lr := UI.hbox(8)
	lr.add_child(UI.icon_rect("sprout", 18, UiTheme.c("text_dim")))
	lr.add_child(UI.label("Farm level"))
	_level_spin = SpinBox.new()
	_level_spin.min_value = AppSettings.LEVEL_MIN
	_level_spin.max_value = AppSettings.LEVEL_MAX
	_level_spin.step = 1
	_level_spin.custom_minimum_size.x = 110
	_level_spin.tooltip_text = "The farm level of this design (the same as the top bar's level; undoable)"
	_level_spin.value_changed.connect(_on_level)
	lr.add_child(_level_spin)
	lr.add_child(UI.spacer())
	hv.add_child(lr)
	_headline = PlanUiKit.wrap_label("", "Heading")
	hv.add_child(_headline)
	_note = PlanUiKit.wrap_label("", "Dim")
	hv.add_child(_note)
	_done_chk = CheckBox.new()
	_done_chk.text = "Show what is complete"
	_done_chk.tooltip_text = "Also list items whose copies are all placed, and trees / bushes"
	_done_chk.focus_mode = Control.FOCUS_NONE
	_done_chk.button_pressed = show_done
	_done_chk.toggled.connect(func(on: bool):
		show_done = on
		_render())
	hv.add_child(_done_chk)
	add_child(head)
	_groups = UI.vbox(8)
	add_child(_groups)
	var up := UI.card()
	var uv := UI.vbox(4)
	up.add_child(uv)
	uv.add_child(UI.label("Coming up", "Heading"))
	_upcoming = UI.vbox(2)
	uv.add_child(_upcoming)
	add_child(up)
	_source = PlanUiKit.wrap_label("", "Faint")
	add_child(_source)


func refresh() -> void:
	var lvl := RealisticAnalyzer.farm_level(ctx.layout())
	var key := "%d|%d|%d|%d" % [ctx.session.stack.version, lvl, ctx.prices.version if ctx.prices else -1, ctx.layout().get_instance_id()]
	if key == _key and not data.is_empty():
		return
	_key = key
	_level_spin.set_value_no_signal(lvl)
	data = LevelChecklist.build(ctx.layout(), ctx.db, ctx.prices, lvl)
	_render()


func _on_level(v: float) -> void:
	if ctx == null or ctx.session == null:
		return
	var lvl := clampi(int(v), AppSettings.LEVEL_MIN, AppSettings.LEVEL_MAX)
	if lvl == RealisticAnalyzer.farm_level(ctx.layout()):
		return
	var p := ctx.layout().profile.duplicate(true)
	p["level"] = lvl
	ctx.set_profile(p, "Set farm level")


func _render() -> void:
	if data.is_empty():
		return
	var lvl := int(data["level"])
	var s := str(data["summary"])
	if not s.is_empty():
		_headline.text = s
	elif (data["over"] as Array).is_empty():
		_headline.text = "Everything level %d allows is placed." % lvl if (data["unknown"] as Array).is_empty() \
			else "Nothing known is left to place at level %d." % lvl
	else:
		_headline.text = "Some items are over what level %d allows." % lvl
	var notes: PackedStringArray = []
	if not (data["over"] as Array).is_empty():
		notes.append("%d over the limit" % (data["over"] as Array).size())
	if not (data["unknown"] as Array).is_empty():
		notes.append("%d with an unknown count" % (data["unknown"] as Array).size())
	_note.text = ("Level %d · " % lvl) + (" · ".join(notes) if not notes.is_empty() else "planned (future) copies are not counted")
	UI.clear(_groups)
	for g: Dictionary in data["groups"]:
		var card := _group_card(g)
		if card != null:
			_groups.add_child(card)
	UI.clear(_upcoming)
	var up: Array = data["upcoming"]
	for r: Dictionary in up.slice(0, 8):
		_upcoming.add_child(_upcoming_row(r))
	if up.is_empty():
		_upcoming.add_child(UI.label("Nothing more unlocks in the data.", "Faint", true))
	_source.text = _source_text()


func _group_card(g: Dictionary) -> Control:
	var rows: Array = (g["rows"] as Array).filter(func(r): return show_done or not (str(r["status"]) in [LevelChecklist.FULL, LevelChecklist.NO_LIMIT]))
	var left := 0
	for r: Dictionary in g["rows"]:
		if str(r["status"]) == LevelChecklist.LEFT:
			left += int(r["left"])
	if rows.is_empty() and not show_done:
		return null
	var card := UI.card()
	var v := UI.vbox(4)
	card.add_child(v)
	var h := UI.hbox(8)
	var t := PlanUiKit.wrap_label(str(g["title"]), "Heading")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	if left > 0:
		h.add_child(PlanUiKit.badge("%d left" % left, "accent"))
	elif str(g["id"]) != "tree":
		h.add_child(PlanUiKit.badge("done", "faint"))
	v.add_child(h)
	if rows.is_empty():
		v.add_child(UI.label("All placed.", "Faint"))
	for r: Dictionary in rows:
		v.add_child(_row(r))
	if str(g["id"]) == "field":
		for r: Dictionary in g["rows"]:
			if str(r["status"]) == LevelChecklist.UNKNOWN:
				v.add_child(PlanUiKit.wrap_label("Fields per level come from your own game files: Asset Manager › Game data (import client prices).", "Faint"))
	return card


func _row(r: Dictionary) -> Control:
	var h := UI.hbox(6)
	var st := str(r["status"])
	var name_btn := UI.button(str(r["name"]), "", "", "Ghost")
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_btn.clip_text = true
	name_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_btn.custom_minimum_size.x = 60
	var placed := int(r["placed"])
	name_btn.tooltip_text = _row_tip(r)
	if placed > 0:
		name_btn.pressed.connect(_show_copies.bind(str(r["item"])))
	h.add_child(name_btn)
	var txt := status_text(r)
	var l := UI.label(txt, "Dim")
	l.add_theme_color_override("font_color", PlanUiKit.tone_color(_tone(st)))
	l.tooltip_text = name_btn.tooltip_text
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	# Never wider than the panel: a long status is cut short (the tooltip has it all).
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_stretch_ratio = 0.65
	l.custom_minimum_size.x = 48
	h.add_child(l)
	var add := UI.icon_button("plus", "Place a %s" % str(r["name"]), "Ghost", 16)
	add.disabled = st == LevelChecklist.LOCKED
	add.pressed.connect(func(): ctx.request_pick_item.emit(str(r["item"])))
	h.add_child(add)
	return h


static func status_text(r: Dictionary) -> String:
	## Short: "2 left (1/3)", "✓ all 2", "over: 3 of 2", "4 placed", "Lv 46", "? (max 3)".
	var placed := int(r["placed"])
	var planned := " +%d plan" % int(r["planned"]) if int(r["planned"]) > 0 else ""
	match str(r["status"]):
		LevelChecklist.LEFT:
			return "%d left (%d/%d)%s" % [int(r["left"]), placed, int(r["allowed"]), planned]
		LevelChecklist.FULL:
			return ("✓ all %d" % placed if placed > 1 else "✓ placed") + planned
		LevelChecklist.OVER:
			return "over: %d of %d%s" % [placed, int(r["allowed"]), planned]
		LevelChecklist.NO_LIMIT:
			return "%d placed%s" % [placed, planned]
		LevelChecklist.LOCKED:
			return "Lv %d · %d placed%s" % [int(r["next_level"]), placed, planned]
		LevelChecklist.LEVEL_UNKNOWN:
			return "%d placed · level ?%s" % [placed, planned]
	var up_to := " (max %d)" % int(r["max_total"]) if int(r["max_total"]) > 0 else ""
	return "%d placed · ?%s%s" % [placed, up_to, planned]


static func status_long(r: Dictionary) -> String:
	## The tooltip's first line: the status in words.
	var placed := int(r["placed"])
	match str(r["status"]):
		LevelChecklist.LEFT:
			return "%d of %d placed — %d more can be placed at this level" % [placed, int(r["allowed"]), int(r["left"])]
		LevelChecklist.FULL:
			return "All %d copies this level allows are placed" % int(r["allowed"])
		LevelChecklist.OVER:
			return "%d placed, but this level allows %d" % [placed, int(r["allowed"])]
		LevelChecklist.NO_LIMIT:
			return "%d placed — no copy limit known" % placed
		LevelChecklist.LOCKED:
			return "Unlocks at level %d (%d placed already)" % [int(r["next_level"]), placed]
		LevelChecklist.LEVEL_UNKNOWN:
			return "%d placed — its unlock level is not known" % placed
	var up_to := "; at most %d on a farm" % int(r["max_total"]) if int(r["max_total"]) > 0 else ""
	return "%d placed — how many this level allows is not known%s" % [placed, up_to]


static func _tone(st: String) -> String:
	match st:
		LevelChecklist.LEFT: return "accent"
		LevelChecklist.OVER, LevelChecklist.LOCKED: return "danger"
		LevelChecklist.UNKNOWN, LevelChecklist.LEVEL_UNKNOWN: return "warn"
	return "faint"


func _row_tip(r: Dictionary) -> String:
	var bits: PackedStringArray = [status_long(r)]
	if int(r["planned"]) > 0:
		bits.append("%d planned (future) cop%s not counted" % [int(r["planned"]), "y" if int(r["planned"]) == 1 else "ies"])
	match str(r["source"]):
		"game_data": bits.append("Copies per level from your game files")
		"research": bits.append("Copies per level from community research")
		"catalogue": bits.append("One copy, unlocked with the item")
	if int(r["max_total"]) > 0:
		bits.append("At most %d on a farm" % int(r["max_total"]))
	if int(r["next_level"]) > 0:
		var cw := _copy_word(r)
		bits.append("%s at level %d" % [cw.left(1).to_upper() + cw.substr(1), int(r["next_level"])])
	if int(r["placed"]) > 0:
		bits.append("Click the name to show the placed copies")
	return "\n".join(bits)


static func _copy_word(r: Dictionary) -> String:
	## "the 3rd Goat Yard" / "Cupcake Maker" (first copy = the item unlocks).
	var n := int(r["next_copy"])
	return str(r["name"]) if n <= 1 else "the %s %s" % [LevelChecklist.ordinal(n), str(r["name"])]


func _upcoming_row(r: Dictionary) -> Control:
	var h := UI.hbox(8)
	var lv := UI.label("Level %d" % int(r["next_level"]), "Dim")
	lv.custom_minimum_size.x = 72
	h.add_child(lv)
	var n := int(r["next_copy"])
	var t := PlanUiKit.wrap_label(str(r["name"]) if n <= 1 else "%s %s" % [LevelChecklist.ordinal(n), str(r["name"])])
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	return h


func _source_text() -> String:
	var n := {"game_data": 0, "research": 0}
	for g: Dictionary in data["groups"]:
		for r: Dictionary in g["rows"]:
			if n.has(str(r["source"])):
				n[str(r["source"])] += 1
	var parts: PackedStringArray = []
	if int(n["game_data"]) > 0:
		parts.append("your game files (%d items)" % int(n["game_data"]))
	if int(n["research"]) > 0:
		parts.append("community research (%d items)" % int(n["research"]))
	var src := ("Copies per level: " + " and ".join(parts) + ". ") if not parts.is_empty() else ""
	return src + "Counts never guessed: an unknown count says so. Decorations aren't listed."


func _show_copies(item_id: String) -> void:
	var uids: Array = []
	for o: PlacedObject in ctx.layout().objects.values():
		if o.item_id == item_id:
			uids.append(o.uid)
	if not uids.is_empty():
		ctx.request_focus.emit(uids, true)
