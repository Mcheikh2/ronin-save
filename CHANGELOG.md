# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). The `.rsav` file format has its own version numbers
(container 1, binary form 1, JSON form 1), and any later release must keep reading files of these
versions.

## [0.2.0] - 2026-12-26

Saves over a lowered limit are kept, a legacy importer for the games' own save files, and the fixes of
the review's open issues (VERIFICATION.md, "Wave 3 improvements"). The file format did not change
(container 1, binary form 1, JSON form 1): 0.2.0 reads every 0.1.x file, and 0.1.x reads 0.2.0 files,
whose metadata has two more keys that 0.1.x ignores. The public API is compatible: every addition is
optional or new, and no existing code number changed.

### Added

* **`RSaveError.Code.OVER_LIMITS`**, **`RSaveSlotInfo.Status.OVER_LIMITS`** and **`over_limit`** on
  `RSaveResult`, `RSaveSlotInfo` and `RSaveContainer`: an intact save over the store's `limits` (for
  example after a game update lowered a limit) is no longer treated as damage. See "Changed".
* **`load_slot(slot_id, with_limits)`** and **`load_autosave(with_limits)`**, on the store and on
  `RSaveManager`: load with other limits for one call, such as the limits of the version that wrote
  the save.
* **`RSaveStore.import_legacy(slot_id, legacy_path, decode, info)`** and **`legacy_imports()`**: move a
  save file that the game wrote with its own code into a slot, once, through the game's own decoder;
  the slot is read back and compared before the import is recorded in `root/legacy_imports.json`, and
  the old file is never changed. New codes `ALREADY_IMPORTED` and `SLOT_IN_USE`; constants
  `LEGACY_LEDGER` and `AUTOSAVE_RING`. `examples/05_legacy_import.gd`, and a step-by-step guide in
  docs/ADOPTION.md.
* **`RSaveStore.read_retries`** (3) and **`read_retry_delay_msec`** (100): a load tries a file it could
  not open again before it moves on to an older one.
* **`RSaveMeta.payload_values`** and **`payload_depth`**, recorded in each new file, so the slot list
  shows a save over `max_values` or `max_depth` without decoding it. **`RSaveCodec.nesting_depth()`**.
* **`RSaveContainer.head_checked`**: true once the header hash matched.
* **`RSaveStore.LIBRARY_VERSION`** (`"0.2.0"`).
* **`addons/ronin_save/LICENSE`**, **`THIRD_PARTY_NOTICES.md`** and **`README.md`**, so a game that copies
  only that folder keeps the licence and the notices.

### Changed

* **Saves over the limits.** A load used to report a file over a limit as `TOO_LARGE` or `TOO_DEEP`,
  which were damage codes: it fell back to an older backup or autosave, moved the newer save to the
  quarantine, and pruning deleted it later. Now such a file gives `OVER_LIMITS`: the load stops there,
  nothing is moved, the slot list shows `Status.OVER_LIMITS`, the autosave ring rotates it in its turn
  instead of replacing it as damaged, and `copy_slot` and `export_json` report it. A header, metadata
  or payload that fails its hash is still damage, checked before the size.
* `RSaveError.DAMAGE` no longer holds `TOO_LARGE` and `TOO_DEEP`. They now only refuse data on save
  (and in the codec). Their player messages say so; `OVER_LIMITS` has its own.
* Metadata is decoded with bounds of its own (its section has `max_meta_bytes`), so a lowered
  `max_values` or `max_depth` can no longer make intact metadata unreadable (`META_INVALID`).
* `RSaveSlotNames` refuses every name Microsoft lists as reserved: `com0`, `lpt0` and the superscript
  forms `com¹`, `com²`, `com³`, `lpt¹`, `lpt²`, `lpt³` too, and a device name with spaces before the dot
  (`con .txt`). `from_title` turns them into valid ids (`COM0-save`, `con-save .txt`). Ids that were
  valid before and are refused now: exactly these names.
* Demo: the DAMAGED and RESTORED stamps on a shelf box sit on its picture, so the label stays readable;
  the shelf and the record card show `OVER_LIMITS`.
* docs/ADOPTION.md, the migration guide for games: step 6 now loads a save over a lowered limit in the
  function that makes the load (`load_game`), not in a `failed` handler, which also receives the
  results of saves and copies (for a copy, `slot_id` is the destination). New "Pitfalls" list: schema
  changes need a new `schema_version`, tests use their own folder, one copy of the addon in the
  project, saving runs on the calling thread, `new_run()` only for a new game, and which calls emit
  `failed`.

### Fixed

* A file briefly locked by another program (a virus scanner, a backup tool) made `load_slot` fall back
  to the older `.bak` and tell the player the save was restored; it is now read again first.
* Lowering a limit in a game update could lose the newest save (see "Changed").

### Tests

* 85 tests (61 before): `test_limits.gd` (9), `test_legacy.gd` (10), `test_package.gd` (2), two store
  tests (reserved names; a file locked for a moment, Windows only) and a demo test (the stamps), and
  changed checks in the container tests (`OVER_LIMITS` in place of `TOO_LARGE`).
* The suite, the examples and the measurement scripts also run inside an exported game:
  `export_presets.cfg` ("Windows Desktop") is committed, the killed-writer test and
  `worst_case_memory.gd` start their child process without `--path` there, and the reports in `tests/`
  are written only from the project folder. All 85 tests pass in a Windows release export.
* `tests/check_adoption_guide.sh` compiles the code blocks of docs/ADOPTION.md marked `guide-check`
  into the main scene of an empty project with the addon and the `RoninSave` autoload, and runs them on
  three old save files (one cut short) over two starts, then over a lowered `max_values` (11 checks).
  Guide code that does not compile stops it after the import. The CI workflow (never run) now runs it
  and example 05.

## [0.1.1] - 2026-12-25

Fixes from the independent review (VERIFICATION.md). The file format did not change: 0.1.0 and 0.1.1
read and write the same files.

### Fixed

* **JSON form and control characters.** A string holding U+000B was written as `\v`, which JSON does
  not have, so a JSON-encoded save or export holding one could not be read back; over a good save, the
  next load restored the backup and quarantined the new save. U+0001 to U+001F that JSON needs escaped
  were also written raw. They are now written as `\u00XX`.
* **Escaped NUL in JSON.** A `\u0000` escape made Godot's parser print an engine error and replace the
  character; it is now refused with `DECODE_FAILED`.
* **Autosave ring and newer saves.** An autosave of a newer schema or container (left by a later build
  of the game) blocked the ring: once it was full, every autosave failed with `NEWER_ON_DISK`. Such
  entries are now passed over.
* **`copy_slot` onto a newer container.** It moved a slot written by a newer Ronin Save to the
  quarantine as damaged; it now fails with `NEWER_ON_DISK`, as `save_slot` does.
* **Quarantine pruning.** The file a load had just quarantined could be deleted at once, because the
  order used the modified time, which a rename keeps. The order is now the time written in each name.
  A negative `keep_quarantined` no longer breaks pruning.
* **`RSaveSlotNames.from_title`** turned `CON.txt` into `CON.txt-save`, which is still a device name
  and not a valid id. It now gives `CON-save.txt`.
* **Playtime and pauses.** Each pause of the scene tree added up to 0.25 s of playtime.

### Changed

* Docs: SECURITY.md no longer says damaged files are never deleted (the quarantine keeps 8), explains
  that lowering the limits in an update affects saves already on disk, says what the worst-case memory
  figures count, and lists the PNG decoder's messages on a crafted thumbnail. The `RSaveThumbnail`
  doc comment no longer claims the decoder never prints.
* Tests: 61 (two new store tests, and new checks in five others).

## [0.1.0] - 2026-12-25

The first release.

### Added

* **Storage:** `RSaveStore`, with named manual slots, a rotating autosave ring that never overwrites a
  manual slot, metadata (title, playtime, created and saved times, game and schema versions, run id,
  the game's own summary) and optional PNG thumbnails. Slots can be listed, sorted, copied and deleted.
* **Loading with recovery:** `load_slot` falls back to an unfinished write, then to the slot's backup,
  then to the newest valid autosave of the same playthrough. Damaged files are moved to a quarantine
  folder.
* **The codec:** `RSaveCodec`, an explicit typed encoding in a binary form and a readable JSON form. Both
  round-trip every supported type exactly: float bits, ints beyond 2^53, StringName, NodePath, math
  types, typed arrays and dictionaries, and packed arrays. It refuses Objects, Callables, Signals, RIDs
  and Projections. It never calls `str_to_var` or `bytes_to_var` and never loads resources. A
  signaling NaN inside a math type or Color comes back quiet, because GDScript reads those components as
  64-bit floats.
  `value_count()` reports how many values the last encode or decode counted against the limit.
* **The `.rsav` container:** a 104-byte header with SHA-256 over the header, metadata and thumbnail, and
  another over the payload. Compression is FastLZ, Deflate, Zstandard (the measured default) or gzip.
* **Atomic writes:** `RSaveAtomicWriter` writes a temporary file and verifies it, keeps a `.bak` that
  only ever holds a checked file, and never renames onto an existing file. `RSaveFaults` hooks let tests
  stop a write at any stage.
* **Migrations and schemas:** `RSaveMigrations` with N to N+1 steps and dry runs that report every change
  (`RSaveMigrationReport`). `RSaveSchema` declares the shape of the data, with the path of every
  problem.
* **The autoload:** `RSaveManager`, with the signals `saved`, `loaded`, `recovered`, `failed`, `deleted`,
  `slots_changed` and `autosave_due`, plus playtime counting and viewport thumbnails.
* **Limits:** `RSaveLimits` bounds what a load reads and allocates. A save refuses data over the same
  limits.
* **The demo:** the archive room, with slots, a migration from version 1, a damaged file restored from
  its backup and from an autosave, a refused newer save and the JSON export.
* **Tests:** 59 tests in 9 suites, including fuzzers with recorded seeds and a test that kills a writing
  Godot process.
* **Benchmarks:** five game-shaped payloads and a value-kind benchmark. There is also a worst-case
  memory script for crafted files.
* **Docs:** API, architecture, adoption in the wave-1 RONIN games, benchmarks, decisions, security and
  verification, and four runnable examples.
