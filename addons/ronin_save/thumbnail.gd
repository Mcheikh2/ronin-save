class_name RSaveThumbnail
extends RefCounted
## PNG thumbnails for save slots. A thumbnail is stored in its own section of the file and covered by
## the header's SHA-256. Before Godot's PNG decoder sees the bytes, their structure is checked (the PNG
## signature, an IHDR of sane size first, every chunk inside the data, IEND last), so bytes that are not
## a PNG, or a PNG cut short, are refused without the decoder printing errors. The compressed image data
## inside the chunks is not checked: a crafted thumbnail with valid hashes and a broken image stream
## makes Godot's decoder print errors, and decode() returns null.

const MAX_SIDE := 1024
const _SIGNATURE: Array[int] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]


## Scale an image to fit max_size (keeping its proportions) and encode it as PNG.
static func encode(image: Image, max_size: Vector2i = Vector2i(320, 180)) -> PackedByteArray:
	if image == null or image.is_empty():
		return PackedByteArray()
	var img := image.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	var s := minf(float(max_size.x) / img.get_width(), float(max_size.y) / img.get_height())
	if s < 1.0:
		img.resize(maxi(1, roundi(img.get_width() * s)), maxi(1, roundi(img.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	return img.save_png_to_buffer()


## Decode PNG bytes into an Image, or null when the bytes are not a well-formed PNG.
static func decode(png: PackedByteArray) -> Image:
	if not is_well_formed(png):
		return null
	var img := Image.new()
	if img.load_png_from_buffer(png) != OK or img.is_empty():
		return null
	return img


## Decode into a texture for a TextureRect, or null.
static func to_texture(png: PackedByteArray) -> ImageTexture:
	var img := decode(png)
	return ImageTexture.create_from_image(img) if img != null else null


## Structural check of a PNG: signature, IHDR first with sides in 1..MAX_SIDE, chunks inside the data,
## IEND last and exactly at the end.
static func is_well_formed(png: PackedByteArray) -> bool:
	var n := png.size()
	if n < 8 + 25 + 12:
		return false
	for i in 8:
		if png[i] != _SIGNATURE[i]:
			return false
	var at := 8
	var first := true
	while at + 12 <= n:
		var length := _be32(png, at)
		var kind := png.slice(at + 4, at + 8).get_string_from_ascii()
		if length < 0 or length > n - at - 12:
			return false
		if first:
			if kind != "IHDR" or length != 13:
				return false
			var w := _be32(png, at + 8)
			var h := _be32(png, at + 12)
			if w < 1 or h < 1 or w > MAX_SIDE or h > MAX_SIDE:
				return false
			first = false
		at += 12 + length
		if kind == "IEND":
			return at == n
	return false


static func _be32(b: PackedByteArray, at: int) -> int:
	return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]
