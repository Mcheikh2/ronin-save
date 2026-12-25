class_name RSaveManager
extends Node
## An autoload front end for [RSaveStore]: signals, playtime counting, playthrough (run) ids and
## screenshots for slot thumbnails. Add [code]res://addons/ronin_save/save_manager.gd[/code] as an
## autoload (the demo names it RoninSave), configure it once, then save and load from anywhere:
## [codeblock]
## func _ready() -> void:
##     RoninSave.configure("user://saves", 3, "1.2.0")
##     RoninSave.store.migrations.add(1, "items -> inventory", _v1_to_v2).add(2, "pixels -> cells", _v2_to_v3)
##     RoninSave.store.schema = MY_SCHEMA
##     RoninSave.recovered.connect(func(r: RSaveResult) -> void: show_notice(r.message))
##
## func _on_new_game() -> void:
##     RoninSave.new_run()                      # autosaves of this playthrough stand in for its slots
##
## func _on_save_pressed() -> void:
##     RoninSave.save_slot("slot-1", world.to_save(), {"title": "Harbour, day 12",
##         "thumbnail": RoninSave.capture_thumbnail()})
## [/codeblock]
## Every method returns the [RSaveResult] of the store as well as emitting the signals.

## A save or autosave succeeded.
signal saved(result: RSaveResult)
## A load succeeded (also emitted after [signal recovered]).
signal loaded(result: RSaveResult)
## A load succeeded from a backup, an unfinished write or an autosave; show [member RSaveResult.message].
signal recovered(result: RSaveResult)
## A save, load, copy or import failed; [member RSaveResult.message] is fit for players.
signal failed(result: RSaveResult)
signal deleted(slot_id: String)
## The slot list may look different: after a save, copy, delete, import or quarantine.
signal slots_changed()
## Emitted every [member autosave_interval_sec] seconds of play when it is above zero.
signal autosave_due()

var store: RSaveStore = RSaveStore.new()
## Seconds played in this run; saved with every save and restored by every load.
var playtime_sec: float = 0.0
## Count playtime (switch off in menus). Playtime also stops while the tree is paused.
var counting_playtime: bool = true
## Seconds of play between [signal autosave_due] signals; 0 switches them off.
var autosave_interval_sec: float = 0.0

var _last_ticks: int = 0
var _since_autosave: float = 0.0


func _ready() -> void:
	_last_ticks = Time.get_ticks_usec()


func _notification(what: int) -> void:
	# _process does not run while the tree is paused: restart the clock, or the first frame after the
	# pause would count up to a quarter second of it.
	if what == NOTIFICATION_UNPAUSED:
		_last_ticks = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	# Real time (unaffected by Engine.time_scale), at most a quarter second per frame so that a
	# debugger break or a suspended laptop does not add hours of play.
	var now := Time.get_ticks_usec()
	var step := minf(float(now - _last_ticks) / 1_000_000.0, 0.25)
	_last_ticks = now
	if not counting_playtime:
		return
	playtime_sec += step
	if autosave_interval_sec > 0.0:
		_since_autosave += step
		if _since_autosave >= autosave_interval_sec:
			_since_autosave = 0.0
			autosave_due.emit()


## Set up the store in one call and return it for further settings.
func configure(root: String, schema_version: int, game_version: String = "", migrations: RSaveMigrations = null,
		schema: RSaveSchema = null) -> RSaveStore:
	store.root = root
	store.schema_version = schema_version
	store.game_version = game_version
	if migrations != null:
		store.migrations = migrations
	store.schema = schema
	return store


## Start a new playthrough: a fresh random run id and zero playtime.
func new_run() -> String:
	store.run_id = Crypto.new().generate_random_bytes(8).hex_encode()
	playtime_sec = 0.0
	_since_autosave = 0.0
	return store.run_id


func save_slot(slot_id: String, data: Dictionary, info: Dictionary = {}) -> RSaveResult:
	var r := store.save_slot(slot_id, data, _with_playtime(info))
	_after_save(r)
	return r


func autosave(data: Dictionary, info: Dictionary = {}) -> RSaveResult:
	var with_title := _with_playtime(info)
	if not with_title.has("title"):
		with_title["title"] = "Autosave"
	var r := store.autosave(data, with_title)
	_since_autosave = 0.0
	_after_save(r)
	return r


## Load a slot; on success the run id and playtime of the save become the current ones. A save over
## the store's limits gives OVER_LIMITS (and [signal failed]); pass [param with_limits] to load it with
## other limits for this call only (see [method RSaveStore.load_slot]).
func load_slot(slot_id: String, with_limits: RSaveLimits = null) -> RSaveResult:
	return _after_load(store.load_slot(slot_id, with_limits))


func load_autosave(with_limits: RSaveLimits = null) -> RSaveResult:
	return _after_load(store.load_autosave(with_limits))


func list_slots(sort: int = RSaveStore.Sort.SAVED_NEWEST, include_autosaves: bool = true) -> Array[RSaveSlotInfo]:
	return store.list_slots(sort, include_autosaves)


func slot_info(slot_id: String) -> RSaveSlotInfo:
	return store.slot_info(slot_id)


func copy_slot(from_id: String, to_id: String, new_title: String = "") -> RSaveResult:
	var r := store.copy_slot(from_id, to_id, new_title)
	if r.ok:
		slots_changed.emit()
	else:
		failed.emit(r)
	return r


func delete_slot(slot_id: String) -> int:
	var err := store.delete_slot(slot_id)
	if err == RSaveError.Code.OK:
		deleted.emit(RSaveSlotNames.normalize(slot_id))
		slots_changed.emit()
	return err


func dry_run(slot_id: String) -> RSaveMigrationReport:
	return store.dry_run(slot_id)


func export_json(slot_id: String) -> RSaveResult:
	return store.export_json(slot_id)


func import_json(slot_id: String, text: String) -> RSaveResult:
	var r := store.import_json(slot_id, text)
	_after_save(r)
	return r


## A screenshot of the viewport for a slot thumbnail, or null when nothing is drawn (headless runs).
## Pass it as info["thumbnail"]; the store scales it down and stores it as a PNG.
func capture_thumbnail(viewport: Viewport = null) -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var vp := viewport if viewport != null else get_viewport()
	if vp == null:
		return null
	var image := vp.get_texture().get_image()
	if image == null or image.is_empty():
		return null
	return image


func _with_playtime(info: Dictionary) -> Dictionary:
	var out := info.duplicate()
	if not out.has("playtime_sec"):
		out["playtime_sec"] = playtime_sec
	return out


func _after_save(r: RSaveResult) -> void:
	if r.ok:
		saved.emit(r)
		slots_changed.emit()
	else:
		failed.emit(r)
		if not r.quarantined.is_empty():
			slots_changed.emit()


func _after_load(r: RSaveResult) -> RSaveResult:
	if not r.ok:
		failed.emit(r)
		if not r.quarantined.is_empty():
			slots_changed.emit()
		return r
	if r.meta != null:
		store.run_id = r.meta.run_id
		playtime_sec = r.meta.playtime_sec
	_since_autosave = 0.0
	if r.was_recovered():
		recovered.emit(r)
		slots_changed.emit()
	loaded.emit(r)
	return r
