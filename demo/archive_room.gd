extends Control
## The demo screen of Ronin Save: an expedition game in play (top left), its saves as archive boxes
## on three shelves, a ledger of what the library reported, and a record card for the selected save:
## details, the file record, a migration report, a load or recovery report, or the JSON export.
## Every figure on screen is read back from the real files through the RoninSave autoload.

const Expedition := preload("res://demo/expedition.gd")
const Seed := preload("res://demo/seed_archive.gd")
const Tour := preload("res://demo/capture_tour.gd")
const S := preload("res://demo/style.gd")

const ROOT := "user://ronin_save_demo"
const GAME_VERSION := "1.3.0"

const PLAY := Rect2(24, 66, 960, 172)
const SHELF_TOP := 286.0
const BOX := Vector2(304, 150)
const BOX_GAP := 24.0
const ROW_STEP := 170.0
const COLUMNS := 3
const PER_PAGE := 9
const LEDGER := Rect2(24, 800, 960, 76)
const CARD := Rect2(1008, 66, 568, 810)
const LINE := 24.0
const NAMES: Array[String] = ["Ada Morrow", "Kenji Arai", "Lena Fosk", "Ravi Dunn", "Sana Okafor", "Piet Jansen"]

enum Mode { DETAILS, FILE, MIGRATION, LOAD, EXPORT, NOTE }

## The folder of the demo archive. A test sets its own folder before the room enters the tree.
var root_dir: String = ROOT
var state: Dictionary = {}
var slots: Array[RSaveSlotInfo] = []
var selected_id := ""
var page := 0
var mode := Mode.DETAILS
var report: RSaveMigrationReport = null
var last_load: RSaveResult = null
var export_lines := PackedStringArray()
var export_path := ""
var note_title := ""
var note_text := ""
## Slots restored by a load in this session: id -> where from ("backup", "autosave-2").
var restored := {}
var ledger: Array[String] = []

var _map: ImageTexture = null
var _thumbs := {}
var _file_cache := {}
var _buttons := {}
var _redraw_clock := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	theme = S.button_theme()
	RoninSave.configure(root_dir, Expedition.VERSION, GAME_VERSION, Expedition.migrations(), Expedition.schema())
	RoninSave.saved.connect(_on_saved)
	RoninSave.loaded.connect(_on_loaded)
	RoninSave.recovered.connect(_on_recovered)
	RoninSave.failed.connect(_on_failed)
	RoninSave.slots_changed.connect(_refresh)
	_build_buttons()
	if RoninSave.store.list_slots(RSaveStore.Sort.SLOT_ID, true, false).is_empty():
		_seed()
	_continue()
	_refresh()
	grab_focus()
	if RoninCapture.enabled:
		Tour.run(self)


func _process(delta: float) -> void:
	_redraw_clock += delta
	if _redraw_clock >= 1.0:
		_redraw_clock = 0.0
		queue_redraw()


# ------------------------------------------------------------------------------------------- actions

func walk() -> void:
	for i in 10:
		Expedition.step(state)
	_update_map()


func new_expedition() -> void:
	RoninSave.new_run()
	var name: String = NAMES[randi() % NAMES.size()]
	state = Expedition.new_state(randi(), name)
	_log("new expedition of %s (run %s)" % [name, RoninSave.store.run_id])
	_update_map()


func save_new() -> void:
	var n := 1
	while FileAccess.file_exists(RoninSave.store.slot_path("expedition-%d" % n)):
		n += 1
	var id := "expedition-%d" % n
	var r := RoninSave.save_slot(id, state, _info("Day %d, %s" % [int(state["clock"]["day"]), str(state["party"]["name"]).get_slice(" ", 0)]))
	if r.ok:
		select_id(id)


func save_over() -> void:
	var info := _selected()
	if info == null:
		return
	if info.kind == RSaveMeta.KIND_AUTOSAVE:
		_note("NOT SAVED", "Autosaves are written only by the autosave ring. Choose a manual slot, or save to a new slot.")
		return
	var r := RoninSave.save_slot(info.slot_id, state, _info(info.title()))
	if r.ok:
		restored.erase(info.slot_id)
		select_id(info.slot_id)
	else:
		_note("NOT SAVED", "%s\n\n%s: %s" % [r.message, r.error_name(), r.detail])


func autosave() -> void:
	var r := RoninSave.autosave(state, _info("Autosave"))
	if r.ok:
		select_id(r.slot_id)


func continue_newest() -> void:
	_continue()
	mode = Mode.LOAD
	queue_redraw()


func load_selected() -> void:
	var info := _selected()
	if info == null:
		return
	var id := info.slot_id
	var title := info.title()
	var r := RoninSave.load_slot(id)
	last_load = r
	if r.ok:
		state = r.data
		_update_map()
		if r.was_recovered():
			restored[id] = r.recovered_from
			if r.recovered_from.begins_with("autosave") and not id.begins_with("autosave"):
				# The slot's own files were unreadable and were moved aside: this game writes the recovered
				# state back under the slot's name, so the player finds the slot where it was.
				var back := RoninSave.save_slot(id, r.data, {"title": title, "playtime_sec": r.meta.playtime_sec,
					"thumbnail": Expedition.render_image(r.data), "extra": Seed.summary(r.data), "run_id": r.meta.run_id})
				if back.ok:
					_log("%s written again from %s" % [id, r.recovered_from])
	mode = Mode.LOAD
	selected_id = id
	queue_redraw()


func dry_run_selected() -> void:
	var info := _selected()
	if info == null:
		return
	report = RoninSave.dry_run(info.slot_id)
	mode = Mode.MIGRATION
	_log("dry run of %s: %s" % [info.slot_id, ("%d changes, nothing written" % report.change_count()) if report.ok else report.detail])
	queue_redraw()


func inspect_selected() -> void:
	mode = Mode.FILE
	queue_redraw()


func show_details() -> void:
	mode = Mode.DETAILS
	queue_redraw()


func export_selected() -> void:
	var info := _selected()
	if info == null:
		return
	var r := RoninSave.export_json(info.slot_id)
	if not r.ok:
		_note("NOT EXPORTED", "%s\n\n%s: %s" % [r.message, r.error_name(), r.detail])
		return
	DirAccess.make_dir_recursive_absolute(root_dir.path_join("exports"))
	export_path = root_dir.path_join("exports").path_join(info.slot_id + ".json")
	var f := FileAccess.open(export_path, FileAccess.WRITE)
	if f != null:
		f.store_string(r.text)
		f.close()
	export_lines = r.text.split("\n")
	_log("exported %s as JSON: %d lines, %d bytes" % [info.slot_id, export_lines.size(), r.text.to_utf8_buffer().size()])
	mode = Mode.EXPORT
	queue_redraw()


func copy_selected() -> void:
	var info := _selected()
	if info == null:
		return
	var base := info.slot_id.trim_prefix("autosave-") if info.kind == RSaveMeta.KIND_AUTOSAVE else info.slot_id
	if info.kind == RSaveMeta.KIND_AUTOSAVE:
		base = "kept-autosave"
	var id := base + "-copy"
	var n := 2
	while FileAccess.file_exists(RoninSave.store.slot_path(id)):
		id = "%s-copy-%d" % [base, n]
		n += 1
	var r := RoninSave.copy_slot(info.slot_id, id)
	if r.ok:
		_log("copied %s to %s" % [info.slot_id, id])
		select_id(id)
	else:
		_note("NOT COPIED", "%s\n\n%s: %s" % [r.message, r.error_name(), r.detail])


func delete_selected() -> void:
	var info := _selected()
	if info == null:
		return
	var err := RoninSave.delete_slot(info.slot_id)
	restored.erase(info.slot_id)
	_log("deleted %s (file, backup and leftovers)" % info.slot_id if err == RSaveError.Code.OK else "could not delete %s: %s" % [info.slot_id, RSaveError.name_of(err)])


## Flip a byte of the selected slot's file on purpose (and of its backup with also_backup), so the
## next load has to detect it and recover.
func damage_selected(also_backup: bool = false) -> void:
	var info := _selected()
	if info == null:
		return
	var what := Seed.damage_file(info.path, RoninSave.store.limits)
	_log("damaged %s on purpose: %s" % [info.path.get_file(), what])
	if also_backup and FileAccess.file_exists(info.path + ".bak"):
		_log("damaged %s on purpose: %s" % [(info.path + ".bak").get_file(), Seed.damage_file(info.path + ".bak", RoninSave.store.limits)])
	restored.erase(info.slot_id)
	mode = Mode.DETAILS
	_refresh()


func reset_archive() -> void:
	_wipe(root_dir)
	restored.clear()
	ledger.clear()
	_thumbs.clear()
	_file_cache.clear()
	_seed()
	_continue()
	selected_id = ""
	page = 0
	mode = Mode.DETAILS
	_refresh()


func select_id(id: String) -> void:
	selected_id = id
	for i in slots.size():
		if slots[i].slot_id == id:
			page = i / PER_PAGE
	if mode != Mode.FILE:
		mode = Mode.DETAILS
	queue_redraw()


# ----------------------------------------------------------------------------------------- internals

func _seed() -> void:
	for line in Seed.build(RoninSave.store):
		_log(line)
	_log("demo archive seeded with sample saves (demo data, see demo/seed_archive.gd)")


func _continue() -> void:
	var r := RoninSave.load_autosave()
	last_load = r
	if r.ok:
		state = r.data
	else:
		RoninSave.new_run()
		state = Expedition.new_state(4242, "Mara Quist")
	_update_map()


func _info(title: String) -> Dictionary:
	return {"title": title, "thumbnail": Expedition.render_image(state), "extra": Seed.summary(state)}


func _refresh() -> void:
	# Shelf order: manual slots filed by name, then the autosave ring.
	var all := RoninSave.store.list_slots(RSaveStore.Sort.SLOT_ID, true, true)
	var manual: Array[RSaveSlotInfo] = []
	var autos: Array[RSaveSlotInfo] = []
	for i in all:
		(autos if i.kind == RSaveMeta.KIND_AUTOSAVE else manual).append(i)
	slots = manual + autos
	_file_cache.clear()
	var ids := slots.map(func(i: RSaveSlotInfo) -> String: return i.slot_id)
	if not ids.has(selected_id):
		selected_id = slots[0].slot_id if not slots.is_empty() else ""
	page = clampi(page, 0, maxi(0, (slots.size() - 1) / PER_PAGE))
	queue_redraw()


func _selected() -> RSaveSlotInfo:
	for i in slots:
		if i.slot_id == selected_id:
			return i
	return null


func _update_map() -> void:
	_map = ImageTexture.create_from_image(Expedition.render_image(state))
	queue_redraw()


func _note(title: String, text: String) -> void:
	note_title = title
	note_text = text
	mode = Mode.NOTE
	queue_redraw()


func _log(line: String) -> void:
	ledger.append("%s  %s" % [Time.get_time_string_from_system(), line])
	if ledger.size() > 200:
		ledger = ledger.slice(ledger.size() - 200)
	queue_redraw()


func _on_saved(r: RSaveResult) -> void:
	_log("saved %s: %s in %.1f ms" % [r.slot_id, _size(r.bytes_written), r.elapsed_usec / 1000.0])


func _on_loaded(r: RSaveResult) -> void:
	var how := "" if r.migrated_from == 0 else ", migrated from schema v%d" % r.migrated_from
	_log("loaded %s%s in %.1f ms" % [r.slot_id, how, r.elapsed_usec / 1000.0])


func _on_recovered(r: RSaveResult) -> void:
	_log("RECOVERED %s from %s; damaged file moved to quarantine" % [r.slot_id, r.recovered_from])


func _on_failed(r: RSaveResult) -> void:
	_log("%s failed: %s (%s)" % [r.slot_id, r.error_name(), r.detail.left(90)])


func _build_buttons() -> void:
	var play := [["walk", "[W] Walk 10 steps", walk], ["new", "[R] New expedition", new_expedition],
		["save_new", "[N] Save to new slot", save_new], ["save_over", "[S] Save over slot", save_over],
		["autosave", "[A] Autosave", autosave], ["continue", "[L] Continue newest", continue_newest]]
	for i in play.size():
		var b := _button(play[i][1], play[i][2])
		b.position = Vector2(PLAY.end.x - 16 - 2 * 176 - 8 + (i % 2) * 184, PLAY.position.y + 40 + (i / 2) * 38)
		b.size = Vector2(176, 30)
		_buttons[play[i][0]] = b
	var card := [["load", "[Enter] Load", load_selected], ["dry", "[M] Dry run", dry_run_selected],
		["inspect", "[I] File", inspect_selected], ["json", "[J] JSON", export_selected],
		["copy", "[C] Copy", copy_selected], ["damage", "[X] Damage", damage_selected],
		["delete", "[Del] Delete", delete_selected], ["reset", "[Z] Reset demo", reset_archive]]
	for i in card.size():
		var b := _button(card[i][1], card[i][2])
		b.position = Vector2(CARD.position.x + 24 + (i % 4) * 132, CARD.end.y - 84 + (i / 4) * 38)
		b.size = Vector2(124, 30)
		_buttons[card[i][0]] = b


func _button(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	add_child(b)
	return b


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	for i in _page_range():
		if _box_rect(i - page * PER_PAGE).has_point(mb.position):
			select_id(slots[i].slot_id)
			if mb.double_click:
				load_selected()
			accept_event()
			return


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_W: walk()
		KEY_R: new_expedition()
		KEY_N: save_new()
		KEY_S: save_over()
		KEY_A: autosave()
		KEY_L: continue_newest()
		KEY_ENTER, KEY_KP_ENTER: load_selected()
		KEY_M: dry_run_selected()
		KEY_I: inspect_selected() if mode != Mode.FILE else show_details()
		KEY_J: export_selected()
		KEY_C: copy_selected()
		KEY_X: damage_selected(k.shift_pressed)
		KEY_DELETE: delete_selected()
		KEY_Z: reset_archive()
		KEY_LEFT: _move(-1)
		KEY_RIGHT: _move(1)
		KEY_UP: _move(-COLUMNS)
		KEY_DOWN: _move(COLUMNS)
		KEY_PAGEUP: _move(-PER_PAGE)
		KEY_PAGEDOWN: _move(PER_PAGE)
		KEY_ESCAPE: show_details()
		_: return
	get_viewport().set_input_as_handled()


func _move(by: int) -> void:
	if slots.is_empty():
		return
	var at := 0
	for i in slots.size():
		if slots[i].slot_id == selected_id:
			at = i
	select_id(slots[clampi(at + by, 0, slots.size() - 1)].slot_id)


func _page_range() -> Array:
	return range(page * PER_PAGE, mini(slots.size(), (page + 1) * PER_PAGE))


## Where a slot's box is drawn on the current page, in the room's coordinates; an empty rect when the
## slot is not on this page. The input test clicks there.
func box_rect_of(id: String) -> Rect2:
	for i in _page_range():
		if slots[i].slot_id == id:
			return _box_rect(i - page * PER_PAGE)
	return Rect2()


func _box_rect(index_on_page: int) -> Rect2:
	var col := index_on_page % COLUMNS
	var row := index_on_page / COLUMNS
	return Rect2(Vector2(PLAY.position.x + col * (BOX.x + BOX_GAP), SHELF_TOP + row * ROW_STEP), BOX)


func _wipe(dir: String) -> void:
	# Only ever inside the archive folder, and never user:// itself.
	if not root_dir.begins_with("user://") or root_dir.trim_prefix("user://").strip_edges().is_empty() \
			or not dir.begins_with(root_dir):
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_wipe(dir.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


static func _size(n: int) -> String:
	if n < 1024:
		return "%d B" % n
	if n < 1024 * 1024:
		return "%.1f KiB" % (n / 1024.0)
	return "%.2f MiB" % (n / 1048576.0)


func _thumb(info: RSaveSlotInfo, big: bool) -> Texture2D:
	if info.thumbnail.is_empty():
		return null
	var key := "%s:%s:%s" % [info.slot_id, info.header_sha256, big]
	if _thumbs.has(key):
		return _thumbs[key]
	var img := RSaveThumbnail.decode(info.thumbnail)
	var tex: Texture2D = null
	if img != null:
		if big:
			img.resize(img.get_width() * 2, img.get_height() * 2, Image.INTERPOLATE_NEAREST)
		else:
			img.resize(108, 72, Image.INTERPOLATE_LANCZOS)
		tex = ImageTexture.create_from_image(img)
	_thumbs[key] = tex
	return tex


# ------------------------------------------------------------------------------------------- drawing

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), S.GROUND)
	_draw_header()
	_draw_play()
	_draw_shelf()
	_draw_ledger()
	_draw_card()


func _draw_header() -> void:
	draw_rect(Rect2(0, 0, size.x, 50), S.GROUND_DARK)
	draw_line(Vector2(0, 50), Vector2(size.x, 50), S.PLANK, 2.0)
	S.spaced(self, Vector2(24, 33), "RONIN SAVE", 18, S.PAPER, 3.0)
	var x := 24.0 + S.spaced_width("RONIN SAVE", 18, 3.0) + 18.0
	S.text(self, Vector2(x, 33), "archive room / a demo of versioned saves for Godot 4", 14, S.PAPER_DIM)
	S.text_right(self, size.x - 24, 33, "store %s   game %s reads schema v1-v%d" % [root_dir, GAME_VERSION, Expedition.VERSION], 13, S.PAPER_DIM)


func _draw_play() -> void:
	var r := PLAY
	draw_rect(r, S.PAPER)
	S.frame(self, r, S.BOARD_EDGE)
	S.spaced(self, r.position + Vector2(16, 25), "IN PLAY", 12, S.INK_FAINT, 2.0)
	var party: Dictionary = state.get("party", {})
	var clock: Dictionary = state.get("clock", {"day": 1, "hour": 0.0})
	var map_rect := Rect2(r.position + Vector2(16, 34), Vector2(192, 128))
	if _map != null:
		draw_texture_rect(_map, map_rect, false)
	S.frame(self, map_rect.grow(1.0), S.INK)
	var x := r.position.x + 228
	var y := r.position.y + 48
	S.text(self, Vector2(x, y), str(party.get("name", "")), 18, S.INK, S.BOLD)
	var hour := float(clock.get("hour", 0.0))
	S.text(self, Vector2(x, y + 23), "day %d, %02d:%02d   step %d" % [int(clock.get("day", 1)), int(hour), int(fmod(hour, 1.0) * 60.0),
		(state.get("route", PackedVector2Array()) as PackedVector2Array).size() - 1], 14, S.INK_SOFT)
	var health := float(party.get("health", 0.0))
	S.text(self, Vector2(x, y + 45), "health", 14, S.INK_SOFT)
	var bar := Rect2(x + 64, y + 36, 150, 9)
	draw_rect(bar, S.PAPER_DIM)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * health, bar.size.y)), S.INK)
	S.frame(self, bar, S.INK_SOFT)
	S.text(self, Vector2(bar.end.x + 10, y + 45), "%d%%" % int(round(health * 100.0)), 14, S.INK_SOFT)
	S.text(self, Vector2(x, y + 67), "mapped %d%% of the 24 x 16 map" % int(round(Expedition.explored_share(state) * 100.0)), 14, S.INK_SOFT)
	var inv := PackedStringArray()
	var inventory: Dictionary = state.get("inventory", {})
	for k: Variant in inventory:
		inv.append("%s %d" % [k, inventory[k]])
	S.text(self, Vector2(x, y + 89), S.fit("carrying " + ", ".join(inv), 340, 14), 14, S.INK_SOFT)
	var journal: Array = state.get("journal", [])
	S.text(self, Vector2(x, y + 111), S.fit("journal: " + (str(journal.back()) if not journal.is_empty() else "empty"), 340, 13), 13, S.INK_FAINT)
	S.text(self, Vector2(r.end.x - 16 - 360, r.end.y - 14), "run %s   played %s (counting)" % [RoninSave.store.run_id.left(16),
		_clock_text(RoninSave.playtime_sec)], 12, S.INK_FAINT)


static func _clock_text(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]


func _draw_shelf() -> void:
	var total := slots.size()
	var title := "SHELF   %d saves on file" % total
	S.spaced(self, Vector2(PLAY.position.x, SHELF_TOP - 16), title, 12, S.PAPER, 2.0)
	var hint := "click a box or use the arrow keys" + ("   page %d of %d (PgUp/PgDn)" % [page + 1, (total - 1) / PER_PAGE + 1] if total > PER_PAGE else "")
	S.text_right(self, PLAY.end.x, SHELF_TOP - 16, hint, 12, S.PAPER_DIM)
	for row in 3:
		var y := SHELF_TOP + row * ROW_STEP + BOX.y
		draw_rect(Rect2(PLAY.position.x - 10, y, PLAY.size.x + 20, 9), S.PLANK)
		draw_line(Vector2(PLAY.position.x - 10, y), Vector2(PLAY.end.x + 10, y), S.PLANK_EDGE, 1.0)
	var shown := _page_range()
	for k in PER_PAGE:
		var rect := _box_rect(k)
		if k < shown.size():
			_draw_box(slots[shown[k]], rect)
		else:
			_draw_empty_space(rect)


func _draw_empty_space(r: Rect2) -> void:
	var c := Color(S.PAPER_DIM, 0.35)
	for side in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
			[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
		draw_dashed_line(side[0], side[1], c, 1.0, 6.0)
	S.text(self, r.get_center() + Vector2(-S.char_width(12) * 6.0, 4), "empty space", 12, c)


func _draw_box(info: RSaveSlotInfo, r: Rect2) -> void:
	var selected := info.slot_id == selected_id
	draw_rect(r, S.BOARD)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 7)), S.BOARD_LID)
	S.frame(self, r, S.BOARD_EDGE)
	# Finger hole of the box.
	var hole := Rect2(r.position.x + r.size.x / 2 - 30, r.position.y + 13, 60, 11)
	draw_rect(Rect2(hole.position + Vector2(5.5, 0), hole.size - Vector2(11, 0)), S.HOLE)
	draw_circle(hole.position + Vector2(5.5, 5.5), 5.5, S.HOLE)
	draw_circle(hole.position + Vector2(hole.size.x - 5.5, 5.5), 5.5, S.HOLE)
	# The label in its metal holder.
	var holder := Rect2(r.position + Vector2(10, 32), Vector2(r.size.x - 20, r.size.y - 42))
	draw_rect(holder, S.STEEL)
	var p := holder.grow(-2.0)
	draw_rect(p, S.PAPER)
	var photo := box_photo(r)
	var tex := _thumb(info, false)
	if tex != null:
		draw_texture_rect(tex, photo, false)
	else:
		draw_rect(photo, S.PAPER_DIM)
		S.hatch(self, photo, S.RULE, 7.0)
		S.text(self, photo.position + Vector2(13, 41), "no picture", 12, S.INK_FAINT)
	S.frame(self, photo, S.INK_SOFT)
	var tx := p.position.x + 124
	var tw := p.end.x - tx - 6
	var kind := "AUTO" if info.kind == RSaveMeta.KIND_AUTOSAVE else ""
	S.text(self, Vector2(tx, p.position.y + 18), S.fit(info.slot_id.to_upper(), tw, 13), 13, S.INK, S.BOLD)
	var meta := info.meta
	var lines := PackedStringArray()
	if meta != null:
		lines.append(meta.title)
		var day: Variant = meta.extra.get("day", null)
		lines.append(("day %s  " % day if day != null else "") + meta.playtime_text())
		lines.append("v%d  %s" % [info.schema_version, _size(info.file_size) if info.file_size > 0 else ""])
	else:
		lines.append("no readable label")
	for i in lines.size():
		S.text(self, Vector2(tx, p.position.y + 36 + i * 17), S.fit(lines[i], tw, 12), 12, S.INK_SOFT)
	draw_line(Vector2(p.position.x + 6, p.position.y + 84), Vector2(p.end.x - 6, p.position.y + 84), S.RULE, 1.0)
	var status := _status_line(info)
	S.text(self, Vector2(p.position.x + 6, p.position.y + 99), S.fit(status[0], p.size.x - 12, 11), 11, status[1], S.MEDIUM)
	if kind != "":
		S.text_right(self, p.end.x - 6, p.position.y + 18, kind, 11, S.INK_FAINT, S.MEDIUM)
	# The stamps go on the picture, which they fit inside, so the label text beside it stays readable.
	if info.status == RSaveSlotInfo.Status.DAMAGED or info.status == RSaveSlotInfo.Status.RECOVERABLE:
		S.stamp(self, photo.get_center(), "DAMAGED", S.RED, BOX_STAMPS["DAMAGED"][0], BOX_STAMPS["DAMAGED"][1])
	elif restored.has(info.slot_id):
		S.stamp(self, photo.get_center(), "RESTORED", S.GREEN, BOX_STAMPS["RESTORED"][0], BOX_STAMPS["RESTORED"][1])
	if selected:
		S.frame(self, r.grow(4.0), S.INK, 3.0)
		draw_rect(Rect2(r.position.x + 8, r.end.y + 1, 46, 7), S.PAPER)


## Size and turn of the stamps on a shelf box, which sit on its picture.
const BOX_STAMPS := {"DAMAGED": [14, -8.0], "RESTORED": [13, -6.0]}


## The picture on a shelf box drawn at r.
static func box_photo(r: Rect2) -> Rect2:
	return Rect2(r.position + Vector2(18, 40), Vector2(108, 72))


## The label text beside the picture: slot id, title, day and playtime, schema and file size.
static func box_label(r: Rect2) -> Rect2:
	return Rect2(r.position.x + 136, r.position.y + 34, r.size.x - 154, 84)


func _status_line(info: RSaveSlotInfo) -> Array:
	match info.status:
		RSaveSlotInfo.Status.DAMAGED:
			return ["FILE FAILS ITS CHECK - NO GOOD BACKUP", S.RED]
		RSaveSlotInfo.Status.RECOVERABLE:
			return ["FILE FAILS ITS CHECK - BACKUP PASSES", S.RED]
		RSaveSlotInfo.Status.NEWER:
			var gv := info.meta.game_version if info.meta != null else "?"
			return ["WRITTEN BY GAME %s - LEFT ALONE" % gv, S.INK_SOFT]
		RSaveSlotInfo.Status.OVER_LIMITS:
			return ["OVER THIS BUILD'S LIMITS - KEPT AS IT IS", S.INK_SOFT]
	if restored.has(info.slot_id):
		return ["RESTORED FROM %s" % str(restored[info.slot_id]).to_upper(), S.GREEN]
	if info.needs_migration:
		return ["SCHEMA v%d - MIGRATES TO v%d ON LOAD" % [info.schema_version, Expedition.VERSION], S.INK]
	if info.kind == RSaveMeta.KIND_AUTOSAVE:
		var seq := info.meta.sequence if info.meta != null else 0
		return ["AUTOSAVE NO. %d - EVERY CHECK PASSED" % seq, S.INK_SOFT]
	return ["MANUAL SLOT - EVERY CHECK PASSED", S.INK_SOFT]


func _draw_ledger() -> void:
	var r := LEDGER
	draw_rect(r, S.PAPER)
	S.frame(self, r, S.BOARD_EDGE)
	S.spaced(self, r.position + Vector2(16, 21), "LEDGER", 12, S.INK_FAINT, 2.0)
	var shown := ledger.slice(maxi(0, ledger.size() - 3))
	for i in shown.size():
		var y := r.position.y + 23 + i * 19
		draw_line(Vector2(r.position.x + 110, y + 4), Vector2(r.end.x - 16, y + 4), S.RULE, 1.0)
		S.text(self, Vector2(r.position.x + 110, y), S.fit(shown[i], r.size.x - 130, 12), 12, S.INK if i == shown.size() - 1 else S.INK_SOFT)


# --------------------------------------------------------------------------------------- record card

func _draw_card() -> void:
	var r := CARD
	draw_rect(r, S.PAPER)
	S.frame(self, r, S.BOARD_EDGE)
	var titles := {Mode.DETAILS: "DETAILS", Mode.FILE: "FILE RECORD", Mode.MIGRATION: "MIGRATION REPORT",
		Mode.LOAD: "LOAD REPORT", Mode.EXPORT: "JSON EXPORT", Mode.NOTE: "NOTE"}
	S.spaced(self, r.position + Vector2(24, 30), "RECORD CARD", 12, S.INK_FAINT, 2.0)
	S.text_right(self, r.end.x - 24, r.position.y + 30, titles[mode], 12, S.INK_FAINT, S.MEDIUM)
	draw_line(Vector2(r.position.x, r.position.y + 44), Vector2(r.end.x, r.position.y + 44), S.RULE_RED, 2.0)
	var ruled := mode == Mode.DETAILS or mode == Mode.MIGRATION or mode == Mode.LOAD or mode == Mode.NOTE
	if ruled:
		var y := r.position.y + 44 + LINE
		while y < r.end.y - 100:
			draw_line(Vector2(r.position.x + 1, y), Vector2(r.end.x - 1, y), S.RULE, 1.0)
			y += LINE
	match mode:
		Mode.DETAILS:
			_card_details()
		Mode.FILE:
			_card_file()
		Mode.MIGRATION:
			_card_migration()
		Mode.LOAD:
			_card_load()
		Mode.EXPORT:
			_card_export()
		Mode.NOTE:
			_card_note()


## Baseline of ruled line k (1 = the first line under the red rule).
func _line_y(k: int) -> float:
	return CARD.position.y + 44 + k * LINE - 6


func _card_title(title: String, sub: String) -> void:
	S.text(self, Vector2(CARD.position.x + 24, _line_y(2) - 2), S.fit(title, CARD.size.x - 48, 22), 22, S.INK, S.BOLD)
	S.text(self, Vector2(CARD.position.x + 24, _line_y(3)), S.fit(sub, CARD.size.x - 48, 13), 13, S.INK_SOFT)


## A "LABEL  value" row on ruled line k; long values wrap onto following lines. Returns the next line.
func _row(k: int, label: String, value: String, color: Color = S.INK, max_lines: int = 2) -> int:
	var x := CARD.position.x + 24
	S.text(self, Vector2(x, _line_y(k)), label, 11, S.INK_FAINT, S.MEDIUM)
	var lines := S.wrap(value, CARD.size.x - 48 - 112, 13)
	for i in mini(lines.size(), max_lines):
		S.text(self, Vector2(x + 112, _line_y(k + i)), lines[i], 13, color)
	return k + mini(lines.size(), max_lines)


func _card_details() -> void:
	var info := _selected()
	if info == null:
		_card_title("No saves", "The shelf is empty. Save the expedition with N.")
		return
	var meta := info.meta
	var kind := "autosave ring entry" if info.kind == RSaveMeta.KIND_AUTOSAVE else "manual slot"
	_card_title(info.title(), "%s   %s%s" % [info.slot_id, kind, "   label and picture from its backup" if info.meta_from_backup else ""])
	var photo := Rect2(CARD.position.x + 24, _line_y(4) - 10, 384, 256)
	var tex := _thumb(info, true)
	if tex != null:
		draw_texture_rect(tex, photo, false)
	else:
		draw_rect(photo, S.PAPER_DIM)
		S.hatch(self, photo, S.RULE, 9.0)
		S.text(self, photo.position + Vector2(118, 134), "saved without a picture", 13, S.INK_FAINT)
	S.frame(self, photo, S.INK_SOFT)
	var k := 15
	var status := ""
	var status_color := S.INK
	match info.status:
		RSaveSlotInfo.Status.OK:
			status = "the file passes every check (header, metadata, picture and payload hashes)"
		RSaveSlotInfo.Status.NEWER:
			status = "written by a newer game (schema v%d); this build reads up to v%d and leaves it alone" % [info.schema_version, Expedition.VERSION]
		RSaveSlotInfo.Status.OVER_LIMITS:
			status = "over this build's limits (%s); the file is kept as it is, never moved aside, and loads with the limits it was written under" % info.over_limit
		_:
			status = "the file fails its check: %s (%s)." % [RSaveError.name_of(info.error), info.detail]
			status += " Its backup passes; loading restores it." if info.backup_ok else " No backup passes; loading falls back to an autosave of the same run."
			status_color = S.RED
	k = _row(k, "STATUS", status, status_color, 3)
	if meta != null:
		k = _row(k, "SAVED", "%s   (created %s)" % [meta.saved_text(), meta.created_text()])
		k = _row(k, "PLAYED", "%s   %d write%s to this slot" % [meta.playtime_text(), meta.save_count, "" if meta.save_count == 1 else "s"])
		k = _row(k, "WRITTEN BY", "game %s, schema v%d%s" % [meta.game_version, info.schema_version,
			(" (migrates to v%d on load)" % Expedition.VERSION) if info.needs_migration else ""])
		k = _row(k, "RUN", meta.run_id if meta.run_id != "" else "-")
		k = _row(k, "SUMMARY", _summary_text(meta.extra))
	k = _row(k, "FILE", "%s   %s" % [info.path.trim_prefix(root_dir + "/"), _size(info.file_size)])
	var of_backup := " (backup)" if info.meta_from_backup else ""
	if info.raw_length > 0:
		k = _row(k, "PAYLOAD", "%s, %s, %s (%s decoded)%s" % [RSaveContainer.encoding_name(info.encoding),
			RSaveContainer.compression_name(info.compression), _size(info.payload_length), _size(info.raw_length), of_backup])
	if info.payload_sha256 != "":
		k = _row(k, "SHA-256", info.payload_sha256.left(32) + "..." + of_backup)
	var backup := "none yet (made when the slot is saved again)"
	if info.has_backup:
		backup = "%s.bak %s" % [info.path.get_file(), "passes its check" if info.backup_ok else "fails its check"]
	k = _row(k, "BACKUP", backup)
	if info.status == RSaveSlotInfo.Status.DAMAGED or info.status == RSaveSlotInfo.Status.RECOVERABLE:
		S.stamp(self, Vector2(CARD.end.x - 110, _line_y(6)), "DAMAGED", S.RED, 26, -8.0)
	elif restored.has(info.slot_id):
		S.stamp(self, Vector2(CARD.end.x - 110, _line_y(6)), "RESTORED", S.GREEN, 24, -6.0)


## The demo game's slot-list summary in words ("day 9, Mara Quist, 34% mapped, 7 items").
static func _summary_text(extra: Dictionary) -> String:
	var parts := PackedStringArray()
	if extra.has("day"):
		parts.append("day %s" % extra["day"])
	if extra.has("party"):
		parts.append(str(extra["party"]))
	if extra.has("mapped"):
		parts.append("%s%% mapped" % extra["mapped"])
	if extra.has("items"):
		parts.append("%s items" % extra["items"])
	for key: Variant in extra:
		if not ["day", "party", "mapped", "items", "steps"].has(key):
			parts.append("%s %s" % [key, extra[key]])
	return ", ".join(parts) if not parts.is_empty() else "-"


static func _local_time(unix: float) -> String:
	if unix <= 0.0:
		return "not recorded"
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return Time.get_datetime_string_from_unix_time(int(unix) + bias, true)


func _card_file() -> void:
	var info := _selected()
	if info == null:
		return
	var path := info.path
	var bytes: PackedByteArray = _file_cache.get(path, PackedByteArray())
	if bytes.is_empty() and FileAccess.file_exists(path):
		bytes = FileAccess.get_file_as_bytes(path)
		_file_cache[path] = bytes
	var x := CARD.position.x + 24
	S.text(self, Vector2(x, CARD.position.y + 78), S.fit(path.trim_prefix(root_dir + "/"), CARD.size.x - 48, 20), 20, S.INK, S.BOLD)
	S.text(self, Vector2(x, CARD.position.y + 100), "%d bytes on disk; the first 104 are the header" % bytes.size(), 13, S.INK_SOFT)
	if bytes.size() < RSaveContainer.HEADER_SIZE:
		S.text(self, Vector2(x, CARD.position.y + 140), "The file is shorter than a header.", 13, S.RED)
		return
	# Hex of the header; each field is shaded, alternating two tones, so its bytes read as one group.
	var starts := [0, 8, 10, 12, 13, 14, 16, 20, 24, 28, 32, 36, 40, 72]
	var y0 := CARD.position.y + 132
	var cw := S.char_width(12)
	for row in 7:
		var y := y0 + row * 19
		S.text(self, Vector2(x, y), "%04x" % (row * 16), 12, S.INK_FAINT)
		for col in 16:
			var i := row * 16 + col
			if i >= RSaveContainer.HEADER_SIZE:
				break
			var field := 0
			for f in starts.size():
				if i >= starts[f]:
					field = f
			var cx := x + cw * (6 + col * 3 + (1 if col >= 8 else 0))
			draw_rect(Rect2(cx - 2, y - 13, cw * 2 + 4 + (cw if col != 7 and col != 15 and i + 1 < RSaveContainer.HEADER_SIZE and starts.find(i + 1) < 0 else 0.0), 17),
				S.HIGHLIGHT if field % 2 == 0 else S.PAPER_DIM)
			S.text(self, Vector2(cx, y), "%02x" % bytes[i], 12, S.INK)
	var c := RSaveContainer.from_bytes(bytes, RoninSave.store.limits, RSaveContainer.Read.FULL)
	var head := RSaveContainer.from_bytes(bytes, RoninSave.store.limits, RSaveContainer.Read.HEAD)
	var ok_payload := c.error == RSaveError.Code.OK
	var ok_head := head.error == RSaveError.Code.OK
	var y := y0 + 7 * 19 + 26
	var fields := [
		["0", "magic", "89 52 53 41 56 45 0d 0a  (\\x89RSAVE\\r\\n)"],
		["8", "container", "version %d, header %d bytes" % [bytes.decode_u16(8), bytes.decode_u16(10)]],
		["12", "payload", "%s form, %s" % [RSaveContainer.encoding_name(bytes[12]), RSaveContainer.compression_name(bytes[13])]],
		["16", "schema", "version %d of the game's data" % bytes.decode_u32(16)],
		["20", "sections", "metadata %s, picture %s, payload %s (%s decoded)" % [_size(bytes.decode_u32(20)), _size(bytes.decode_u32(24)),
			_size(bytes.decode_u32(28)), _size(bytes.decode_u32(32))]],
		["40", "payload hash", bytes.slice(40, 52).hex_encode() + "...  " + ("matches" if ok_payload else "DOES NOT MATCH" if ok_head else "-")],
		["72", "header hash", bytes.slice(72, 84).hex_encode() + "...  " + ("matches" if ok_head else "DOES NOT MATCH")],
	]
	for f in fields:
		S.text(self, Vector2(x, y), f[0], 12, S.INK_FAINT)
		S.text(self, Vector2(x + 34, y), f[1], 12, S.INK_SOFT, S.MEDIUM)
		var red: bool = String(f[2]).contains("DOES NOT")
		var wrapped := S.wrap(f[2], CARD.size.x - 48 - 150, 12)
		for i in wrapped.size():
			S.text(self, Vector2(x + 150, y + i * 18), wrapped[i], 12, S.RED if red else S.INK)
		y += 18 * wrapped.size() + 6
	y += 14
	S.spaced(self, Vector2(x, y), "METADATA SECTION", 11, S.INK_FAINT, 1.5)
	y += 22
	var meta := info.meta
	if meta == null:
		S.text(self, Vector2(x, y), "unreadable", 12, S.RED)
		return
	var md := meta.to_dict()
	for key: String in md:
		var v := str(md[key])
		if key.ends_with("_unix"):
			v = "%.3f (%s)" % [float(md[key]), _local_time(float(md[key]))]
		elif key == "extra":
			v = _summary_text(md[key])
		S.text(self, Vector2(x, y), key, 12, S.INK_SOFT)
		S.text(self, Vector2(x + 150, y), S.fit(v, CARD.size.x - 48 - 150, 12), 12, S.INK)
		y += 18
		if y > CARD.end.y - 110:
			break


func _card_migration() -> void:
	if report == null:
		return
	var x := CARD.position.x + 24
	var name := report.source.get_file()
	if not report.ok:
		_card_title("No migration", "%s: %s" % [name, RSaveError.name_of(report.error)])
		var k := 5
		for line in S.wrap(report.detail, CARD.size.x - 48, 13):
			S.text(self, Vector2(x, _line_y(k)), line, 13, S.INK)
			k += 1
		return
	if report.from_version == report.to_version:
		_card_title("Already current", "%s is schema v%d; there is nothing to migrate" % [name, report.from_version])
		return
	_card_title("Schema v%d to v%d" % [report.from_version, report.to_version], "%s   dry run: nothing was written" % name)
	var k := 4
	var last_line := 23
	for step in report.steps:
		if k > last_line:
			break
		var timing := "%.2f ms" % (float(step["usec"]) / 1000.0)
		var head := "STEP %d > %d" % [step["from"], step["to"]]
		S.text(self, Vector2(x, _line_y(k)), head, 12, S.INK, S.BOLD)
		var label_x := x + S.char_width(12) * (head.length() + 2)
		var room := CARD.end.x - 24 - label_x - S.char_width(12) * (timing.length() + 2)
		var label_lines := S.wrap(str(step["label"]), room, 12)
		S.text(self, Vector2(label_x, _line_y(k)), label_lines[0], 12, S.INK_SOFT)
		S.text_right(self, CARD.end.x - 24, _line_y(k), timing, 12, S.INK_FAINT)
		k += 1
		if label_lines.size() > 1:
			var rest := " ".join(label_lines.slice(1))
			S.text(self, Vector2(label_x, _line_y(k)), S.fit(rest, CARD.end.x - 24 - label_x, 12), 12, S.INK_SOFT)
			k += 1
		var changes: Array = step["changes"]
		for i in changes.size():
			if k > last_line:
				S.text(self, Vector2(x + 34, _line_y(k)), "... %d more change%s" % [changes.size() - i, "" if changes.size() - i == 1 else "s"], 12, S.INK_FAINT)
				k += 1
				break
			var c: Dictionary = changes[i]
			var mark := "~"
			var text := "%s: %s to %s" % [c["path"], c["before"], c["after"]]
			match String(c["change"]):
				"added":
					mark = "+"
					text = "%s = %s" % [c["path"], c["after"]]
				"removed":
					mark = "-"
					text = "%s (was %s)" % [c["path"], c["before"]]
				"reordered":
					text = "%s: keys in a new order" % c["path"]
			S.text(self, Vector2(x + 16, _line_y(k)), mark, 13, S.INK, S.BOLD)
			S.text(self, Vector2(x + 34, _line_y(k)), S.fit(text, CARD.size.x - 48 - 34, 12), 12, S.INK)
			k += 1
	var verdict := "the migrated data matches the schema of v%d" % report.to_version if report.problems.is_empty() \
		else "%d problem(s): %s" % [report.problems.size(), report.problems[0]]
	k = _row(k, "SCHEMA CHECK", verdict, S.INK if report.problems.is_empty() else S.RED)
	if k <= 26:
		_row(k, "NEXT", "Enter loads it; the data is migrated in memory and the file keeps v%d until the game saves over it" % report.from_version, S.INK_SOFT, 2)


func _card_load() -> void:
	var r := last_load
	if r == null:
		return
	var x := CARD.position.x + 24
	if r.ok and not r.was_recovered():
		_card_title("Loaded " + r.slot_id, "%s in %.1f ms" % [r.path.trim_prefix(root_dir + "/"), r.elapsed_usec / 1000.0])
	elif r.ok:
		_card_title("Recovered " + r.slot_id, "loaded from %s in %.1f ms" % [r.recovered_from, r.elapsed_usec / 1000.0])
		S.stamp(self, Vector2(CARD.end.x - 120, _line_y(2)), "RESTORED", S.GREEN, 24, -6.0)
	else:
		_card_title("Not loaded: " + r.slot_id, r.error_name())
		if RSaveError.is_damage(r.error):
			S.stamp(self, Vector2(CARD.end.x - 110, _line_y(2)), "DAMAGED", S.RED, 26, -8.0)
	var k := 5
	if r.ok:
		var party: Dictionary = r.data.get("party", {})
		k = _row(k, "IN PLAY NOW", "the expedition of %s, day %d" % [party.get("name", "?"), int(r.data.get("clock", {}).get("day", 0))])
		if r.meta != null:
			k = _row(k, "RUN", "%s, playtime continues from %s" % [r.meta.run_id, r.meta.playtime_text()])
		if r.migrated_from > 0:
			k = _row(k, "MIGRATED", "from schema v%d to v%d in memory (%d steps; M shows them); the file on disk is unchanged" % [r.migrated_from,
				Expedition.VERSION, Expedition.VERSION - r.migrated_from])
	else:
		k = _row(k, "IN PLAY", "unchanged; a failed load never touches it", S.INK_SOFT)
	if r.message != "":
		k = _row(k, "TO THE PLAYER", "\"%s\"" % r.message, S.INK, 3)
	k += 1
	S.spaced(self, Vector2(x, _line_y(k)), "FILES TRIED, IN ORDER", 11, S.INK_FAINT, 1.5)
	k += 1
	for i in r.attempts.size():
		if k > 24:
			break
		var a: Dictionary = r.attempts[i]
		var code := int(a["error"])
		var ok := code == RSaveError.Code.OK
		var verdict_color := S.GREEN if ok else (S.RED if RSaveError.is_damage(code) else S.INK_SOFT)
		S.text(self, Vector2(x, _line_y(k)), "%d" % (i + 1), 13, S.INK_FAINT)
		S.text(self, Vector2(x + 22, _line_y(k)), S.fit("%s  %s" % [a["source"], str(a["path"]).get_file()], 330, 13), 13, S.INK)
		S.text_right(self, CARD.end.x - 24, _line_y(k), "passes" if ok else str(a["error_name"]), 12, verdict_color, S.MEDIUM)
		k += 1
		if not ok and str(a["detail"]) != "":
			for line in S.wrap(str(a["detail"]), CARD.size.x - 48 - 22, 12).slice(0, 2):
				S.text(self, Vector2(x + 22, _line_y(k)), line, 12, S.INK_SOFT)
				k += 1
	for q in r.quarantined:
		k = _row(k + 1, "MOVED ASIDE", "quarantine/" + q.get_file(), S.INK_SOFT)
	if not r.ok and r.quarantined.is_empty():
		k = _row(k + 1, "ON DISK", "the file is left exactly as it was", S.INK_SOFT)
	if r.recovered_from == "backup":
		k = _row(k, "RESTORED", "the backup was copied back to %s, which passes its check again" % RoninSave.store.slot_path(r.slot_id).get_file(), S.INK_SOFT)
	elif r.recovered_from.begins_with("autosave") and restored.has(r.slot_id) and not r.slot_id.begins_with("autosave"):
		k = _row(k, "RESTORED", "the game saved the recovered state back into %s" % r.slot_id, S.INK_SOFT)
	if not r.alternatives.is_empty():
		k = _row(k, "ALSO VALID", ", ".join(r.alternatives) + " (other runs; the game may offer them)", S.INK_SOFT)


func _card_export() -> void:
	var x := CARD.position.x + 24
	S.text(self, Vector2(x, CARD.position.y + 78), S.fit(export_path.get_file(), CARD.size.x - 48, 20), 20, S.INK, S.BOLD)
	S.text(self, Vector2(x, CARD.position.y + 100), "%d lines; every value round-trips exactly" % export_lines.size(), 13, S.INK_SOFT)
	draw_line(Vector2(x + 34, CARD.position.y + 112), Vector2(x + 34, CARD.end.y - 100), S.RULE_RED, 1.0)
	var y := CARD.position.y + 132
	var i := 0
	while y < CARD.end.y - 104 and i < export_lines.size():
		S.text(self, Vector2(x, y), "%3d" % (i + 1), 11, S.INK_FAINT)
		S.text(self, Vector2(x + 44, y), S.fit(export_lines[i].replace("\t", "  "), CARD.size.x - 48 - 44, 12), 12, S.INK)
		y += 17
		i += 1


func _card_note() -> void:
	_card_title(note_title, "")
	var k := 4
	for line in S.wrap(note_text, CARD.size.x - 48, 13):
		S.text(self, Vector2(CARD.position.x + 24, _line_y(k)), line, 13, S.INK)
		k += 1
