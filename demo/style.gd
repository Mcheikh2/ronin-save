extends RefCounted
## Colours, type and drawing helpers of the archive room: a storage room with warm grey walls, boxes
## of acid-free board on steel shelves, paper labels in metal holders, typed text, and two rubber
## stamps (DAMAGED in red, RESTORED in green) that are only ever drawn for a real state.

const GROUND := Color("7a7368")
const GROUND_DARK := Color("6a645a")
const PLANK := Color("57524a")
const PLANK_EDGE := Color("958e81")
const BOARD := Color("c9c0af")
const BOARD_EDGE := Color("8c8474")
const BOARD_LID := Color("b9af9c")
const HOLE := Color("4c4740")
const PAPER := Color("f4efe4")
const PAPER_DIM := Color("e4ddcd")
const RULE := Color("e2d9c8")
const RULE_RED := Color("c98273")
const STEEL := Color("48443e")
const INK := Color("2b2a27")
const INK_SOFT := Color("59544b")
const INK_FAINT := Color("8d8678")
const RED := Color("a8322d")
const GREEN := Color("2e6a3b")
const HIGHLIGHT := Color("e9d9a8")

const REGULAR: FontFile = preload("res://demo/fonts/IBMPlexMono-Regular.woff2")
const MEDIUM: FontFile = preload("res://demo/fonts/IBMPlexMono-Medium.woff2")
const BOLD: FontFile = preload("res://demo/fonts/IBMPlexMono-Bold.woff2")


## Width of one character of Plex Mono at a size (every glyph has the same advance).
static func char_width(size: int) -> float:
	return REGULAR.get_char_size(0x30, size).x


## Cut text to the characters that fit in a width, ending with "..." when cut.
static func fit(text: String, width: float, size: int) -> String:
	var n := int(floor(width / char_width(size)))
	if text.length() <= n:
		return text
	return text.left(maxi(n - 3, 0)) + "..."


## Split text into lines of at most the characters that fit in a width, breaking at spaces.
static func wrap(text: String, width: float, size: int) -> PackedStringArray:
	var n := maxi(int(floor(width / char_width(size))), 8)
	var out := PackedStringArray()
	for paragraph in text.split("\n"):
		var line := ""
		for word in paragraph.split(" "):
			while word.length() > n:
				if line != "":
					out.append(line)
					line = ""
				out.append(word.left(n))
				word = word.substr(n)
			if line == "":
				line = word
			elif line.length() + 1 + word.length() <= n:
				line += " " + word
			else:
				out.append(line)
				line = word
		out.append(line)
	return out


static func text(ci: CanvasItem, at: Vector2, s: String, size: int, color: Color, font: Font = REGULAR) -> void:
	ci.draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func text_right(ci: CanvasItem, right_x: float, baseline: float, s: String, size: int, color: Color, font: Font = REGULAR) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	ci.draw_string(font, Vector2(right_x - w, baseline), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Text with extra space between letters, as on a rubber stamp or a typed heading.
static func spaced(ci: CanvasItem, at: Vector2, s: String, size: int, color: Color, spacing: float, font: Font = BOLD) -> void:
	var x := at.x
	for i in s.length():
		ci.draw_char(font, Vector2(x, at.y), s[i], size, color)
		x += font.get_char_size(s.unicode_at(i), size).x + spacing


static func spaced_width(s: String, size: int, spacing: float, font: Font = BOLD) -> float:
	var w := 0.0
	for i in s.length():
		w += font.get_char_size(s.unicode_at(i), size).x + spacing
	return w - spacing


static func frame(ci: CanvasItem, r: Rect2, color: Color, width: float = 1.0) -> void:
	ci.draw_rect(r, color, false, width)


## A rubber stamp: a double border and spaced capitals, turned a little, in slightly thin ink.
static func stamp(ci: CanvasItem, center: Vector2, word: String, color: Color, size: int = 24, angle_deg: float = -7.0) -> void:
	var ink := Color(color, 0.9)
	var spacing := size * 0.22
	var outer := Rect2(-_stamp_size(word, size) / 2.0, _stamp_size(word, size))
	ci.draw_set_transform(center, deg_to_rad(angle_deg), Vector2.ONE)
	ci.draw_rect(outer, ink, false, 3.0)
	ci.draw_rect(outer.grow(-5.0), ink, false, 1.0)
	spaced(ci, Vector2(outer.position.x + size * 0.55, size * 0.36), word, size, ink, spacing)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The screen area a stamp covers, its turned border included (half of its 3 px line outside it).
static func stamp_bounds(center: Vector2, word: String, size: int, angle_deg: float) -> Rect2:
	var half := _stamp_size(word, size) / 2.0 + Vector2(1.5, 1.5)
	var turn := Transform2D(deg_to_rad(angle_deg), center)
	var out := Rect2(turn * -half, Vector2.ZERO)
	for corner in [Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]:
		out = out.expand(turn * corner)
	return out


static func _stamp_size(word: String, size: int) -> Vector2:
	return Vector2(spaced_width(word, size, size * 0.22) + size * 1.1, size * 1.75)


## Diagonal hatching inside a rect (an empty photo corner, unexplored map).
static func hatch(ci: CanvasItem, r: Rect2, color: Color, step: float = 6.0) -> void:
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var a := Vector2(x, r.end.y)
		var b := Vector2(x + r.size.y, r.position.y)
		# Clip the segment to the rect.
		if a.x < r.position.x:
			a = Vector2(r.position.x, r.end.y - (r.position.x - a.x))
		if b.x > r.end.x:
			b = Vector2(r.end.x, r.position.y + (b.x - r.end.x))
		if a.x <= b.x:
			ci.draw_line(a, b, color, 1.0)
		x += step


## The theme of the action buttons: typed paper tabs with an ink border and square corners.
static func button_theme() -> Theme:
	var t := Theme.new()
	t.default_font = MEDIUM
	t.default_font_size = 13
	var normal := _box(PAPER, INK_SOFT, 1)
	var hover := _box(Color("fffaf0"), INK, 2)
	var pressed := _box(INK, INK, 1)
	var focus := _box(Color(0, 0, 0, 0), RED, 2)
	var disabled := _box(PAPER_DIM, INK_FAINT, 1)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", PAPER)
	t.set_color("font_hover_pressed_color", "Button", PAPER)
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", INK_FAINT)
	return t


static func _box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(0)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s
