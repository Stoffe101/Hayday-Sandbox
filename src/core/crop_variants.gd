class_name CropVariants
extends RefCounted
## Crops on fields (pure): an installed pack's field art can carry one variant per
## crop and growth stage ("crop_<crop>_<stage>", built from your own client's
## fields table by tools/private_assets/build_pack.py), each with its metadata:
## {crop, crop_name, stage, stage_name, unlock_level}. Without such a pack there
## are no crops (never invented): the field stays a plain field.

## Growth stages in the order the game grows them ([id, short label, tooltip]).
const STAGES := [["s1", "1", "Growing: stage 1 of 3"], ["s2", "2", "Growing: stage 2 of 3"], ["s3", "3", "Growing: stage 3 of 3"],
	["ripe", "Ripe", "Ripe: ready to harvest"]]
const DEFAULT_STAGE := "ripe"


static func stage_ids() -> Array:
	return STAGES.map(func(s): return s[0])


static func table(variants: Dictionary) -> Array:
	## [{crop, name, unlock_level (-1 unknown), stages: {stage id: variant id}}], by
	## unlock level (unknown last), then name. Variants without crop metadata are skipped.
	var by := {}
	for vid in variants:
		var v: Variant = variants[vid]
		if not v is Dictionary or str((v as Dictionary).get("crop", "")).is_empty():
			continue
		var crop := str(v["crop"])
		var e: Dictionary = by.get(crop, {"crop": crop, "name": str(v.get("crop_name", crop.capitalize())),
			"unlock_level": int(v.get("unlock_level", -1)), "stages": {}})
		(e["stages"] as Dictionary)[str(v.get("stage", ""))] = str(vid)
		by[crop] = e
	var out: Array = by.values()
	out.sort_custom(func(a, b):
		var la := int(a["unlock_level"]) if int(a["unlock_level"]) > 0 else 1 << 30
		var lb := int(b["unlock_level"]) if int(b["unlock_level"]) > 0 else 1 << 30
		return la < lb or (la == lb and str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0))
	return out


static func parse(variants: Dictionary, vid: String) -> Dictionary:
	## {crop, stage} of a crop variant; {} for anything else ("" = the empty field).
	var v: Variant = variants.get(vid)
	if not v is Dictionary or str((v as Dictionary).get("crop", "")).is_empty():
		return {}
	return {"crop": str(v["crop"]), "stage": str(v.get("stage", ""))}


static func compose(variants: Dictionary, crop: String, stage: String) -> String:
	## The variant id for a crop at a stage ("" = no crop). A stage the pack doesn't
	## have falls back to the ripe stage, then to any stage of that crop.
	if crop.is_empty():
		return ""
	for e: Dictionary in table(variants):
		if e["crop"] != crop:
			continue
		var st: Dictionary = e["stages"]
		if st.has(stage):
			return str(st[stage])
		if st.has(DEFAULT_STAGE):
			return str(st[DEFAULT_STAGE])
		return str(st.values()[0]) if not st.is_empty() else ""
	return ""


static func is_crop_variant(variants: Dictionary, vid: String) -> bool:
	return not parse(variants, vid).is_empty()


static func describe(variants: Dictionary, vid: String) -> String:
	## "Wheat · Ripe" for a crop variant, "" otherwise.
	var v: Variant = variants.get(vid)
	if not v is Dictionary or str((v as Dictionary).get("crop", "")).is_empty():
		return ""
	var stage := str(v.get("stage", ""))
	var label := stage
	for s in STAGES:
		if s[0] == stage:
			label = "Ripe" if stage == "ripe" else "stage %s" % s[1]
	return "%s · %s" % [str(v.get("crop_name", v["crop"])), label]
