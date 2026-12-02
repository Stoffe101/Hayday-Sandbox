# Features (implemented)

Status: ✅ implemented & tested · 🟡 implemented, partially verified · ⬜ not implemented (see ROADMAP).

## Canvas & rendering
* ✅ 2:1 isometric grid in the game's tile frame, tile picking, pan (Space/middle/right-drag, D pan tool, arrows when nothing selected) with inertia, smooth zoom at cursor (12–400 %), world limits with rubber band
* ✅ F fits the selection or the farm, Shift+F the whole world, H / Home centres the farmhouse; 1–9 / Ctrl+1–9 go to / save views (stored in the layout, undoable)
* ✅ Original procedural terrain for the public map (grass, road, bridge, river, forest, cliff along the north edge as a visual choice); locked plots (hatched, numbered), level-locked plots in Realistic mode; decorative forest scenery
* ✅ Fixed landmarks (farmhouse, order board, truck, roadside shop, newspaper mailbox) drawn as world entries; selectable, never movable; approximate public positions don't block placement
* ✅ Topological depth sorting (incremental per edit), flat layer for paths, separate soft shadow layer
* ✅ Ambient animation of a few placeholder decorations, setting Off / Reduced / Full (default follows the OS reduce-motion preference)
* ✅ Pixel-accurate picking with footprint fallback (large objects select reliably)
* ✅ Grid fades with zoom; occupied-tile overlay (O); item name labels; notes layer; planning layers (see below)
* ✅ Original terrain details: grass tone variation, river banks, road verges, a visible boundary between owned and locked land, winter tints
* ✅ Missing/unknown art → footprint-sized vector fallback; unknown items kept and shown with "?"

## Catalogue
* ✅ 1,967 items, 17 categories, instant search (name/id/category/tags, relevance scoring), category chips
* ✅ English names only: the public catalogue's own translations for the 35 items the wiki only names in Russian
  (marked unofficial; the Russian names still find them in search), replaced by the game's own English text when
  a private pack built from your client is installed (docs/ITEM_DATABASE.md "Names")
* ✅ Favourites (right-click a tile, or ☆ Favourite in the inspector / the farm's right-click menu) in **your own
  folders**: chips above the grid (All · Unsorted · your folders · ＋); right-click a chip to rename, move or delete it
  (its items stay favourites); drag a tile onto a chip or use "Move to folder"; kept in the settings. A category
  tab on the rail always shows that whole category (it leaves Favourites / Recent)
* ✅ The catalogue's scroll bar is 12 px wide with a visible track and sits at the panel's edge with a gap before the
  tiles; the gap belongs to no tile (a click there picks nothing, the hover doesn't light a tile up), so a click
  aimed at the right-hand column picks that tile and a click aimed at the bar scrolls
* ✅ Resizing the catalogue: its edge stops at the narrowest the panel can be drawn, so the grip always stays on the
  edge you see and can be dragged out again; the colour swatches stay circles, shrinking to fit one row (18 → 12 px)
  and wrapping only below that
* ✅ Favourites tab: All and Unsorted, then an arrow chip that shows / hides your folders (remembered); the folder you
  are viewing stays visible while they are folded away
* ✅ **Keyword and colour search**: what an item is (bench → seat, lantern → light, ditch → water…), season and event
  words, plurals and spellings ("flowers", "grey"/"gray"), several words narrow it down ("pink flowers"); colours are
  measured from the installed art in the background (cached; no new pack needed) and ranked by how much of the art
  has that colour; a row of colour swatches filters by colour
* ✅ Recently placed, sort by relevance/name/level/size
* ✅ Filters: fits my level, trusted sizes only, hide reference-only, only items with their own art
* ✅ Thumbnail grid with progressive loading, detail card with size/level/price/status badges
* ✅ Every tile shows the price of the next copy in this design (coin / diamond / voucher / pearl mark; ↑ when the
  price rises per copy), "Not sold" or "? price"; the tooltip names the full price. Same PriceBook as the budget.
* ✅ Variant picker for placed objects whose art has variants (inspector, undoable); art badges + variant counts

## Editing tools
* ✅ Select; **tile selection**: drag across empty ground and the ground tiles light up as whole diamonds; every
  object whose footprint stands on one of them is selected (big buildings by any one tile; art that hangs over
  other tiles never counts). Shift+drag adds tiles, Ctrl+drag removes them, a click on empty ground clears. The
  selected ground stays highlighted under the objects (soft fill, tile lines, one outline around everything
  selected) and moves with the selection when it is dragged. Settings › "Drag on empty ground selects" keeps the
  classic screen rectangle for those who prefer it.
* ✅ **Move a whole arrangement by its ground**: press anywhere on the selected tiles — an empty one, or one a
  tree's or building's art hangs over — and drag: every selected object moves together, relative positions intact
  (✥ cursor over the selected ground; a click there changes nothing). The preview shows the real art at the
  destination, the selected ground travelling with it, and red tiles plus a reason where it can't land. It all
  moves or nothing does (an area with a locked object refuses and says why); one undo step, and undo / redo / arrow
  nudges carry the selected ground along.
* ✅ **Every multi-object move is all or nothing** — dragged by any selected object (also one lying under another
  object's art in a dense garden), by a group member, by the selected ground, or nudged with the arrow keys. A
  selection holding a locked object or a fixed obstacle doesn't move at all: the blocker is outlined while the
  button is held and the message says what to do. Moving just the rest is an explicit step: the inspector's
  **Leave out N locked / fixed** deselects them, then the move works.
* ✅ **Alt+drag selects the ground even under oversized art** (a plain click on that art still picks the object;
  Alt+click is still the eyedropper).
* ✅ Shift/Ctrl+click add, double-click selects all of a type, select all; click again to select the object behind; right-click "Objects here"
* ✅ Drag-move single/multi/groups with live preview, hysteresis, per-tile validity and blocker outlines; invalid drops snap back with a reason, or (Alt / setting) jump to the nearest free spot
* ✅ Layout tools: symmetry placement (3 mirror lines), repeat arrays, align, equal spacing, fence/path line and outline brushes, stamps (`.hdstamp`, export/import)
* ✅ Place: click, paint strokes (every tile between pointer events too, as a chain whose pieces share an edge, so
  quick or diagonal strokes of paths, ditches and fences join), Shift line, Ctrl/“Fill” rectangle, repeat placement;
  per-tile green/red/orange preview with reasons
* ✅ Erase click/stroke, Shift-drag area clear; eyedropper (I / Alt+click)
* ✅ Rotate (mirror, swaps W×H) only for items the game allows — including the Barn and the Silo (square, so their
  tiles stay put); rotating into a conflict is allowed and flagged (matches the game's Dec 2025 behaviour)
* ✅ Copy / cut / paste stamp / duplicate — a press-and-drag while pasting paints copies along the stroke (copied path,
  ditch or fence pieces join up); R while pasting rotates the copy, not the original
* ✅ Group / ungroup (clicking a member selects the group; **click it again to pick just that member** — move, rotate
  or delete it on its own; "Select whole group" goes back); **group names** (inspector, one undo step each) and a
  Farm-tab list of groups by name with a show / hide eye per group; lock / unlock
* ✅ **Hide objects or whole groups** (Ctrl+H, inspector, right-click): not drawn, still on their tiles and in the
  budget; a dashed outline stays on the ground, a click on it selects them; Farm tab › Show all hidden; saved with the
  layout — design behind a tree without deleting it
* ✅ **Inspector**: ☆ Favourite, Hide, and **Similar items** (same size, category, colours, kind) — click one to place it
* ✅ **Where it fits** (W while placing): light-blue tiles wherever a click would place the picked item
* ✅ **Scatter brush** (place tool › Scatter): drag an area, a random mix of chosen items fills it at the set density,
  only where they may stand; Re-roll swaps in another arrangement; one undo step
* ✅ **Ruler** (U): drag to measure in tiles; hover to see how much free ground runs each way from a tile
* ✅ **Crops on fields** (installed original-art pack): select fields (one or a whole painted block) and pick the
  **Crop** (None or any of your client's 40 crops, with its unlock level) and the **Stage** (1, 2, 3 or Ripe) in the
  inspector — one undo step for all of them, each field keeps its stage when the crop changes. While placing or
  painting fields the same pickers set the crop of the new fields. Without the pack a field stays a plain field
  (crops are never invented)
* ✅ Planned (future) objects; editor-only reserved-space markers
* ✅ Fences and paths auto-connect per item (16 shapes), graceful degradation for packs with fewer shapes — also the
  Ditch, Creek, Canal, Minigolf practice track, Leafy path and Card game fence. Shapes follow every edit (place,
  paint, line, fill, move, remove, paste, duplicate, undo / redo, load, season, pack reload); the paste preview and
  a dragged piece show the shape they will get, and the pieces they leave or join change with them (big drags of
  over 120 objects keep the shapes they had until the drop).
* ✅ Notes tool (N): click adds a note; drag adds a rectangular planning area (zones of older layouts became areas)
* ✅ **Notes pinned to objects**: a note clicked onto an object is pinned to it (onto a group member: to the group) and
  moves with it — every move, nudge, rotation, undo and redo; a small pin on its corner shows it. If the object is
  deleted the note stays where it was. Right-click a note › Unpin to keep it in place
* ✅ **Removing notes**: hover a note for its × (one click deletes it, one undo step); the Erase tool deletes a note it
  clicks; right-click › Delete; double-click (or the Notes tool) edits it
* ✅ **Edge scrolling** (tool-bar button, or View tab › Edge scrolling; off by default, remembered), as in strategy /
  MOBA games: push the pointer against any border of the window (the 12 px outside the panels, below the tool bar)
  and the camera scrolls that way at once; just past the window too (the taskbar under a maximised window, a screen
  edge in windowed mode) while the app has focus; the farm view's own edges next to the panels scroll after a short
  pause (crossing them on the way to a panel doesn't). The speed eases in and out (1,300 px/s at full speed); a drag in
  progress goes along; menus and dialogs stop it, tooltips don't; the map's edge stops it
* ✅ Command-based undo/redo, gesture = one step, nudges merge, bounded history, dirty tracking
* ✅ Context menu, full keyboard shortcuts, F1 cheat-sheet

## Land & modes
* ✅ Data-driven map (schema 2, game tile frame) with 32×32 starting land, 52 main-section plots, adjacency and unlock rule (the 48×32 map is retired; its layouts migrate)
* ✅ Land tool: click plots to lock/unlock, Shift-click all; unlock all / starting land only; in Realistic mode plots above the farm level are refused
* ✅ Farm level per layout (default in Settings); Creative is the full sandbox, Realistic limits by level (brush, eyedropper, paste, duplicate)
* ✅ Creative ↔ Realistic switch never changes the layout
* ✅ Realistic report: required level, level-locked items, shortages vs. inventory, max-per-farm, land needed, cost from known prices only, budgets, unverified sizes, items from other areas, planned exclusions; issues grouped by reason, click to select the objects
* ✅ "I own everything placed now" inventory snapshot; "assume unlisted items owned" default
* ⬜ Upper plots and across-road sections (geometry unknown — listed, not drawn)

## Layouts
* ✅ Create from templates (starter with movable barn and silo, fully expanded, empty; "brand-new game farm" only with private world data), 5 original sample designs
* ✅ Gallery with thumbnails, filter, open, duplicate, rename, delete→trash, revision restore, import/export `.hdlayout`
* ✅ Atomic saves + .bak, recovery from corrupted files, autosave + crash recovery prompt, revision snapshots, Save / Don't save / Cancel prompt when closing with unsaved changes
* ✅ Versioned schema (v4: adds the `planning` block), migrations 0→1→2→3→4 with a load report and a backup of the original file (`<file>.v<N>-backup` on the first save), missing/renamed/resized item handling, unknown fields preserved; rename is undoable
* ✅ Compare with another layout: added/removed/moved overlay and item deltas
* ✅ Export PNG: whole farm / unlocked land / objects / view; 0.5–3×; transparent; grid; labels; tiled rendering for large images

## Screenshot reference
* ✅ Several images per layout; import (copied to user data), per-image opacity, visibility, lock and order, above/below objects, drag to move, scale/rotation; every change undoable
* ✅ Calibration from 2 to 24 points (View tab › reference image › Calibrate: 2 / 3 / 4 points, then Add point). Click a point on the screenshot, then the same tile corner on the grid; a corner or the centre of a landmark snaps to it. 2 points: position, rotation, uniform scale (exact, error not measurable). 3+: affine least squares (also fixes a stretched image). With more points than the fit needs, each point's error is listed in tiles and pixels, with a verdict (good: RMS < 0.25 tile and max < 0.5; fair: RMS < 0.5 and max < 1.0; else poor) and a 2:1 isometric check. Points can be removed (refit); every change is undoable
* ⬜ Automatic detection (computer vision) — researched only; manual alignment is the reliable path

## Farm planning

Workflow: **Design → Budget → Areas → Phases → Shop → Build → Guide** (the strip in the top bar opens each step;
on narrow windows it becomes one Plan menu). Rules, saved fields and formats: [PLANNING.md](PLANNING.md). Every
planning edit is one undoable command (`SetPlanning` / `SetProfile`); nothing here changes the design itself
unless noted.

### Price data
* ✅ `data/prices/hayday_prices.json`: 1,962 records (the 5 missing catalogue items are editor-only markers),
  each with a method, price (when known), per-copy step or schedule, maximum count, availability, confidence,
  sources and notes. Coverage (from [PRICING_RESEARCH.md](research/PRICING_RESEARCH.md) §7): 338 shop items
  (217 coins, 121 diamonds), 66 voucher, 38 event currency, 5 free; 1,514 can't be bought (1,500 not sold in
  the shop, 14 rewards); 1 unknown. 125 items have a per-copy step, 21 an explicit per-copy schedule.
* ✅ Four layers: catalogue cost fields < price file < **prices from your own game files** (private, optional)
  < your overrides. Every price shows where it came from.
* ✅ **Prices from your game files** (Asset manager > Game data; `docs/research/CLIENT_PRICES.md`): import the
  data tables of your own Hay Day client. Records are matched by verified export names, aliases, translation ids
  and exact names, and unclear ones wait in a review list for your decision. The import shows before/after
  coverage, and you can restore the previous version or remove it. Appearance parts of the farmhouse, truck and
  roadside shop are kept apart, and the skin picker shows a preset's part cost. Everything stays in your private
  data folder.
* ✅ Pearls as a currency. The game's numbered vouchers are mapped to green/blue/purple/gold (verified against
  research). Prices can rise every N copies, and the 999-diamond placeholder is never a price.
* ✅ **Price your shop shows now** (price dialog): the price the game shows for your next copy sets your purchase
  count, so later copies are priced from there (undoable).
* ✅ **Edit price…** (Shop row, Budget tab pencil, or wherever an unknown price is listed): shows the record of each
  layer with sources and confidence, previews copies 1–10, and saves your override to
  `user://price_overrides.json` (never the repository). "Remove my override" restores the researched value.
* 🟡 The rule for what the per-copy step counts (copies owned, or copies ever bought) is unverified; the app uses
  copies owned unless you record "purchased" in the inventory.

### Inventory
* ✅ **Inventory dialog** (Budget tab › Record inventory…, Shop tab › Inventory…): farm level, balances (coins,
  diamonds, vouchers, event currencies, expansion supplies) and per item the copies owned and bought so far.
  Search and filters; type a number and press Enter to go to the next row. A blank field means "not recorded",
  which the budget treats as unknown ownership (to buy, and counted), not as 0.
* ✅ "Fill from this design" and "Fill from my real farm" raise owned counts to at least what the design / the
  baseline uses (recorded counts are never lowered).
* ✅ Import CSV or JSON (tolerant: header or none, `,` `;` or tab, names or ids, aliases; unknown and ambiguous
  rows are reported, not guessed) and export CSV / JSON. Apply = one undo step; Cancel discards.

### Samples on your world
* ✅ The bundled samples are drawn on the public map. Opened as a new layout in another world (private game data
  with the real road, driveway and landmarks), objects that would stand where the game never allows them are
  fitted: fence / path pieces and 1×1 items there are left out, larger objects move to the nearest free spot; a
  message says how many. `tools/ci/check_samples.gd` reports this per sample for the active world.
* ✅ An open layout with objects on the road, water or a fixed landmark gets **Fit to this farm…** in its Issues
  list: the same repair, after a confirmation, as one undo step. Saved layouts are never changed by themselves.

### Budget card (canvas)
* ✅ A card in a corner of the canvas: what is counted ("Selected area · 24 objects", "Whole farm · 260 objects",
  "Area: …", "Phase: …"), the mode, the cost per currency in large type (never converted), and one status line:
  whether your recorded balances cover it ("Your balance covers it", "Short: 12,400 coins", "No balance recorded
  for diamonds") — a missing balance is never treated as 0. The breakdown (⌄) lists per currency Needed / You
  have / Missing, the counts, what the total leaves out and where the prices come from (your game files,
  researched, your own price, unverified).
* ✅ The inspector shows the cost too: the selected object's price (this copy, the next copy when prices rise,
  copies in the design and owned, a price-source badge), a multi-selection's total in the current mode plus its
  design cost, and the next copy's price of the item being placed. Placement previews add the cost of the copies
  being placed ("6 × Fence · 6 fit · 582 coins").
* ✅ Scope follows the selection, else the active area, else the active phase, else the whole farm; click the
  scope to pin it to the whole farm instead.
* ✅ Modes (click the mode to switch): **Design cost** (every object priced as a purchase, inventory ignored),
  **Still to buy** (owned copies deducted, plus the expansion supplies of locked plots the design stands on),
  **Remaining cost** (also deducts copies bought during the project).
* ✅ A warning next to the total counts unknown prices, items that can't be bought and unknown ownership; click it
  for the breakdown. The ⋮ menu shows or hides the breakdown, shrinks it to one line, moves it to another corner,
  opens the Budget tab or hides it — the top bar's wallet button or Shift+B brings it back. Size, corner,
  mode and scope are remembered in the settings.
* ✅ **Budget limit** (⋮ › Set budget limit…, saved in the layout, one undo step): the card says how much is left, or
  in red how far over the whole design is, in the card's current mode.

### Plan panel (J)
* ✅ Opens in the inspector's place on the right (J, the top-bar strip, or Esc / J / X to close). Tabs: Budget,
  Level, Areas, Phases, Shop, Build, Guide, Accuracy. Resizable; on narrow panels the tab rail shows icons only.
* ✅ **Level checklist** (K, the top bar's checklist button or Plan › Level): what you can still place at the farm
  level — production buildings, animal homes, fields, fruit trees and bushes (no decorations). A headline ("You can
  still place 5 more Smelters, a Popcorn Pot and …"), a card per group with a row per item (left / all placed / over
  the limit / count unknown, + to place it, click the name to show the copies), what unlocks next, and a level box
  (the same farm level as the top bar, undoable). Copies per level come only from data: your game files'
  `exp_levels.csv` (imported client prices) or community research; a one-copy item's copy unlocks with it; anything
  else says "count unknown" (fields without your game data, for example). Planned copies are not counted.
* ✅ **Budget tab**: "Can I build this?" card at the top; whole farm, selection, active area and active phase side
  by side; what is not in the totals (unknown prices with an edit button, can't-buy items, unknown ownership)
  with ways to fix it; land supplies; area and phase targets (over-target in red); the most expensive objects and
  areas (click to show them); the heatmap legend.
* ✅ **Can I build this?** Blocking rows (overlaps and invalid spots, objects on fixed farm buildings, locked land,
  expansions above the farm level and items above the farm level — the last two in Realistic Mode only —, over
  the maximum count, can't be bought and not owned, items from other areas) and check rows (unverified
  footprints, unknown items, no inventory record). Kept apart from costs; each row selects, frames and
  highlights its objects.

### Areas
* ✅ Draw with Plan › Areas › **Rectangle** (drag), **Polygon** (click corners; double-click, Enter or a click on
  the first corner closes it; Backspace removes the last corner; Esc or right-click cancels) or **From
  selection** (a rectangle around the selected objects). The notes tool (N) also makes a rectangle area by
  dragging. Camera input passes through while drawing.
* ✅ Rename, recolour, show / hide on the farm, coin and diamond targets, Picture… (PNG of the area, placeholder
  art), **Save as stamp** (the area's objects with their relative positions into the stamp library; fixed farm
  buildings left out; the layout is not edited), Delete (objects stay).
* ✅ Clicking a row makes it the active area (budget scope, canvas highlight) and frames it. An object belongs to
  every area that contains any tile of its footprint; when shown areas share objects, the tab says that their
  totals overlap.
* ⬜ Moving or reshaping an existing area (delete and redraw).

### Phases
* ✅ Add phase, rename, recolour, reorder (▲ ▼ = build order), attach areas (check boxes), mark done, delete.
* ✅ An object's phase is its manual assignment (**Assign selection…**, **Clear manual**), else the first phase in
  build order with an area containing it, else *Unphased*. Phase totals add up to the farm total.
* ✅ Each phase shows its objects, Design / To buy / Remaining cost, status (not started, in progress, ready to
  build, completed), target, Show (frame and highlight) and Picture… (with guide step numbers).
* ✅ **Available budget**: edit your coin and diamond balances; the tab lists which phases they pay for in build
  order (Remaining cost, summed; a lower bound once a phase has unknown prices).

### Shop
* ✅ Shopping list for the whole farm, the selection, a phase or an area, in To buy / Remaining / Design mode,
  grouped (Decorations, Fences, Paths, Trees, Bushes, Flowers, Production machines, Animal homes, Farm
  buildings, Expansion supplies, Other) with subtotals.
* ✅ Search, sort (group, name, cost, still needed, unlock level), filter chips (Unfinished, Can't buy, Unknown
  price, Over limit). Rows show still needed, next price (a range when the price rises per copy) and badges;
  a click opens details with a **bought** counter (+1 or typed), Edit price… and Show on farm.
* ✅ Expansion supplies rows: needed for the locked plots, what you have (balances), missing; supplies have no coin
  price.
* ✅ **Add bought items to inventory** moves the bought counts into owned in one undo step. **Export CSV…**
  writes the list (unknown stays "unknown").

### Build
* ✅ Checklist per phase (build order) and item group: not acquired / acquired, not placed / placed in Hay Day,
  with a progress bar per phase and overall.
* ✅ Mark selected placed / Not placed, Mark phase placed, Show remaining (highlight and frame), per-group ticks.
  A burst of ticks merges into one undo step. Objects moved after being marked placed are listed with Show,
  Placed here and Not placed.
* ✅ Header toggle for Compare with my farm.

### Guide
* ✅ Numbered steps in stages: unlock land, clear obstacles, store and move existing objects (with a baseline),
  large buildings, paths and fences, trees / bushes / flowers / fields, decorations. Within a stage: phases in
  build order, then clusters of touching copies of the same item.
* ✅ A card for the current step with directions relative to the nearest visible map landmark (empty tiles between
  them and the direction as seen on screen; flagged when the landmark position is approximate) and exact tiles;
  Previous / Next,
  Show on the farm, **Mark step done** (marks its objects placed, or ticks steps without objects).
* ✅ Export guide…: printable HTML (a section per phase, optional pictures), CSV checklist, JSON, plain text,
  an overview PNG, a PNG per phase. Pictures use the placeholder art unless you pick "Installed art (private)";
  those pictures can't be saved in the program folder and the app warns not to share them.
* ⬜ PDF export: print the HTML page to PDF from a browser.
* 🟡 Installed-art pictures were exercised with the synthetic test pack only, not with a real private pack.

### Accuracy
* ✅ Farm Accuracy Report: a one-line headline, then sections on map source, start land, expansions, landmarks,
  footprints, the layout's use of approximate data, the calibration result of every reference screenshot and
  what is still uncertain. It never calls anything exact; at best "matches a screenshot within N tiles".
* ✅ **Calibrate a screenshot** opens the View tab's reference images; **Copy report as text**.

### My real farm and Compare
* ✅ **My real farm** dialog: take a snapshot of the open layout ("Use this layout as my real farm") or read
  another saved layout without changing it. Objects are matched by id and item, so use the layout this design was
  copied from. Shows what the design keeps, moves, adds and removes; Remove snapshot. Undoable.
* ✅ The baseline counts as owned copies (a lower bound), its unchanged objects count as placed, and the guide
  stores, moves and clears from it. A removed copy is reused by a new copy of the same item (not bought again).
* ✅ **Compare with my farm** (View tab, Build tab header): unchanged objects faded, moved ones with a dashed old
  footprint and an arrow, new ones tinted, removed ones as dashed ghosts with a cross; a legend with counts.
  Progress marks and guide numbers are hidden meanwhile. Without a baseline the toggle opens the dialog.

### Canvas layers, overview map, object layers
* ✅ Planning layers (View tab): areas, progress marks, cost heatmap (coins buckets < 100, < 1,000, < 10,000,
  ≥ 10,000; other currencies only; nothing to pay; unknown and can't-buy hatched), guide step numbers, budget
  chip. Not in exported pictures unless an export asks for them.
* ✅ **Overview map** (Shift+M or View tab): owned and locked land, road, water, fixed farm buildings, objects in
  category colours (the active phase in its colour), area outlines and the camera's view; click or drag to move
  the camera. Collapsible. Shown only when the free canvas is at least 700×420 logical px.
* ✅ **Object layers** (View tab): show, dim or hide Decorations, Production buildings, Animal homes, Trees &
  bushes, Fences, Paths, Fields & other. View only, remembered in the settings; hidden objects can't be picked,
  box-selected or erased.

## Art & data
* ✅ Original CC0 placeholder art for all items (475 dedicated + shared generic), 16 connection shapes for fences/paths, truck landmark placeholder
* ✅ Private packs can carry world data (landmark positions, initial objects, water-decoration zones), catalogue corrections and additions; verified with the maintainer's own pack in W5 (self-test with the pack installed, world check against the client's level data, uninstall cycle `--selftest=packcycle`)
* ✅ Pack terrain ([TERRAIN_PACKS.md](TERRAIN_PACKS.md)): ground tiles per season, edge meshes, foreground pieces, add / multiply / screen blending, animated water clips, camera limits from the pieces; the procedural ground returns when the pack is removed
* ✅ Object animations and glow from a pack (`anim` patch sheets that replace part of the static image, additive `glow` layers), on the canvas, in ghosts and in PNG exports; lazily loaded, only in view, Off / Reduced / Full
* ✅ Water decorations (items tagged `water_deco`) only inside the world's water-decoration zones; the zones are drawn while such an item is armed or dragged
* 🟡 What still needs an in-game screenshot (truck anchor, farmhouse art, tile seam, clouds, camera limits, water-zone rule): [KNOWN_ISSUES.md](KNOWN_ISSUES.md#pending-a-real-screenshot-and-how-to-settle-each-one)
* ✅ In-app art importer (folders, sprite sheets, manifests, trimming, hashing, report) into private packs
* ✅ Layered asset packs, hot reload after import; `.zip` pack install (Settings or `-- --install-pack=`)
* ✅ Asset Manager (Ctrl+Shift+A): footprint preview with original/placeholder/onion skin, drag/arrow anchor
  editing, scale (per item or whole category), verify / reject, variants, review queue, pack overview — all saved
  to per-pack `overrides.json`

## App
* ✅ Dark/light themes, UI scale auto/100–300 %, resizable panels with remembered widths, catalogue collapses to a category rail ([), auto-hiding inspector (]), Tab = full canvas, toasts, welcome onboarding, help built from the key bindings
* ✅ Offline; data in `%APPDATA%\HaydaySandbox` (Windows) / `~/.local/share/HaydaySandbox` (Linux), including `price_overrides.json`
* 🟡 Windows build: produced and packaged by CI; headless checks and visual tests run on a Windows PC (`tools\ci\windows_checks.ps1`, `visual_tests.ps1`, single commands through `run_godot.ps1`); manual checklist not completed — see TESTING.md
