class_name ItemKeywords
extends RefCounted
## Search keywords for catalogue items, so a search finds things by what they
## are, their season or event, and their colour, not only by their exact name
## ("yellow", "light", "christmas", "water", "seat", "pink flowers" …).
##
##   for_item(it)      words derived from the item's name, id, category, tags and season
##   colors_of(img)    the colour families an item's art is mostly made of (measured)
##   alternatives(t)   a query word and the spellings that should find the same things
##
## Pure functions; the measured colours are computed by ColorIndex (src/assets).

## Colour families the search knows, in swatch order, with a display colour.
const COLORS := {
	"red": Color("#d8443c"), "orange": Color("#ee8a2c"), "yellow": Color("#f2cf3a"),
	"green": Color("#5fae49"), "turquoise": Color("#3bbfb4"), "blue": Color("#3d7fd6"),
	"purple": Color("#8d5bc7"), "pink": Color("#ec7fb0"), "brown": Color("#8a5a35"),
	"white": Color("#f2f0ea"), "grey": Color("#9a9a9a"), "black": Color("#2b2b2b"),
}

## Words in a name (or id) that imply other search words.
const NAME_WORDS := {
	# colours spelled other ways
	"golden": ["yellow", "gold"], "gold": ["yellow"], "lemon": ["yellow"], "sunflower": ["yellow", "flower"],
	"banana": ["yellow"], "crimson": ["red"], "ruby": ["red"], "scarlet": ["red"], "rose": ["pink", "flower"],
	"lavender": ["purple", "flower"], "violet": ["purple"], "lilac": ["purple"], "navy": ["blue"], "azure": ["blue"],
	"teal": ["turquoise"], "aqua": ["turquoise"], "silver": ["grey"], "gray": ["grey"], "snow": ["white", "winter"],
	"ivory": ["white"], "ebony": ["black"], "wooden": ["wood", "brown"], "wood": ["brown"], "log": ["wood", "brown"],
	"chocolate": ["brown"], "rainbow": ["colourful", "colorful"], "colorful": ["colourful"],
	# what it is
	"bench": ["seat", "furniture"], "chair": ["seat", "furniture"], "sofa": ["seat", "furniture"], "stool": ["seat"],
	"swing": ["seat", "playground"], "hammock": ["seat"], "table": ["furniture"], "umbrella": ["shade"],
	"lamp": ["light"], "lantern": ["light", "lamp"], "streetlight": ["light", "lamp"], "torch": ["light"],
	"candle": ["light"], "lights": ["light"], "light": ["lamp"], "lighthouse": ["light", "tower"],
	"tree": ["nature", "plant"], "sapling": ["tree", "nature", "plant"], "palm": ["tree", "tropical", "summer"],
	"pine": ["tree", "evergreen"], "spruce": ["tree", "evergreen"], "fir": ["tree", "evergreen"],
	"maple": ["tree", "autumn"], "oak": ["tree"], "birch": ["tree"], "willow": ["tree"], "cherry": ["tree", "pink"],
	"blossom": ["flower", "spring", "pink"], "bush": ["plant", "green"], "shrub": ["bush", "plant"],
	"hedge": ["bush", "green", "border"], "topiary": ["bush", "green", "garden"],
	"flower": ["plant", "garden"], "flowers": ["flower", "plant", "garden"], "flowerbed": ["flower", "garden"],
	"tulip": ["flower"], "tulips": ["flower"], "daisy": ["flower"], "daisies": ["flower"], "lily": ["flower"],
	"lilies": ["flower"], "orchid": ["flower"], "poppy": ["flower", "red"], "poppies": ["flower", "red"],
	"pansies": ["flower"], "crocus": ["flower"], "petunia": ["flower"], "hydrangea": ["flower"],
	"cactus": ["plant", "desert"], "mushroom": ["nature"], "mushrooms": ["mushroom", "nature"],
	"rock": ["stone", "nature"], "rocks": ["stone", "nature"], "stone": ["rock"], "boulder": ["stone", "rock"],
	"fountain": ["water"], "pond": ["water"], "pool": ["water"], "lake": ["water"], "waterfall": ["water"],
	"creek": ["water", "stream"], "ditch": ["water", "stream"], "canal": ["water"], "river": ["water"],
	"well": ["water"], "bridge": ["water", "path"], "boat": ["water"],
	"statue": ["sculpture"], "sculpture": ["statue"], "bust": ["statue"],
	"arch": ["entrance", "gate"], "archway": ["arch", "entrance"], "gate": ["entrance"], "door": ["entrance"],
	"path": ["ground", "road", "walkway"], "paths": ["path", "ground"], "tile": ["path", "ground"], "tiles": ["path", "ground"],
	"fence": ["border"], "wall": ["border", "fence"], "railing": ["fence", "border"],
	"house": ["building"], "hut": ["building"], "shed": ["building"], "cabin": ["building"], "tent": ["building"],
	"kiosk": ["building", "stall"], "stall": ["building", "stand"], "stand": ["stall"], "booth": ["stall"],
	"tower": ["building"], "windmill": ["building", "mill"], "gazebo": ["building", "garden"],
	"playground": ["play", "kids"], "slide": ["playground"], "sandbox": ["playground"],
	"sign": ["signpost"], "signpost": ["sign"], "mailbox": ["post"],
	"cart": ["wagon"], "wagon": ["cart"], "car": ["vehicle"], "tractor": ["vehicle"], "truck": ["vehicle"],
	"barrel": ["wood"], "crate": ["box", "wood"], "basket": ["wicker"],
	"pumpkin": ["autumn", "halloween", "orange"], "scarecrow": ["autumn", "halloween"],
	"ghost": ["halloween"], "spooky": ["halloween"], "witch": ["halloween"], "bat": ["halloween"],
	"skull": ["halloween"], "cauldron": ["halloween"], "haunted": ["halloween"],
	"christmas": ["winter", "xmas"], "xmas": ["christmas", "winter"], "santa": ["christmas", "winter"],
	"snowman": ["winter", "christmas", "snow"], "reindeer": ["christmas", "winter"], "gingerbread": ["christmas"],
	"ornament": ["christmas"], "frost": ["winter"], "ice": ["winter"], "icy": ["winter"], "frozen": ["winter"],
	"easter": ["spring"], "egg": ["easter"], "bunny": ["easter", "rabbit", "animal"],
	"valentine": ["love", "heart"], "valentines": ["valentine", "love"], "heart": ["love"], "hearts": ["love", "heart"],
	"wedding": ["love"], "spring": ["blossom"], "summer": ["sun"], "beach": ["summer", "sand"],
	"tropical": ["summer"], "autumn": ["fall"], "fall": ["autumn"], "harvest": ["autumn"], "winter": ["snow"],
	"birthday": ["party", "celebration"], "party": ["celebration"], "anniversary": ["celebration", "party"],
	"halloween": ["spooky"], "lunar": ["chinese", "new year"], "chinese": ["lunar"],
}

## Category ids → words.
const CATEGORY_WORDS := {
	"production": ["building", "machine", "production"], "farm_building": ["building"],
	"animal_home": ["animal", "building"], "field": ["crop", "field"], "fruit_tree": ["tree", "fruit", "plant"],
	"bush": ["bush", "plant", "berry"], "fence": ["fence", "border"], "path": ["path", "ground"],
	"water": ["water"], "flowers": ["flower", "plant", "garden"], "nature": ["nature", "plant"],
	"furniture": ["furniture"], "structures": ["building", "structure"], "seasonal": ["seasonal", "event"],
	"decoration": ["decoration"],
}

## Spellings that find the same thing in a query.
const SYNONYMS := {
	"gray": ["grey"], "grey": ["gray"], "colorful": ["colourful"], "colourful": ["colorful"],
	"seat": ["bench", "chair"], "lamp": ["light", "lantern"], "light": ["lamp", "lantern"],
	"xmas": ["christmas"], "fall": ["autumn"], "pathway": ["path"], "walkway": ["path"], "road": ["path"],
	"pond": ["water"], "stream": ["creek", "ditch"], "plant": ["flower", "bush", "tree"],
	"rock": ["stone"], "stones": ["stone"], "gold": ["golden", "yellow"], "purple": ["violet", "lilac"],
}


static func words_of(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var t := text.to_lower()
	for ch in ["_", "-", "(", ")", ",", ".", "'", "’", "&", "/", "!"]:
		t = t.replace(ch, " ")
	for w in t.split(" ", false):
		out.append(w)
	return out


static func for_item(it: ItemDef) -> PackedStringArray:
	## Extra search words for an item (not including its own name words).
	var have := {}
	var src := words_of(it.name)
	src.append_array(words_of(it.id))
	if it.public_name != it.name:
		src.append_array(words_of(it.public_name))
	for t in it.tags:
		src.append_array(words_of(str(t)))
	if not it.season.is_empty():
		src.append_array(words_of(it.season))
	var out := PackedStringArray()
	for w in src:
		have[w] = true
	for w in src:
		for k in NAME_WORDS.get(w, []):
			if not have.has(k):
				have[k] = true
				out.append(k)
				for k2 in NAME_WORDS.get(k, []):   # one more step: "maple" → "tree" → "nature"
					if not have.has(k2):
						have[k2] = true
						out.append(k2)
	for k in CATEGORY_WORDS.get(it.category, []):
		if not have.has(k):
			have[k] = true
			out.append(k)
	return out


static func alternatives(token: String) -> PackedStringArray:
	## The query word plus what should also match it: singular forms ("flowers" →
	## "flower", "benches" → "bench", "daisies" → "daisy") and synonyms.
	var out := PackedStringArray([token])
	if token.length() > 3 and token.ends_with("ies"):
		out.append(token.left(-3) + "y")
	if token.length() > 3 and token.ends_with("es"):
		out.append(token.left(-2))
	if token.length() > 3 and token.ends_with("s") and not token.ends_with("ss"):
		out.append(token.left(-1))
	for s in SYNONYMS.get(token, []):
		if not s in out:
			out.append(s)
	return out


static func color_of_pixel(c: Color) -> String:
	## The colour family of one opaque pixel ("" = too dark / unclear to count).
	var h := c.h
	var s := c.s
	var v := c.v
	if s < 0.16 or (s < 0.28 and v > 0.9):
		if v > 0.82:
			return "white"
		if v < 0.22:
			return "black"
		return "grey"
	if v < 0.16:
		return "black"
	if h < 0.03 or h >= 0.95:
		return "pink" if (s < 0.5 and v > 0.75) else "red"
	if h < 0.115:
		return "brown" if (v < 0.6 or (s < 0.45 and v < 0.8)) else "orange"
	if h < 0.18:
		return "yellow" if (s >= 0.42 and v >= 0.6) else "brown"   # pale tan wood is brown
	if h < 0.45:
		return "green"
	if h < 0.53:
		return "turquoise"
	if h < 0.72:
		return "blue"
	if h < 0.84:
		return "purple"
	return "pink"


static func colors_of(img: Image, max_colors: int = 3) -> PackedStringArray:
	## The colour families an item's art is mostly made of, most common first.
	var shares := color_shares(img, max_colors)
	var fams := shares.keys()
	fams.sort_custom(func(a, b): return float(shares[a]) > float(shares[b]))
	return PackedStringArray(fams)


static func color_shares(img: Image, max_colors: int = 3) -> Dictionary:
	## family -> share of the opaque pixels, for each family with at least ~16 % (the
	## most common one always, if it has 8 %). Green needs more (grass and leaves are
	## everywhere). Search ranks colour matches by the share.
	var out := {}
	if img == null or img.is_empty():
		return out
	var im := img.duplicate() as Image
	if im.is_compressed():
		if im.decompress() != OK:
			return out
	im.convert(Image.FORMAT_RGBA8)
	var w := mini(im.get_width(), 48)
	var h := mini(im.get_height(), 48)
	if w < 1 or h < 1:
		return out
	if im.get_width() != w or im.get_height() != h:
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var counts := {}
	var total := 0
	for y in h:
		for x in w:
			var c := im.get_pixel(x, y)
			if c.a < 0.6:
				continue
			var f := color_of_pixel(c)
			if f.is_empty():
				continue
			counts[f] = int(counts.get(f, 0)) + 1
			total += 1
	if total < 12:
		return out
	var fams := counts.keys()
	fams.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	for i in fams.size():
		var f: String = fams[i]
		var share := float(counts[f]) / total
		var need := 0.28 if f == "green" else 0.16
		if share >= need or (i == 0 and share >= 0.08):
			out[f] = snappedf(share, 0.01)
		if out.size() >= max_colors:
			break
	return out
