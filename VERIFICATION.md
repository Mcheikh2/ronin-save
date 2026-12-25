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
