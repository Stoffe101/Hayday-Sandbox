extends TestCase
## Display names are English, always: the client localization is read by its
## English column name (never position, never the system locale), a pack can
## replace a name only with English text, removing the pack restores it, and a
## non-English name from any source falls back to English.

const RU := "Лесная тропа"   # made-up Russian text


func _write(name: String, text: String) -> String:
	var p := "user://test_texts_%s.csv" % name
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return p


func test_english_column_is_found_by_name() -> void:
	var first := _write("first", "Name,EN,comments\nstring,string,string\nTID_A,Made-up bench,\nTID_B,<TODO:>,\n")
	var later := _write("later", "Name,RU,DE,en\nstring,string,string,string\nTID_A,%s,Bank,Made-up bench\n" % RU)
	var none := _write("none", "TID,RU\nstring,string\nTID_A,%s\n" % RU)
	assert_eq(ClientPrices.read_texts(first), {"TID_A": "Made-up bench"}, "English first; <TODO:> skipped")
	assert_eq(ClientPrices.read_texts(later), {"TID_A": "Made-up bench"}, "English after Russian and German, lower-case header")
	assert_eq(ClientPrices.read_texts(none), {}, "no English column: nothing (never the Russian one)")
	for p in [first, later, none]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func test_locale_does_not_matter() -> void:
	## Nothing in the catalogue path reads the OS / UI locale.
	var before := TranslationServer.get_locale()
	var db := fixture_db()
	var names := {}
	for it: ItemDef in db.ordered:
		names[it.id] = it.name
	for loc in ["sv_SE", "ru_RU", "en_US"]:
		TranslationServer.set_locale(loc)
		var db2 := fixture_db()
		for it: ItemDef in db2.ordered:
			assert_eq(it.name, names[it.id], "%s under locale %s" % [it.id, loc])
	TranslationServer.set_locale(before)


func test_is_english_name() -> void:
	assert_true(ItemDef.is_english_name("Leafy Path"))
	assert_true(ItemDef.is_english_name("Flower Crown (decoration)"))
	assert_false(ItemDef.is_english_name(RU))
	assert_false(ItemDef.is_english_name(""))
	assert_false(ItemDef.is_english_name("   "))
	assert_false(ItemDef.is_english_name("TID_DECO_BENCH"))


func test_non_english_catalogue_name_falls_back_to_english() -> void:
	var db := ItemDatabase.new()
	db.load_categories("res://tests/fixtures/categories.json")
	db.add_item(ItemDef.from_dict({"id": "made_up_trail", "name": RU, "category": "decoration", "footprint": [1, 1]}, []))
	db.finalize()
	var it := db.get_item("made_up_trail")
	assert_eq(it.name, "Made up trail", "an English fallback from the id, never the Russian text")
	assert_eq(it.name_status, "id_fallback")
	assert_true(db.warnings.size() > 0, "and it is reported")


func test_pack_names_are_english_only_and_revert() -> void:
	var db := fixture_db()
	var lamp := db.get_item("t_lamp")
	var pub := lamp.name
	var rep := db.apply_overrides({"format": ItemDatabase.OVERRIDES_FORMAT, "version": 1, "items": {
		"t_lamp": {"name": "Official Lamp Name"},
		"t_fence": {"name": RU},
		"t_path": {"name": "TID_PATH"}}}, "test_pack")
	assert_eq(lamp.name, "Official Lamp Name", "an English pack name replaces the catalogue name")
	assert_eq(lamp.name_status, "game_text")
	assert_eq(db.get_item("t_fence").name, db.get_item("t_fence").public_name, "a Russian pack name is refused")
	assert_eq(db.get_item("t_path").name, db.get_item("t_path").public_name, "a raw text key is refused")
	assert_eq((rep["invalid"] as Array).size(), 2, "both refusals are reported")
	assert_true(lamp.search_text.contains(pub.to_lower()), "the public name still finds it")
	# Reapplying (catalogue / pack reload) gives the same names; reverting restores the public ones.
	db.apply_overrides({"format": ItemDatabase.OVERRIDES_FORMAT, "version": 1, "items": {"t_lamp": {"name": "Official Lamp Name"}}}, "test_pack")
	assert_eq(lamp.name, "Official Lamp Name", "stable across reloads")
	db.revert_overrides()
	assert_eq(lamp.name, pub, "removing the pack restores the public name")
	assert_eq(lamp.name_status, "")


func test_pack_names_survive_the_apps_override_parser() -> void:
	## The app reads a pack's catalog_overrides.json through PackOverrides first:
	## an entry that only renames must not be dropped as "changes nothing".
	var errs: Array = []
	var parsed := PackOverrides.parse_catalog_overrides({"format": PackOverrides.CATALOG_FORMAT, "version": 1, "items": {
		"t_lamp": {"name": "Official Lamp Name", "name_status": "game_text", "name_evidence": "made-up evidence"},
		"t_fence": {"name": ""}}}, errs)
	assert_true((parsed["items"] as Dictionary).has("t_lamp"), "a name-only entry is kept (%s)" % str(errs))
	assert_false((parsed["items"] as Dictionary).has("t_fence"), "an empty name is refused")
	assert_eq(errs.size(), 1, "…and reported")
	var db := fixture_db()
	db.apply_overrides(parsed, "test_pack")
	assert_eq(db.get_item("t_lamp").name, "Official Lamp Name", "the parsed name reaches the catalogue")
	assert_eq(db.get_item("t_lamp").name_status, "game_text")


func test_pack_name_equal_to_translation_confirms_it() -> void:
	## The game's English text can be exactly the catalogue's translation: nothing is
	## renamed, but the name counts as the game's own from then on (and reverts).
	var db := fixture_db()
	var lamp := db.get_item("t_lamp")
	lamp.name_status = "unofficial_translation"
	lamp.public_name_status = "unofficial_translation"
	var rep := db.apply_overrides({"format": ItemDatabase.OVERRIDES_FORMAT, "version": 1, "items": {
		"t_lamp": {"name": lamp.name, "name_status": "game_text"}}}, "test_pack")
	assert_eq(lamp.name_status, "game_text", "confirmed by the game's text")
	assert_eq((rep["renamed"] as Array).size(), 0, "not a rename")
	assert_eq(rep["named"], ["t_lamp"])
	assert_eq(db.overrides_pack, "test_pack", "the pack counts as applied")
	db.revert_overrides()
	assert_eq(lamp.name_status, "unofficial_translation", "removing the pack restores the status")


func test_pack_additions_never_show_russian() -> void:
	var db := fixture_db()
	var rep := db.apply_overrides({"format": ItemDatabase.OVERRIDES_FORMAT, "version": 1, "items": {},
		"additions": {"made_up_creek": {"name": RU, "category": "decoration", "footprint": [1, 1]}}}, "test_pack")
	var it := db.get_item("made_up_creek")
	assert_not_null(it)
	assert_true(ItemDef.is_english_name(it.name), "an addition with a Russian name is shown in English (%s)" % it.name)
	assert_true((rep["invalid"] as Array).size() >= 1)


func test_public_catalogue_is_english() -> void:
	## The whole public catalogue: every display name English, ids unchanged by renames.
	var db := ItemDatabase.new()
	db.load_default()
	var bad: Array = []
	for it: ItemDef in db.ordered:
		if not ItemDef.is_english_name(it.name) or it.name_status == "id_fallback":
			bad.append(it.id)
	assert_eq(bad, [], "non-English public names")
	for iid in ["item_decoration_29", "item_fence", "item_decoration_12", "item"]:
		var it := db.get_item(iid)
		assert_not_null(it, "%s keeps its id" % iid)
		if it:
			assert_eq(it.name_status, "unofficial_translation", "%s is marked as an unofficial translation" % iid)
