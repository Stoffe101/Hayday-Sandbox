extends TestCase
## Crops on fields (CropVariants): crop / stage metadata of a pack's field variants —
## the table for the pickers, parsing, and composing a variant id. Made-up crops.


func _vars() -> Dictionary:
	var v := {"winter": {"file": "x"}}   # a look that is not a crop
	for c in [["oat_x", "Oat X", 40], ["bean_y", "Bean Y", 7], ["mystery_z", "Mystery Z", -1]]:
		for st in CropVariants.stage_ids():
			if c[0] == "mystery_z" and st != "s2":
				continue   # a crop with one stage only
			v["crop_%s_%s" % [c[0], st]] = {"file": "f", "crop": c[0], "crop_name": c[1], "stage": st, "unlock_level": c[2]}
	return v


func test_table_by_unlock_level() -> void:
	var t := CropVariants.table(_vars())
	assert_eq(t.map(func(e): return e["crop"]), ["bean_y", "oat_x", "mystery_z"], "by unlock level, unknown last")
	assert_eq(t[0]["name"], "Bean Y")
	assert_eq((t[1]["stages"] as Dictionary).size(), 4)
	assert_true(CropVariants.table({"winter": {"file": "x"}}).is_empty(), "no crops without crop metadata (never invented)")


func test_parse_and_compose() -> void:
	var v := _vars()
	assert_eq(CropVariants.parse(v, "crop_oat_x_s3"), {"crop": "oat_x", "stage": "s3"})
	assert_eq(CropVariants.parse(v, "winter"), {}, "another look is not a crop")
	assert_eq(CropVariants.parse(v, ""), {}, "the empty field")
	assert_eq(CropVariants.compose(v, "bean_y", "s1"), "crop_bean_y_s1")
	assert_eq(CropVariants.compose(v, "", "s1"), "", "no crop: the empty field")
	assert_eq(CropVariants.compose(v, "mystery_z", "ripe"), "crop_mystery_z_s2", "a missing stage falls back to one the pack has")
	assert_eq(CropVariants.compose(v, "nope", "ripe"), "", "an unknown crop: nothing")
	assert_true(CropVariants.is_crop_variant(v, "crop_bean_y_ripe") and not CropVariants.is_crop_variant(v, "winter"))
	assert_eq(CropVariants.describe(v, "crop_bean_y_ripe"), "Bean Y · Ripe")
	assert_eq(CropVariants.describe(v, "crop_oat_x_s2"), "Oat X · stage 2")
