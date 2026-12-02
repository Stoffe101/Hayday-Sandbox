class_name EditorController
extends Node
## Translates pointer/keyboard input on the farm canvas into tool behaviour.
## One continuous gesture (drag-move, paint stroke, line, rectangle, erase
## stroke) always produces exactly one undo step.
##
## Fixed landmarks (FarmMap.landmarks, drawn as renderer world entries) are
## picked pixel-accurately with ObjectRenderer.pick_any(): hovering highlights
## one, clicking selects it (EditorSession.select_landmark), and trying to drag,
## erase, eyedrop or rotate one only emits `fixed_refused` with the session's
## friendly explanation (main.gd shows it near the cursor). Tile / box selection
## only ever selects placed objects.
##
## Select tool, drag on empty ground (setting "select_style"): "tiles" (default)
## selects the ground tiles between the press and the pointer — every object
## whose footprint stands on one of them joins the selection; Shift adds, Ctrl
## removes. "marquee" is the classic screen rectangle (Shift/Ctrl toggle).

signal status_changed(text: String)
signal hover_changed(tile: Vector2i, uid: int)
signal request_text(title: String, initial: String, callback: Callable)
signal request_context_menu(screen_pos: Vector2, uid: int)
signal plot_hovered(plot_id: String)
signal calibration_point(world: Vector2)
## An edit was refused because the target is a fixed landmark (text from
## EditorSession.explain_fixed; screen_pos = where the pointer is).
signal fixed_refused(text: String, screen_pos: Vector2)
## The hovered fixed landmark changed ("" = none).
signal landmark_hovered(id: String)
signal request_landmark_menu(screen_pos: Vector2, landmark_id: String)
## Right-click on a note's label: main shows Edit / Delete / Unpin.
signal request_note_menu(screen_pos: Vector2, note_index: int)
## The notes tool's drag added a planning area (its id).
signal area_created(area_id: String)

const DRAG_THRESHOLD := 5.0
## Up to this many dragged objects are previewed live by the renderer (depth
## sorted at the drop position); more use overlay ghosts, which stay cheap.
const LIVE_DRAG_MAX := 120
const LIFT_PX := 10.0
## Newly placed objects land from this height (ObjectRenderer.drop).
const PLACE_DROP_PX := 6.0
## Snap-to-valid only searches for selections up to this size.
const SNAP_MAX := 24
const BLOCKER_MAX := 40
## A second click within this distance and time goes one object deeper.
const CYCLE_SLOP_PX := 5.0
const CYCLE_WINDOW_MS := 2500

var camera: FarmCamera
var renderer: ObjectRenderer
var overlay: EditorOverlay
var ground: GroundLayer
var session: EditorSession

var _press_pos := Vector2.ZERO
var _press_tile := Vector2i.ZERO
var _press_button := 0
var _dragging := false
var _gesture := ""             ## pan | move | tiles | marquee | paint | line | rect | erase | erase_rect | zone | stamp
# Tile selection drag
var _tile_rect := Rect2i()
var _tile_op := "replace"      ## replace | add (Shift) | subtract (Ctrl)
var _tile_count := 0           ## objects the current rectangle covers
## The press landed on the selected ground: a drag moves the whole selection
## (even from an empty tile, or one covered by another object's art).
var _region_grab := false
## The press hit a selected object under another (unselected) object's art: a drag
## moves the selection; a plain click selects the top object, as usual.
var _sel_under := false
## The canvas control (main.gd) whose cursor shape the hover sets.
var cursor_control: Control
var _move_uids: Array = []
var _move_conn: Array = []        ## the dragged objects that join neighbours (fences, paths, ditches …)
var _conn_base := {}              ## …their shapes when the drag started (uid -> mask)
var _move_delta := Vector2i.ZERO
var _paint_objs: Array = []
var _paint_last := Vector2i(-99999, -99999)   ## last tile a paint stroke reached
var _group_pick := 0              ## clicked a member of the selected group: a click picks just it
var _stamp_ats: Array = []         ## paste stroke: top corners of the copies so far
var _stamp_rects: Array = []       ## …and the footprints they take
var _paint_tiles: Dictionary = {}
var _erase_uids: Dictionary = {}
var _space_down := false
var _last_mouse := Vector2.ZERO
var _hover_tile := Vector2i.ZERO
var _hover_uid := 0
var _hover_lm := ""
var _press_lm := ""            ## landmark under the pointer when the gesture started
var stamp_mode := false        ## pasting the clipboard
var calibrating := false       ## screenshot reference calibration clicks
var _press_world := Vector2.ZERO
var _alt_down := false
# Move drag
var _drag_raw := Vector2i.ZERO ## tile delta under the pointer (before snapping)
var _drag_snap := false
var _drag_live := false        ## renderer preview (else overlay ghosts)
var _drag_fresh := false       ## nothing shown yet for this drag
var drag_stats := {"moves": 0, "recomputes": 0}
# Overlapping objects
var _press_stack: Array = []   ## objects_here() at the press
var _press_repeat := false     ## this press is another click on the same spot
var _last_click_world := Vector2.ZERO
var _last_click_ms := -1000000
## objects_here() at the last right-click (main.gd lists it in the context menu).
var last_context_stack: Array = []


func _ready() -> void:
	if camera:
		camera.view_changed.connect(_on_camera_view_changed)


func _on_camera_view_changed() -> void:
	## The world moved under a still pointer: a drag must follow it.
	if session != null and _dragging and not _gesture in ["pan", "rpan"]:
		_update_drag(tile_at(_last_mouse), _last_mouse)
		overlay.cursor_world = world_at(_last_mouse)
		overlay.refresh()


func bind(s: EditorSession) -> void:
	session = s
	_cancel_gesture()
	stamp_mode = false
	_update_overlay_state()


func world_at(screen: Vector2) -> Vector2:
	return camera.screen_to_world(screen)


func tile_at(screen: Vector2) -> Vector2i:
	return Iso.world_to_tile(world_at(screen))


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func handle_input(event: InputEvent) -> bool:
	if session == null:
		return false
	if event is InputEventMouseButton:
		return _mouse_button(event)
	if event is InputEventMouseMotion:
		_mouse_motion(event)
		return true
	if event is InputEventMagnifyGesture:
		camera.zoom_at(_last_mouse, event.factor)
		return true
	if event is InputEventPanGesture:
		camera.pan_screen(-event.delta * 12.0)
		return true
	return false


func _mouse_button(e: InputEventMouseButton) -> bool:
	_last_mouse = e.position
	_alt_down = e.alt_pressed
	# High-precision wheels report fractions of a notch in `factor`.
	var notches := e.factor if e.factor > 0.0 else 1.0
	if e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
		camera.wheel_zoom(e.position, notches)
		return true
	if e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		camera.wheel_zoom(e.position, -notches)
		return true
	if e.pressed:
		camera.stop_motion()
	if e.button_index == MOUSE_BUTTON_MIDDLE or (e.button_index == MOUSE_BUTTON_LEFT and (_space_down or session.tool == "pan")):
		if e.pressed:
			_begin(e, "pan")
			camera.begin_user_pan()
		else:
			_end(e)
		return true
	if e.button_index == MOUSE_BUTTON_RIGHT:
		if e.pressed:
			_press_pos = e.position
			_press_button = MOUSE_BUTTON_RIGHT
			_gesture = "rpan"
			_dragging = false
		else:
			if not _dragging:
				_right_click(e.position)
			elif _gesture == "rpan":
				camera.end_user_pan()
			_cancel_gesture_soft()
		return true
	if e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and _note_press(e):
			return true
		if e.pressed:
			if e.double_click and session.tool == "select":
				_double_click(e.position)
				return true
			_left_press(e)
		else:
			_end(e)
		return true
	return false


func _begin(e: InputEventMouseButton, gesture: String) -> void:
	_group_pick = 0
	_press_pos = e.position
	_press_tile = tile_at(e.position)
	_press_world = world_at(e.position)
	_press_button = e.button_index
	_gesture = gesture
	_dragging = false


func _mouse_motion(e: InputEventMouseMotion) -> void:
	var prev := _last_mouse
	_last_mouse = e.position
	_alt_down = e.alt_pressed
	if _gesture == "pan" or (_gesture == "rpan" and (e.button_mask & MOUSE_BUTTON_MASK_RIGHT)):
		if _gesture == "rpan" and not _dragging and e.position.distance_to(_press_pos) > DRAG_THRESHOLD:
			_dragging = true
			camera.begin_user_pan()
		if _gesture == "pan" or _dragging:
			camera.pan_screen(e.position - prev)
		return
	if not _gesture.is_empty() and not _dragging and e.position.distance_to(_press_pos) > DRAG_THRESHOLD:
		_dragging = true
		_start_drag()
	var t := tile_at(e.position)
	_hover_tile = t
	if _dragging:
		_update_drag(t, e.position)
	else:
		_update_hover(t, e.position)
		_update_note_hover(e.position)
	overlay.cursor_world = world_at(e.position)
	overlay.refresh()


func pick_at(w: Vector2) -> Dictionary:
	## Top-most placed object or fixed landmark under a world point:
	## {"kind": "object" | "landmark" | "", "uid": int, "id": landmark id}.
	var r := renderer.pick_any(w)
	var kind := str(r.get("kind", ""))
	var lid := ""
	if kind == "landmark":
		lid = LandmarkView.id_of(str(r.get("key", "")))
		if lid.is_empty() or session.map == null or session.map.landmark(lid) == null:
			kind = ""
	return {"kind": kind, "uid": int(r.get("uid", 0)) if kind == "object" else 0, "id": lid}


func objects_here(w: Vector2) -> Array:
	## Everything under a world point, top-most first:
	## [{"kind": "object" | "landmark", "uid": int, "id": landmark id, "name": String}].
	var out: Array = []
	for r: Dictionary in renderer.pick_all(w):
		if str(r.get("kind", "")) == "landmark":
			var lid := LandmarkView.id_of(str(r.get("key", "")))
			var lm: Landmark = session.map.landmark(lid) if session.map != null and not lid.is_empty() else null
			if lm != null and lm.selectable:
				out.append({"kind": "landmark", "uid": 0, "id": lid, "name": lm.name})
		else:
			var o := session.layout.get_obj(int(r.get("uid", 0)))
			if o != null:
				var it := session.db.get_item(o.item_id)
				out.append({"kind": "object", "uid": o.uid, "id": "", "name": it.name if it else o.item_id + " (unknown)"})
	return out


func _selected_index(stack: Array) -> int:
	## Index in objects_here() of the first entry that is currently selected, or -1.
	for i in stack.size():
		var e: Dictionary = stack[i]
		if (e["kind"] == "landmark" and e["id"] == session.selected_landmark) or (e["kind"] == "object" and e["uid"] in session.selection):
			return i
	return -1


func select_stack_entry(e: Dictionary) -> void:
	## Selects one entry of objects_here() (click cycling, "Objects here" menu).
	if e.get("kind", "") == "landmark":
		session.select_landmark(str(e["id"]))
	else:
		session.select([int(e["uid"])])


func _is_repeat_click(w: Vector2) -> bool:
	return Time.get_ticks_msec() - _last_click_ms <= CYCLE_WINDOW_MS and w.distance_to(_last_click_world) * camera.current_zoom() <= CYCLE_SLOP_PX


func _whole_group_selected(uid: int) -> bool:
	var o := session.layout.get_obj(uid)
	if o == null or o.group_id == 0:
		return false
	var members := session.layout.expand_to_groups([uid])
	if members.size() < 2 or session.selection.size() != members.size():
		return false
	for m in members:
		if not m in session.selection:
			return false
	return true


func _finish_click(e: InputEventMouseButton) -> void:
	## Press and release without a drag: another click on the same spot selects
	## the next object down; a click on a member of the selected group picks just it.
	if _group_pick != 0:
		session.select([_group_pick], false, false)
		_group_pick = 0
		_last_click_world = _press_world
		_last_click_ms = Time.get_ticks_msec()
		return
	if _press_repeat and not (e.shift_pressed or e.ctrl_pressed) and _press_stack.size() >= 2:
		var i := _selected_index(_press_stack)
		if i >= 0:
			select_stack_entry(_press_stack[(i + 1) % _press_stack.size()])
	_last_click_world = _press_world
	_last_click_ms = Time.get_ticks_msec()


func _refuse_fixed(landmark_id: String, action: String, screen: Vector2) -> void:
	var why := session.explain_fixed(landmark_id, action)
	if not why.is_empty():
		fixed_refused.emit(why, screen)


func _update_hover(t: Vector2i, screen: Vector2) -> void:
	var w := world_at(screen)
	var uid := 0
	var lid := ""
	if session.tool in ["select", "erase", "pick"] and not stamp_mode:
		var hit := pick_at(w)
		uid = hit["uid"]
		lid = hit["id"]
	_hover_uid = uid
	overlay.hover_uid = uid
	if lid != _hover_lm:
		_hover_lm = lid
		var lm: Landmark = session.map.landmark(lid) if not lid.is_empty() else null
		overlay.landmark_hover = lm.rect() if lm else Rect2i()
		landmark_hovered.emit(lid)
	overlay.hover_tile = t
	overlay.show_hover_tile = session.tool in ["select", "annotate"]
	# Over the selected ground the whole selection can be dragged: say so with the cursor.
	var reg := session.selection_region
	var on_area := session.tool == "select" and _gesture.is_empty() and reg != null and reg.has(t) and not session.selection.is_empty()
	if on_area != overlay.region_hover:
		overlay.region_hover = on_area
		overlay.refresh()
	if cursor_control != null and session.tool == "select":
		cursor_control.mouse_default_cursor_shape = Control.CURSOR_MOVE if on_area else Control.CURSOR_ARROW
	overlay.line_tiles = []
	if session.tool == "place" or stamp_mode:
		_update_place_ghost(t)
	else:
		overlay.ghosts = []
		overlay.water_zones = []
		overlay.ghost_result = null
		overlay.cursor_text = ""
		overlay.cursor_reasons = PackedStringArray()
		_set_blockers(null)
	if session.tool == "measure" and _gesture.is_empty():
		var runs := session.free_runs(t)
		overlay.measure_hover = [t, runs]
		overlay.cursor_text = ("Free here: %d tiles along ↘ · %d along ↙" % [runs.x, runs.y]) if runs != Vector2i.ZERO else "Not free here"
	if session.tool == "land":
		var pid := session.map.plot_id_at(t)
		var blocked := not pid.is_empty() and not plot_unlock_block(pid).is_empty()
		if ground.highlight_plot != pid or ground.highlight_blocked != blocked:
			ground.highlight_plot = pid
			ground.highlight_blocked = blocked
			ground.queue_redraw()
		plot_hovered.emit(pid)
	hover_changed.emit(t, uid)
	_status_for_hover(t, uid)


func _status_for_hover(t: Vector2i, uid: int) -> void:
	var parts := PackedStringArray(["Tile %d, %d" % [t.x, t.y]])
	if overlay.region_hover:
		parts.append("Drag to move the %d selected objects" % session.selection.size())
	var k := session.map.kind_at(t)
	match k:
		FarmMap.Kind.PLOT:
			var pid := session.map.plot_id_at(t)
			var p := session.map.plot(pid)
			var open := session.map.is_plot_unlocked(pid, session.layout.unlocked_plots)
			var txt := "%s (%s)" % [p.get("name", "Plot"), "unlocked" if open else "locked"]
			if not open and session.tool == "land":
				var why := plot_unlock_block(pid)
				if not why.is_empty():
					txt += " · " + why
			parts.append(txt)
		FarmMap.Kind.ROAD: parts.append("Road")
		FarmMap.Kind.WATER: parts.append("Water")
		FarmMap.Kind.VOID: parts.append("Outside the farm")
		FarmMap.Kind.SCENERY, FarmMap.Kind.BLOCKED: parts.append("Restricted")
	if uid != 0:
		var o := session.layout.get_obj(uid)
		var it := session.db.get_item(o.item_id) if o else null
		if o:
			parts.append("%s · %d×%d%s%s" % [it.name if it else o.item_id + " (unknown)", o.size.x, o.size.y,
				" · locked" if o.locked else "", " · planned" if o.planned else ""])
	elif not _hover_lm.is_empty():
		var lm := session.map.landmark(_hover_lm)
		if lm:
			parts.append("%s · fixed landmark (part of the farm)" % lm.name)
	status_changed.emit("   ·   ".join(parts))


# ---------------------------------------------------------------------------
# Placement ghost
# ---------------------------------------------------------------------------

func ghost_origin(item: ItemDef, t: Vector2i) -> Vector2i:
	var sz := item.size_for(session.place_flipped and item.flippable)
	return t - Vector2i((sz.x - 1) / 2, (sz.y - 1) / 2)


func _set_blockers(r: PlacementRules.Result) -> void:
	## Outlines what stands in the way of `r` in red (null / ok: nothing).
	var uids: Array = []
	var rects: Array = []
	if r != null and not r.ok:
		uids = r.blocking_uids.keys().slice(0, BLOCKER_MAX)
		for lid in r.landmark_ids:
			var lm: Landmark = session.map.landmark(lid) if session.map else null
			if lm:
				rects.append(lm.rect())
	overlay.blocker_uids = uids
	overlay.blocker_rects = rects


func _result_reasons(r: PlacementRules.Result) -> PackedStringArray:
	return r.reasons(session.layout, session.db, session.map) if r != null and not r.ok else PackedStringArray()


func _update_place_ghost(t: Vector2i) -> void:
	if stamp_mode:
		var size := session.clipboard_size()
		var at := t - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
		var rects: Array = []
		var gs: Array = []
		var zones: Array = []
		for c in session.clipboard:
			var it := session.db.get_item(c["item"])
			gs.append({"item": it, "origin": at + (c["offset"] as Vector2i), "flipped": c["flipped"], "variant": c["variant"]})
			rects.append(Rect2i(at + (c["offset"] as Vector2i), c["size"]))
			zones.append(session.layout.zone_items.has(str(c["item"])))
		Connections.ghost_masks(session.layout, session.db, gs)   # a pasted line shows joined
		overlay.ghosts = gs
		overlay.water_zones = session.map.water_deco_zone_rects() if true in zones else []
		overlay.ghost_result = PlacementRules.check_stamp(session.layout, session.map, rects, {}, zones)
		overlay.cursor_text = "Paste %d object%s" % [gs.size(), "" if gs.size() == 1 else "s"]
		overlay.cursor_reasons = _result_reasons(overlay.ghost_result)
		_set_blockers(overlay.ghost_result)
		return
	var item := session.db.get_item(session.active_item)
	# Water decorations go only into the river's zones: show them while one is armed.
	overlay.water_zones = session.map.water_deco_zone_rects() if PlacementRules.is_zone_item(item) else []
	if item == null:
		overlay.ghosts = []
		overlay.ghost_result = null
		overlay.cursor_text = "Pick an item from the catalogue"
		overlay.cursor_reasons = PackedStringArray()
		_set_blockers(null)
		return
	var origin := ghost_origin(item, t)
	var flipped := session.place_flipped and item.flippable
	var g := {"item": item, "origin": origin, "flipped": flipped, "variant": session.place_variant}
	if not item.connect_group.is_empty():
		g["mask"] = _preview_mask(item, origin)
	overlay.ghosts = [g]
	var r := PlacementRules.check_item(session.layout, session.map, item, origin, flipped)
	overlay.ghost_result = r
	var txt := "%s · %d×%d" % [item.name, item.size_for(flipped).x, item.size_for(flipped).y]
	if not item.is_footprint_trusted():
		txt += " · size unverified"
	txt += cost_text(item.id, 1)
	overlay.cursor_text = txt
	overlay.cursor_reasons = _result_reasons(r)
	_set_blockers(r)


func _preview_mask(item: ItemDef, origin: Vector2i) -> int:
	var mask := 0
	for bit in Connections.DIRS:
		var n := session.layout.object_at(origin + (Connections.DIRS[bit] as Vector2i))
		if n:
			var nit := session.db.get_item(n.item_id)
			if nit and nit.connect_group == item.connect_group:
				mask |= bit
	return mask


# ---------------------------------------------------------------------------
# Press / drag / release per tool
# ---------------------------------------------------------------------------

func _left_press(e: InputEventMouseButton) -> void:
	_begin(e, "")
	var w := world_at(e.position)
	if calibrating:
		calibration_point.emit(w)
		return
	if e.alt_pressed and session.tool == "select" and not stamp_mode:
		# Alt+drag = select the GROUND under any art (Shift/Ctrl still add/remove);
		# Alt+click without a drag = eyedropper, as before.
		_tile_op = "subtract" if e.ctrl_pressed else ("add" if e.shift_pressed else "replace")
		_gesture = "alt_ground"
		return
	if e.alt_pressed and session.tool == "place":
		_eyedrop(w)
		return
	if stamp_mode:
		# Pasting: a click places one copy; a press-and-drag paints copies along the
		# stroke (copied path / ditch / fence pieces join up like a painted line).
		_gesture = "stamp"
		_stamp_ats = []
		_stamp_rects = []
		_paint_last = _press_tile
		_stamp_try(_press_tile)
		return
	_press_lm = ""
	match session.tool:
		"select":
			_tile_op = "replace"
			_region_grab = false
			_press_stack = objects_here(w)
			# On the selected ground (no Shift/Ctrl): a drag moves the whole selection,
			# whatever art covers the tile; a plain click still selects what it hits.
			var reg := session.selection_region
			if reg != null and reg.has(_press_tile) and not (e.shift_pressed or e.ctrl_pressed) and not session.selection.is_empty():
				_region_grab = true
				_gesture = "move"
				return
			var si := _selected_index(_press_stack)
			_sel_under = false
			if si > 0 and session.selection.size() > 1 and not (e.shift_pressed or e.ctrl_pressed):
				# A selected object is under the pointer, below another object's art: the
				# selection moves as a whole (dense gardens: trees overlap their neighbours).
				_sel_under = true
				_gesture = "move"
				return
			_press_repeat = si >= 0 and _press_stack.size() >= 2 and session.selection.size() <= 1 \
				and not (e.shift_pressed or e.ctrl_pressed) and _is_repeat_click(w)
			if _press_repeat:
				# Clicking the same spot again: keep the selection for now. A drag
				# moves what was selected; a plain release goes one object deeper.
				var cur: Dictionary = _press_stack[si]
				_press_lm = cur["id"]
				_gesture = "landmark" if cur["kind"] == "landmark" else "move"
				return
			var hit: Dictionary = _press_stack[0] if not _press_stack.is_empty() else {"kind": "", "uid": 0, "id": ""}
			var uid: int = hit["uid"]
			if hit["kind"] == "landmark":
				# Fixed landmark: select it (its own card in the inspector);
				# dragging it only explains that it is fixed.
				_press_lm = hit["id"]
				session.select_landmark(_press_lm)
				_gesture = "landmark"
			elif uid != 0:
				_group_pick = 0
				if e.shift_pressed or e.ctrl_pressed:
					session.select([uid], true)
				elif not uid in session.selection:
					session.select([uid])
				elif _whole_group_selected(uid):
					# The group is selected and one member is clicked again: a click (no
					# drag) picks just that member; a drag still moves the whole group.
					_group_pick = uid
				_gesture = "move"
			else:
				_gesture = _ground_gesture(e)
		"place":
			if e.ctrl_pressed:
				_gesture = "rect"
			elif e.shift_pressed or session.brush == "line":
				_gesture = "line"
			elif session.brush == "rect":
				_gesture = "rect"
			elif session.brush == "scatter":
				_gesture = "scatter"
				_preview_scatter(_press_tile)
			else:
				_gesture = "paint"
				_paint_objs = []
				_paint_tiles = {}
				_paint_at(_press_tile)
				_paint_last = _press_tile
		"measure":
			_gesture = "measure"
			overlay.measure = [_press_tile, _press_tile]
			overlay.measure_text = EditorOverlay.measure_label(_press_tile, _press_tile)
			overlay.refresh()
		"erase":
			_erase_uids = {}
			if e.shift_pressed:
				_gesture = "erase_rect"
			else:
				_gesture = "erase"
				_erase_at(w)
		"pick":
			_eyedrop(w)
		"land":
			_toggle_plot(session.map.plot_id_at(_press_tile), e.shift_pressed)
		"annotate":
			_gesture = "zone"


func _ground_gesture(e: InputEventMouseButton) -> String:
	## What a drag from empty ground does with the Select tool (and which way it combines).
	_tile_op = "subtract" if e.ctrl_pressed else ("add" if e.shift_pressed else "replace")
	return _ground_gesture_for(_tile_op)


func _ground_gesture_for(_op: String) -> String:
	return "marquee" if str(App.settings.get_v("select_style")) == "marquee" else "tiles"


func _keep_pickable() -> Callable:
	## Objects an object layer hides can't be picked, so they aren't selected either.
	if renderer == null or renderer.layer_hidden_count() == 0:
		return Callable()
	return func(u: int) -> bool: return not renderer.is_layer_hidden(u)


func _update_tiles(t: Vector2i) -> void:
	var r := Iso.rect_from_corners(_press_tile, t)
	if r == _tile_rect and overlay.tile_drag == r:
		return
	_tile_rect = r
	var found := TileRegion.rect_uids(session.layout, r, _keep_pickable())
	_tile_count = found.size()
	overlay.tile_drag = r
	overlay.tile_drag_op = _tile_op
	overlay.tile_drag_uids = found if found.size() <= EditorOverlay.TILE_PREVIEW_MAX else []
	var verb: String = {"add": "Add ", "subtract": "Remove "}.get(_tile_op, "")
	overlay.cursor_text = "%s%d × %d tiles · %s object%s" % [verb, r.size.x, r.size.y, UI.fmt_int(_tile_count), "" if _tile_count == 1 else "s"]


func _start_drag() -> void:
	if _gesture == "alt_ground":
		_gesture = "tiles"
		return
	if _gesture == "move" and session.selection.size() > 1:
		# A selection moves as a whole or not at all: never leave objects behind.
		var blockers := session.move_blockers()
		if not blockers.is_empty():
			_gesture = ""
			_region_grab = false
			overlay.blocker_uids = blockers   # outlined in red until the pointer moves on
			overlay.refresh()
			fixed_refused.emit(session.move_block_text(blockers), _press_pos)
			return
	match _gesture:
		"landmark":
			_refuse_fixed(_press_lm, "drag", _press_pos)
			_gesture = "landmark_held"
		"move":
			_move_uids = session.selection.duplicate() if session.selection.size() > 1 else session.editable_selection()
			if _move_uids.is_empty():
				_gesture = _ground_gesture_for(_tile_op) if session.selection.is_empty() else ""
				if not session.selection.is_empty():
					var why := session.move_refusal_message()
					if why.is_empty() or why.begins_with("Locked"):
						session.message.emit("Locked objects can't be moved — unlock with L", "warn")
					else:
						fixed_refused.emit(why, _press_pos)   # obstacles: subtle hint near the cursor
				return
			_move_conn = []
			_conn_base = {}
			for u in _move_uids:
				var mo := session.layout.get_obj(u)
				var mit := session.db.get_item(mo.item_id) if mo else null
				if mit and not mit.connect_group.is_empty():
					_move_conn.append(u)
					_conn_base[u] = Connections.mask_for(session.layout, session.db, mo)
			_move_delta = Vector2i.ZERO
			_drag_raw = Vector2i.ZERO
			_drag_snap = false
			_drag_fresh = true
			drag_stats = {"moves": 0, "recomputes": 0}
			_drag_live = _move_uids.size() <= LIVE_DRAG_MAX
			if _drag_live:
				renderer.set_drag_preview(_move_uids, Vector2i.ZERO)
				renderer.lift_to(_move_uids, LIFT_PX)
				overlay.begin_drag(_move_uids, LIFT_PX)
				overlay.water_zones = session.map.water_deco_zone_rects() if _moves_zone_item() else []
			else:
				renderer.set_hidden(_move_uids)


func _snap_wanted() -> bool:
	## The setting, flipped while Alt is held; never for big selections.
	return (bool(App.settings.get_v("drag_snap_valid")) != _alt_down) and _move_uids.size() <= SNAP_MAX


func _update_move(screen: Vector2) -> void:
	drag_stats["moves"] += 1
	var cont := Iso.world_to_grid(world_at(screen)) - Iso.world_to_grid(_press_world)
	var raw := DragMath.hysteresis(cont, _drag_raw)
	var snap := _snap_wanted()
	if raw == _drag_raw and snap == _drag_snap and not _drag_fresh:
		return
	_drag_raw = raw
	_drag_snap = snap
	_drag_fresh = false
	drag_stats["recomputes"] += 1
	_move_delta = raw
	var res := PlacementRules.check_group_move(session.layout, session.map, _move_uids, _move_delta)
	var snapped := false
	if snap and not res.ok:
		var near: Variant = DragMath.nearest_valid(raw, DragMath.SNAP_RADIUS, _move_fits)
		if near != null:
			_move_delta = near
			res = PlacementRules.check_group_move(session.layout, session.map, _move_uids, _move_delta)
			snapped = true
	if _drag_live:
		renderer.set_drag_preview(_move_uids, _move_delta)
		# Pieces that join their neighbours (fences, paths, ditches …) show the shape
		# they will have where they'd land, and the ones they leave or join too.
		# Only the connecting pieces matter (others never join anything).
		if not _move_conn.is_empty():
			renderer.set_preview_masks(Connections.move_preview_masks(session.layout, session.db, _move_conn, _move_delta, _conn_base))
		overlay.drag_delta = _move_delta
		overlay.drag_result = res
	else:
		# Big selections (outlined ghosts): pieces keep the shape they had when the drag
		# started (recomputing every shape per pointer event costs too much there); the
		# drop gives the exact shapes.
		var gs: Array = []
		for u in _move_uids:
			var o := session.layout.get_obj(u)
			if o != null:
				var g := {"item": session.db.get_item(o.item_id), "origin": o.origin + _move_delta, "flipped": o.flipped, "variant": o.variant}
				if _conn_base.has(u):
					g["mask"] = _conn_base[u]
				gs.append(g)
		overlay.ghosts = gs
		overlay.ghost_result = res
	_set_blockers(res)
	overlay.move_active = true
	overlay.move_delta = _move_delta
	overlay.move_ok = res.ok
	overlay.cursor_text = "Move %d · Δ %d, %d%s" % [_move_uids.size(), _move_delta.x, _move_delta.y, " · snapped" if snapped else ""]
	if not res.ok:
		overlay.cursor_text += " · can't drop here"
	overlay.cursor_reasons = _result_reasons(res)


func _move_fits(delta: Vector2i) -> bool:
	return PlacementRules.check_group_move(session.layout, session.map, _move_uids, delta).ok


func _stop_move_visuals() -> void:
	if _drag_live:
		renderer.clear_drag_preview()
		renderer.drop(_move_uids)   # lands where the drop (or the cancel) puts them
	else:
		renderer.set_hidden([])
	_drag_live = false
	overlay.end_drag()
	overlay.water_zones = []
	overlay.move_active = false
	overlay.move_delta = Vector2i.ZERO
	overlay.move_ok = true


func _update_drag(t: Vector2i, screen: Vector2) -> void:
	match _gesture:
		"move":
			_update_move(screen)
		"tiles":
			_update_tiles(t)
		"marquee", "erase_rect", "zone":
			var a := _press_world
			var b := world_at(screen)
			if _gesture == "marquee":
				overlay.marquee = Rect2(a, b - a)
			else:
				var r := Iso.rect_from_corners(_press_tile, t)
				overlay.marquee = Rect2()
				overlay.ghosts = []
				var res := PlacementRules.Result.new()
				for tt in Iso.tiles_of(r.position, r.size):
					res.tiles.append(tt)
					res.codes.append(PlacementRules.OCCUPIED if _gesture == "erase_rect" else PlacementRules.LOCKED_LAND)
				overlay.ghost_result = res
				overlay.cursor_text = "%d × %d" % [r.size.x, r.size.y]
		"paint":
			_paint_to(t)
		"scatter":
			_preview_scatter(t)
		"stamp":
			for tt in line4(_paint_last, t):
				_stamp_try(tt)
			_paint_last = t
			_preview_stamps()
		"measure":
			overlay.measure = [_press_tile, t]
			overlay.measure_text = EditorOverlay.measure_label(_press_tile, t)
			overlay.cursor_text = overlay.measure_text
		"line", "rect":
			_preview_multi(t)
		"erase":
			_erase_at(world_at(screen))


func _end(e: InputEventMouseButton) -> void:
	var g := _gesture
	var was_drag := _dragging
	_gesture = ""
	_dragging = false
	match g:
		"pan":
			camera.end_user_pan()
		"landmark":
			_finish_click(e)
		"move":
			if was_drag:
				_stop_move_visuals()
				if _move_delta != Vector2i.ZERO:
					var r := PlacementRules.check_group_move(session.layout, session.map, _move_uids, _move_delta)
					if r.ok:
						session.move_selection_region(_move_delta)
						session.execute(EditCommands.MoveObjects.new(_move_uids, _move_delta))
					else:
						session.message.emit("Can't drop here: " + r.message(session.layout, session.db, session.map), "warn")
			elif _region_grab or _sel_under:
				# A click on the selected ground / a selected object under other art: the
				# object on top is selected as usual; empty ground keeps the selection.
				if not _press_stack.is_empty():
					select_stack_entry(_press_stack[0])
				_finish_click(e)
			else:
				_finish_click(e)
			_region_grab = false
			_sel_under = false
			_move_uids = []
			_move_conn = []
			_conn_base = {}
			overlay.ghosts = []
			overlay.ghost_result = null
		"alt_ground":
			_eyedrop(_press_world)   # Alt+click without a drag
		"tiles":
			if was_drag:
				session.select_tiles(Iso.rect_from_corners(_press_tile, tile_at(e.position)), _tile_op, _keep_pickable())
			elif _tile_op == "replace":
				session.clear_selection()
			_clear_tiles()
		"marquee":
			if was_drag:
				var uids := renderer.uids_in_world_rect(overlay.marquee.abs())
				session.select(uids, e.shift_pressed or e.ctrl_pressed)
			elif not (e.shift_pressed or e.ctrl_pressed):
				session.clear_selection()
			overlay.marquee = Rect2()
		"paint":
			_commit_paint()
		"scatter":
			overlay.ghosts = []
			overlay.ghost_result = null
			var n := session.scatter_place(Iso.rect_from_corners(_press_tile, tile_at(e.position)))
			if n > 0:
				session.message.emit("Scattered %d objects — Re-roll in the inspector for another arrangement" % n, "info")
		"measure":
			pass   # the measurement stays on screen until the next press / Esc
		"line", "rect":
			_commit_multi(tile_at(e.position))
		"erase":
			_commit_erase()
		"erase_rect":
			var r := Iso.rect_from_corners(_press_tile, tile_at(e.position))
			for u in session.layout.uids_in_rect(r):
				if not renderer.is_layer_hidden(u):   # hidden layers are out of reach
					_erase_uids[u] = true
			_commit_erase()
		"zone":
			var r := Iso.rect_from_corners(_press_tile, tile_at(e.position))
			_create_annotation(r, was_drag)
		"stamp":
			if was_drag and not _stamp_ats.is_empty():
				_commit_stamp_stroke()
			else:
				_commit_stamp()
			_stamp_ats = []
			_stamp_rects = []
	overlay.line_tiles = []
	overlay.cursor_text = ""
	overlay.cursor_reasons = PackedStringArray()
	_set_blockers(null)
	_update_hover(tile_at(e.position), e.position)
	overlay.refresh()


func _clear_tiles() -> void:
	_region_grab = false
	_sel_under = false
	_tile_rect = Rect2i()
	_tile_count = 0
	if overlay:
		overlay.tile_drag = Rect2i()
		overlay.tile_drag_uids = []


func _cancel_gesture() -> void:
	if renderer and _gesture == "move" and _dragging:
		_stop_move_visuals()
	_clear_tiles()
	if _gesture == "pan" or (_gesture == "rpan" and _dragging):
		camera.end_user_pan()
	_gesture = ""
	_press_lm = ""
	_dragging = false
	_move_uids = []
	_move_conn = []
	_conn_base = {}
	_paint_objs = []
	_paint_last = Vector2i(-99999, -99999)
	if overlay:
		overlay.scatter_area = Rect2i()
		overlay.ghosts = []
		overlay.ghost_result = null
		overlay.marquee = Rect2()
		overlay.line_tiles = []
		overlay.cursor_text = ""
		overlay.cursor_reasons = PackedStringArray()
		overlay.blocker_uids = []
		overlay.blocker_rects = []
		overlay.refresh()


func _cancel_gesture_soft() -> void:
	_gesture = ""
	_dragging = false


func cancel_gesture() -> bool:
	## Cancels a drag / stroke in progress only (undo and redo use this; Esc uses cancel()).
	if _gesture.is_empty():
		return false
	_cancel_gesture()
	return true


func cancel() -> bool:
	## Esc: cancel the innermost thing. Returns true if something was cancelled.
	if calibrating:
		calibrating = false
		return true
	if not _gesture.is_empty():
		_cancel_gesture()
		return true
	if stamp_mode:
		stamp_mode = false
		_cancel_gesture()
		return true
	if session.tool != "select":
		session.set_tool("select")
		return true
	if session.has_selection():
		session.clear_selection()
		return true
	return false


# --- place tool ---------------------------------------------------------------

func _paint_to(t: Vector2i) -> void:
	## Paints every tile between the last one and `t` along a 4-connected line: a quick
	## stroke leaves no gaps, and a diagonal one is a staircase whose pieces share an
	## edge (paths, ditches and fences join; corners alone don't connect).
	if _paint_last.x == -99999:
		_paint_at(t)
	else:
		for tt in line4(_paint_last, t):
			_paint_at(tt)
	_paint_last = t


static func line4(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	## Tiles from a (exclusive) to b (inclusive), one axis step at a time, staying
	## as close as possible to the straight line.
	var out: Array[Vector2i] = []
	var dx := absi(b.x - a.x)
	var dy := absi(b.y - a.y)
	var sx := signi(b.x - a.x)
	var sy := signi(b.y - a.y)
	var p := a
	var ix := 0
	var iy := 0
	while ix < dx or iy < dy:
		if iy >= dy or (ix < dx and (0.5 + ix) * dy < (0.5 + iy) * dx):
			p.x += sx
			ix += 1
		else:
			p.y += sy
			iy += 1
		out.append(p)
	return out


func _paint_at(t: Vector2i) -> void:
	var item := session.db.get_item(session.active_item)
	if item == null:
		return
	if not item.can_place():
		var why := session.item_block_reason(item.id)
		session.message.emit(why if not why.is_empty() else item.not_placeable_reason(), "warn")
		return
	var origin := ghost_origin(item, t)
	var flipped := session.place_flipped and item.flippable
	var rects: Array = []
	for o: PlacedObject in _paint_objs:
		rects.append(o.rect())
	var r := Rect2i(origin, item.size_for(flipped))
	rects.append(r)
	var res := PlacementRules.check_stamp(session.layout, session.map, rects, {}, PlacementRules.is_zone_item(item))
	if not res.ok:
		if _paint_objs.is_empty() and not _dragging:
			session.message.emit(PlacementRules.check_item(session.layout, session.map, item, origin, flipped).message(session.layout, session.db, session.map), "warn")
		return
	var o := session.make_object(item, origin)
	_paint_objs.append(o)
	var gs: Array = []
	for po: PlacedObject in _paint_objs:
		gs.append({"item": item, "origin": po.origin, "flipped": po.flipped, "variant": po.variant})
	Connections.ghost_masks(session.layout, session.db, gs)   # the stroke shows joined
	overlay.ghosts = gs
	overlay.ghost_result = null
	overlay.cursor_text = "%d × %s%s" % [_paint_objs.size(), item.name, cost_text(item.id, _paint_objs.size())]
	overlay.cursor_world = Iso.tile_center(t)
	overlay.refresh()


var _cost_counts: Dictionary = {}
var _cost_key := ""


func cost_text(item_id: String, count: int) -> String:
	## " · 1,200 coins" for the next `count` copies of an item in the open design
	## (rising prices included), " · price unknown" / " · can't be bought" when
	## the price book has none. "" without prices.
	if App.prices == null or count <= 0 or session == null:
		return ""
	var key := "%d/%d" % [session.get_instance_id(), session.stack.version]
	if key != _cost_key:
		_cost_key = key
		_cost_counts = session.layout.item_counts(true)
	if App.prices.is_not_buyable(item_id):
		return " · can't be bought"
	var p := App.prices.price_of_copies(item_id, int(_cost_counts.get(item_id, 0)) + 1, count)
	if int(p["known"]) == 0:
		return " · price unknown"
	var t := " · " + Currency.format_line(p["cost"], "free")
	if int(p["unknown"]) > 0:
		t += " + %d unknown" % int(p["unknown"])
	return t


func _commit_paint() -> void:
	_paint_last = Vector2i(-99999, -99999)
	if _paint_objs.is_empty():
		return
	var item := session.db.get_item(session.active_item)
	_land(session.place_objects(_paint_objs, "Place %s" % item.name if _paint_objs.size() == 1 else "Paint %d × %s" % [_paint_objs.size(), item.name]))
	App.settings.push_recent("recent_items", item.id)
	_paint_objs = []
	overlay.ghosts = []


func _preview_scatter(t: Vector2i) -> void:
	var area := Iso.rect_from_corners(_press_tile, t)
	var gs: Array = []
	for e: Dictionary in session.scatter_plan(area):
		gs.append({"item": e["item"], "origin": e["origin"], "flipped": e["flipped"], "variant": ""})
	overlay.ghosts = gs
	overlay.ghost_result = null
	overlay.marquee = Rect2()
	overlay.scatter_area = area
	overlay.cursor_text = "Scatter %d × %d tiles · %d objects · density %d%%" % [area.size.x, area.size.y, gs.size(), int(session.scatter_density * 100)]


func _multi_origins(item: ItemDef, t: Vector2i) -> Array:
	var flipped := session.place_flipped and item.flippable
	var sz := item.size_for(flipped)
	var a := ghost_origin(item, _press_tile)
	var b := ghost_origin(item, t)
	var out: Array = []
	if _gesture == "line":
		var d := b - a
		if absi(d.x) >= absi(d.y):
			var steps := absi(d.x) / sz.x
			for i in range(steps + 1):
				out.append(a + Vector2i(i * sz.x * signi(d.x) if d.x != 0 else 0, 0))
		else:
			var steps := absi(d.y) / sz.y
			for i in range(steps + 1):
				out.append(a + Vector2i(0, i * sz.y * signi(d.y)))
	else:
		var nx := absi(b.x - a.x) / sz.x + 1
		var ny := absi(b.y - a.y) / sz.y + 1
		var sx := signi(b.x - a.x) if b.x != a.x else 1
		var sy := signi(b.y - a.y) if b.y != a.y else 1
		for j in ny:
			for i in nx:
				out.append(a + Vector2i(i * sz.x * sx, j * sz.y * sy))
	return out


func _preview_multi(t: Vector2i) -> void:
	var item := session.db.get_item(session.active_item)
	if item == null:
		return
	var flipped := session.place_flipped and item.flippable
	var origins := _multi_origins(item, t)
	var gs: Array = []
	var rects: Array = []
	for o in origins:
		var g := {"item": item, "origin": o, "flipped": flipped, "variant": session.place_variant}
		gs.append(g)
		rects.append(Rect2i(o, item.size_for(flipped)))
	overlay.ghosts = gs
	var zone := PlacementRules.is_zone_item(item)
	overlay.ghost_result = PlacementRules.check_stamp(session.layout, session.map, rects, {}, zone)
	var valid := 0
	for r in rects:
		if PlacementRules.check_rect(session.layout, session.map, r, {}, true, zone).ok:
			valid += 1
	overlay.cursor_text = "%d × %s · %d fit%s" % [origins.size(), item.name, valid, cost_text(item.id, valid)]


func _commit_multi(t: Vector2i) -> void:
	var item := session.db.get_item(session.active_item)
	if item == null:
		return
	var objs: Array = []
	var rects: Array = []
	var skipped := 0
	for o in _multi_origins(item, t):
		var r := Rect2i(o, item.size_for(session.place_flipped and item.flippable))
		if PlacementRules.check_stamp(session.layout, session.map, rects + [r], {}, PlacementRules.is_zone_item(item)).ok:
			rects.append(r)
			objs.append(session.make_object(item, o))
		else:
			skipped += 1
	overlay.ghosts = []
	overlay.ghost_result = null
	if objs.is_empty():
		session.message.emit("Nothing fits there", "warn")
		return
	_land(session.place_objects(objs, "%s %d × %s" % ["Line" if _gesture == "line" else "Fill", objs.size(), item.name]))
	App.settings.push_recent("recent_items", item.id)
	if skipped > 0:
		session.message.emit("Placed %d, skipped %d blocked spot%s" % [objs.size(), skipped, "" if skipped == 1 else "s"], "info")


func _stamp_try(t: Vector2i) -> void:
	## Paste stroke: a copy centred on tile t, if it fits and doesn't overlap the copies
	## already in the stroke.
	var size := session.clipboard_size()
	var at := t - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
	var rects: Array = []
	var zones: Array = []
	for c in session.clipboard:
		var r := Rect2i(at + (c["offset"] as Vector2i), c["size"])
		for q: Rect2i in _stamp_rects:
			if q.intersects(r):
				return
		rects.append(r)
		zones.append(session.layout.zone_items.has(str(c["item"])))
	if not PlacementRules.check_stamp(session.layout, session.map, rects, {}, zones).ok:
		return
	_stamp_ats.append(at)
	_stamp_rects.append_array(rects)


func _preview_stamps() -> void:
	var gs: Array = []
	for at: Vector2i in _stamp_ats:
		for c in session.clipboard:
			gs.append({"item": session.db.get_item(c["item"]), "origin": at + (c["offset"] as Vector2i), "flipped": c["flipped"], "variant": c["variant"]})
	Connections.ghost_masks(session.layout, session.db, gs)
	overlay.ghosts = gs
	overlay.ghost_result = null
	overlay.cursor_text = "Paste %d cop%s" % [_stamp_ats.size(), "y" if _stamp_ats.size() == 1 else "ies"]


func _commit_stamp_stroke() -> void:
	var objs: Array = []
	for at: Vector2i in _stamp_ats:
		objs.append_array(session.clipboard_objects(at))
	overlay.ghosts = []
	if objs.is_empty():
		return
	var uids := session.place_objects(objs, "Paste %d copies" % _stamp_ats.size())
	session.select(uids, false, false)
	_land(uids)


func _commit_stamp() -> void:
	var size := session.clipboard_size()
	var t := _hover_tile
	var at := t - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
	var rects: Array = []
	var zones: Array = []
	for c in session.clipboard:
		rects.append(Rect2i(at + (c["offset"] as Vector2i), c["size"]))
		zones.append(session.layout.zone_items.has(str(c["item"])))
	var r := PlacementRules.check_stamp(session.layout, session.map, rects, {}, zones)
	if not r.ok:
		session.message.emit("Can't paste here: " + r.message(session.layout, session.db, session.map), "warn")
		return
	var uids := session.place_objects(session.clipboard_objects(at), "Paste %d object%s" % [rects.size(), "" if rects.size() == 1 else "s"])
	session.select(uids, false, false)
	_land(uids)


func _land(uids: Array) -> void:
	## Newly placed objects drop the last few pixels onto their tiles (feel only;
	## instant at Ambient animation Off, never part of the undo step).
	if renderer != null and not uids.is_empty():
		renderer.drop(uids, PLACE_DROP_PX)


# --- erase / pick / land / annotate ---------------------------------------------

func _erase_at(w: Vector2) -> void:
	var hit := pick_at(w)
	if hit["kind"] == "landmark":
		_refuse_fixed(hit["id"], "erase", camera.world_to_screen(w))
		return
	var uid: int = hit["uid"]
	if uid == 0 or _erase_uids.has(uid):
		return
	var o := session.layout.get_obj(uid)
	if o.locked:
		session.message.emit("That object is locked", "warn")
		return
	_erase_uids[uid] = true
	var keys := _erase_uids.keys()
	renderer.set_hidden(keys)


func _commit_erase() -> void:
	renderer.set_hidden([])
	var uids: Array = []
	for u in _erase_uids:
		var o := session.layout.get_obj(u)
		if o and not o.locked:
			uids.append(u)
	_erase_uids = {}
	overlay.ghost_result = null
	if not uids.is_empty():
		session.execute(EditCommands.RemoveObjects.new(uids, "Erase %d object%s" % [uids.size(), "" if uids.size() == 1 else "s"]))


func _eyedrop(w: Vector2) -> void:
	var hit := pick_at(w)
	if hit["kind"] == "landmark":
		_refuse_fixed(hit["id"], "copy", camera.world_to_screen(w))
		return
	var uid: int = hit["uid"]
	if uid == 0:
		return
	var o := session.layout.get_obj(uid)
	if o == null or session.db.get_item(o.item_id) == null:
		return
	session.set_active_item(o.item_id)
	session.place_flipped = o.flipped
	session.place_variant = o.variant
	session.message.emit("Picked %s" % session.db.get_item(o.item_id).name, "info")


func plot_unlock_block(pid: String) -> String:
	## Why the plot can't be unlocked right now ("" = it can): in Realistic
	## mode a plot whose known level requirement is above the farm level
	## ("Requires level 45"). Creative mode is the full sandbox.
	if session.layout.mode != FarmLayout.MODE_REALISTIC or pid.is_empty():
		return ""
	if session.map.is_plot_unlocked(pid, session.layout.unlocked_plots):
		return ""
	var info := RealisticAnalyzer.plot_level_info(session.map, pid, RealisticAnalyzer.farm_level(session.layout))
	return "" if bool(info["ok"]) else str(info["reason"])


func _toggle_plot(pid: String, all_mode: bool) -> void:
	var map := session.map
	var old := session.layout.unlocked_plots.keys()
	var unlocked := map.canonical_unlocked(session.layout.unlocked_plots)
	var new_list: Array = unlocked.keys()
	var realistic := session.layout.mode == FarmLayout.MODE_REALISTIC
	var label := ""
	if all_mode:
		var all_open := true
		for p in map.all_plot_ids():
			all_open = all_open and unlocked.has(p)
		if all_open:
			new_list = []
			label = "Lock all land"
		else:
			new_list = []
			var skipped := 0
			for p in map.all_plot_ids():
				if unlocked.has(p) or plot_unlock_block(p).is_empty():
					new_list.append(p)
				else:
					skipped += 1
			label = "Unlock all land"
			if skipped > 0:
				session.message.emit("%d plot%s need a higher farm level and stay locked" % [skipped, "" if skipped == 1 else "s"], "info")
	elif pid.is_empty():
		return
	elif map.is_plot_unlocked(pid, unlocked):
		new_list.erase(map.resolve_plot_id(pid))
		label = "Lock " + str(map.plot(pid).get("name", pid))
	else:
		var why := plot_unlock_block(pid)
		if not why.is_empty():
			session.message.emit("%s: %s (your farm is level %d)" % [str(map.plot(pid).get("name", pid)), why, RealisticAnalyzer.farm_level(session.layout)], "warn")
			return
		var cid := map.resolve_plot_id(pid)
		new_list.append(cid)
		label = "Unlock " + str(map.plot(pid).get("name", pid))
		if realistic and not cid in map.unlockable_plots(unlocked):
			session.message.emit("Note: in the game this plot only unlocks after a neighbouring plot", "warn")
	# Ids of other maps (kept by the layout) stay as they are.
	for k in old:
		if not map.has_plot(str(k)) and not k in new_list:
			new_list.append(k)
	session.execute(EditCommands.SetLand.new(old, new_list, label))


func annotation_at(t: Vector2i) -> int:
	## Index of the topmost annotation covering tile t (where it is now), or -1.
	return Notes.index_at(session.layout, t)


func _update_note_hover(screen: Vector2) -> void:
	## The note label under the pointer shows its × (delete); the pointer becomes a hand on it.
	var nh := overlay.note_hit(world_at(screen))
	var idx := int(nh.get("index", -1))
	if idx != overlay.hover_note:
		overlay.hover_note = idx
	var was := note_close_hover
	note_close_hover = str(nh.get("part", "")) == "close"
	if cursor_control != null and note_close_hover:
		cursor_control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif cursor_control != null and was and session.tool == "select":
		cursor_control.mouse_default_cursor_shape = Control.CURSOR_ARROW


var note_close_hover := false   ## the pointer is on a note's × (main shows a hand cursor)


func _note_press(e: InputEventMouseButton) -> bool:
	## A press on a note's label: its × (or the Erase tool) deletes the note, a double-click
	## (or the Notes tool) edits it. Anything else falls through to what is underneath.
	if stamp_mode or session.tool in ["place", "pan"]:
		return false
	var nh := overlay.note_hit(world_at(e.position))
	if nh.is_empty():
		return false
	var idx := int(nh["index"])
	if nh["part"] == "close" or session.tool == "erase":
		delete_note(idx)
		return true
	if e.double_click or session.tool == "annotate":
		edit_note(idx)
		return true
	return false


func delete_note(idx: int) -> void:
	## One undo step.
	if idx < 0 or idx >= session.layout.annotations.size():
		return
	var old := session.layout.annotations.duplicate(true)
	session.execute(EditCommands.SetAnnotations.new(old, Notes.without(old, idx), "Delete note"))
	overlay.hover_note = -1
	note_close_hover = false
	overlay.refresh()


func unpin_note(idx: int) -> void:
	## The note stays where it is and no longer follows its object / group (one undo step).
	if idx < 0 or idx >= session.layout.annotations.size():
		return
	var old := session.layout.annotations.duplicate(true)
	session.execute(EditCommands.SetAnnotations.new(old, Notes.unpinned(session.layout, old, idx), "Unpin note"))


func edit_note(idx: int) -> void:
	if idx >= 0 and idx < session.layout.annotations.size():
		_edit_annotation(idx)


func _edit_annotation(idx: int) -> void:
	var a: Dictionary = session.layout.annotations[idx]
	request_text.emit("Edit note (clear the text to delete it)", str(a.get("text", "")), func(text: String):
		var old := session.layout.annotations.duplicate(true)
		var list := session.layout.annotations.duplicate(true)
		if text.strip_edges().is_empty():
			list.remove_at(idx)
			session.execute(EditCommands.SetAnnotations.new(old, list, "Delete note"))
		else:
			list[idx]["text"] = text.strip_edges()
			session.execute(EditCommands.SetAnnotations.new(old, list, "Edit note")))


func _create_annotation(r: Rect2i, as_zone: bool) -> void:
	if as_zone:
		_create_area(r)
		return
	var existing := annotation_at(r.position)
	if existing >= 0:
		_edit_annotation(existing)
		return
	var kind := Notes.KIND
	request_text.emit("Note text", "", func(text: String):
		if text.strip_edges().is_empty() and not as_zone:
			return
		var old := session.layout.annotations.duplicate(true)
		var list := session.layout.annotations.duplicate(true)
		var colors := ["#4b7fc4", "#e0853a", "#8a62b5", "#3e9e9a", "#c75d8e", "#6aa84f"]
		# On an object (or a group member) the note is pinned to it and moves with it.
		var note := Notes.make(session.layout, session.layout.next_annotation, r, text.strip_edges(),
			colors[session.layout.next_annotation % colors.size()])
		list.append(note)
		session.layout.next_annotation += 1
		session.execute(EditCommands.SetAnnotations.new(old, list, "Add " + kind)))


func _create_area(r: Rect2i) -> void:
	## Dragging with the notes tool marks a planning area (docs/PLANNING.md §3):
	## one undoable SetPlanning step once it has a name (empty = "Area N").
	var plan := session.layout.planning
	request_text.emit("Area name", PlanScope.next_area_name(plan), func(text: String):
		var cur := session.layout.planning
		var nm := text.strip_edges()
		if nm.is_empty():
			nm = PlanScope.next_area_name(cur)
		session.execute(EditCommands.SetPlanning.new(cur, PlanDoc.with_area(cur, PlanScope.rect_area(r, nm)), "Add area “%s”" % nm))
		area_created.emit(str(PlanDoc.areas(session.layout.planning).back().get("id", ""))))


func _right_click(screen: Vector2) -> void:
	var nh := overlay.note_hit(world_at(screen))
	if not nh.is_empty() and not stamp_mode and session.tool != "place":
		request_note_menu.emit(screen, int(nh["index"]))
		return
	if stamp_mode or session.tool == "place":
		stamp_mode = false
		session.set_tool("select")
		_cancel_gesture()
		return
	last_context_stack = objects_here(world_at(screen))
	var si := _selected_index(last_context_stack)
	if si >= 0 and last_context_stack[si]["kind"] != "object":
		si = 0     # a selected landmark must not grab clicks meant for objects in front
	var hit: Dictionary = {"kind": "", "uid": 0, "id": ""}
	if not last_context_stack.is_empty():
		hit = last_context_stack[maxi(si, 0)]
	if hit["kind"] == "landmark":
		session.select_landmark(hit["id"])
		request_landmark_menu.emit(screen, hit["id"])
		return
	var uid: int = hit["uid"]
	if uid != 0 and not uid in session.selection:
		session.select([uid])
	request_context_menu.emit(screen, uid)


func _double_click(screen: Vector2) -> void:
	var hit := pick_at(world_at(screen))
	if hit["kind"] == "landmark":
		session.select_landmark(hit["id"])
		return
	var uid: int = hit["uid"]
	if uid == 0:
		return
	var o := session.layout.get_obj(uid)
	var same: Array = []
	for p: PlacedObject in session.layout.objects.values():
		if p.item_id == o.item_id:
			same.append(p.uid)
	session.select(same, false, false)
	session.message.emit("Selected all %d × %s" % [same.size(), session.db.get_item(o.item_id).name if session.db.get_item(o.item_id) else o.item_id], "info")


func start_stamp() -> void:
	if session.clipboard.is_empty():
		session.message.emit("Clipboard is empty", "warn")
		return
	stamp_mode = true
	session.set_tool("select")
	_update_place_ghost(_hover_tile)
	overlay.refresh()


func clear_hover() -> void:
	## Pointer left the canvas: forget the hovered object / landmark.
	_hover_uid = 0
	if not _hover_lm.is_empty():
		_hover_lm = ""
		overlay.landmark_hover = Rect2i()
		landmark_hovered.emit("")


func set_space(down: bool) -> void:
	_space_down = down


func camera_moved() -> void:
	## The view scrolled under a still pointer (edge scrolling): the tile under it, a
	## drag in progress and the hover follow, as if the pointer had moved.
	if _gesture in ["pan", "rpan"]:
		return
	var t := tile_at(_last_mouse)
	_hover_tile = t
	if _dragging:
		_update_drag(t, _last_mouse)
	else:
		_update_hover(t, _last_mouse)
	overlay.cursor_world = world_at(_last_mouse)
	overlay.refresh()


func camera_gesture() -> bool:
	## The user is panning by hand (middle / right drag, Space or the hand tool).
	return _gesture in ["pan", "rpan"]


func refresh_hover() -> void:
	_update_hover(_hover_tile, _last_mouse)
	overlay.refresh()


func _update_overlay_state() -> void:
	if overlay and session:
		overlay.selection = session.selection
		overlay.session = session
		overlay.refresh()


func _moves_zone_item() -> bool:
	## True while the dragged objects include a water decoration (zones shown).
	for u in _move_uids:
		if PlacementRules.is_zone_object(session.layout, session.layout.get_obj(u)):
			return true
	return false
