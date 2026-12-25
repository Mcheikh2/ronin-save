extends RefCounted
## The small game whose state the demo and the tests save: an expedition mapping a 24 x 16 grid.
##
## Its save format went through three schema versions, which is what the migrations below replay:
## [codeblock]
## v1  party {name, x, y, hp 0..10}, items [String], day, fog PackedByteArray, seed
## v2  items counted into inventory Dictionary[String, int]; hp -> health 0.0..1.0; journal Array[String]
## v3  party.pos Vector2i and banner Color; day -> clock {day, hour}; fog -> explored (0 unknown,
##     1 seen, 2 visited); route PackedVector2Array; rng {seed, state}; map_size Vector2i
## [/codeblock]
## Every step checks its input against the schema of the version it reads and returns an error text
## instead of failing halfway, the pattern docs/API.md recommends for game migrations.

const VERSION := 3
const SIZE := Vector2i(24, 16)
const CELL := 8
const ITEMS: Array[String] = ["rope", "lamp oil", "chalk", "compass", "brass key", "seed pouch", "map scrap", "flint"]
const ROUTE_LIMIT := 400

const PAPER := Color("efe9dc")
const HATCH := Color("d8cfbd")
const SEEN := Color("e3d7bd")
const VISITED := Color("cbb68c")
const GRID := Color("e6dfcf")
const RED_INK := Color("a8322d")
const INK := Color("2b2a27")



static func migrations() -> RSaveMigrations:
	return RSaveMigrations.new() \
		.add(1, "Count items into an inventory; health as a fraction", _v1_to_v2) \
		.add(2, "Position as Vector2i; clock, visited map, route and RNG state", _v2_to_v3)


## The shape of version 3 data, checked on every load.
static func schema() -> RSaveSchema:
	return RSaveSchema.dict({
		"party": RSaveSchema.dict({
			"name": RSaveSchema.text().size_between(1, 40),
			"pos": RSaveSchema.of_type(TYPE_VECTOR2I).check(_inside_map),
			"health": RSaveSchema.floating().between(0.0, 1.0),
			"banner": RSaveSchema.of_type(TYPE_COLOR),
		}),
		"inventory": RSaveSchema.dict_of(RSaveSchema.text(), RSaveSchema.integer().between(0, 9999)),
		"journal": RSaveSchema.array_of(RSaveSchema.text().max_length(200)).size_between(0, 500),
		"clock": RSaveSchema.dict({"day": RSaveSchema.integer().between(1, 100000), "hour": RSaveSchema.floating().between(0.0, 24.0)}),
		"explored": RSaveSchema.packed(TYPE_PACKED_BYTE_ARRAY).size(SIZE.x * SIZE.y).between(0, 2),
		"route": RSaveSchema.packed(TYPE_PACKED_VECTOR2_ARRAY).size_between(1, ROUTE_LIMIT),
		"rng": RSaveSchema.dict({"seed": RSaveSchema.integer(), "state": RSaveSchema.integer()}),
		"map_size": RSaveSchema.one_of([SIZE]),
	})


static func schema_v1() -> RSaveSchema:
	return RSaveSchema.dict({
		"party": RSaveSchema.dict({"name": RSaveSchema.text().size_between(1, 40), "x": RSaveSchema.integer().between(0, SIZE.x - 1),
			"y": RSaveSchema.integer().between(0, SIZE.y - 1), "hp": RSaveSchema.integer().between(0, 10)}),
		"items": RSaveSchema.array_of(RSaveSchema.text()).size_between(0, 1000),
		"day": RSaveSchema.integer().between(1, 100000),
		"fog": RSaveSchema.packed(TYPE_PACKED_BYTE_ARRAY).size(SIZE.x * SIZE.y).between(0, 1),
		"seed": RSaveSchema.integer(),
	})


static func schema_v2() -> RSaveSchema:
	return RSaveSchema.dict({
		"party": RSaveSchema.dict({"name": RSaveSchema.text().size_between(1, 40), "x": RSaveSchema.integer().between(0, SIZE.x - 1),
			"y": RSaveSchema.integer().between(0, SIZE.y - 1), "health": RSaveSchema.floating().between(0.0, 1.0)}),
		"inventory": RSaveSchema.dict_of(RSaveSchema.text(), RSaveSchema.integer().between(0, 9999)),
		"journal": RSaveSchema.array_of(RSaveSchema.text()),
		"day": RSaveSchema.integer().between(1, 100000),
		"fog": RSaveSchema.packed(TYPE_PACKED_BYTE_ARRAY).size(SIZE.x * SIZE.y).between(0, 1),
		"seed": RSaveSchema.integer(),
	})


static func _inside_map(v: Variant) -> String:
	var p: Vector2i = v
	return "" if p.x >= 0 and p.y >= 0 and p.x < SIZE.x and p.y < SIZE.y else "outside the map"


static func _v1_to_v2(d: Dictionary) -> Variant:
	var problems := schema_v1().validate(d, 1)
	if not problems.is_empty():
		return "not a version 1 save: " + problems[0]
	var inventory: Dictionary[String, int] = {}
	for item: String in d["items"]:
		inventory[item] = inventory.get(item, 0) + 1
	var party: Dictionary = d["party"]
	party["health"] = float(party["hp"]) / 10.0
	party.erase("hp")
	d.erase("items")
	d["inventory"] = inventory
	var journal: Array[String] = []
	d["journal"] = journal
	return d


static func _v2_to_v3(d: Dictionary) -> Variant:
	var problems := schema_v2().validate(d, 1)
	if not problems.is_empty():
		return "not a version 2 save: " + problems[0]
	var party: Dictionary = d["party"]
	var pos := Vector2i(party["x"], party["y"])
	party.erase("x")
	party.erase("y")
	party["pos"] = pos
	party["banner"] = Color("a8322d")
	d["clock"] = {"day": d["day"], "hour": 8.0}
	d.erase("day")
	var explored: PackedByteArray = d["fog"]
	explored[pos.y * SIZE.x + pos.x] = 2
	d.erase("fog")
	d["explored"] = explored
	d["route"] = PackedVector2Array([Vector2(pos)])
	var rng := RandomNumberGenerator.new()
	rng.seed = d["seed"]
	d["rng"] = {"seed": d["seed"], "state": rng.state}
	d.erase("seed")
	d["map_size"] = SIZE
	return d


# ----------------------------------------------------------------------------------------- simulation

## A new expedition at the harbour on the west edge.
static func new_state(seed: int, name: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var explored := PackedByteArray()
	explored.resize(SIZE.x * SIZE.y)
	var start := Vector2i(1, SIZE.y / 2)
	var inventory: Dictionary[String, int] = {"rope": 2, "lamp oil": 3}
	var journal: Array[String] = ["Day 1: set out from the harbour."]
	var s := {
		"party": {"name": name, "pos": start, "health": 1.0, "banner": Color("a8322d")},
		"inventory": inventory,
		"journal": journal,
		"clock": {"day": 1, "hour": 8.0},
		"explored": explored,
		"route": PackedVector2Array([Vector2(start)]),
		"rng": {"seed": seed, "state": rng.state},
		"map_size": SIZE,
	}
	_reveal(s, start)
	return s


## Advance the expedition by one move. Deterministic: everything random comes from the RNG state
## kept in the save, so a loaded game continues exactly as the original would have.
static func step(s: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = s["rng"]["seed"]
	rng.state = s["rng"]["state"]
	var party: Dictionary = s["party"]
	var pos: Vector2i = party["pos"]
	var roll := rng.randf()
	var dir := Vector2i(1, 0) if roll < 0.4 else (Vector2i(0, 1) if roll < 0.6 else (Vector2i(0, -1) if roll < 0.8 else Vector2i(-1, 0)))
	var next := (pos + dir).clamp(Vector2i.ZERO, SIZE - Vector2i.ONE)
	party["pos"] = next
	party["health"] = clampf(float(party["health"]) + rng.randf_range(-0.03, 0.022), 0.05, 1.0)
	var clock: Dictionary = s["clock"]
	clock["hour"] = float(clock["hour"]) + 1.5 + rng.randf() * 0.5
	if float(clock["hour"]) >= 24.0:
		clock["hour"] = float(clock["hour"]) - 24.0
		clock["day"] = int(clock["day"]) + 1
	var route: PackedVector2Array = s["route"]
	route.append(Vector2(next) + Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.22, 0.22)))
	if route.size() > ROUTE_LIMIT:
		route = route.slice(route.size() - ROUTE_LIMIT)
	s["route"] = route
	_reveal(s, next)
	if rng.randf() < 0.09:
		var item: String = ITEMS[rng.randi_range(0, ITEMS.size() - 1)]
		var inventory: Dictionary = s["inventory"]
		inventory[item] = int(inventory.get(item, 0)) + 1
		var journal: Array = s["journal"]
		if journal.size() < 500:
			journal.append("Day %d: found %s at %d, %d." % [clock["day"], item, next.x, next.y])
	s["rng"]["state"] = rng.state


static func _reveal(s: Dictionary, at: Vector2i) -> void:
	var explored: PackedByteArray = s["explored"]
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := at + Vector2i(dx, dy)
			if c.x >= 0 and c.y >= 0 and c.x < SIZE.x and c.y < SIZE.y and explored[c.y * SIZE.x + c.x] == 0:
				explored[c.y * SIZE.x + c.x] = 1
	explored[at.y * SIZE.x + at.x] = 2
	s["explored"] = explored


static func explored_share(s: Dictionary) -> float:
	var explored: PackedByteArray = s.get("explored", PackedByteArray())
	if explored.is_empty():
		return 0.0
	var n := 0
	for b in explored:
		if b > 0:
			n += 1
	return float(n) / float(explored.size())


# ------------------------------------------------------------------------------------------- pictures

## The expedition map as an image (8 px per cell), used for slot thumbnails.
static func render_image(s: Dictionary) -> Image:
	var img := Image.create_empty(SIZE.x * CELL, SIZE.y * CELL, false, Image.FORMAT_RGB8)
	img.fill(PAPER)
	var explored: PackedByteArray = s.get("explored", PackedByteArray())
	for cy in SIZE.y:
		for cx in SIZE.x:
			var v := explored[cy * SIZE.x + cx] if explored.size() == SIZE.x * SIZE.y else 0
			var rect := Rect2i(cx * CELL, cy * CELL, CELL, CELL)
			if v == 0:
				for i in CELL:
					for j in CELL:
						if (i + j) % 4 == 0:
							img.set_pixel(rect.position.x + i, rect.position.y + j, HATCH)
			else:
				img.fill_rect(rect.grow(-1), SEEN if v == 1 else VISITED)
	var route: PackedVector2Array = s.get("route", PackedVector2Array())
	for i in range(1, route.size()):
		_line(img, (route[i - 1] + Vector2(0.5, 0.5)) * CELL, (route[i] + Vector2(0.5, 0.5)) * CELL, RED_INK)
	var party: Dictionary = s.get("party", {})
	var pos: Variant = party.get("pos", null)
	if pos is Vector2i:
		var p: Vector2i = pos
		img.fill_rect(Rect2i(p.x * CELL + 2, p.y * CELL + 2, CELL - 4, CELL - 4), INK)
	return img


static func _line(img: Image, a: Vector2, b: Vector2, color: Color) -> void:
	var steps := int(maxf(absf(b.x - a.x), absf(b.y - a.y))) + 1
	for i in steps + 1:
		var p := a.lerp(b, float(i) / float(steps))
		var x := int(p.x)
		var y := int(p.y)
		if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
			img.set_pixel(x, y, color)


# ------------------------------------------------------------------------------- fixture-era samples

## The sample saves of each schema version used by tests/fixtures/make_fixtures.gd.
static func sample_v1() -> Dictionary:
	var fog := PackedByteArray()
	fog.resize(SIZE.x * SIZE.y)
	for y in range(5, 10):
		for x in range(0, 8):
			fog[y * SIZE.x + x] = 1
	return {
		"party": {"name": "Ines Vale", "x": 6, "y": 7, "hp": 7},
		"items": ["rope", "rope", "lamp oil", "compass", "rope"],
		"day": 3,
		"fog": fog,
		"seed": 1187,
	}


static func sample_v2() -> Dictionary:
	var fog := PackedByteArray()
	fog.resize(SIZE.x * SIZE.y)
	for y in range(3, 12):
		for x in range(0, 12):
			fog[y * SIZE.x + x] = 1
	var inventory: Dictionary[String, int] = {"rope": 1, "chalk": 4, "brass key": 1}
	var journal: Array[String] = ["Day 2: the marsh path is flooded.", "Day 5: the ridge camp is dry."]
	return {
		"party": {"name": "Tomas Reyes", "x": 10, "y": 4, "health": 0.85},
		"inventory": inventory,
		"journal": journal,
		"day": 6,
		"fog": fog,
		"seed": 9001,
	}


static func sample_v3(steps: int = 90) -> Dictionary:
	var s := new_state(4242, "Mara Quist")
	for i in steps:
		step(s)
	return s
