# Decisions

This file records the design decisions, the alternatives considered and the reasons. D1 to D25 were
made on 2026-12-25 while building 0.1.0, by the agent that built the project, working alone. D26 to D31
were made the same day by the independent reviewer (verify agent, wave 2) while fixing the defects in
VERIFICATION.md for 0.1.1; the reviewer also corrected D8, D10, D11, D13 and D23 where they no longer
matched the code. D32 to D42 were made on 2026-12-26 by the wave-3 hygiene agent for 0.2.0 (VERIFICATION.md,
"Wave 3 improvements"). The newest are at the end.

## Prior art

The full notes are in `research/ronin-save.md` in the RONIN workspace. In short:

* Atomic writes, a `.bak`, SHA-256 and N to N+1 migrations are already common in Godot save addons:
  gamespice-platform/save, SaveState Lite, EasyStore and others.
* The closest one, gamespice-platform/save, needs Godot 4.7 or newer and stores JSON.
* Migration previews are a paid feature in SaveState.
* None of the pages we read describes exact typed encoding, fuzzing or fault-injection tests.
* Four of the five wave-1 RONIN games shipped saves that a crash or a damaged file could break (see
  [ADOPTION.md](ADOPTION.md)).

Ronin Save therefore aims to be **exact and provably robust** on Godot 4.5.

---

### D1. Plain typed GDScript, no GDExtension and no `plugin.cfg`

* **Decision:** every class is typed GDScript in `addons/ronin_save/`. There is no editor plugin.
* **Why:** a GDExtension would need builds for every platform and could not be tested here for any
  platform but Windows. The library has no editor features, so a `plugin.cfg` would only add an
  "enable" step that does nothing.
* **Cost:** encoding and decoding run at GDScript speed. Packed arrays avoid most of it (D16).

### D2. Global class names with the `RSave` prefix

* **Decision:** `RSaveStore`, `RSaveCodec` and so on.
* **Why:** the wave-1 games already have classes called `SaveIO` and `SaveCodec`. A prefix avoids name
  clashes when a game adopts the library during a gradual migration. Tests and demo scripts use
  `preload` and add no global names.

### D3. An explicit typed codec, never `str_to_var`, `bytes_to_var` or resources

* **Decision:** the codec writes one tag per value and reads only the tags it knows. It refuses Objects,
  Callables, Signals, RIDs and Projections.
* **Why:** `str_to_var` and `bytes_to_var` with objects allowed can build objects, and Godot resources
  can carry scripts that run when they are loaded. A save file comes from the disk, which a player or
  another program can change, so it must never be able to run code (SECURITY.md).
* **Alternative rejected:** `var_to_bytes` and `bytes_to_var` without objects. They are safe, but their
  format is the engine's Variant encoding rather than one this library controls, and their errors do
  not say which value failed.

### D4. Two forms, both exact: binary by default, JSON on request

* **Decision:** `RSaveStore.encoding` defaults to `BINARY`. `JSON` writes a readable form with the same
  guarantees, and `export_json` and `import_json` give the readable form of any slot.
* **Why:** after Zstandard compression, the binary form was smaller for four of the five payloads and
  the same size for the fifth. Through the store it saved 1.1 to 3.8 times faster (BENCHMARKS.md). The
  JSON form exists for debugging and for hand-edited test saves.
* **JSON rules:** ints within 2^53 are bare. A float is bare only when it is not whole and its shortest
  text reads back to the same bits; otherwise it is tagged, with its bits when needed. Everything else
  is tagged with its type. See ARCHITECTURE.md.

### D5. Zstandard is the default compression, chosen by measurement

* **Decision:** `RSaveStore.compression = ZSTD`.
* **Measurement** (2026-12-25, `tests/bench.gd`, five game-shaped payloads, median of 7 runs):
  * in total, Zstandard made 2,246.8 KiB, Deflate 2,276.7, gzip 2,276.8 and FastLZ 3,058.9 KiB;
  * in total, Zstandard compressed in 15.24 ms against 208.42 for Deflate and 209.40 for gzip, and
    decompressed in 5.22 ms, the fastest (an earlier run on slightly older code gave the same order);
  * Deflate was smaller on one payload, by 3%.
* When compression would not make a payload smaller, the container stores it uncompressed.

### D6. Two SHA-256 hashes and an exact length

* **Decision:** one hash covers the header, metadata and thumbnail; another covers the payload. The file
  length must equal the sum of the section lengths.
* **Why:**
  * Every byte is covered, so truncation, appended bytes and bit flips are caught before decoding.
    The test suite flips all 6,776 bits of one file and catches every flip.
  * Two hashes let a slot list check the small sections without reading the payload (`Read.HEAD`).
  * A payload that fails while its header holds still shows its title and thumbnail, marked damaged.
* **Alternative rejected:** CRC32. It is enough for random damage, but SHA-256 costs only a few
  milliseconds per megabyte here and also catches casual edits. It is not a signature (SECURITY.md).

### D7. The write order never renames onto an existing file

* **Decision:** write `.tmp`, flush, read it back and compare. Then move the current file to `.bak` (or
  to the quarantine when it is damaged), then rename `.tmp` into place.
* **Why:** reports from reading the engine source say that on Windows, Godot's rename onto an existing
  file deletes the target first, which would make that replace non-atomic. The research probes did not
  test the timing directly, so the writer avoids the case altogether. With this order, a complete
  checked save is on disk at every moment.
* **Tests:** a crash after each of the 8 stages, torn writes of 40 lengths, failed flushes, read-backs and
  renames, two crashes in a row, and a separate Godot process killed 8 times at random moments.
* **Accepted limit:** GDScript cannot call `fsync`, so the guarantee covers a crash or a kill, not a
  power cut.

### D8. Damaged files go to a quarantine folder, which keeps the newest 8

* **Decision:** a damaged slot file that a recovery replaces is moved to
  `quarantine/<file>.<UTC time>.damaged`. The 8 most recently quarantined are kept (`keep_quarantined`);
  moving a ninth there deletes the oldest. (The review corrected the title, which said "never deleted
  by a load", and the order: see D28.)
* **Why:** a player or a developer may still want the bytes, and the Agent Arena review found a game
  that silently overwrote an unreadable autosave. The limit keeps a looping failure from filling the
  disk.

### D9. Recovery order: unfinished write, backup, then autosaves of the same run

* **Decision:** after the slot's file, `load_slot` tries:
  1. a `.tmp` that passes every check (a write that stopped just before its rename);
  2. the `.bak`;
  3. the newest valid autosave whose run id matches the slot's.

  Valid autosaves of other runs are returned in `alternatives` and are not loaded, unless
  `recover_from_other_runs` is on.
* **Why:** an autosave from another playthrough is valid data but the wrong game. Loading it silently
  would be worse than an error, so the game decides what to offer.

### D10. A schema mismatch counts as damage

* **Decision:** `SCHEMA_MISMATCH` is in `RSaveError.DAMAGE`, so recovery may move such a file to the
  quarantine.
* **Why:** a file whose hashes hold but whose data breaks the schema was written by something other
  than this game's save path, because `validate_on_save` refuses such data. That means a hand edit, a
  forged file or a game bug. The file is kept in the quarantine until `keep_quarantined` newer damaged
  files push it out (D8).
* **Not damage:** a newer schema or container, `NO_MIGRATION` and `MIGRATION_FAILED`. Those files are
  fine for another version of the game and are never moved.

### D11. Newer files are refused and never overwritten by default

* **Decision:** loading a newer schema or container gives `NEWER_SCHEMA` or `UNSUPPORTED_CONTAINER`
  with no fallback. Saving over one gives `NEWER_ON_DISK` unless `info.overwrite_newer` is true, and so
  does `copy_slot` onto one; `autosave` passes such ring entries over (D27).
* **Why:** a player who goes back to an older version of the game must not lose a save from the newer
  one.

### D12. A load never writes migrated data back

* **Decision:** migrations run in memory. The file keeps its version until the game saves.
* **Why:** a failed or wrong migration must not damage the only copy. A dry run shows the changes
  first.

### D13. Slot ids are case-insensitive, Windows-safe file names

* **Decision:** ids are 1 to 64 characters long, with no characters that Windows refuses and no device
  names (`con`, `nul`, `com1`...), also before a dot (`con.txt`). They are stored in lower case. The
  `autosave` prefix is reserved. `from_title` puts `-save` right after a device name (D29).
* **Why:** a save made on Linux must still work on Windows. The Empires review found `?`, `con` and
  300-character names failing.

### D14. The autosave ring writes the missing, then the damaged, then the oldest entry

* **Decision:** there are 3 entries by default, and each file records a sequence number.
* **Why:** with two or more entries the newest autosave is never the one being written, so a crash
  during an autosave cannot take the last good one.

### D15. Playtime counts real time, capped per frame

* **Decision:** `RSaveManager` adds real elapsed time, at most 0.25 s per frame, while the tree is not
  paused.
* **Why:** `Engine.time_scale` must not speed up the clock. A debugger break or a sleeping laptop must
  not add hours.

### D16. Packed arrays are copied in bulk; the docs tell games to use them

* **Decision:** packed arrays are written as raw little-endian bytes in one copy. The JSON form switches
  them to base64 above 256 elements.
* **Measurement** (`tests/bench_value_kinds.gd`): 20,000 ints decode in 0.04 ms as a
  `PackedInt64Array` and in 14 ms as an `Array`.

### D17. Thumbnails are checked before Godot's PNG decoder sees them

* **Decision:** `RSaveThumbnail.is_well_formed` checks the signature, the IHDR size (at most
  1024 x 1024) and the chunk layout. `encode` scales to 320 x 180 and stores RGB.
* **Why:** Godot's PNG decoder prints engine errors on malformed input, and the library promises silence
  on hostile files. The size limit bounds memory.

### D18. Limits are checked before reading or allocating, and when saving

* **Decision:** files, payloads after decompression, metadata, thumbnails, nesting depth and value count
  each have a limit (`RSaveLimits`): 64 MiB, 32 MiB, 64 KiB, 2 MiB, 64 levels and 1,000,000 values.
  Saving refuses data over the same limits.
* **Why:** a hostile file must not be able to claim a huge size and make the game allocate it. And a
  game must never write a save that the same store then refuses to load: before this rule, data with
  more values than the limit saved fine and then failed to load.
* **Measurement:** under the first defaults (64 MiB payload, 4,000,000 values), a payload of 4 million
  empty Dictionaries (19.1 MB before compression) made one decode allocate 616 MB and take 12.5 s. That
  was a one-off probe script, not kept. Of the game-shaped payloads, the largest is 3.9 MiB
  (genesis-like) and the one with the most values counts 59,507 (factory-like; BENCHMARKS.md). At the
  new defaults, the worst crafted file found peaks at 256 MB, and the slowest took 2.9 s in one run and
  4.3 s in another (`tests/worst_case_memory.gd`, SECURITY.md). That still leaves 8 times the largest
  payload in size and 16 times in values.
* **Both directions count alike.** `RSaveCodec.value_count()` gives the count, and a test checks that
  saving and loading, in both forms, count the same values for data of every type. That test found the
  JSON decoder counting each typed array twice, and not counting object keys or the strings of a
  PackedStringArray; all three are fixed.

### D19. An own test runner, with a Logger that catches engine errors

* **Decision:** `tests/run_tests.gd` is a small runner with no third-party framework. A `Logger`
  subclass (new in Godot 4.5) records engine errors during each test. A test fails if any appears,
  unless the test declares them. The exit code is the number of failures. The run starts on the first
  frame and awaits each test, so a test can drive a scene in the running tree; the demo's input test
  does.
* **Why:**
  * "Never prints an engine error on any input" is part of the contract and has to be tested.
  * GUT and GdUnit4 would be extra dependencies for a library that has none.

### D20. Fixed seeds for every random test, except the process kill test

* **Decision:** every random test uses a fixed seed, and every fuzzer prints its seed and count. The four
  fuzzers use the seeds 20261225 to 20261228.
* **Exception:** the kill test depends on when the operating system stops the process, so its outcome
  counts vary from run to run. Every run must still load every time.

### D21. The demo writes a recovered state back under the slot's name

* **Decision:** when the archive room loads a slot that recovers from an autosave, it saves the
  recovered state again under the slot's id.
* **Why:** the library leaves that choice to the game. A game may prefer to show the player where the
  data came from first. The demo shows one reasonable policy, and the RESTORED stamp then matches a
  real file on disk.

### D22. Demo font: IBM Plex Mono, WOFF2 from the npm package

* **Decision:** IBM Plex Mono Regular, Medium and Bold (SIL OFL 1.1), from `@ibm/plex-mono` 2.5.0.
* **How:** the package was fetched with `npm pack` and unpacked by hand, so its install scripts never
  ran (the package has a telemetry `postinstall`). Godot 4.5.1 imports WOFF2 directly. Hashes are in
  THIRD_PARTY_NOTICES.md.

### D23. The release is an addon zip made with `git archive`, not a Godot export

* **Decision:** `builds/ronin-save/` holds `ronin-save-addon-<version>.zip` (0.1.0 first, 0.1.1 after
  the review) and a source zip of the whole repository. The addon zip holds only
  `addons/ronin_save/`, with `LICENSE` and `THIRD_PARTY_NOTICES.md` inside that folder, so unzipping
  it in a game's folder adds nothing at the game's top level and the licence travels with the code.
* **Why:** an addon is distributed as source. Godot export templates are not installed on this machine,
  so the demo cannot be exported here anyway.

### D24. Engine facts that shaped the code

These Godot 4.5.1 behaviours were found while building and are handled or documented:

* The literal `-0.0` folds to `+0.0`. A constant expression such as `-1.0 * 0.0` came back as `+0.0` in
  one probe script and as `-0.0` in another; equal constants appear to be pooled. Tests build negative
  zero from its bits.
* Float literals below about 2.2e-308, such as `5e-324`, read as `0.0`. Tests build subnormals from
  their bits.
* A `String` cannot hold NUL or a lone surrogate, so such text is refused with `UNSUPPORTED_TYPE`.
* GDScript reads the float32 components of vectors, rects, transforms, planes, quaternions, bases,
  AABBs and colors as 64-bit floats, and that conversion quiets a signaling NaN. So a signaling NaN
  inside one of these types comes back quiet, with its payload kept: a probe turned `0x7f800001` into
  `0x7fc00001` in both forms. Float scalars and packed float arrays keep every bit.
* Godot's Deflate and gzip decoders print `Condition "err != 1"` for a bad stream. The payload hash is
  checked first, so only a crafted file with a valid hash reaches them.
* Godot's JSON parser prints a warning for a number whose exponent is beyond +/-511.
* `get_string_from_utf8` prints errors on invalid bytes, so the codec checks UTF-8 itself.
* Windows refuses device names such as `CON.rsav`, so slot ids exclude them.

### D25. The kill test waits until the killed process has released its files

* **Decision:** the writer process of the kill test holds a lock file open for its whole life. After
  `OS.kill()`, the test waits until it can delete that file, and only then loads.
* **Why:** on Windows, `OS.is_process_running()` turns false as soon as `OS.kill()` returns, but the
  process ends a moment later and can still finish a rename. A load in that moment races a writer that
  is still running, which is not the situation the test is about: a game restarts long after a crash.
  The test failed once in a full run with `IO_ERROR` (the slot file could not be opened). A probe of
  150 kill rounds without the wait failed 5 loads the same way. Each time the folder held the `.bak`
  and the `.tmp` but no slot file, so the writer had been renaming the slot file to `.bak`, and each
  load succeeded 20 ms later. With the wait, 150 rounds failed none; every round had to wait, at most 35 ms.
* **What it does not change:** the library. A load that meets a file another process is renaming fails
  with `IO_ERROR` and moves nothing aside (ARCHITECTURE.md, "Threads and processes").

### D26. The JSON form writes control characters as \u00XX and refuses an escaped NUL (review)

* **Decision:** after printing a document with `JSON.stringify` for each string, `to_json` scans the
  text once. If a string held a control character that `JSON.stringify` gets wrong (it writes U+000B
  as `\v`, which JSON does not have, and leaves U+0001 to U+0007 and U+000E to U+001F raw), the
  document is printed again with those characters as `\u00XX`. `from_json` refuses a `\u0000` escape
  before Godot's parser sees it.
* **Why:** the review found that a JSON-encoded save holding a vertical tab could not be read back;
  over a good save, the next load restored the backup and quarantined the new save. Godot's parser
  turns `\u0000` into U+FFFD and prints an engine error, and a Godot String cannot hold NUL anyway.
* **Alternative rejected:** quoting every string with a regular-expression check. It was correct but
  made JSON encoding of 20,000 short strings about 30% slower (72-75 ms to 97-98 ms, measured back to
  back); one scan of the finished document costs nothing measurable.

### D27. The autosave ring passes over entries that hold a newer save (review)

* **Decision:** `autosave()` picks, in order: a missing entry, a damaged one, the oldest entry that is
  not newer; only when every entry holds a save of a newer schema or container does it name the oldest
  of those, which `_write` then refuses with `NEWER_ON_DISK` (unless `overwrite_newer`).
* **Why:** an autosave left by a later build of the game (a player who went back to an older version)
  was the oldest entry forever, so every autosave failed once the ring was full. D11 still holds: the
  newer file is never replaced.

### D28. Quarantine pruning orders files by the time in their names (review)

* **Decision:** `_prune_quarantine` sorts by the `YYYYMMDDTHHMMSS[-n]` stamp that
  `RSaveAtomicWriter.quarantine` writes into each name, then by modified time, and clamps
  `keep_quarantined` to zero or more.
* **Why:** a rename keeps a file's modified time. A save damaged before the files already in the
  quarantine looked older than all of them, so the file a load had just moved there was deleted at
  once and `RSaveResult.quarantined` named a file that no longer existed.

### D29. from_title marks the device name itself (review)

* **Decision:** `from_title("CON.txt")` gives `CON-save.txt`.
* **Why:** it gave `CON.txt-save`, which `normalize` still reads as the device name `con` and refuses,
  so the "valid id" was not valid.
* **Not handled (open):** names that Windows also treats as devices but this check does not know, such
  as `con .txt` (a space before the dot) and `COM¹`. Changing `normalize` would change which existing
  ids are valid, so it was left for the maintainers. *Later: closed in 0.2.0 by D36.*

### D30. Playtime restarts its clock when the tree is unpaused (review)

* **Decision:** `RSaveManager` sets `_last_ticks` on `NOTIFICATION_UNPAUSED`.
* **Why:** `_process` does not run while the tree is paused, so the first frame after a pause counted
  up to 0.25 s of it. The API says playtime stops while the tree is paused.

### D31. A review release is 0.1.1, built the same way as 0.1.0 (review)

* **Decision:** the fixes above change the addon, so the zips in `builds/ronin-save/` were rebuilt
  from the review commit as 0.1.1, with the commands of D23. The 0.1.0 zips were removed from that
  folder; `git archive` at commit `37de36c` rebuilds them byte for byte.
* **Why:** two different zips must not carry the same version.

### D32. A save over the limits is OVER_LIMITS, not damage (wave 3)

* **Decision:** a new code, `RSaveError.Code.OVER_LIMITS`, with the limit's name in `over_limit`, and
  `RSaveSlotInfo.Status.OVER_LIMITS`. `TOO_LARGE` and `TOO_DEEP` leave `RSaveError.DAMAGE`; they now only
  refuse data on save. The container checks the header hash (header, metadata, thumbnail) before it
  applies `max_file_bytes` and `max_payload_bytes`, and the payload hash before `max_payload_bytes`, so
  damage is still found first; the store turns the codec's `TOO_LARGE` and `TOO_DEEP` on intact data
  into `OVER_LIMITS`. `load_slot` and `load_autosave` stop at the first candidate that is over the
  limits and move nothing; `_is_good_file` counts such a file as good, so a save over it turns it into
  the `.bak` instead of quarantining it; the autosave ring replaces such an entry in its turn.
  `load_slot(id, with_limits)` and `load_autosave(with_limits)` load with other limits for one call.
* **Why:** the review's medium issue. When an update lowered a limit, a load fell back to an older
  backup or autosave, moved the newer save to the quarantine, and pruning deleted it later: the player
  lost progress without being asked. A file over the limits is intact and may hold the newest progress.
* **Alternatives rejected:** keep the damage codes but skip the quarantine (the load would still go
  back to older data without a word, and the next save would push the newer file out of the `.bak`);
  load such files with no limits (a crafted header that claims a 2000 MiB payload would be
  decompressed); fall back to the older save and keep the newer one aside (the player continues from
  older progress).
* **Cost:** a slot whose file is over the limits no longer recovers from its backup by itself; the game
  decides (load with the earlier limits, or `read_file(slot_path(id) + ".bak")`). Damage inside the
  payload of a file over `max_file_bytes` cannot be seen, because that payload is never read; the file
  is kept, and a load with larger limits finds the damage and recovers as usual (a test shows both).

### D33. Each file records its payload's value count and depth (wave 3)

* **Decision:** `RSaveMeta.payload_values` and `payload_depth`, written by every save: the codec's
  `value_count()` (for the JSON form, the larger of that and the commas and brackets that the JSON
  reader's pre-check counts) and the new `RSaveCodec.nesting_depth()`. `to_dict` leaves them out while
  they are -1, so metadata built elsewhere keeps its 0.1.x layout.
* **Why:** the slot list never decodes payloads, but it must show a save over a lowered `max_values` or
  `max_depth`. A test checks that a load accepts exactly the recorded figures and refuses one less.
* **Not covered:** files written before 0.2.0 have no counts, so the list shows them as before and only
  a load finds them over these two limits; that load still stops with `OVER_LIMITS` and moves nothing
  (tested with a fixture written by 0.1.0).

### D34. Metadata is decoded with bounds of its own (wave 3)

* **Decision:** `_meta_of` decodes the metadata section with `max_depth` 250 and `max_values` equal to
  the section's byte count, not with `limits.max_values` and `limits.max_depth`.
* **Why:** the section already has its own limit (`max_meta_bytes`, 64 KiB), and every value takes at
  least one byte. Bounding it with a lowered `max_values` made intact metadata `META_INVALID`, which is
  damage, so the same update that lowered a limit would have quarantined saves with a rich summary.

### D35. A load tries a file it could not open again (wave 3)

* **Decision:** `read_retries` (3) and `read_retry_delay_msec` (100) on the store. Every candidate of a
  load (file, `.tmp`, `.bak`, autosaves) and the importer's read go through one helper that retries
  `IO_ERROR` and notes "(read N times)" in the attempt's detail.
* **Why:** the review's low issue: a virus scanner or backup tool holding the newest file made the load
  fall back to the older `.bak` and tell the player the save was restored. The retry costs nothing when
  the file opens; when it does not, it blocks the calling thread for at most 300 ms per file by default.
  A test holds a file open with Windows sharing mode "None" from a separate process for 1.5 s.

### D36. Slot ids refuse Microsoft's whole list of device names (wave 3)

* **Decision:** `con`, `prn`, `aux`, `nul`, `com0` to `com9`, `lpt0` to `lpt9` and `com¹`, `com²`,
  `com³`, `lpt¹`, `lpt²`, `lpt³`, alone or before a dot, also with spaces before the dot. `from_title`
  puts `-save` right after the device word (`COM0` gives `COM0-save`, `con .txt` gives `con-save .txt`).
* **Why:** Microsoft's "Naming Files, Paths, and Namespaces" lists these names, and older Windows
  versions treat them as devices. On this machine (Windows 11 10.0.26300) Godot itself refused
  `com0.rsav` and `lpt0.rsav` ("reserved Windows system pipe") and opened the superscript and space
  forms as ordinary files; the list is followed anyway, because players run older Windows versions.
* **Cost:** ids that were valid in 0.1.x and are refused now: exactly these names.

### D37. The legacy importer: the game's decoder, a read-back check and a ledger (wave 3)

* **Decision:** `import_legacy(slot_id, old_path, decode, info)`. The game supplies the decoder (its old
  loader), so the library knows no game's old format. The call refuses a slot that holds anything
  (`SLOT_IN_USE`), saves, reads the slot back and compares it with `RSaveDiff.equal`, deletes what it
  wrote when that fails, and only then records `{slot, sha256, bytes, imported_unix, game_version}`
  under the old path in `root/legacy_imports.json` (written atomically, with a `.bak`). The same path
  with the same SHA-256 gives `ALREADY_IMPORTED`. The old file is only read. `AUTOSAVE_RING` imports
  into the first entry of an empty autosave ring. Without `info.run_id`, an import gets a random run id.
* **Why:** ten games will move their players' saves right after this release, each through its own
  agent. The importer must be safe to call on every start, never overwrite progress made in the new
  version, never lose the old file, and prove that the slot holds what the decoder returned.
* **Alternatives rejected:** renaming or deleting the old file after the import (a player who goes back
  to the old version would lose the save, and the library would write outside its folder); a marker
  file beside the old save (the same); no ledger, relying on `SLOT_IN_USE` (a second start could not
  tell "already imported" from "the player already saved here"); one shared run id for all imports
  (autosave recovery could then cross between unrelated old saves).

### D38. The addon folder carries its licence and notices (wave 3)

* **Decision:** `addons/ronin_save/LICENSE` (a byte copy of the root `LICENSE`), its own
  `THIRD_PARTY_NOTICES.md` and a short `README.md` with the version. The addon zip is built from that
  folder alone. `tests/test_package.gd` checks the copy, and that every place that states the version
  agrees.
* **Why:** games copy only `addons/ronin_save/`. The 0.1.x zip added the files at build time, so a copy
  taken from the repository had no licence.

### D39. The demo's shelf stamps sit on the picture (wave 3)

* **Decision:** the DAMAGED (size 14) and RESTORED (size 13) stamps of a shelf box are centred on its
  108 x 72 picture; a test checks that they fit inside it and stay off the label.
* **Why:** the review's low issue: centred on the label, they hid the day, playtime and size lines.

### D40. Release 0.2.0 (wave 3)

* **Decision:** the version is 0.2.0, a minor release: new API, and a changed meaning of `TOO_LARGE`
  and `TOO_DEEP` for loads (Semantic Versioning allows that in 0.x). The file format did not change:
  0.1.x reads files written by 0.2.0 (it ignores the two new metadata keys), and 0.2.0 reads 0.1.x
  files. `RSaveStore.LIBRARY_VERSION` states the version in code. The 0.1.1 zips were removed from
  `builds/ronin-save/`, since every rebuilt package gets a new version (studio decision D-026);
  `git archive` at `d024805` rebuilds them.
* **Build:** the addon zip is `git archive --format=zip -o <zip> HEAD addons/ronin_save`, an archive
  of the commit limited to the folder. The first 0.2.0 build archived the tree
  `HEAD:addons/ronin_save` instead; git then does not read the repository's `.gitattributes`
  (`eol=lf`), and with this machine's `core.autocrlf=true` all 37 files came out with CRLF line
  endings. The build's comparison with the clean clone caught it, and that zip was never published.

### D41. A slot-list entry decodes each file's metadata once (wave 3)

* **Decision:** `slot_info` decodes the metadata of the file and of its backup at most once each and
  passes it to the limit check; `copy_slot` and the autosave ring do the same.
* **Why:** the first version of D32 and D33 decoded the same metadata up to four times per entry, and
  `list_slots` over the benchmark's 23 entries became about 20% slower (headers only: 17.72 and 16.62 ms
  before, 20.83 and 20.54 ms after). The figures after this change are in VERIFICATION.md.

### D42. The tests also run in an exported game; the export preset is committed (wave 3)

* **Decision:** `export_presets.cfg` (one preset, "Windows Desktop", which also packs the test
  fixtures and the notices the package test reads) is committed instead of git-ignored. The test and
  measurement scripts work inside an export: a child process gets `--path` only when
  `ProjectSettings.globalize_path("res://")` names a folder, and the reports in `tests/` are written only
  then.
* **Why:** the review's low issue "no exported game". Godot's export templates are now in the studio's
  tools, and `tools/godot-export.sh` expects the preset in the project. In an export `res://` is the
  `.pck`, so `globalize_path("res://")` is empty: Godot refused `--path ""` (the killed-writer test
  failed in all 8 rounds), and a report written to `res://tests/` landed in the working folder (a run
  from the repository folder replaced `tests/last-run.txt`). Nothing in `addons/ronin_save/` changed: the
  library only writes under the folder the game gives it.
* **Alternatives:** a separate test project for exports (more to keep in step), or leaving the scripts
  as they were and running exports only from an empty folder (the killed-writer test still fails).

### D43. The migration guide's code is compiled and run (wave 3, continuation)

* **Decision:** the code blocks of docs/ADOPTION.md that a game copies (steps 2, 3, 4 and 6) are marked
  `<!-- guide-check -->`, and `tests/check_adoption_guide.sh` copies them verbatim into the main scene of
  an empty project with the addon and the `RoninSave` autoload, then runs them against old save files
  (11 checks). Guide code that does not compile stops the check after the import; the run itself has
  `--quit-after 600`. The check's work folder gets a `.gdignore`, because a second copy of the addon
  inside a Godot project breaks that project's import.
* **Why:** the ten RONIN games follow the guide literally, right after this release. Its code had
  never been run as written: the 0.2.0 text of step 6 loaded a save over the limits from a handler of
  `RoninSave.failed`, which also receives copies, whose `slot_id` is the destination (a probe loaded the
  empty destination slot). Step 6 now does it inside the function that makes the load (`load_game`).
* **Alternatives:** a GDScript test inside the suite with the guide's code pasted in (it would drift
  from the text); no check (the text could break unseen).

### D44. 0.2.0 is released from the final commit; the scratch build of 76384a2 is discarded (wave 3, continuation)

* **Decision:** the release keeps the number 0.2.0 and is built from the commit that records the
  continuation, not from `76384a2`.
* **Why:** D-026 of the studio asks for a new number for every rebuilt package. No 0.2.0 package was
  ever in `builds/ronin-save/` (the first run built one into `scratch/` at 01:21 and was cut off before
  copying it; that folder held 0.1.1), so 0.2.0 is new there. Between `76384a2` and the release only
  documentation, the guide check, CONTRIBUTING.md and the CI file changed: `addons/ronin_save/` is the
  same.
* **Alternatives:** 0.2.1 for the same library code (a second number for an addon that never shipped as
  0.2.0).

### D45. Two low issues stay open on purpose (wave 3, continuation)

* **Files written before 0.2.0 list as OK over a lowered `max_values` or `max_depth`.** Listing them
  correctly means decoding every such payload on every listing, and a load already keeps them
  (`OVER_LIMITS`). No RONIN game has such a file: none had adopted the library before 0.2.0.
* **An intact save that fails the game's schema at its own schema version counts as damage.** What a
  load should do with it (fall back as now, or stop and keep it, as for `OVER_LIMITS`) changes recovery
  for every game and is the maintainers' choice. The guide's pitfalls tell the games to raise
  `schema_version` with every schema change, which avoids the case.
