# Screenshots

Every image here is a capture of the real program. Nothing is drawn, mocked or edited. All of them were
made with Godot 4.5.1 (official build) on Windows 11, on 2026-12-25 or (01 to 09 and the `wave3-`
captures) on 2026-12-26, and each PNG was opened and checked after capture.

* **01 to 09** come from one windowed run of the demo, at 00:34 on 2026-12-26, on the 0.2.0 code. They
  replace the first set, taken at 15:34 on 2026-12-25 with 0.1.0, which showed the same states with
  the shelf stamps over the labels and a 108-line export. The capture tour
  (`demo/capture_tour.gd`) calls the same methods that the demo's keys and buttons call, and saves each
  frame with RoninCapture (`addons/ronin_capture/ronin_capture.gd`). Every state on screen is the
  library's real result. The sample saves are demo data, written by `demo/seed_archive.gd`. A separate
  test (`test_keys_and_clicks_drive_the_room`) drives the same screen with real key and mouse events.
* **10 and 11** are terminal captures of real commands, made with the studio's `termshot` tool. It runs
  the command and renders its actual output, exit code and capture time.

## The images

| File | What it shows |
|---|---|
| [01-shelf-and-details.png](01-shelf-and-details.png) | The archive room. Top left is the expedition in play. The shelf holds eight saves: five manual slots and the three-entry autosave ring, each with its title, day, playtime, schema version, size and thumbnail. `first-expedition` is a schema v1 file without a picture, `beta-test` was written by a newer game, and `lantern-cave` carries the red DAMAGED stamp because one byte of its payload was flipped on purpose. Since 0.2.0 the stamp sits on the box's picture, so the label's day, playtime and size lines stay readable. The record card on the right shows the details of `chapter-2`. |
| [02-file-record.png](02-file-record.png) | The file record of `chapter-2.rsav`: its 104-byte header in hex with the fields highlighted, each field decoded (magic, container version, payload form and compression, schema, section lengths), both SHA-256 hashes marked as matching, and the metadata section. |
| [03-migration-report.png](03-migration-report.png) | The dry run of the v1 save `first-expedition`: steps 1 to 2 and 2 to 3, each with its description, its time and every field it removed (-) or added (+), 17 changes in all. The migrated data matches the v3 schema, and nothing was written. |
| [04-migrated-load.png](04-migrated-load.png) | `first-expedition` loaded. It was migrated from v1 to v3 in memory, the file on disk is unchanged, and the expedition of Ines Vale is now in play. |
| [05-damaged-detected.png](05-damaged-detected.png) | The details of `lantern-cave`: its file fails the payload check (`PAYLOAD_CORRUPT`) and its backup passes. The label and picture come from the backup. |
| [06-restored-from-backup.png](06-restored-from-backup.png) | `lantern-cave` loaded. The files tried, in order: the file (`PAYLOAD_CORRUPT`), then the backup (passes). The damaged file was moved to `quarantine/` and the backup was copied back, so the shelf shows the green RESTORED stamp. The player sees "Your latest save could not be read. The previous save of this slot was restored." |
| [07-restored-from-autosave.png](07-restored-from-autosave.png) | `chapter-2` damaged on purpose, with no backup: the file fails, there is no `.bak`, and the newest autosave of the same run (`autosave-2`) passes. The demo game then saves the recovered state back under `chapter-2`. |
| [08-newer-version-refused.png](08-newer-version-refused.png) | `beta-test`, written with schema 4 by game 2.0.0-beta, is refused with `NEWER_SCHEMA` because this game reads up to schema 3. It is not recovered, not moved aside and not changed. |
| [09-json-export.png](09-json-export.png) | `chapter-1` exported as JSON: 110 lines in which ints, floats, `Vector2i`, `Color` and a typed `Dictionary[String, int]` keep their exact types and values. The metadata now records the payload's value count and nesting depth (`payload_values` 44, `payload_depth` 2), which the slot list compares with the limits. |
| [10-tests.png](10-tests.png) | The full test suite: 59 passed, 0 failed, exit code 0. The notes show the counts and seeds of the fuzzers (50,000 mutated files, 10,000 resealed payloads, 240 compressed streams, 300 damaged slot folders), the 6,776 single-bit flips, the 40 stopped writes and the 8 killed writer processes. The `WARNING: Exponent too high` comes from Godot's own JSON parser on a hand-made hostile number; it is expected (SECURITY.md). |
| [11-benchmark.png](11-benchmark.png) | The benchmark on five game-shaped payloads: encode and decode times of both forms, the size and speed of each compression mode, whole saves and loads through the store, and the slot listing. docs/BENCHMARKS.md explains the numbers. |
| [review-restored-from-backup.png](review-restored-from-backup.png) | Captured by the independent review at 17:04 on the fixed code (commit `e4bbb19`): the same state as 06, `lantern-cave` recovered from its backup. The record card names the quarantined file, `lantern-cave.rsav.20261225T160422.damaged`; the UTC time in that name is what the quarantine now orders by. Every other frame of that run (01 to 09) was opened and matched its caption of the time. |
| [review-tests.png](review-tests.png) | Captured by the independent review at 17:05 (16:05 UTC) on the fixed code: the full suite, **61 passed, 0 failed**, exit code 0, with the two new store tests (`test_quarantine_keeps_the_file_it_just_moved_there`, `test_saves_of_a_newer_version_are_passed_over_not_replaced`). Capture 10 is the builder's run of 0.1.0 (59 tests). |
| [wave3-tests.png](wave3-tests.png) | The full suite of 0.2.0 at commit `2657e14` (00:57 on 2026-12-26), rendered from `tests/last-run.txt`: **85 passed, 0 failed**, exit code 0. New since 0.1.1: the nine `limits` tests (each limit lowered below a real save), the ten `legacy` tests, the two `package` tests, the reserved-name and locked-file store tests and the demo's stamp test. |
| [wave3-export-tests.png](wave3-export-tests.png) | The same suite inside a Windows release export of `2657e14` (00:59), rendered from the run's log: **85 passed, 0 failed**. The killed-writer test killed the exported game's own writer process 8 times, and all 8 loads succeeded. |
| [wave3-legacy-import.png](wave3-legacy-import.png) | Example 05, run for real at 01:02: an old JSON save is imported into `slot-1`, the old file is unchanged, a second import gives `ALREADY_IMPORTED`, the slot loads, the ledger names the file and its SHA-256, and a file the game's decoder refuses gives `DECODE_FAILED` and writes nothing. |
| [wave3-guide-check.png](wave3-guide-check.png) | `tests/check_adoption_guide.sh`, run for real at 02:14 on 2026-12-26: the code blocks of docs/ADOPTION.md marked `guide-check` (the decoder, the import table and loop, `load_game` with the earlier limits) compiled into an empty project with the addon and the `RoninSave` autoload. Three old save files, one of them cut short: the first start imports two and refuses the cut one with the guide's own warning, the second start changes nothing, the old files keep their hashes, and a save over a lowered `max_values` loads through `load_game`. **11 passed, 0 failed**, exit code 0. |

## Commands

The demo captures (01 to 09) were made from the project folder with one command. It needs a window,
and it quits by itself after the last shot. Since 2026-12-26 a windowed run in the studio holds one of
its shared GPU slots (`tools/gpu-slot.sh`) for the length of the run; the 00:34 run took 9 s:

```sh
source "/e/MCHEIKH - WORKSPACE/ronin-apps/tools/env.sh"     # sets $GODOT_ISO and $RONIN_ROOT
cd "$RONIN_ROOT/godot-addons/ronin-save"
bash "$RONIN_ROOT/tools/mem-guard.sh" 3                       # waits for 3 GB of free memory (shared machine)
bash "$RONIN_ROOT/tools/gpu-slot.sh" bash "$GODOT_ISO" --path . --resolution 1600x900 -- --ronin-shots="E:/MCHEIKH - WORKSPACE/ronin-apps/godot-addons/ronin-save/docs/screenshots"
```

The terminal captures, run from the project folder:

```sh
# 10 (15:53)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/10-tests.png --cwd . \
  --title "Ronin Save - full test suite" --width 1500 --max-lines 95 \
  -- bash '"$GODOT_ISO"' --headless --path . -s res://tests/run_tests.gd
# 11 (15:10)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/11-benchmark.png --cwd . \
  --title "Ronin Save - benchmark" --width 1500 --max-lines 90 \
  -- bash '"$GODOT_ISO"' --headless --path . -s res://tests/bench.gd
```

The review captures, from the project folder at commit `e4bbb19`:

```sh
# review-restored-from-backup.png (17:04): the tour wrote its nine frames to a scratch folder, and
# frame 06 was copied here unchanged
bash "$RONIN_ROOT/tools/mem-guard.sh" 3
bash "$GODOT_ISO" --path . --resolution 1600x900 -- --ronin-shots="E:/MCHEIKH - WORKSPACE/ronin-apps/godot-addons/ronin-save/scratch/shots"
cp scratch/shots/06-restored-from-backup.png docs/screenshots/review-restored-from-backup.png
# review-tests.png (17:05)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/review-tests.png --cwd . \
  --title "Ronin Save - full test suite (review, after the fixes)" --width 1500 --max-lines 100 \
  -- bash '"$GODOT_ISO"' --headless --path . -s res://tests/run_tests.gd
```

The wave-3 captures (2026-12-26), from the project folder. The first two render a report that was
already written, so the picture's own time is when it was drawn (01:02); the run times are in the
captions:

```sh
# wave3-tests.png: tests/last-run.txt of the full run at 00:57 (commit 2657e14)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/wave3-tests.png --cwd . \
  --input tests/last-run.txt --exit-code 0 \
  --label 'bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd' \
  --title "Ronin Save 0.2.0 - full test suite" --width 1500 --max-lines 110
# wave3-export-tests.png: the log of the suite inside the release export (00:59); the export was made
# from a clean clone with tools/godot-export.sh and the committed export_presets.cfg
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/wave3-export-tests.png --cwd . \
  --input scratch/export/runs/suite.txt --exit-code 0 \
  --label 'GODOT=scratch/export/out/RoninSave.exe RONIN_GODOT_HOME=scratch/export/.godot-home bash "$GODOT_ISO" --headless -s res://tests/run_tests.gd' \
  --title "Ronin Save 0.2.0 - full test suite inside an exported release build" --width 1500 --max-lines 110
# wave3-legacy-import.png: example 05, run by termshot
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/wave3-legacy-import.png --cwd . \
  --title "Ronin Save 0.2.0 - importing a game's own save file" --width 1500 --max-lines 40 \
  -- bash '"$GODOT_ISO"' --headless --path . -s res://examples/05_legacy_import.gd
# wave3-guide-check.png: the check of the migration guide's code, run by termshot (it makes its own
# empty project in scratch/guide-check)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/wave3-guide-check.png --cwd . \
  --title "Ronin Save 0.2.0: the code of docs/ADOPTION.md compiled and run in an empty project" --width 1300 \
  -- bash tests/check_adoption_guide.sh
```

The `scratch/` folder was deleted afterwards; [../VERIFICATION.md](../VERIFICATION.md) ("Wave 3
improvements") records the export and its runs.

`$GODOT_ISO` is the studio's wrapper (`tools/godot-iso.sh`). It runs Godot 4.5.1 with its settings
and `user://` kept inside the project, in `.godot-home/`. Outside the studio, use your own Godot 4.5
binary in its place.

Capture 11 ran at 15:10. After it, the library changed only in doc comments (`limits.gd`, `codec.gd`
and `atomic_writer.gd`; no code), and `tests/bench.gd` did not change. The later changes were to the
demo (its folder became a variable for the input test), the test runner (it now waits for frames), the
tests and the examples. Capture 10 is the run of 15:53, on the same code as the release apart from
documentation and one line of example output. The later full runs, in fresh clones, are listed in
[../VERIFICATION.md](../VERIFICATION.md).
