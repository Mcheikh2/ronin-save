# Ronin Save

Versioned saves for Godot 4.5, in typed GDScript: an exact file format, schema migrations, atomic writes,
checksums, and recovery when a file is damaged.

![The archive room demo: a shelf of eight saves with thumbnails, a damaged save stamped in red, and the record card of the selected save](docs/screenshots/01-shelf-and-details.png)

*The demo project, the "archive room". The shelf holds five manual slots and the three-entry autosave
ring. `first-expedition` was written by version 1 of the game, `beta-test` by a newer game, and
`lantern-cave` has one byte of its payload flipped on purpose. This is a real capture from Godot 4.5.1;
every picture in this README is listed with the command that made it in
[docs/screenshots/README.md](docs/screenshots/README.md).*

Ronin Save is a set of small classes in `addons/ronin_save/`. It has no native code, no editor plugin and
no dependencies besides Godot. Version 0.2.0 has been tested on Windows 11 with Godot 4.5.1 only.

| You need | Ronin Save gives you | Class |
|---|---|---|
| Save slots | Named manual slots and a rotating autosave ring that never overwrites a manual slot. Each file records its title, playtime, created and saved times, game and schema versions, the playthrough's run id, a small summary of your own and an optional PNG thumbnail. Slots can be listed, sorted, copied and deleted. | `RSaveStore` |
| Data that comes back exactly as it was | An explicit typed encoding, in a compact binary form and a readable JSON form. Ints stay ints (beyond 2^53 too), floats keep their bits, and StringName, NodePath, vectors, transforms, colors, typed arrays and dictionaries and the packed arrays keep their types. Objects, Callables and RIDs are refused with the path of the value. | `RSaveCodec` |
| Saves that survive a crash | A write path that never replaces the only good copy: a temporary file, written, flushed, read back and compared, then renamed. The previous good file becomes the `.bak`. | `RSaveAtomicWriter` |
| To know when a file is damaged | A 104-byte header with two SHA-256 hashes and exact lengths, so a cut, an appended byte or any flipped bit is caught before decoding. | `RSaveContainer` |
| A game that still starts when a save is damaged | Recovery in a fixed order: an unfinished write, then the slot's backup, then the newest valid autosave of the same playthrough. Damaged files are moved aside, and every load returns a result with a message for the player. | `RSaveStore.load_slot`, `RSaveResult` |
| Old saves that load in a new version | Migrations from version N to N+1, a dry run that lists every change without writing, and refusal of files from a newer game. A save over limits that an update lowered is kept and reported (`OVER_LIMITS`), never treated as damaged. | `RSaveMigrations`, `RSaveMigrationReport` |
| To move players' existing saves over | A one-time importer: your old loader decodes each old file, the result is saved into a slot, read back and compared, and recorded in a ledger; the old file is never touched. | `RSaveStore.import_legacy` |
| Wrong data caught early | A declared shape of the save data, checked on every load and save, with the path of each problem. | `RSaveSchema` |
| One place to call from the game | An autoload with signals (`saved`, `loaded`, `recovered`, `failed`, ...), playtime counting and viewport thumbnails. | `RSaveManager` |

## Why it exists

The studio's first five games each wrote their own save code, and the reviews found broken saves in four
of them: in-place writes that could destroy the only save, damaged files that half-loaded, values that
came back with the wrong type, an unreadable autosave overwritten without a word, and saves that did not
continue the game identically. [docs/ADOPTION.md](docs/ADOPTION.md) lists that code, game by game.

Godot gives you the parts but not a safe whole:

* Godot's JSON does not round-trip. `JSON.parse_string` returns every int as a float, so 2^53 + 1 comes
  back as 9007199254740992.0, and floats change too: in probes on Godot 4.5.1, 14,473 of about 20,000
  random-bit doubles came back different through `JSON.stringify` with full precision, and 3,742 of
  5,000 through `JSON.from_native`.
* `str_to_var`, and `bytes_to_var` with objects allowed, can create objects, and a resource file can
  carry a script. A save from a stranger should never run code. Ronin Save calls neither and never loads
  resources.
* Renaming onto an existing file is not atomic on Windows: reports from reading the engine source say
  the target is deleted first, so a crash at that moment would leave no save. Ronin Save never renames
  onto an existing file.

Several save addons exist; [docs/DECISIONS.md](docs/DECISIONS.md) lists the ones compared. Ronin Save sets
out to prove its claims with tests: exact round trips of every type, every single-bit flip detected, a
write stopped at every stage, a writer process killed at random moments, and fuzzers with recorded seeds
and counts. The addon pages reviewed for the comparison do not describe tests of that kind.

**Who it is for:** Godot 4.5 developers who need saves that survive crashes, damaged files and game
updates, and who want to see the tests that say so.

**Who it is not for:** games that want to save Objects, Nodes or Resources directly (write the plain data
they hold), games that need encryption or protection against a player who edits saves on purpose (a hash
catches damage, not a determined player), and C# projects (C# was not tried).

## Screenshots

| | |
|---|---|
| ![Migration report: schema v1 to v3, every change listed, nothing written](docs/screenshots/03-migration-report.png) | ![Lantern cave restored from its backup, with the green RESTORED stamp](docs/screenshots/06-restored-from-backup.png) |
| **03** A dry run of a version 1 save: two migration steps and 17 changes, checked against the v3 schema; nothing is written. | **06** The damaged `lantern-cave` loaded: its file fails the payload hash, the backup passes, the damaged file is moved to `quarantine/` and the backup is copied back. |
| ![Chapter 2 recovered from the newest autosave of the same run](docs/screenshots/07-restored-from-autosave.png) | ![A save from a newer game refused and left untouched](docs/screenshots/08-newer-version-refused.png) |
| **07** With no backup, the newest autosave of the same playthrough stands in, and the game saves it back under the slot's name. | **08** A save written by a newer game is refused with `NEWER_SCHEMA` and left exactly as it was. |
| ![The JSON export of chapter 1](docs/screenshots/09-json-export.png) | ![The file record: the header in hex and every field decoded](docs/screenshots/02-file-record.png) |
| **09** The JSON form: readable, and exact. Typed values are tagged, floats that plain JSON would change carry their bits. | **02** The file record: the 104-byte header in hex, each field decoded, both hashes checked. |
| ![The full test suite of 0.2.0: 85 passed, 0 failed](docs/screenshots/wave3-tests.png) | ![The benchmark on five game-shaped payloads](docs/screenshots/11-benchmark.png) |
| **Tests** The suite of 0.2.0: 85 passed, 0 failed, with the fuzz counts and seeds. The same suite inside a release export: [wave3-export-tests.png](docs/screenshots/wave3-export-tests.png). | **11** The benchmark (docs/BENCHMARKS.md). |
| ![Example 05 importing a game's own save file](docs/screenshots/wave3-legacy-import.png) | |
| **Import** Example 05 moves an old JSON save into a slot: imported once, the old file unchanged, a second call does nothing, a file the decoder refuses writes nothing. | |

## Install

1. Copy `addons/ronin_save/` into your project, keeping the folder name. Godot 4.5 is the only
   requirement.
2. Register the autoload. In **Project > Project Settings > Globals > Autoload**, add
   `res://addons/ronin_save/save_manager.gd` with the name `RoninSave`, or add this to `project.godot`:

   ```ini
   [autoload]
   RoninSave="*res://addons/ronin_save/save_manager.gd"
   ```

3. Open the project in the editor once, or run `godot --headless --path . --import`, so that Godot
   registers the `RSave*` class names. There is no plugin to enable: the addon has no `plugin.cfg`.

The release zip `ronin-save-addon-0.2.0.zip` (built into the studio's `builds/ronin-save/` folder) holds
only `addons/ronin_save/`. The folder carries its own `LICENSE`, `THIRD_PARTY_NOTICES.md` and
`README.md`, so a game that copies only that folder keeps them. Unzip it in your project's folder for
step 1. A game that saved with its own code before follows the step-by-step guide in
[docs/ADOPTION.md](docs/ADOPTION.md#moving-a-games-own-save-files-into-ronin-save).

## Use

A sketch of the calls a game makes; the runnable versions are in [`examples/`](examples).

```gdscript
# Once, when the game starts: where the saves live, the schema version this game writes, and how
# older versions are migrated (see examples/02_migrations.gd).
RoninSave.configure("user://saves", 3, "1.4.0", migrations, schema)
RoninSave.failed.connect(func(r: RSaveResult) -> void: show_message(r.message))
RoninSave.recovered.connect(func(r: RSaveResult) -> void: show_message(r.message))

# A new playthrough, a manual save with a title and thumbnail, an autosave.
RoninSave.new_run()
RoninSave.save_slot("slot-1", game_state, {"title": "Harbour, day 3", "thumbnail": RoninSave.capture_thumbnail()})
RoninSave.autosave(game_state)

# Loading always returns a result; it never throws and never half-loads.
var r := RoninSave.load_slot("slot-1")
if r.ok:
	game_state = r.data           # migrated and schema-checked; r.recovered_from says if a backup was used
else:
	show_message(r.message)       # for the player; r.error and r.detail are for you

# Once, on the first start after moving to Ronin Save: bring a save file the game wrote with its own
# code over (examples/05_legacy_import.gd). Later starts get ALREADY_IMPORTED.
RoninSave.store.import_legacy("slot-1", "user://savegame.json", decode_old_save)

# A slot list for a load menu, newest first, without decoding any payload.
for info in RoninSave.list_slots(RSaveStore.Sort.SAVED_NEWEST):
	print(info.title(), "  ", info.status_name(), "  ", info.meta.playtime_text() if info.meta else "")
```

The five examples cover saving and loading with metadata, migrations and dry runs, recovery from a
damaged file, the autoload's signals, and importing a save file the game wrote before it used Ronin
Save. Each runs headless, after one import:

```sh
godot --headless --path . --import
godot --headless --path . -s res://examples/01_save_and_load.gd
```

## Configuration

Every setting lives on the store (`RoninSave.store`). The defaults are meant to be kept:

| Setting | Default | |
|---|---|---|
| `encoding` | `BINARY` | `JSON` writes the readable form instead. Both are exact. |
| `compression` | `ZSTD` | Chosen by measurement on five game-shaped payloads ([docs/BENCHMARKS.md](docs/BENCHMARKS.md)). |
| `autosave_count` | 3 | Files in the autosave ring. |
| `schema_version`, `migrations`, `schema` | 1, empty, none | The version this game writes, the steps from older versions, the shape of the data. |
| `validate_on_save` | true | Refuse to write data that breaks the schema, so a bad save never replaces a good one. |
| `recover_from_other_runs` | false | Allow recovery from another playthrough's autosave. |
| `keep_quarantined` | 8 | Damaged files kept in `quarantine/`. Only files proven damaged go there. |
| `limits` | 64 MiB file, 32 MiB payload, 1,000,000 values, 64 levels | What a load may read and allocate; a save refuses data over the same limits. A file over them gives `OVER_LIMITS` and stays where it is; `load_slot(id, other_limits)` loads it. |
| `read_retries`, `read_retry_delay_msec` | 3, 100 ms | A file that cannot be opened (held by a virus scanner, say) is tried again before a load falls back to an older one. |

[docs/API.md](docs/API.md) describes every class, method and signal.

## The demo

The project folder is the demo. Open it in Godot 4.5 and press F5, or run `godot --path .`. It is an
expedition game with an archive of saves, and every figure on screen is read back from the real files.

| Key | | Key | |
|---|---|---|---|
| W | Walk 10 steps | Enter, or a double-click | Load the selected save |
| R | New expedition (new run) | M | Dry run: what migrating would change |
| N | Save to a new slot | I | The file record (header, hashes, metadata) |
| S | Save over the selected slot | J | Export as JSON |
| A | Autosave | C | Copy |
| L | Continue from the newest autosave | X, Shift+X | Damage the file (and its backup) on purpose |
| arrows, PgUp, PgDn, a click | Select a save | Delete | Delete |
| Esc | Back to the details | Z | Reset the demo archive |

The sample saves are demo data, written by `demo/seed_archive.gd` into `user://ronin_save_demo`. The
font is IBM Plex Mono (OFL), bundled in `demo/fonts/`.

## Tests

```sh
godot --headless --path . --import
godot --headless --path . -s res://tests/run_tests.gd
```

The exit code is the number of failed tests, and the report goes to `tests/last-run.txt`. The last full
run, on 2026-12-26 with Godot 4.5.1 on Windows 11, for 0.2.0: **85 passed, 0 failed**. The same 85
tests also pass inside a Windows release export of the project (below). Among them:

* every type round-trips exactly in both forms, including 2,000 random float bit patterns, NaN payloads,
  -0.0 and subnormals;
* all 6,776 single-bit flips of an 847-byte file are caught, and every cut and extension;
* a write stopped at each of its 8 stages, from 5 starting states, always leaves a loadable save;
  40 torn writes never replace the save; a writer process killed 8 times at random moments always
  leaves a loadable save;
* fuzzers, each with a fixed seed: 50,000 mutated files (seed 20261225) with 0 crashes and 0 wrong
  successes; 10,000 payloads mutated and resealed with valid hashes (seed 20261226); 240 compressed
  streams of garbage (seed 20261227); 300 slot folders with random damage and deletions
  (seed 20261228), none of which loaded wrong data;
* every limit lowered below a real save, including a file written by 0.1.0: the save keeps its slot
  through load, list, copy, export and pruning, and loads with the earlier limits;
* legacy imports: once only, never over a slot in use, the old file unchanged, refused data never
  written, a ledger that survives damage;
* any engine error that a test does not expect fails it (a Godot 4.5 `Logger` catches them);
* the demo's keys and clicks, sent as input events to the running scene.

To run them inside an exported game, export with the committed preset and start the export through
`tools/godot-iso.sh` (in the RONIN workspace):

```sh
bash "$RONIN_ROOT/tools/godot-export.sh" <a clean clone> "Windows Desktop" <out>/RoninSave.exe release
GODOT=<out>/RoninSave.exe RONIN_GODOT_HOME=<scratch>/.godot-home bash "$GODOT_ISO" --headless -s res://tests/run_tests.gd
```

The code of the migration guide for games ([docs/ADOPTION.md](docs/ADOPTION.md)) has a check of its own:
`bash tests/check_adoption_guide.sh` compiles the guide's marked code blocks into an empty project with
the addon and runs them (11 checks; it uses `$GODOT`, or `godot` on the PATH).

[docs/VERIFICATION.md](docs/VERIFICATION.md) lists every command that was run and its result.
[VERIFICATION.md](VERIFICATION.md) is the independent review: what it reproduced, the seven defects it
found and fixed, and what is still open; its last section records 0.2.0.

## Performance

From `tests/bench.gd` on a Ryzen 9 7900X with the Godot 4.5.1 editor binary, which keeps Godot's debug
features on (median of 7 runs; binary form with Zstandard; full tables and method in
[docs/BENCHMARKS.md](docs/BENCHMARKS.md)). In two runs inside a Windows release export, every load was
11 to 38% faster and the two largest payloads saved 9 to 34% faster (same page). The payloads are
synthetic, shaped like the saves of the studio's games:

| Payload | File | `save_slot` | `load_slot` |
|---|---|---|---|
| Genesis-like world | 1,854.4 KiB | 127 ms | 141 ms |
| Empires-like campaign | 240.8 KiB | 105 ms | 128 ms |
| Factory-like base | 135.9 KiB | 64 ms | 85 ms |
| Startup-Wars-like company | 14.4 KiB | 16 ms | 6 ms |
| Arena-like player profile | 3.0 KiB | 14 ms | 2 ms |

Everything runs on the calling thread. Large numeric data should go in packed arrays, which are copied in
bulk; plain Arrays and Dictionaries cost roughly 0.5 to 3 microseconds per element.

## Platforms and requirements

* **Godot 4.5**, standard (single-precision) build. Tested with 4.5.1 (official) only.
* **Windows 11:** tested. **Linux, macOS, Android, iOS and the web:** not tested. The library is plain
  GDScript and uses only Godot's file API, but the rename and file-system behaviour it relies on was
  checked on Windows only.
* **Exported games:** tested on Windows. The full suite (85 tests, including a writer process killed 8
  times), the five examples and the demo (headless) ran inside a release export made with Godot's
  official 4.5.1 template and the committed `export_presets.cfg`. No debug export, and no export for
  another platform, was made.

## Limitations

* **Crash-safe, not power-loss-safe.** GDScript cannot call `fsync`. The write order survives a crash or
  a killed process; after a power cut the operating system may not have written the newest file.
* **No encryption, no signing.** The hashes detect damage and casual edits, not a determined player.
* **Main thread only.** Nothing has been tested from worker threads.
* **The JSON form is slow to write floats** in plain Arrays, about 8 to 13 microseconds each. The binary
  form, the default, has no such cost.
* **Strings cannot hold NUL or a lone surrogate**, because a Godot `String` cannot. Such text is refused.
* **A signaling NaN inside a vector, transform or Color comes back quiet**, with the same payload:
  GDScript reads those components as 64-bit floats. Float scalars and packed float arrays keep every bit.
* **Three engine messages on hand-made input.** Godot's JSON parser prints a warning for a number with
  an exponent beyond +/-511, its Deflate and gzip decoders print an error for a broken stream, and its
  PNG decoder prints errors when the game decodes a thumbnail whose image data is broken. All need a
  crafted file; the load or decode still fails cleanly. See [SECURITY.md](SECURITY.md).
* **Limits:** a crafted file within the default limits can make one load use about 256 MB of memory
  (Godot's own count; Windows saw about 240 MB more private bytes) and a few seconds. Lower
  `store.limits` for small devices or saves from strangers, best before release: since 0.2.0 a save
  already over a lowered limit is kept and reported as `OVER_LIMITS`, but it loads only with the
  earlier limits (SECURITY.md). Files written before 0.2.0 record no value count, so the slot list
  shows them as OK until a load finds them over `max_values` or `max_depth`.
* **The quarantine keeps 8 files.** Damaged files are moved aside, not deleted at once, but the oldest
  go when more than `keep_quarantined` have been moved there.
* **CI has never run.** `.github/workflows/ci.yml` is written for Linux but was not run.

## Documentation

* [docs/API.md](docs/API.md): every class, method and signal
* [ARCHITECTURE.md](ARCHITECTURE.md): the file layout, the write path, the recovery chain, migrations
* [docs/ADOPTION.md](docs/ADOPTION.md): what Ronin Save would replace in each of the studio's games, and how
* [docs/BENCHMARKS.md](docs/BENCHMARKS.md): sizes and times, and why Zstandard is the default
* [docs/DECISIONS.md](docs/DECISIONS.md): the design decisions, the alternatives and the prior art
* [docs/VERIFICATION.md](docs/VERIFICATION.md): what was run to check all of the above
* [VERIFICATION.md](VERIFICATION.md): the independent review (wave 2) and its fixes
* [SECURITY.md](SECURITY.md): the threat model, the limits and how to report a problem
* [CHANGELOG.md](CHANGELOG.md) and [ROADMAP.md](ROADMAP.md)

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Run the test suite before
sending a change, and add a test for any bug you fix. Everyone taking part follows the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Licence

MIT, see [LICENSE](LICENSE); `addons/ronin_save/` carries a copy, with its own notices. The demo's font, IBM Plex Mono, is under the SIL Open Font License 1.1; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
