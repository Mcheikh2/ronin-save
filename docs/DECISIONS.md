# Decisions

This file records the design decisions, the alternatives considered and the reasons. D1 to D25 were
made on 2026-12-25 while building 0.1.0, by the agent that built the project, working alone. D26 to D31
were made the same day by the independent reviewer (verify agent, wave 2) while fixing the defects in
VERIFICATION.md for 0.1.1; the reviewer also corrected D8, D10, D11, D13 and D23 where they no longer
matched the code. The newest are at the end.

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
  ids are valid, so it was left for the maintainers.

### D30. Playtime restarts its clock when the tree is unpaused (review)

* **Decision:** `RSaveManager` sets `_last_ticks` on `NOTIFICATION_UNPAUSED`.
* **Why:** `_process` does not run while the tree is paused, so the first frame after a pause counted
  up to 0.25 s of it. The API says playtime stops while the tree is paused.

### D31. A review release is 0.1.1, built the same way as 0.1.0 (review)

* **Decision:** the fixes above change the addon, so the zips in `builds/ronin-save/` were rebuilt
  from the review commit as 0.1.1, with the commands of D23. The 0.1.0 zips were removed from that
  folder; `git archive` at commit `37de36c` rebuilds them byte for byte.
* **Why:** two different zips must not carry the same version.
