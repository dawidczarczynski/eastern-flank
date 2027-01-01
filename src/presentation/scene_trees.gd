class_name SceneTrees
extends RefCounted
## Switches the whole tree set between the shipped trees and those of the battle look (TASK-317c):
## meshes (SceneTreeMeshes), leaf cards (photographed leaves, `card`) and with them the baked
## impostors. Everything cached from the other set is dropped, so a LOW battle after another one
## in the same process has the shipped trees again.

const CARDS := "res://assets/third_party/textures/leaf_cards/%s.png"
## The leaf card of each TreeMeshes species.
const CARD_OF := {
	&"pine": "pine",
	&"spruce": "spruce",
	&"birch": "birch",
	&"oak": "oak",
	&"alder": "alder",
	&"shrub": "shrub",
	&"undergrowth": "shrub",
}
## Alpha from which a texel is drawn (foliage_body.gdshaderinc ALPHA_SCISSOR_THRESHOLD).
const CUT := 0.5

static var _cards: Dictionary = {}


## Main thread, before anything of a map is built.
static func use(rich: bool) -> void:
	if TreeMeshes.rich == rich:
		return
	TreeMeshes.rich = rich
	TreeMeshes.reset()
	TreeField.reset_models()
	VisualScale.reset_tree_heights()
	TreeImpostors.reset()


## The photographed card of `species` with mipmaps that keep its share of drawn texels.
static func card(species: StringName) -> ImageTexture:
	var file: String = CARD_OF[species]
	if not _cards.has(file):
		var image := (load(CARDS % file) as Texture2D).get_image()
		if image.is_compressed():
			image.decompress()
		_cards[file] = ImageTexture.create_from_image(with_mipmaps(image))
	return _cards[file]


## `image` as RGBA8 with a mip chain whose alpha is scaled per level so that the same share of
## texels passes CUT: averaged alpha would make distant crowns thin and see-through.
static func with_mipmaps(image: Image) -> Image:
	var level := image.duplicate() as Image
	level.clear_mipmaps()
	level.convert(Image.FORMAT_RGBA8)
	var width := level.get_width()
	var wanted := _share(_alphas(level), 1.0)
	var data := level.get_data()
	while level.get_width() > 1:
		level.resize(level.get_width() >> 1, level.get_height() >> 1, Image.INTERPOLATE_BILINEAR)
		var alphas := _alphas(level)
		var low := 0.25
		var high := 6.0
		for step in 10:
			var middle := (low + high) * 0.5
			if _share(alphas, middle) < wanted:
				low = middle
			else:
				high = middle
		var bytes := level.get_data()
		for i in alphas.size():
			bytes[i * 4 + 3] = mini(int(alphas[i] * high), 255)
		data.append_array(bytes)
	return Image.create_from_data(width, width, true, Image.FORMAT_RGBA8, data)


static func _alphas(image: Image) -> PackedByteArray:
	var bytes := image.get_data()
	var out := PackedByteArray()
	@warning_ignore("integer_division")
	var count := bytes.size() / 4
	out.resize(count)
	for i in count:
		out[i] = bytes[i * 4 + 3]
	return out


static func _share(alphas: PackedByteArray, factor: float) -> float:
	var drawn := 0
	var limit := CUT * 255.0 / factor
	for a in alphas:
		if a >= limit:
			drawn += 1
	return float(drawn) / alphas.size()
