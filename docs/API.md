# API

Every class is a global `class_name` with the `RSave` prefix and lives in `addons/ronin_save/`. Each
script also has doc comments, so Godot's built-in help (F1 in the editor) shows the same text. The
runnable examples in [`examples/`](../examples) use most of what is listed here.

* [RSaveManager](#rsavemanager-the-autoload): the autoload, with signals
* [RSaveStore](#rsavestore): slots, autosaves, loading with recovery, listing
* [RSaveResult and RSaveError](#rsaveresult): what every call returns
* [RSaveSlotInfo and RSaveMeta](#rsaveslotinfo): what a slot list shows
* [RSaveMigrations and RSaveMigrationReport](#rsavemigrations): versions and dry runs
* [RSaveSchema](#rsaveschema): the declared shape of the data
* [RSaveCodec](#rsavecodec): the typed binary and JSON forms
* [Smaller helpers](#smaller-helpers): RSaveThumbnail, RSaveSlotNames, RSaveDiff, RSaveContainer, RSaveLimits, RSaveFaults

## What can be saved

The data of a save is a `Dictionary`. It may hold these types at any depth:

* null, bool, int, float, String, StringName, NodePath;
* Vector2, Vector2i, Vector3, Vector3i, Vector4, Vector4i, Rect2, Rect2i, Transform2D, Plane, Quaternion,
  AABB, Basis, Transform3D, Color;
* Array and Dictionary, typed or not;
* the ten packed arrays.

Every value comes back with its exact type, its dictionary key order and, for every float, its exact
bits. The one exception comes from GDScript: a signaling NaN inside a vector, rect, transform, plane,
quaternion, basis, AABB or Color comes back quiet, with the same payload.

Objects (and so Resources and Nodes), Callables, Signals, RIDs and Projections are refused with
`UNSUPPORTED_TYPE` and the path of the value (`data.player.weapon`). Saving them is the game's job: write
the plain data they hold.

## RSaveManager (the autoload)

`res://addons/ronin_save/save_manager.gd` extends `Node`. Add it as an autoload. The demo and the examples
name it `RoninSave`:

```ini
[autoload]
RoninSave="*res://addons/ronin_save/save_manager.gd"
```

| Member | |
|---|---|
| `store: RSaveStore` | The store it wraps. Every setting lives there. |
| `playtime_sec: float` | Seconds played in this run. It is added to every save and restored by every load. |
| `counting_playtime: bool` | Switch off in menus. Playtime also stops while the tree is paused. It counts real time and adds at most 0.25 s per frame. |
| `autosave_interval_sec: float` | When above 0, `autosave_due` is emitted after this many seconds of play. |
| `configure(root, schema_version, game_version = "", migrations = null, schema = null) -> RSaveStore` | Sets up the store in one call. |
| `new_run() -> String` | Starts a playthrough: a random run id and zero playtime. |
| `save_slot(id, data, info = {})`, `autosave(data, info = {})` | Like the store's methods, and they add `playtime_sec`. |
| `load_slot(id, with_limits = null)`, `load_autosave(with_limits = null)` | Like the store's methods. On success, the save's run id and playtime become the current ones. `with_limits` (0.2.0) loads with other limits for this call only. |
| `list_slots(sort, include_autosaves)`, `slot_info(id)`, `copy_slot(...)`, `delete_slot(id)`, `dry_run(id)`, `export_json(id)`, `import_json(id, text)` | The store's methods, plus signals. |
| `capture_thumbnail(viewport = null) -> Image` | A screenshot of the viewport for `info["thumbnail"]`. It returns null in headless runs. |

| Signal | When |
|---|---|
| `saved(result)` | A save, autosave or import succeeded. |
| `loaded(result)` | A load succeeded. It is also emitted after `recovered`. |
| `recovered(result)` | A load succeeded from a backup, an unfinished write or an autosave. Show `result.message`. |
| `failed(result)` | A save, load, copy or import failed. `result.message` is fit for players. |
| `deleted(slot_id)` | A slot was deleted. |
| `slots_changed()` | The slot list may look different: after a save, copy, delete, import, recovery or quarantine. |
| `autosave_due()` | `autosave_interval_sec` seconds of play have passed. |

## RSaveStore

A store works without the scene tree, so tools and tests can use it directly:
`RSaveStore.new("user://saves")`.

| Setting | Default | |
|---|---|---|
| `root` | `user://ronin_save` | It holds `slots/`, `autosave/` and `quarantine/`. |
| `schema_version` | 1 | The version this game writes and reads. Older files are migrated and newer ones refused. |
| `game_version` | `""` | Recorded in every file. |
| `encoding` | `BINARY` | `RSaveContainer.Encoding.BINARY` or `JSON`. Both are exact; JSON is readable in a text editor. |
| `compression` | `ZSTD` | `NONE`, `FASTLZ`, `DEFLATE`, `ZSTD` or `GZIP`. The default was chosen by measurement ([BENCHMARKS.md](BENCHMARKS.md)). |
| `autosave_count` | 3 | Files in the autosave ring. |
| `run_id` | `""` | The current playthrough. Recovery uses only autosaves with the same run id. |
| `migrations` | empty | An `RSaveMigrations`. |
| `schema` | null | An `RSaveSchema`. It is checked on every load, and on every save while `validate_on_save` is on. |
| `limits` | see below | An `RSaveLimits`. |
| `validate_on_save` | true | Refuse to write data that does not match the schema, so a bad save never replaces a good one. |
| `recover_from_other_runs` | false | When a slot's run cannot be told, allow recovery from any run's newest autosave. |
| `keep_quarantined` | 8 | How many damaged files the quarantine folder keeps: the most recently quarantined ones (by the time in their names). Older ones are deleted. Only files proven damaged go there: never a save over the limits or of a newer version. |
| `read_retries` | 3 | (0.2.0) How many more times a load tries a file it could not open (`IO_ERROR`, for example while a virus scanner holds it) before it moves on to the next candidate. 0 tries once. |
| `read_retry_delay_msec` | 100 | (0.2.0) The wait before each retry, in milliseconds. It blocks the calling thread. |

| Constant | |
|---|---|
| `LIBRARY_VERSION` | (0.2.0) The release, `"0.2.0"`. |
| `EXTENSION` | `".rsav"`. |
| `AUTOSAVE_RING` | (0.2.0) `"autosave"`: the slot id that `import_legacy` reads as "the first entry of the autosave ring". |
| `LEGACY_LEDGER` | (0.2.0) `"legacy_imports.json"`: the ledger of legacy imports under `root`. |

### Saving

* `save_slot(slot_id, data: Dictionary, info := {}) -> RSaveResult` writes a manual slot. `info` may hold:
  * `title`: shown in slot lists, up to 200 characters; the slot id by default;
  * `playtime_sec`;
  * `extra`: a small Dictionary for the game's slot list, such as the chapter and the level;
  * `thumbnail`: an `Image`, which is scaled to fit 320 x 180 and stored as PNG, or PNG bytes up to
    1024 x 1024;
  * `run_id`;
  * `overwrite_newer`: true to replace a save written by a newer version of the game. Without it, the
    call fails with `NEWER_ON_DISK`.
* `autosave(data, info := {}) -> RSaveResult` writes the oldest or a damaged entry of the ring. With two
  or more entries it never overwrites the newest, and it never touches a manual slot. An entry that holds
  a save of a newer version (left by a later build of the game) is passed over; only when every entry
  holds one does the call fail with `NEWER_ON_DISK`.

The created time and the save count of a slot carry over when it is overwritten.

### Loading

* `load_slot(slot_id, with_limits: RSaveLimits = null) -> RSaveResult` loads a manual slot or an autosave
  id (`autosave-1`). It falls back in this order: a finished `.tmp` of an interrupted write, then the
  `.bak`, then the newest valid autosave of the same run. See
  [ARCHITECTURE.md](../ARCHITECTURE.md#the-recovery-chain).
  * A file that the store could not open is tried again (`read_retries`) before the next one.
  * A file over the store's `limits` stops the search (0.2.0): the result is `OVER_LIMITS`, with the
    limit's name in `result.over_limit` and, when the header could be checked, the file's metadata in
    `result.meta`. Nothing is moved or quarantined, so a game update that lowered a limit never loses a
    save. Pass `with_limits` (for example the limits of the version that wrote the save) to load it with
    other limits for this call only. A newer save (`NEWER_SCHEMA`) is reported before `OVER_LIMITS`.
* `load_autosave(with_limits: RSaveLimits = null) -> RSaveResult` loads the newest valid autosave,
  falling back to older ones and then to their backups. An entry over the limits stops it as above.
* `read_file(path)` and `read_bytes(bytes) -> RSaveResult` read one file with every check, migration and
  schema check, but without recovery. Use them for a fixture or a save a player sent you. A file over
  the limits gives `OVER_LIMITS` and `over_limit` here too.
* `dry_run(slot_id)` and `dry_run_file(path) -> RSaveMigrationReport` show what migrating would change and
  which schema problems the result would have. They write nothing.

### Listing and managing

* `list_slots(sort := Sort.SAVED_NEWEST, include_autosaves := true, verify_payload := true)` returns an
  `Array[RSaveSlotInfo]`. It never decodes a payload. With `verify_payload` it streams each payload
  through SHA-256, so a damaged payload shows in the list.
  * `Sort` is one of `SAVED_NEWEST`, `SAVED_OLDEST`, `TITLE`, `PLAYTIME`, `CREATED_NEWEST` and `SLOT_ID`.
* `slot_info(slot_id, verify_payload := true) -> RSaveSlotInfo` returns one entry.
* `copy_slot(from_id, to_id, new_title := "") -> RSaveResult` copies a checked file without decoding it.
  The copy gets a new title, `"<title> (copy)"` by default, and a new created time. Like `save_slot`, it
  fails with `NEWER_ON_DISK` rather than replace a slot that holds a save of a newer version.
* `delete_slot(slot_id) -> int` deletes the file, its backup and any leftover `.tmp`. It returns an
  `RSaveError.Code`, which is `NOT_FOUND` when there was nothing to delete.
* `export_json(slot_id) -> RSaveResult` puts the slot's data, as stored and not migrated, in
  `result.text` as an exact JSON document: `{"slot", "schema_version", "meta", "data"}`.
* `import_json(slot_id, text) -> RSaveResult` writes such a document back, which may have been edited by
  hand. It migrates the document and checks it against the schema first.
* `slot_path(slot_id) -> String` returns the file of an id, or `""` when the id is not allowed.
* `copy_slot` refuses a source over the limits with `OVER_LIMITS` (0.2.0), and `export_json` reports it
  the same way, with `over_limit` set.

### Importing a save from before Ronin Save (0.2.0)

`import_legacy(slot_id, legacy_path, decode: Callable, info := {}) -> RSaveResult` moves one save file
that the game wrote with its own code into a slot, once. [ADOPTION.md](ADOPTION.md#moving-a-games-own-save-files-into-ronin-save)
gives the step-by-step guide and `examples/05_legacy_import.gd` runs it.

* `decode` is the game's old reader: `func(bytes: PackedByteArray, path: String) -> Variant`. It returns
  the state as the game saves it now (a `Dictionary`), or a `String` that says why the file cannot be
  used. It runs after the checks below, and only once per call.
* `slot_id` is a manual slot id, or `RSaveStore.AUTOSAVE_RING` (`"autosave"`) for the first entry of an
  empty autosave ring.
* `info` takes what `save_slot` takes (`title`, `playtime_sec`, `extra`, `thumbnail`, `run_id`), plus
  `schema_version` when the decoder returns data of an older schema version: the store's migrations
  then bring it to `schema_version` before it is saved. It is read after `decode` runs, so a decoder may
  fill it in. Without `run_id`, the save gets a new random run id.
* In order, the call: checks the arguments; reads the old file (with `read_retries`); returns
  `ALREADY_IMPORTED` if the ledger holds this path with the same SHA-256; returns `SLOT_IN_USE` if the
  slot already has a file, a backup or an unfinished write (for the ring: any entry); runs `decode`;
  migrates; saves; reads the slot back and compares it with what was saved (`RSaveDiff.equal`); and
  only then records the import in the ledger. When the read-back fails, the files just written are
  deleted and the code of that read (or `VERIFY_FAILED`) is returned.
* The old file is only read. It is never changed, moved or deleted: that stays the game's decision.
* Results: `OK` (with the data read back in `result.data`), `ALREADY_IMPORTED` (`result.slot_id` names
  the slot it went to), `SLOT_IN_USE`, `NOT_FOUND`, `IO_ERROR`, `OVER_LIMITS` (the old file is larger
  than `limits.max_file_bytes`; it is not read), `DECODE_FAILED` (the decoder returned a String, whose
  text is in `detail`, or no Dictionary), `INVALID_SLOT`, `INVALID_ARGUMENT` (an invalid Callable or
  `schema_version`), `NEWER_SCHEMA`, every code of `save_slot` and the migrations, and the read-back
  codes above.

`legacy_imports() -> Dictionary` returns the ledger: `{legacy path: {"slot", "sha256", "bytes",
"imported_unix", "game_version"}}`. The ledger is `root/legacy_imports.json`, written atomically with a
`.bak` like a save, and read from its backup when it is damaged.

## RSaveResult

Every save, load, copy and import returns one. No call throws, and none crashes on any input.

| Field | |
|---|---|
| `ok: bool`, `error: int` | `error` is an `RSaveError.Code`, 0 when `ok`. `error_name()` returns its name. |
| `data: Dictionary` | The loaded data, migrated to the current schema version. Empty on failure. |
| `meta: RSaveMeta` | The metadata of the file used. |
| `message: String` | A sentence fit for players. It is empty after a plain successful load. |
| `detail: String` | What went wrong, or where the data came from, for logs. |
| `recovered_from: String` | `""`, `"unfinished write"`, `"backup"` or an autosave id. `was_recovered()` tests it. |
| `migrated_from: int` | The schema version of the file before migration, or 0. |
| `attempts: Array[Dictionary]` | Every file tried, in order: `{source, path, error, error_name, detail}`. |
| `quarantined: PackedStringArray` | Damaged files that this call moved to `quarantine/`. |
| `alternatives: PackedStringArray` | Valid autosaves of other runs that the game may offer when nothing could be recovered. |
| `over_limit: String` | (0.2.0) With `OVER_LIMITS`: the limit the file is over, by its `RSaveLimits` name (`"max_values"`, `"max_file_bytes"`...). Otherwise `""`. |
| `path`, `slot_id`, `text`, `bytes_written`, `elapsed_usec` | |

### RSaveError

`RSaveError.Code` lists every outcome:

| Kind | Codes |
|---|---|
| Missing or unreadable | `NOT_FOUND`, `IO_ERROR` |
| Damage | `NOT_A_SAVE`, `TRUNCATED`, `EXTRA_BYTES`, `HEADER_CORRUPT`, `PAYLOAD_CORRUPT`, `DECOMPRESS_FAILED`, `DECODE_FAILED`, `META_INVALID`, `SCHEMA_MISMATCH` |
| Over this game's limits (0.2.0) | `OVER_LIMITS`: an intact file larger or deeper than `store.limits` allow. Not damage: it is kept in its slot, never quarantined or pruned, and loads with the limits it was written under. |
| Newer than the game | `UNSUPPORTED_CONTAINER`, `NEWER_SCHEMA`, `NEWER_ON_DISK` |
| Migration | `NO_MIGRATION`, `MIGRATION_FAILED` |
| Refused data | `UNSUPPORTED_TYPE`, `INVALID_SLOT`, `INVALID_ARGUMENT`, and on save `TOO_LARGE` and `TOO_DEEP` (the data is over the limits, so it is not written) |
| Legacy import (0.2.0) | `ALREADY_IMPORTED`, `SLOT_IN_USE` |
| Failed writes | `WRITE_FAILED`, `VERIFY_FAILED`, `RENAME_FAILED`, `SIMULATED_CRASH` (from the test hooks only) |

The damage codes are listed in `RSaveError.DAMAGE`, and `RSaveError.is_damage(code)` tests a code.
Before 0.2.0, `TOO_LARGE` and `TOO_DEEP` were damage codes and a load reported them for files over the
limits; a load now reports `OVER_LIMITS` for those files, and the two codes only refuse data on save
(and in the codec, which keeps its own codes). New codes are added at the end of the enum, so the
numbers of the existing ones do not change.

* `RSaveError.message(code)` returns the player sentence.
* `RSaveError.set_message(code, text)` replaces it, to translate it or change its tone.
* `RSaveError.name_of(code)` returns the enum name.

## RSaveSlotInfo

One entry of `list_slots()`:

| Field | |
|---|---|
| `slot_id`, `kind`, `path` | `kind` is `"manual"` or `"autosave"`. |
| `status` | One of `Status.OK`, `DAMAGED` (no good backup), `RECOVERABLE` (damaged or missing, but the backup passes), `NEWER` and `OVER_LIMITS` (0.2.0: the file, or the backup or unfinished write that a load would stop at, is over this store's limits; it is kept as it is). `status_name()` returns its name. |
| `error`, `detail` | Why the slot's own file failed. |
| `over_limit` | (0.2.0) With `Status.OVER_LIMITS`: the limit's name, as in `RSaveResult.over_limit`. The list reads `max_values` and `max_depth` from counts the metadata records, so it does not decode payloads; files written before 0.2.0 record no counts, and for them only a load finds these two limits. |
| `meta: RSaveMeta` | It comes from the backup when the file is damaged and the backup is good; `meta_from_backup` is then true. |
| `thumbnail: PackedByteArray` | PNG bytes. Decode them with `RSaveThumbnail.decode()` or `to_texture()`. |
| `has_backup`, `backup_ok`, `schema_version`, `needs_migration` | |
| `encoding`, `compression`, `file_size`, `payload_length`, `raw_length`, `payload_sha256`, `header_sha256` | |
| `title()` | The metadata title, or the slot id. |

### RSaveMeta

The metadata section of a file:

* `title`, `kind`, `playtime_sec`, `created_unix`, `saved_unix`, `game_version`, `schema_version`,
  `run_id`;
* `sequence`: it increases with every autosave;
* `save_count`;
* `extra`: the game's own Dictionary;
* `payload_values` and `payload_depth` (0.2.0): the payload's value count, as `max_values` counts it,
  and its nesting depth, recorded when the file is written; -1 in files written before 0.2.0, and then
  left out of the metadata as before;
* the helpers `playtime_text()` (`H:MM:SS`), `saved_text()` and `created_text()` (local time,
  `YYYY-MM-DD HH:MM`).

## RSaveMigrations

```gdscript
store.migrations \
	.add(1, "gold becomes coins; a bank appears", func(d: Dictionary) -> Variant:
		d["coins"] = d["gold"]
		d.erase("gold")
		d["bank"] = 0
		return d) \
	.add(2, "position becomes a cell", _v2_to_v3)
```

* `add(from_version, label, step: Callable) -> RSaveMigrations` registers the step from N to N+1.
  * A step gets a deep copy of the data.
  * It returns the new Dictionary, or a String that says why the data cannot be migrated. A String
    makes the load fail with `MIGRATION_FAILED`, and nothing is half-applied.
* A gap in the steps fails with `NO_MIGRATION`.
* `has_step(v)`, `versions()` and `label_of(v)` describe the registered steps.
* `run(data, from, to, record_changes := false) -> RSaveMigrationReport` runs the steps on a copy.

### RSaveMigrationReport

* `ok`, `error`, `detail`, `from_version`, `to_version`, `source`;
* `steps`: one `{from, to, label, usec, changes}` per step;
* `data`: the migrated data;
* `problems`: schema problems that the dry run found in the result;
* `change_count()`;
* `summary()`: a plain text report with one line per change. Added lines start with `+`, removed lines
  with `-` and changed lines with `~`.

Each change is `{path, change, before, after}`. `change` is one of `added`, `removed`, `changed`,
`retyped` and `reordered`, and the paths start at `data` (`data.party.lead`).

## RSaveSchema

A schema is built from these parts:

* **Types:** `any()`, `of_type(TYPE_VECTOR2I)`, `boolean()`, `integer()`, `floating()`, `number()`,
  `text()`, `string_name()` and `packed(TYPE_PACKED_BYTE_ARRAY)`.
* **Containers:** `dict({...})` with required keys, `dict_of(key_schema, value_schema)`,
  `array_of(item_schema)` and `one_of([...])`.
* **Rules** (they chain):
  * `optional()`, `nullable()`;
  * `between(lo, hi)`, `at_least(lo)`, `at_most(hi)`, which also apply to every element of a numeric
    packed array;
  * `allow_non_finite()`: floats refuse NaN and infinity unless this is called;
  * `size(n)`, `size_between(lo, hi)`, `max_length(n)`;
  * `allow_unknown_keys()`;
  * `check(func(value) -> String)` for custom rules such as cross-references. It returns `""` when the
    value is fine.
* `validate(value, max_problems := 20) -> PackedStringArray` returns lines such as
  `data.party.lead: expected String, found int (42)`.

```gdscript
var schema := RSaveSchema.dict({
	"day": RSaveSchema.integer().between(1, 100000),
	"explorer": RSaveSchema.of_type(TYPE_VECTOR2I),
	"inventory": RSaveSchema.dict_of(RSaveSchema.string_name(), RSaveSchema.integer().between(0, 999)),
	"terrain": RSaveSchema.packed(TYPE_PACKED_BYTE_ARRAY).size(48 * 27).between(0, 5),
	"notes": RSaveSchema.text().max_length(2000).optional(),
})
```

## RSaveCodec

You only need the codec directly for your own formats or tools.

* `to_binary(value) -> PackedByteArray` and `from_binary(bytes) -> Variant` handle the binary form.
* `to_json(value, indent := "\t") -> String` and `from_json(text) -> Variant` handle the JSON form. Both
  forms are exact; [ARCHITECTURE.md](../ARCHITECTURE.md#the-json-form) gives the rules.
* On failure, `to_binary` returns an empty array and the decoders return null. The call sets `error`
  (an `RSaveError.Code`) and `error_detail`, which holds the path of the value. The codec never prints
  an engine error. One exception is outside its control: Godot's JSON parser prints a warning for a
  number whose exponent is beyond about +/-511, which only a hand-made document contains.
* `max_depth` (64) and `max_values` (1,000,000) bound an encode and a decode. Data over them is refused
  when it is encoded, so whatever the codec writes, it can read back.
* `value_count() -> int`: how many values the last encode wrote or the last decode read, counted as
  `max_values` counts them. Both forms and both directions give the same number for the same data
  (a test checks this), so it shows how close a save is to the limit. Of the benchmark payloads, the
  factory-like base counts the most: 59,507.
* `nesting_depth() -> int` (0.2.0): the deepest nesting the last encode or decode reached, as
  `max_depth` counts it.
* Static helpers:
  * `float_bits_hex(x)`, `float32_bits_hex(x)` and `hex_to_float(hex)`;
  * `storable_text(s)`: false for text holding NUL or a lone surrogate;
  * `is_supported_type(t)`, `type_label(t)`;
  * `utf8_to_string(bytes)`: strict, and null when the bytes are not valid UTF-8.

## Smaller helpers

### RSaveThumbnail

* `encode(image, max_size := Vector2i(320, 180)) -> PackedByteArray` scales the image down (Lanczos) and
  encodes it as RGB PNG.
* `decode(png) -> Image` and `to_texture(png) -> ImageTexture` return null for bytes that are not a
  well-formed PNG.
* `is_well_formed(png)` checks the PNG signature, the IHDR (at most 1024 x 1024) and the chunk layout
  before Godot's decoder sees the bytes. It does not check the compressed image data: a crafted PNG
  with a broken image stream passes, and Godot's decoder then prints errors while `decode()` returns
  null.

### RSaveSlotNames

Slot ids become file names. An id is 1 to 64 characters long and may not contain `< > : " / \ | ? *` or
control characters. It may not start or end with a dot or a space, may not be a Windows device name,
and may not start with the reserved prefix `autosave`. Ids are case-insensitive. The device names are
Microsoft's list: `con`, `prn`, `aux`, `nul`, `com0` to `com9`, `lpt0` to `lpt9` and the superscript
forms `com¹`, `com²`, `com³`, `lpt¹`, `lpt²`, `lpt³` (0.2.0 adds `com0`, `lpt0` and the superscripts),
alone or before a dot, also with spaces before the dot (`con .txt`, 0.2.0).

* `normalize(id) -> String` returns the lower-case file form, or `""` when the id is not allowed.
* `is_valid(id)` tests an id.
* `from_title(text)` turns text that a player typed into a valid id: forbidden characters become `-`,
  a device name gets `-save` after it (`CON.txt` gives `CON-save.txt`), and the reserved prefix gets
  `save-` in front.

### RSaveDiff

* `equal(a, b)` is exact equality. Types must match, key order counts, and floats compare by their bits.
* `first_difference(a, b)` returns one line, such as `data.player.hp: retyped 42 -> 42.0`.
* `diff(before, after, max_entries)` returns the change list.
* `preview(v)` returns a short text form of a value.

### RSaveContainer

The file format; see [ARCHITECTURE.md](../ARCHITECTURE.md#the-rsav-file).

* `pack(schema, encoding, compression, meta, thumbnail, payload) -> PackedByteArray` builds a file.
* `from_file(path, limits, mode)` and `from_bytes(bytes, limits, mode)` read one. `mode` is one of
  `Read.HEAD`, `CHECK` and `FULL`.
  * The header and the metadata and thumbnail lengths are read first; a section over its limit stops
    the read with `OVER_LIMITS` before that section is read.
  * Then the header hash is checked (`head_checked`, 0.2.0, is true once it matches), so damage is
    told apart from size: a file over `max_file_bytes` or a payload over `max_payload_bytes` gives
    `OVER_LIMITS` only after the header, metadata and thumbnail passed, and (in `CHECK` and `FULL`)
    the payload hash still decides between `PAYLOAD_CORRUPT` and `OVER_LIMITS`. The payload of a file
    over `max_file_bytes` is never read.
  * `over_limit` (0.2.0) names the limit, as in `RSaveResult.over_limit`.
* `compression_name(mode)` and `encoding_name(mode)` return display names.

### RSaveLimits

A load stops at a file over these limits before it reads or allocates the part concerned, and a save
refuses data over them (`TOO_LARGE`, `TOO_DEEP`), so a game never writes a save it cannot read back.
SECURITY.md gives the measured worst case at these defaults.

Since 0.2.0 a file over the limits is `OVER_LIMITS`, not damage: lowering a limit in a game update
keeps every existing save where it is. Keep the earlier limits in the game and pass them to
`load_slot(id, earlier_limits)` to load such a save once, then save it again within the new limits.

| Limit | Default |
|---|---|
| `max_file_bytes` | 64 MiB |
| `max_payload_bytes` | 32 MiB, after decompression |
| `max_meta_bytes` | 64 KiB |
| `max_thumbnail_bytes` | 2 MiB |
| `max_depth` | 64 |
| `max_values` | 1,000,000: each scalar, Array element, Dictionary key and value, and string of a PackedStringArray; other packed arrays count as one |

### RSaveFaults

These are test hooks for the atomic writer: `crash_after` (a stage name from
`RSaveAtomicWriter.STAGES`), `torn_write_bytes`, `fail_flush`, `corrupt_read_back` and
`fail_commit_rename`. Production code leaves `store.faults` null.
