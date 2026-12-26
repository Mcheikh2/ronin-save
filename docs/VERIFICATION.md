# Verification

This page lists what was run to check Ronin Save 0.1.0, with each result, and what was not checked. All
of it ran on 2026-12-25 (times are local, UTC+1). The raw output of the last runs is committed:
[`tests/last-run.txt`](../tests/last-run.txt), [`tests/bench-last-run.txt`](../tests/bench-last-run.txt),
[`tests/bench-value-kinds-last-run.txt`](../tests/bench-value-kinds-last-run.txt) and
[`tests/worst-case-memory-last-run.txt`](../tests/worst-case-memory-last-run.txt).

> **Later:** this is the builder's record of 0.1.0. The independent review of the same day, its seven
> fixes and release 0.1.1 are recorded in [../VERIFICATION.md](../VERIFICATION.md). Since then,
> `tests/last-run.txt` holds a run of 0.1.1 (61 tests), not the 0.1.0 run described below.

## Machine and engine

| | |
|---|---|
| Machine | AMD Ryzen 9 7900X (12 cores, 24 logical), Windows 11 Pro 10.0.26300. Other agents were building their own projects on it at the same time, so times vary. |
| Engine | Godot 4.5.1-stable, official build (`v4.5.1.stable.official.f62fdbde1`), single precision: the editor binary `Godot_v4.5.1-stable_win64_console.exe` |
| How Godot ran | Always through the studio's wrapper, `bash "$GODOT_ISO" <args>` (`tools/godot-iso.sh`), which keeps Godot's settings and `user://` inside the project folder, in `.godot-home/`. Outside the studio, `godot <args>` does the same job. |

Every command below runs from the project folder.

## Summary

| Check | Command | Result |
|---|---|---|
| Import of a fresh clone (44ef89a) | `bash "$GODOT_ISO" --headless --path . --import` | exit 0, no engine errors or warnings, no new files for git |
| Full test suite | `bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd` | **59 passed, 0 failed**, exit 0 |
| The four examples | `bash "$GODOT_ISO" --headless --path . -s res://examples/0N_<name>.gd` | each exit 0, no engine messages |
| Demo, headless start | `bash "$GODOT_ISO" --headless --path . --quit-after 90` | exit 0, no engine messages |
| Demo, windowed capture tour | see [screenshots/README.md](screenshots/README.md) | 9 captures, each opened and checked |
| Benchmarks | `-s res://tests/bench.gd`, `-s res://tests/bench_value_kinds.gd` | [BENCHMARKS.md](BENCHMARKS.md) |
| Worst-case crafted files | `-s res://tests/worst_case_memory.gd` | [SECURITY.md](../SECURITY.md) |
| The addon zip in a bare project | see "The release zip" below | import and the four examples ran; output identical apart from times and run ids |

## The test suite

59 tests in 9 suites: `codec` 13, `container` 9, `atomic` 6, `schema` 3, `migration` 6, `store` 13,
`manager` 2, `demo` 3 and `fuzz` 4. The runner (`tests/run_tests.gd`) installs a `Logger` that records
every engine error, and a test fails if one appears that it did not declare. The exit code is the number
of failed tests.

### Full runs

| Time | Code | Result | Duration | Notes |
|---|---|---|---|---|
| 15:08 | before the input test was added | 58 passed, 0 failed | not recorded | |
| 15:28 | with the input test | 59 passed, 0 failed | 80.7 s | the slowest run; see "Run time" below |
| 15:43 | before the kill-test fix | 58 passed, **1 failed** | 43.3 s | the kill test; see "The one failure" below |
| 15:53:27 | the fix for that failure (committed as 723b1ad) | **59 passed, 0 failed** | 36.0 s | captured as [10-tests.png](screenshots/10-tests.png); this is the committed `tests/last-run.txt` |
| 15:56:46 | fresh clone of 723b1ad | 59 passed, 0 failed | 33.9 s | |
| 16:00:13 | fresh clone of 44ef89a | 59 passed, 0 failed | 40.5 s | the last commit that changed code, tests or examples |

What the 15:53 run reports (all in [10-tests.png](screenshots/10-tests.png)):

* all 6,776 single-bit flips of an 847-byte file caught: `HEADER_CORRUPT` 2,731, `PAYLOAD_CORRUPT`
  3,872, `TRUNCATED` 101, `NOT_A_SAVE` 64, `EXTRA_BYTES` 8;
* writes stopped at each of 8 stages from 5 starting states (40 in all), and 40 torn writes of 0 to 931
  bytes, all leaving a loadable save;
* a writing Godot process killed 8 times at random moments: 8 loads succeeded (6 from the slot file, 2
  from an unfinished write). The fresh clone at 16:00 got 7 and 1. The counts vary by design (D20);
* the binary decoder refused or decoded 17 hand-made hostile inputs, 10,821 truncations and 300 random
  payloads without an engine error. The JSON decoder refused 20 hand-made hostile documents and refused
  or decoded 300 mutated ones without an engine error; Godot's JSON parser printed its one expected
  warning, `Exponent too high` (SECURITY.md);
* a 400-step expedition saved at step 200 continued bit for bit like the uninterrupted run, in both
  forms.

### Fuzzers

| Fuzzer | Seed | Count | Outcome |
|---|---|---|---|
| mutated files | 20261225 | 50,000 | 0 crashes, 0 wrong successes; 581 loaded the original data because the mutation changed nothing that matters |
| resealed payload mutants (valid hashes) | 20261226 | 10,000 | 311 loaded, each one matching the schema; the rest refused (`DECODE_FAILED` 9,456, `MIGRATION_FAILED` 127, `SCHEMA_MISMATCH` 106) |
| compressed garbage with valid hashes | 20261227 | 240 | all refused; for the 120 Deflate and gzip streams Godot's own decoder prints an error, which the test declares (SECURITY.md) |
| slot folders with random deletions and damage | 20261228 | 300 | 135 loaded their own file, 68 recovered, 97 loaded nothing; none loaded wrong data |

The runs at 15:53 and 16:00 gave the same outcome counts for all four fuzzers.

### Runs of one suite

The runner takes `-- --only=<word>` and runs the tests whose suite or name contains the word.

* `-- --only=codec`: 13 passed, after the value-count fix below.
* `-- --only=demo`: 4 passed (the 3 demo tests and the schema test of the demo state).
* `-- --only=garbage`: 1 passed; its note shows the seed 20261227.
* `-- --only=killed_writer`: 1 passed, after the fix below.

### Do the tests catch faults?

* **The input test.** `test_keys_and_clicks_drive_the_room` sends real key and mouse events to the demo
  scene in the running tree. As a check, the demo's handler for the C key was replaced with `pass` and
  the double-click was turned off. The test then failed with 4 failures. Both changes were undone, and a
  search of the file confirmed it.
* **The value-count test.** `test_saving_and_loading_count_values_alike` checks that saving and loading,
  in both forms, count the same values against `RSaveLimits.max_values`. Its first run failed: the JSON
  decoder counted 170 values where the encoder had counted 168. It was counting each typed array twice,
  and not counting dictionary keys or the strings of a `PackedStringArray`. All three were fixed in
  `codec.gd` (DECISIONS D18).
* **The kill test** found the race described next.

### The one failure

At 15:43 the kill test failed once: a load returned `IO_ERROR` ("could not open victim.rsav"). A probe
script then ran 150 kill rounds the same way. 5 loads failed like that, each time with only the `.bak`
and the `.tmp` in the folder, and each of the 5 loaded correctly when retried 20 ms later. So the test
had loaded while the killed writer was still renaming the slot file to `.bak`. On Windows,
`OS.is_process_running()` turns false as soon as `OS.kill()` returns, but the process can still finish a
file operation after that.

The fix is in the test, not the library: the writer process holds a lock file open for its whole life,
and the test loads only once it can delete that file. With the wait, 150 probe rounds failed none; every
round had to wait, at most 35 ms. In the final runs the slowest writer released its files 10 ms after
the kill. The library already fails such a load with `IO_ERROR` and moves no file aside (DECISIONS D25,
ARCHITECTURE.md "Threads and processes").

### Run time

The full suite took between 33.9 and 80.7 seconds in the runs above. For the slow 15:28 run, the runner
had just changed to start on the first frame and await each test, so it was checked. The slowest test,
the slot-folder fuzzer, took 42 s with the new runner and 36 s with the old one in that busy period. Run
back to back afterwards, it took 23.5 s with the old runner and 20.5 s with the new one. The time
followed the machine's disk load, not the runner. In the 15:53 run it took 16.7 s.

## Examples

Each example prints what it does. Output of the fresh clone of 44ef89a at 16:00 (the times and the run
id change from run to run):

```text
01  save: ok=true, bytes_written=518, detail "518 bytes (binary payload, Zstandard)"
    identical to what was saved: true
    seed came back as 9007199254740993, speed as 3fd3333333333334
02  Migration 1 -> 3 of campaign.rsav: ok   (two steps, every removed and added field listed)
    newer file: ok=false, NEWER_SCHEMA
03  slot-1 is RECOVERABLE: PAYLOAD_CORRUPT (the payload does not match its SHA-256)
    load: ok=true, recovered from backup, data { "day": 4 }
    load: ok=true, recovered from autosave-0, data { "day": 6 }
04  signal saved, slots_changed, loaded, and failed for NOT_FOUND and INVALID_SLOT (a device name)
```

`examples/example_util.gd` is a helper, not an example.

## The demo

* **Headless start.** `--quit-after 90` exited 0 with no engine messages, in the working copy and in both
  fresh clones.
* **Windowed run.** At 15:34 the capture tour (`demo/capture_tour.gd`) drove the demo in a 1600 x 900
  window and saved captures 01 to 09. Each was opened and checked; none is blank or half drawn. The
  tour calls the same methods as the keys and buttons.
* **Input.** The test `test_keys_and_clicks_drive_the_room` sends key presses and mouse clicks through the
  viewport in a headless run: walking, a new run, new slot, save, autosave, continue, the arrow keys and
  Page Up and Down, the dry run, a migrated load, the file record, the JSON export, copy, delete,
  damage with X and recovery from the backup by a double-click, damage with Shift+X and recovery from
  the autosave, and reset.

## Benchmarks and worst cases

| Script | Time | Output |
|---|---|---|
| `tests/bench.gd` | 15:10:14, 46.4 s | `tests/bench-last-run.txt`, capture [11-benchmark.png](screenshots/11-benchmark.png) |
| `tests/bench_value_kinds.gd` | 15:11:31 | `tests/bench-value-kinds-last-run.txt` |
| `tests/worst_case_memory.gd` | 15:12:05 | `tests/worst-case-memory-last-run.txt` |

After these runs the library changed only in doc comments (`limits.gd`, `codec.gd` and
`atomic_writer.gd`). Each script had also run about an hour earlier, on code that differed only in how
values are counted: the sizes were identical and the times moved by up to about 36% (BENCHMARKS.md). The
worst-case memory peaks were the same in both runs and the times differed (SECURITY.md).

One figure comes from a script that was not kept: under the first default limits (64 MiB payload,
4,000,000 values), a payload of 4 million empty Dictionaries made one decode allocate 616 MB and take
12.5 s. It led to the current limits (DECISIONS D18).

## Engine facts found by probes

Short probe scripts checked these Godot 4.5.1 behaviours on this machine. The scripts were throwaway and
are not kept; the behaviours are handled in the code or covered by tests, as noted.

| Behaviour | Where it matters |
|---|---|
| A signaling NaN inside a vector, transform or Color comes back quiet with the same payload (`0x7f800001` became `0x7fc00001`, in both forms); float scalars and packed float arrays keep every bit | documented in codec.gd, API.md, README and D24 |
| In a `-s` script, autoloads exist in `_initialize` but the root is not yet in the tree, so `push_input` fails there | the runner starts on the first frame (D19) |
| `OS.is_process_running(pid)` is false right after `OS.kill(pid)`, but the process can hold its files for up to about 35 ms more | the kill test waits (D25) |
| `DirAccess.remove_absolute` on a file that another process holds open fails, without an engine error | the kill test's lock file relies on it |
| The JSON facts in the README (14,473 of about 20,000 doubles changed by `JSON.stringify` with full precision; 3,742 of 5,000 by `JSON.from_native`) | from the research probes in `research/ronin-save.md` in the RONIN workspace |
| `-0.0` and subnormal literals, Deflate and gzip messages, the JSON exponent warning, Windows device names | listed in DECISIONS D24 |

## Fresh clones

To check that the repository works without anything from the working folder, it was cloned with
`git clone` into a git-ignored folder and checked there.

* **723b1ad.** Import exit 0, tests 59 of 59 (33.9 s), the four examples exit 0, the demo's headless
  start exit 0. Two things were found:
  * the first import created `.import` files for the eleven PNGs in `docs/screenshots/`, which git saw
    as new files. `docs/.gdignore` now keeps Godot out of `docs/`;
  * example 1 printed the byte count twice. It now prints `bytes_written` and `detail` by name.
  Both were fixed in 44ef89a.
* **44ef89a.** Import exit 0 in 6 s with no engine messages, and `git status` showed no new files
  afterwards. Tests 59 of 59 (40.5 s). The four examples exit 0, and the demo's headless start exit 0.

The commits after 44ef89a change documentation and the manifest only; in the library that is one doc
comment, in `atomic_writer.gd`. The final commit was checked again the same way before the release
(`builds/ronin-save/BUILD.txt`).

## The release zip

From a clean clone of 44ef89a, the addon zip was built with `git archive` (the exact commands are in
`builds/ronin-save/BUILD.txt` in the RONIN workspace). It was unzipped into an empty Godot project whose
`project.godot` registers the `RoninSave` autoload, as the README's install steps say. With the four
examples copied in, `--import` exited 0 with no engine messages, and each example exited 0. Their output
was identical to the repository's, apart from times and the random run id. The final zips were built
the same way from the final commit; `BUILD.txt` records that commit, the checks and the SHA-256 sums.

## Adoption notes

[ADOPTION.md](ADOPTION.md) cites eight save files of the wave-1 games with their line counts. Shortly
after 16:00 the counts were checked again against these commits, and all eight matched:

| Game | Commit |
|---|---|
| ronin-agent-arena | fd164ac518480497cd9e426305eacfc1cd2fef85 |
| ronin-empires | 5e4c85b4ffae3c9326fec420aad659aaf7a577f7 |
| ronin-factory | 6236e73cee82178e5580ede08942b105cc73ffb2 |
| ronin-genesis | ae25e95bdbeadadfdbc51178cc97c143324106a1 |
| ronin-startup-wars | 7c190edfdb2bc216b86116a67ddb3361a856dfde |

Only the line counts were checked again, not the behaviour described.

## Not verified

* **Other systems.** Linux, macOS, Android, iOS and the web were not run. The writer's file operations
  (rename, remove, read-back) ran on Windows only.
* **Exported games.** Export templates are not installed on this machine, so no exported build was made,
  and the benchmarks ran on the editor binary only. *Later (2026-12-26, 0.2.0): the full suite, the
  examples, the demo and the benchmarks ran inside a Windows release export; see
  [../VERIFICATION.md](../VERIFICATION.md), "Wave 3 improvements", and BENCHMARKS.md.*
* **Other engines.** Godot versions other than 4.5.1, double-precision builds, and C# were not tried.
* **Threads.** Nothing was run from worker threads.
* **Power loss.** GDScript cannot call `fsync`; a power cut was not simulated.
* **A full disk.** A failed write was simulated with the fault hooks (`RSaveFaults`), not with a real
  full disk.
* **CI.** `.github/workflows/ci.yml` was written but has never run.
* **A person at the keyboard.** The windowed demo was driven by the capture tour and the keys by the
  input test; nobody played it by hand.
* **`RSaveManager.capture_thumbnail()` with a real window.** The test only checks that it returns null
  headless; the demo draws its thumbnails from the game state.
* **`RSaveStore.Sort.CREATED_NEWEST`.** The other five sort orders are tested.
* **Use in a real game.** No game has adopted the library yet (ADOPTION.md is a plan).
* **Slower machines.** Every time on these pages comes from one Ryzen 9 7900X.
