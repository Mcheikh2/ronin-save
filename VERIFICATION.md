# Verification: Ronin Save (T07)

Independent review by the verify agent, wave 2, on 2026-12-25. The reviewer did not build the addon.
Roles: software QA engineer, data integrity reviewer, code quality reviewer. The builder's own record
is [docs/VERIFICATION.md](docs/VERIFICATION.md); this file is the review.

* **Commit reviewed:** `37de36c` ("Point the run-time figure and the status at the recorded runs"),
  14 commits, clean working tree, release 0.1.0.
* **Review commits:** `e4bbb19` (seven fixes, each with a test that failed before it), `2fb94ea` (the
  corrected docs and two review captures), and the commit that adds this file (this record, STATUS.md
  and the manifest). Release 0.1.1 was built from that last commit (`builds/ronin-save/BUILD.txt`).
* **Verdict: verified-with-issues.** A fresh clone imports and passes all 59 tests, the four examples,
  the demo and the three measurement scripts reproduce the reported results, and all 11 screenshots are
  real captures that match their captions. The review found seven defects and fixed them: JSON-form
  saves holding a vertical tab could not be read back (and over a good save, the new save was
  quarantined as damaged); an autosave left by a newer game version blocked the autosave ring for
  good; `copy_slot` quarantined a slot written by a newer Ronin Save; quarantine pruning could delete
  the file a load had just quarantined; `from_title("CON.txt")` returned an invalid id; each pause added
  up to 0.25 s of playtime; and an escaped NUL in JSON made Godot print an engine error. It also
  corrected four overstated claims (below). After the fixes, 61 of 61 tests pass in a fresh clone. What
  is open is one medium issue (lowering the limits in an update counts big saves as damaged; now
  documented) and low ones.

## Environment

| Item | Value |
|---|---|
| OS | Windows 11 Pro 10.0.26300 |
| CPU | AMD Ryzen 9 7900X 12-Core Processor |
| GPU / renderer | NVIDIA GeForce RTX 5070 Ti, driver 621.40, OpenGL 3.3 Compatibility (windowed run) |
| Engine | Godot 4.5.1.stable.official.f62fdbde1, always through `bash "$GODOT_ISO"` (`tools/godot-iso.sh`) |
| Other tools | Git Bash, git 2.46.2, Node v24.21.0 (termshot, and a strict JSON reader for one check) |
| Free memory | 16.7 to 21.0 GB at every `tools/mem-guard.sh 3` check (all "go") |

Other agents were running builds on the machine at the same time, so times vary from run to run.

## 1. Reproduction of 0.1.0 as a newcomer (commit `37de36c`)

All in a fresh clone, `git clone -q . scratch/clone` (scratch/ is git-ignored), from the clone's folder.

| Command | Result |
|---|---|
| `bash "$GODOT_ISO" --headless --path . --import` | exit 0 in 9 s, no engine errors or warnings; `git status` clean afterwards |
| `bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd` | **59 passed, 0 failed** (56.7 s), exit 0, 16:27:38. The fuzz outcome counts are identical to the builder's run (50,000 mutants: TRUNCATED 22115, EXTRA_BYTES 12535, HEADER_CORRUPT 7045, PAYLOAD_CORRUPT 2047, NOT_A_SAVE 5677, OK 581; 10,000 resealed: DECODE_FAILED 9456, MIGRATION_FAILED 127, OK 311, SCHEMA_MISMATCH 106; 300 folders: own 135, recovered 68, nothing 97); 6,776 bit flips caught; stopped writes {nothing 2, new 28, old 10}; killed writer 8 of 8 loads. Only engine message: the expected `WARNING: Exponent too high`. |
| `-s res://examples/01_save_and_load.gd` ... `04_autoload.gd` | each exit 0; output as in the README (518 bytes; migration 1 to 3 with 17 changes; recovery from the backup and from `autosave-0`; the signals, including `NOT_FOUND` and `INVALID_SLOT` for `con`) |
| `bash "$GODOT_ISO" --headless --path . --quit-after 90` (the demo) | exit 0, no engine messages |
| `-s res://tests/bench.gd` (16:32:38, 44.2 s) | sizes identical to docs/BENCHMARKS.md; times within run-to-run noise: genesis-like save/load 129.84/133.90 ms (reported 127.27/140.53), empires-like 108.46/127.63 (105.40/127.79), arena-like 7.64/1.63 (13.54/2.36); compression totals Zstandard 2,246.8 KiB in 16.36 ms (15.24), FastLZ 12.06 (12.08), Deflate 197.16 (208.42), gzip 207.65 (209.40); listing 14.17/32.36 ms (15.45/33.55) |
| `-s res://tests/worst_case_memory.gd` (16:38:52) | memory peaks identical to SECURITY.md (+256, +162, +101, +83 MB); times 122 ms, 1.9 s, 1.6 s, 2.9 s (reported 96 ms, 2.3 s, 2.0 s, 4.3 s) |
| `-s res://tests/bench_value_kinds.gd` (16:39:08) | matches the recorded run, for example 20,000 ints in an Array decode in 13.93 ms (recorded 13.99), the packed array in 0.04 ms (0.04) |

Read-only checks: the commits and the eight line counts that docs/ADOPTION.md and docs/VERIFICATION.md
cite from the wave-1 games match (`git -C <game> rev-parse HEAD` and `log -1` only); the font files'
SHA-256 match THIRD_PARTY_NOTICES.md and `OFL.txt` is present; `addons/ronin_capture/ronin_capture.gd`
is identical to the studio's `tools/godot/ronin_capture.gd`; `sha256sum -c SHA256SUMS.txt` passed for
both 0.1.0 zips; a search of `addons/ronin_save/` found no `str_to_var`, `bytes_to_var`, `load(` or
`OS.execute` (only the tests start processes).

## 2. Defects found and fixed

Each was first shown by a throwaway probe script, then turned into a test. The new tests were run
against the original code (the 0.1.0 clone, with only the test files copied in): five store and codec
tests and one manager test failed there, with the messages below, and pass on the fixed code.

| # | Severity when found | Defect | Fix (commit `e4bbb19`) | Test |
|---|---|---|---|---|
| 1 | high | `JSON.stringify` writes U+000B as `\v`, which JSON does not have, and leaves U+0001 to U+0007 and U+000E to U+001F raw. A JSON-encoded save holding a vertical tab saved with OK but loaded with `DECODE_FAILED` ("Invalid escape sequence"); written over a good save, the next load restored the backup and quarantined the new save, so the new data was lost. `export_json` worked and `import_json` of its own output failed. | strings are written as `\u00XX` when the finished document shows such a character (one scan; D26) | `test_strings_round_trip_exactly` (all 31 control characters, as values, keys and in a PackedStringArray; no raw control character and no `\v` in the output). Old code: 14 failed checks, "not JSON (Invalid escape sequence)". |
| 2 | medium | An autosave of a newer schema (or container) in the ring: once the ring was full, every `autosave()` picked it as the oldest entry and failed with `NEWER_ON_DISK`, for good (probe: calls 3 to 6 all failed). | newer entries are passed over; only when all are newer is the autosave refused (D27) | `test_saves_of_a_newer_version_are_passed_over_not_replaced`. Old code: "autosave 2 next to a newer entry: got NEWER_ON_DISK". |
| 3 | medium | `copy_slot` onto a slot written by a newer Ronin Save (container version 2, valid hashes) returned OK and moved that file to the quarantine as `.damaged`; `save_slot` refuses the same case with `NEWER_ON_DISK`. | `copy_slot` refuses it too | same test. Old code: "copy_slot over a newer container: got OK". |
| 4 | medium | Quarantine pruning sorted by modified time, which a rename keeps. A save damaged before the files already in the quarantine was deleted the moment it was quarantined, and `RSaveResult.quarantined` named a file that no longer existed. From reading the code (not run): a negative `keep_quarantined` would index past the end of the list. | sort by the time in each file's name; clamp the count (D28) | `test_quarantine_keeps_the_file_it_just_moved_there`. Old code: "the file just quarantined is still there" failed. |
| 5 | low | `RSaveSlotNames.from_title("CON.txt")` returned `CON.txt-save`, which `is_valid()` refuses (the device check reads the part before the first dot). Same for `nul.anything`, `Aux.save`, `com1.x`, `lpt9.chapter.two`. | `-save` goes after the device name: `CON-save.txt` (D29) | `test_slot_ids_are_checked_and_case_insensitive`. Old code: 6 failed checks. |
| 6 | low | `RSaveManager` counted up to 0.25 s of every pause of the scene tree as playtime (the first frame after the pause saw the whole pause, capped at 0.25 s), although the API says playtime stops while paused. | the clock restarts on `NOTIFICATION_UNPAUSED` (D30) | `test_playtime_counts_real_time_and_pauses`. Old code: "a paused tree adds no playtime (0.250 s)". |
| 7 | low | A JSON string with an escaped NUL (`\u0000`) made Godot's parser print "Unicode parsing error ... Unexpected NUL character" and load U+FFFD in its place. | refused with `DECODE_FAILED` before the parser (D26) | `test_hostile_json_fails_cleanly` (two cases, plus an escaped backslash before `u0000`, which stays plain text). Old code: "escaped NUL is refused (got OK)" and the engine error. |

Probes that found nothing wrong: binary-form strings with every control character; NodePath edge
cases; 100,000 nested JSON lists and 5,000 nested objects (refused in 1 ms); a lone surrogate escape
(refused cleanly); `Sort.CREATED_NEWEST` (correct; now tested, it was the one untested sort order).

## 3. Other checks

* **Strict JSON.** After fix 1, a document holding all 31 control characters (including U+000B in a
  key) was read by Node's `JSON.parse`, which refuses raw control characters and `\v`: accepted. The
  same probe saved a JSON-encoded slot over a good one with U+000B in it: the load returned OK from the
  slot's own file, nothing was quarantined, and export then import worked.
* **Cost of fix 1.** `tests/bench_value_kinds.gd`, run back to back on the old and the new code, twice:
  a first version that checked every string with a regular expression made JSON encoding of 20,000
  short strings slower (75.3 and 72.5 ms before, 96.9 and 98.1 ms after). The committed version scans
  the finished document once: 76.9 and 69.9 ms before, 65.7 and 66.7 ms after, that is no measurable
  cost. `tests/bench-value-kinds-last-run.txt` was left as the builder recorded it.
* **What the worst-case memory figures count.** `tests/worst_case_memory.gd` reports
  `OS.get_static_memory_peak_usage()`, Godot's own count of what it allocated, which only debug builds
  fill in. A copy of the script that also asked Windows for each load process's peak (PowerShell
  `Get-Process`, `PeakWorkingSet64` and `PeakPagedMemorySize64`) gave, for the four crafted files,
  peak private bytes of 304, 244, 181 and 126 MB (working set 342, 269, 207, 163 MB), against 63 MB
  (106 MB) for a process that loaded a tiny save. So about +241, +181, +118 and +63 MB, close to
  Godot's +256, +162, +101 and +83 MB. SECURITY.md now says which figure is which.
* **Thumbnails.** A PNG with a valid structure but a broken image stream passes
  `RSaveThumbnail.is_well_formed()`; `decode()` then returns null, but Godot's decoder prints
  `WARNING: IDAT: incorrect header check` and three errors. The class comment said a hostile thumbnail
  is refused "without the decoder printing errors"; it was corrected. A load never decodes thumbnails.
* **Licences and files.** MIT `LICENSE`; IBM Plex Mono 2.5.0 under OFL 1.1 with its licence file; no
  other dependency. Every file of the studio's open-source list is present.

## 4. After the fixes

| Command | Result |
|---|---|
| store and codec suites on the fixed code (`-- --suites=res://tests/test_store.gd,res://tests/test_codec.gd`) | 28 passed, 0 failed |
| full suite in the working copy, 16:56 | **61 passed, 0 failed** (42.0 s), exit 0; fuzz counts unchanged |
| examples 01 to 04 and the demo (`--quit-after 90`) | each exit 0, no engine messages; the JSON export of the demo is still 108 lines |
| windowed capture tour, 17:04 (`--resolution 1600x900 -- --ronin-shots=<scratch folder>`) | 9 frames, all opened; each matches its caption in docs/screenshots/README.md |
| termshot of the full suite, 17:05 | 61 passed, 0 failed, exit 0 (docs/screenshots/review-tests.png; tests/last-run.txt) |
| fresh clone of `2fb94ea`: `--import` | exit 0 in 6.2 s, no engine messages |
| fresh clone of `2fb94ea`: full suite | **61 passed, 0 failed** (39.4 s), exit 0; only `tests/last-run.txt` changed |
| fresh clone of `2fb94ea`: examples 01 to 04, the demo | each exit 0, no engine messages |
| `git archive` of `37de36c`, both 0.1.0 zips | byte-identical to the 0.1.0 release (`sha256sum -c` OK), so removing them from `builds/` loses nothing |

The 0.1.1 release build and its checks are recorded in `builds/ronin-save/BUILD.txt`.

## 5. Screenshots checked

Every PNG in docs/screenshots/ was opened.

| File | Real | Note |
|---|---|---|
| 01-shelf-and-details.png | yes | the archive room, eight saves, `lantern-cave` stamped DAMAGED by its real status |
| 02-file-record.png | yes | header hex, decoded fields, both hashes "matches", metadata |
| 03-migration-report.png | yes | dry run v1 to v3, 17 changes, nothing written |
| 04-migrated-load.png | yes | `first-expedition` loaded and migrated in memory |
| 05-damaged-detected.png | yes | `PAYLOAD_CORRUPT`, backup passes |
| 06-restored-from-backup.png | yes | files tried in order, quarantined name, RESTORED stamp |
| 07-restored-from-autosave.png | yes | file fails, no `.bak`, `autosave-2` passes |
| 08-newer-version-refused.png | yes | `NEWER_SCHEMA`, file untouched |
| 09-json-export.png | yes | 108-line exact JSON export |
| 10-tests.png | yes | termshot of the builder's run: 59 passed, 0 failed, exit 0 (0.1.0) |
| 11-benchmark.png | yes | termshot of `tests/bench.gd`, the figures of docs/BENCHMARKS.md |
| review-restored-from-backup.png | yes | new: frame 06 of the review's own windowed run on `e4bbb19` |
| review-tests.png | yes | new: termshot of the full suite on the fixed code, 61 passed, 0 failed |

The design meets the brief: a warm grey ground, paper-white panels, IBM Plex Mono typed labels, and the
red DAMAGED and green RESTORED stamps appear only on real states. One flaw: on the shelf, a stamp
covers the day, playtime and size lines of its label, which become hard to read.

## 6. Claims corrected

* SECURITY.md said damaged files are "never deleted by a load", and D8 and D10 said "nothing is lost":
  the quarantine keeps 8 files and a load deletes the oldest beyond that. Corrected.
* SECURITY.md said lowering the limits "can never make the game write a file it cannot load". True,
  but it did not say that saves already on disk over the new limits count as damaged. Added.
* The worst-case memory figures were called the process's peak memory; they are Godot's allocator
  count. Corrected in SECURITY.md, README.md and `tests/worst_case_memory.gd`, with the Windows figures.
* SECURITY.md and README.md listed two engine messages on crafted input; there are three (the PNG
  decoder). The `RSaveThumbnail` comment overclaimed. Corrected.
* The manifest: tests 59 become 61; `Sort.CREATED_NEWEST` moves from "untested" to "working"; the
  quarantine and autosave entries describe the fixed behaviour; version 0.1.1; the `review` field.

## 7. Open issues

| Severity | Issue |
|---|---|
| medium | Lowering `RSaveLimits` in a game update: an existing save over the new limits fails with `TOO_LARGE` or `TOO_DEEP`, which are in `RSaveError.DAMAGE`, so a load falls back to an older backup or autosave and quarantines the newer save, where pruning eventually deletes it. Now documented in SECURITY.md and ARCHITECTURE.md; the behaviour is a design choice left to the maintainers (one option: treat files over the limits as "not damage", like a newer schema). |
| low | A transient `IO_ERROR` on the slot file (for example a virus scanner holding it) makes `load_slot` fall back to the older `.bak` (`recovered_from = "backup"`, and the player is told). The newer file is not moved, but the game's next two saves push it out. A retry before falling back would avoid this. |
| low | `RSaveSlotNames` does not refuse every name Windows reserves: `COM0`, `LPT0` and the superscript forms `COM¹`, `COM²`, `COM³`, `LPT¹`, `LPT²`, `LPT³`, nor a device name followed by spaces before the dot (`con .txt`). Not tried against Windows here; changing `normalize` changes which ids are valid (D29). |
| low | A crafted thumbnail with valid hashes and a broken image stream makes Godot's PNG decoder print errors when the game decodes it (decode returns null). Documented. |
| low | The JSON form accepts duplicate keys in a hand-edited document (Godot's parser keeps the last one). The result still has to pass the schema. |
| low | Demo: the DAMAGED and RESTORED stamps hide part of the shelf label they sit on. |
| low | Still only exercised on Windows 11 with the Godot 4.5.1 editor binary: no Linux, macOS, mobile or web run, no exported game, no worker threads, CI never run, no use in a real game, the demo not played by a person. All declared by the builder. |

## 8. Code quality notes

The code is typed GDScript with doc comments on every public member, one result type
(`RSaveResult`) and error codes instead of prints, and tests that fail on any unexpected engine error.
Untrusted input is bounded before allocation, and the codec never builds objects. Hot spots are
documented: the JSON form prints floats slowly (8 to 13 microseconds each), `list_slots` streams every
payload through SHA-256 by default, and everything runs on the calling thread. `autosave()` checks the
payload of every ring entry on each call (three SHA-256 passes at the default size); that is
deliberate, so a damaged entry is replaced first.

## 9. Scratch

The review worked in `scratch/` (git-ignored): the clones, the probe scripts, the capture run and the
logs. It was deleted at the end; nothing here depends on it.

## Wave 3 improvements (2026-12-26)

By the wave-3 hygiene agent (Godot engineer, save-system engineer, release engineer, developer
experience), on 2026-12-25 and 2026-12-26. It started from 0.1.1 (`d024805`, 61 tests) and made
release **0.2.0**.

* **Commits:** `c52552d` (library, tests, examples and docs of 0.2.0), `3c76c0e` and `2657e14` (the
  tests and measurement scripts in an exported game, the export preset), `97bb034` (this section,
  status, manifest, screenshots, roadmap), `76384a2` (the corrected build command, below) and, after
  the run was cut off, the commit that adds the subsection "Continuation" at the end of this section.
  The 0.2.0 packages were built from that last commit; the build and its checks are in
  `builds/ronin-save/BUILD.txt`. (Corrected in the continuation: this bullet first said the packages
  were built from `76384a2`. They were, at 01:21, but only into `scratch/out020/`; the run was cut off
  before they were copied, and `builds/ronin-save/` still held 0.1.1.)
* **Environment:** as in the table above, plus Godot's official 4.5.1 Windows export templates, kept in
  the studio's `tools/godot-export-templates/` and used through `tools/godot-export.sh`. Free memory was
  17.7 to 23.8 GB at every `tools/mem-guard.sh 3` check (all "go"). Other agents were building at the
  same time, so times vary from run to run.
* **Method for "failed before":** each new test was run against 0.1.1, in a clone of `d024805` in the
  git-ignored scratch folder with only the test files copied in.

### Changes and why

| # | Change | Why | Test: on 0.1.1, then on 0.2.0 |
|---|---|---|---|
| 1 | **A save over a lowered limit is kept.** A file over this version's `RSaveLimits` gives `OVER_LIMITS` (new code 26), not damage. The load stops there, moves nothing and recovers nothing older; `slot_info` and `list_slots` show `Status.OVER_LIMITS` and name the limit (`over_limit`); `copy_slot` and `export_json` refuse it with the same code; the autosave ring passes over it in its turn; the quarantine and its pruning never see it; `load_slot(id, with_limits)` loads it with the earlier limits. `TOO_LARGE` and `TOO_DEEP` left `RSaveError.DAMAGE`. Each new file records its payload's value count and nesting depth in its metadata, so the list can compare them with the limits without decoding the payload. Metadata is decoded with its own bounds (D32 to D34). | The medium issue of section 7: such a save made a load fall back to the older backup or autosave, was quarantined, and pruning later deleted it. | `tests/test_limits.gd`, 9 tests: each limit lowered below a real save, then load, list, copy, export and prune, plus a file written by 0.1.0. **0 passed, 9 failed** on 0.1.1 (for example "max_file_bytes: the load did not quietly go back to the older save (got OK from backup)" and "nothing was quarantined (.../quarantine/journey.rsav....damaged)"); **9 passed**. |
| 2 | **Legacy importer.** `RSaveStore.import_legacy(slot_id, legacy_path, decode, info)` reads an old save file, runs the game's decoder on its bytes, validates and saves the result into a free slot (or the empty autosave ring), reads the slot back and compares it, and only then records the file's size and SHA-256 in `legacy_imports.json` (written atomically, with a backup). A second call gives `ALREADY_IMPORTED`, a slot in use `SLOT_IN_USE` (new codes 27 and 28); the old file is never changed. Example 05; a step-by-step guide in docs/ADOPTION.md for the game agents (D37). | The ten RONIN games move their own save files to Ronin Save next. | `tests/test_legacy.gd`, 10 tests: **0 passed, 10 failed** on 0.1.1 (the method does not exist there); **10 passed**. |
| 3 | `LICENSE`, `THIRD_PARTY_NOTICES.md` and `README.md` inside `addons/ronin_save/` (D38). | A game copies only that folder. | `tests/test_package.gd`, 2 tests (the second checks that every place stating the version agrees): **0 passed, 2 failed** on 0.1.1; **2 passed**. |
| 4 | A load reads a file it cannot open again, `read_retries` (3) times, `read_retry_delay_msec` (100) apart, before it moves on to the backup (D35). | Low issue: a transient `IO_ERROR` fell back to the older `.bak`. | `test_a_save_file_locked_for_a_moment_is_read_again_not_replaced_by_its_backup` (a PowerShell process holds the file locked for 1.5 s): **failed** on 0.1.1 ("the newest save was read once the lock was gone (OK, recovered from "backup")"); **passes** ("load_slot waited 1618 ms and read it", 17 reads). |
| 5 | `RSaveSlotNames` refuses every name Microsoft lists as reserved, also with spaces before the dot (D36). | Low issue. | `test_every_reserved_windows_name_is_refused`: **failed** on 0.1.1 (17 names accepted, among them `com0`, `LPT0`, `com¹`, `con .txt`); **passes**. A probe on this Windows 11 (10.0.26300): Godot's own file layer refuses `com0` and `lpt0` ("a reserved Windows system pipe"); the superscript forms and the forms with spaces opened as ordinary files here, and are refused anyway because Microsoft documents them as reserved. |
| 6 | The demo's DAMAGED and RESTORED stamps sit on the box's picture (D39). | Low issue: they hid the label's day, playtime and size. | `test_the_stamps_on_a_shelf_box_leave_its_label_readable` (it also checks that the old placement overlapped the label): on 0.1.1 the demo suite **does not load** (the geometry it checks does not exist there); **passes**. Captures 01 and 05 show the result. |
| 7 | The tests and measurement scripts run in an exported game: the killed-writer test and `tests/worst_case_memory.gd` give their child process `--path` only when there is a project folder, and the four scripts that write a report into `res://tests/` write it only then. `export_presets.cfg` is committed (D42). | To test the library in an exported game (the low issue "no exported game"). In an export `res://` is the `.pck` and `ProjectSettings.globalize_path("res://")` is empty. | In a release export of `c52552d`: **84 passed, 1 failed**: the killed-writer test, "the slot loads after the kill (NOT_FOUND: no save in slot victim)" in all 8 rounds, because Godot refused `--path ""` ("Invalid project path specified"; the same writer started without `--path` saved 295 times in 8 s). In the export of `3c76c0e`: **85 passed**. Started from the repository folder, that export also replaced `tests/last-run.txt` and `tests/bench-last-run.txt` (restored from git); with `2657e14`, `git status` stayed clean after the suite, the examples, the demo and all three measurement scripts. |
| 8 | `slot_info` decodes each file's metadata once (D41). | The first version of change 1 decoded it up to four times per entry. | Measurements below. |

Also new, and documented in docs/API.md and CHANGELOG.md: `RSaveStore.LIBRARY_VERSION` (`"0.2.0"`),
`AUTOSAVE_RING`, `LEGACY_LEDGER`, `legacy_imports()`, `RSaveCodec.nesting_depth()`,
`RSaveContainer.head_checked`, `RSaveMeta.payload_values` and `payload_depth`. Nothing was removed or
renamed, and no existing code number changed.

### Commands and results

All from the project folder (or the clone named), through `bash "$GODOT_ISO"`, unless noted.

| Command | Result |
|---|---|
| full suite on `d024805` (0.1.1), 2026-12-25 23:33 | 61 passed, 0 failed |
| the new suites on 0.1.1 (`-s res://tests/run_tests.gd -- --suites=...`) | as in the table above |
| scratch limits probe, 0.1.1 and 0.2.0: each of the six limits lowered below a save that has a backup, then load, list and prune | 0.1.1: all six loaded "OK" **from the backup**, moved 1 file to the quarantine, listed OK, and the newer save was **gone** after pruning. 0.2.0: all six `OVER_LIMITS`, nothing recovered or moved, listed `OVER_LIMITS`, kept in its slot. |
| `--headless --path . --import` | exit 0 (it wrote the `.uid` files of the new scripts) |
| `--headless --path . -s res://tests/run_tests.gd` on `c52552d` (00:36) | **85 passed, 0 failed** (49.3 s), exit 0. First run before the manifest was patched: 84 passed, 1 failed (the package test caught the manifest still saying 0.1.1). |
| the same on `3c76c0e` (00:50) and on `2657e14` (00:57) | **85 passed, 0 failed** (48.9 s and 43.7 s), exit 0; the second is `tests/last-run.txt`. The only engine message in every run is the expected `WARNING: Exponent too high`. |
| `-s res://examples/01_save_and_load.gd` to `05_legacy_import.gd` | each exit 0. Example 05: "import: OK, slot slot-1", "old file unchanged: true", second import `ALREADY_IMPORTED`, "load_slot: OK, gold 120", the ledger entry with the file's SHA-256, and a junk file refused with `DECODE_FAILED` and no slot written. |
| the demo, `--headless --path . --quit-after 90` (01:10) | exit 0, no engine messages |
| fuzzers (in the full suite) | the 50,000-mutant, 10,000-resealed and 240-stream counts are identical to 0.1.1. The 300 slot folders give {own file 124, recovered 73, nothing 103} instead of {135, 68, 97}: the two new metadata keys shift the file layout that the seeded damage lands on. With the counts left out in a scratch copy, the old figures came back exactly. No wrong data in either. |
| 0.1.1 reading 0.2.0 files (scratch: a slot, its backup and an autosave written by 0.2.0 in both forms, read by the 0.1.1 clone) | all loaded OK with the same data; the list shows OK with `backup_ok` true; exit 0. 0.2.0 still loads the 0.1.0 fixtures (migration tests). |
| `tests/worst_case_memory.gd` (00:57) | same memory as SECURITY.md (+256, +162, +101, +83 MB); 89 ms, 1.96 s, 1.70 s, 3.03 s. The committed report was kept. |
| `bash "$RONIN_ROOT/tools/godot-export.sh" <clean clone of 2657e14> "Windows Desktop" scratch/export/out/RoninSave.exe release` | exit 0 in 13 s: `RoninSave.exe` (96,725,504 bytes, Godot's official release template), `RoninSave.pck` (660,616 bytes), `RoninSave.console.exe`; the clone stayed clean |
| `GODOT=scratch/export/out/RoninSave.exe RONIN_GODOT_HOME=scratch/export/.godot-home bash "$GODOT_ISO" --headless -s res://tests/run_tests.gd`, started from the repository folder | **85 passed, 0 failed** (59.3 s), exit 0. The killed-writer test killed the exported game's writer 8 times; all 8 loads succeeded (6 from the slot file, 2 from an unfinished write). The lock test waited 1620 ms. Capture `wave3-export-tests.png`. |
| the exported game: examples 01 to 05, and the demo (`--headless --quit-after 300`) | each exit 0, the same output as from the editor binary, no engine messages; the demo seeded its archive (slots, backups, autosaves) |
| the exported game: `tests/bench.gd` (00:54 and 01:00), `tests/bench_value_kinds.gd`, `tests/worst_case_memory.gd` | each exit 0; the benchmark figures are in docs/BENCHMARKS.md ("Inside an exported release build"). The memory script's load processes ran, but Godot's allocator count reads 0 in a release build (the script says it is filled in by debug builds only); load times 80 ms, 1.65 s, 1.47 s, 3.38 s. |
| `git status --short` after the exported runs | empty |
| windowed capture tour, 00:34, `bash "$RONIN_ROOT/tools/gpu-slot.sh" bash "$GODOT_ISO" --path . --resolution 1600x900 -- --ronin-shots=<docs/screenshots>` after `mem-guard.sh 3` | 9 frames in 9 s, exit 0, each opened (below) |
| `node "$RONIN_ROOT/tools/termshot.mjs" ...` (commands in docs/screenshots/README.md) | three captures, exit 0, each opened |
| first release build, from a clean clone of `97bb034` (01:14): `git archive --format=zip --prefix=addons/ronin_save/ -o <zip> HEAD:addons/ronin_save`, then the clone's import, suite (85 passed, 0 failed, 52.3 s), examples and demo, and `diff -r` of both zips against the clone | the source zip matched the clone, but the addon zip did not: its 37 files had CRLF line endings (`diff -r`: 9,617 lines; `cmp` of its LICENSE: "differ: byte 12, line 1"). An archive of a tree does not read the repository's `.gitattributes` (`eol=lf`), and git here has `core.autocrlf=true`. The zip was not published; the build command became `git archive --format=zip -o <zip> HEAD addons/ronin_save` (D40), and the release was rebuilt from the corrected commit (`builds/ronin-save/BUILD.txt`). |

### Measurements

**Listing.** `tests/bench.gd` (median of 7 runs per figure) was run four times on 0.1.1 and on the new
code, alternately, one run at a time, on the shared machine. Rounds 1 and 2 ran before D41, rounds 3
and 4 after it. `list_slots` of 20 slots and 3 autosaves, headers only / also checking every payload
hash, in ms:

| Round | 0.1.1 | new code |
|---|---|---|
| 1 (before D41) | 17.72 / 37.20 | 20.83 / 43.97 |
| 2 (before D41) | 16.62 / 36.08 | 20.54 / 44.76 |
| 3 (after D41) | 14.32 / 32.55 | 19.86 / 41.79 |
| 4 (after D41) | 24.86 / 58.13 (an outlier) | 19.65 / 38.35 |

A finer scratch measurement (`list_bench.gd`: the same 20 + 3 entries with thumbnails, median of 41
calls, three alternating rounds) found the whole listing within noise (headers only: 13.44, 13.69 and
15.23 ms on 0.1.1; 12.75, 14.80 and 15.45 ms on 0.2.0) and showed where the cost is: decoding one
entry's metadata took 47 to 71 µs on 0.1.1 and 71 to 78 µs on 0.2.0 (two more keys), and one
`slot_info` 435 to 573 µs and 503 to 525 µs. So 0.2.0 costs some tens of microseconds per entry; it
was left there (open issues below).

**Depth tracking in the codec.** Scratch `codec_bench.gd`, median of 41 runs, three alternating
rounds, in ms:

| Measure | 0.1.1 | 0.2.0 |
|---|---|---|
| 20,000 ints in an Array, encode | 13.36 / 11.55 / 12.12 | 18.04 / 11.48 / 11.29 |
| the same, decode | 19.78 / 15.76 / 17.81 | 18.49 / 15.97 / 15.07 |
| 3,000 Dictionaries of 3 ints, encode | 29.86 / 29.42 / 29.26 | 28.60 / 26.09 / 22.94 |
| the same, decode | 47.47 / 47.27 / 46.84 | 46.12 / 46.31 / 40.96 |

No measurable cost. Whole saves and loads in `tests/bench.gd` stayed within the noise over the four
rounds (genesis-like world: save 105 to 133 ms on 0.1.1 and 131 to 138 ms on the new code, load 119 to
153 and 132 to 150 ms). File sizes are unchanged apart from 0.1 KiB more on the factory-like (135.9 to
136.0 KiB) and arena-like (3.0 to 3.1 KiB) files, the two new metadata keys. `tests/bench-last-run.txt`
and docs/BENCHMARKS.md keep the builder's run of 0.1.0; the release-export runs were added to
docs/BENCHMARKS.md.

### Screenshots checked

Every new or recaptured PNG was opened.

| File | Real | Note |
|---|---|---|
| 01 to 09 | yes | recaptured at 00:34 on the 0.2.0 code; the same states as before. On the shelf the stamps sit on the pictures and the labels read in full ("day 12 0:50:40", "v3 4.6 KiB"); 09 is a 110-line export with `payload_values` 44 and `payload_depth` 2; 02 shows the 432-byte metadata. |
| wave3-tests.png | yes | termshot of `tests/last-run.txt` (`2657e14`): 85 passed, 0 failed |
| wave3-export-tests.png | yes | termshot of the exported suite's log: 85 passed, 0 failed |
| wave3-legacy-import.png | yes | termshot of example 05, run live |

### Still open

| Severity | Issue |
|---|---|
| low | Files written before 0.2.0 record no value count or depth, so the slot list shows them as OK when only `max_values` or `max_depth` was lowered below them. A load then gives `OVER_LIMITS` and keeps them (tested with the 0.1.0 fixture). The byte limits are checked in the list for every file. |
| low | An intact save (hashes match) that no longer passes the game's schema at the same schema version counts as damage (`SCHEMA_MISMATCH` is in `RSaveError.DAMAGE`), so it falls back and is quarantined the way saves over the limits were. Only a game that changes its schema without raising `schema_version` meets it. Found by reading the code during change 1; left to the maintainers. |
| low | `list_slots` costs some tens of microseconds more per entry (the two metadata keys; measured above). |
| low | A crafted thumbnail with valid hashes can make Godot's PNG decoder print errors (unchanged, documented). |
| low | The JSON form accepts duplicate keys in a hand-edited document (unchanged). |
| low | Windows 11 only, now in the editor binary and in a Windows release export: no Linux, macOS, Android, iOS or web run (on the web `user://` lives in the browser's storage, where the writer's renames were never tried), no debug export, no worker threads, the CI workflow never ran (it needs a remote: the user's call), no real game yet (the ten games adopt it next), the demo not played by a person. |

### Scratch

The work used `scratch/` (git-ignored): the 0.1.1 clone, the probes, the benchmark logs, the export
clone and its runs. It was deleted at the end; the figures above are copied from it.

### Continuation (2026-12-26, 01:43 to about 02:40)

The first run was cut off at about 01:15 and a second attempt was stopped at about 02:00; this is the
same wave-3 hygiene agent continuing their work, not a new review.

**What the stopped attempts left.** Commits up to `76384a2`, all described above. In `scratch/`, the
0.2.0 zips built from `76384a2` at 01:21 (never copied to `builds/`, which still held 0.1.1). And,
uncommitted, the second attempt's work on the migration guide: `docs/ADOPTION.md` with code blocks
marked `<!-- guide-check -->`, step 6 rewritten (below) and a "Pitfalls" list, and a new script,
`tests/check_adoption_guide.sh`. It had been stopped in the middle of a mutation test: one line of the
guide still read `RSaveError.Code.ALREADY_IMPORTE` (a deliberate typo), and an untouched copy was in
`scratch/c2/ADOPTION.md.keep`. `diff` showed that line as the only difference, and the copy was put
back. The stale scratch was then deleted.

**Changes and why.**

| # | Change | Why | Test |
|---|---|---|---|
| C1 | Committed the second attempt's guide work after review: the guide's code for steps 2, 3, 4 and 6 is marked, and `tests/check_adoption_guide.sh` copies those blocks verbatim into the main scene of an empty project with the addon and the `RoninSave` autoload, then runs them on three old save files (one cut short) over two starts and over a lowered `max_values` (11 checks). | The ten games follow the guide literally, so its code must compile and do what the text says. | The real guide: **11 passed, 0 failed**, exit 0 (02:05, and 02:14 under termshot: `wave3-guide-check.png`). Three mutants, each in a copy under `scratch/` (never in the repository): `ALREADY_IMPORTE` (compile error), `to_dict()[0]` in the decoder (run-time error) and `TOO_LARGE` for `OVER_LIMITS` in `load_game` (wrong behaviour): each exit 1 ("FAIL  load_game loads it with limits_of_1_0() (OVER_LIMITS)" for the last). |
| C2 | Step 6 of the guide: a save over a lowered limit is loaded with the earlier limits inside the function that makes the load (`load_game`), not in a handler of `RoninSave.failed` as the 0.2.0 text first said. | `failed` also carries the results of saves and copies. A probe (scratch project, the old handler connected to `failed`): `copy_slot("slot-1", "slot-9")` of a save over `max_values` emitted `OVER_LIMITS` with `slot_id` `slot-9`, and the old handler's `load_slot` loaded `slot-9`: `NOT_FOUND`. | The new `load_game` passes in the guide check (C1). |
| C3 | Corrected the check script: guide code that does not compile now stops the check right after the import, and the run has `--quit-after 600`. | With the compile mutant, the main scene had no script and never quit: the first version waited for its 300-second time limit (exit 124, then exit 1). | Compile mutant before: exit 1 after 300 s. After: exit 1 in 18 s, with the parse error printed. |
| C4 | `scratch/` and the check's work folder get an empty `.gdignore`; a new pitfall in the guide: one copy of the addon in a project. | At 02:10 the first full run of the suite in the working copy gave **83 passed, 2 failed**: `--import` had scanned two copies of `addons/ronin_save/` under `scratch/` (the stale unzipped 0.2.0 zip and the mutants' copies) and printed `Class "RSaveManager" hides a global script class`, so the `RoninSave` autoload failed to load. A game that unzips the release in a scratch folder inside its project meets the same. | After the stale scratch and the import cache (`.godot/`, git-ignored) were deleted and `scratch/.gdignore` was added: import clean, **85 passed, 0 failed** (below). |
| C5 | CONTRIBUTING.md: the suites `limits`, `legacy` and `package` added to the `--only` list, "three engine messages" (it still said two), and the guide check. CI workflow (never run): example 05 and the guide check added. The guide's pitfall on `SCHEMA_MISMATCH` now says a file is quarantined only when an older save loads, as the code does. | Docs that disagreed with the code. | Read against `tests/run_tests.gd`, SECURITY.md and `store.gd` (`_quarantine_if_damaged` runs only after a fallback loads). |

**Commands and results** (from the project folder, through `bash "$GODOT_ISO"`, TMP, TEMP and TMPDIR
in `scratch/`):

| Command | Result |
|---|---|
| `bash tests/check_adoption_guide.sh` (the guide restored), 02:05 | `guide check: 11 passed, 0 failed`, `check_adoption_guide: OK`, exit 0 in 7.6 s. The only engine messages are the guide's own two warnings for the cut `slot_2.json` (one per start). |
| the three mutants and the real guide, in parallel copies, 02:08 | real: exit 0 in 19 s; compile: exit 1 in 18 s; run time: exit 1 in 19 s (5 checks failed, `SCRIPT ERROR: Out of bounds get index '0'`); behaviour: exit 1 in 18 s (10 passed, 1 failed) |
| `--headless --path . --import`, then `-s res://tests/run_tests.gd`, 02:10 | **83 passed, 2 failed** (C4: the import had scanned the copies in `scratch/`) |
| the same after C4, 02:12 | import exit 0 in 6 s, no engine messages; **85 passed, 0 failed** (57.8 s), exit 0; the only engine message is the expected `WARNING: Exponent too high`; the killed writer: 8 of 8 loads succeeded; the lock test waited 1632 ms and read the file. This is `tests/last-run.txt`. |
| the probe of C2 | as in the table |
| `node "$RONIN_ROOT/tools/termshot.mjs" ... -- bash tests/check_adoption_guide.sh`, 02:14 | exit 0; `docs/screenshots/wave3-guide-check.png`, opened: the real output, 11 passed |

**The 0.2.0 release** was built from the commit that adds this subsection, from a clean clone, with
the commands of `76384a2` (`git archive` of the commit). The clone's import, full suite, guide check,
examples and demo, the comparison of both zips with the clone, and the install of the addon zip into an
empty project (with the five examples run there) are recorded in
`builds/ronin-save/BUILD.txt`, with the SHA-256 in `SHA256SUMS.txt`. The 0.1.1 zips were removed from
`builds/ronin-save/` (BUILD.txt says how to rebuild them byte for byte).

**Not changed, and why.** The six low issues of "Still open" above stay open:

* Files written before 0.2.0 over a lowered `max_values` or `max_depth` list as OK. Listing them
  correctly means decoding each such payload on every listing (a load of the genesis-like save in
  docs/BENCHMARKS.md takes about 140 ms), and a load already keeps them (`OVER_LIMITS`). No RONIN game
  has a file written before 0.2.0: none of the ten tracks `ronin_save` yet (`git ls-files`, 02:20),
  so they all start with this release.
* `SCHEMA_MISMATCH` at the same schema version counts as damage: changing what a load does with an
  intact file that fails the game's own schema is a design choice for the maintainers. The guide's
  pitfalls now tell the games to raise `schema_version` with every schema change.
* The other four need the user (other systems, CI on a remote), or a parser of Godot's own (PNG, JSON).

**Scratch.** `scratch/` (git-ignored) held the earlier attempts' clones, builds and logs, the
mutants, the probe and the release build's clone. It was deleted at the end; the figures above are
copied from it.
