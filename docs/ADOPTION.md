# Adopting Ronin Save in the wave-1 RONIN games

This page covers the five wave-1 games of RONIN Labs. For each one it says what save code Ronin Save
would replace, what stays in the game, and how players' existing saves would move over.

**Status: a plan.** No game has adopted the library yet. The games belong to other projects, and this
project only read their code. The line counts and behaviour below come from the games' sources as they
were on 2026-12-25. The payload sizes and times are the synthetic, game-shaped payloads of
[BENCHMARKS.md](BENCHMARKS.md), not the games' own saves.

## What every game wrote by hand

Each game built its own versions of the same parts:

* a versioned JSON envelope (`"format"` and `"version"`);
* a way around Godot's JSON float rounding (`f:<hex>` strings, base64 shadows, `SimConst.exact`);
* base64 for packed arrays;
* a shape checker that runs before loading;
* a slot list that reads the start of each JSON file;
* a write path.

The write paths differ, and three of them can lose the only save:

| Game | How a save is written | What a crash or a damaged file can do |
|---|---|---|
| Agent Arena | `.tmp`, then remove the old file, then rename | A crash between the remove and the rename leaves only the `.tmp`, and the loader does not look at it. |
| Empires | `.tmp`, then rename onto the old file | Reports from reading the engine source say Godot's rename on Windows deletes the target first; a crash in between would then leave only the `.tmp`. |
| Factory | `FileAccess.open(path, WRITE)` on the slot itself | The old save is truncated before the new one is written. A crash mid-write loses the slot. |
| Genesis | `.tmp`, then rename onto the old file; a second sidecar file for the slot list | The same Windows rename window, and the two files can disagree. |
| Startup Wars | `FileAccess.open(path, WRITE)` on the slot itself; the game deletes the autosave when a run ends | A crash mid-write loses the slot. |

None of them keeps a backup, checks a checksum, or falls back to another file when a slot cannot be read.

## The common migration path

1. Copy `addons/ronin_save/` into the game and add the autoload:
   `RoninSave="*res://addons/ronin_save/save_manager.gd"`.
2. Configure a store in a new folder, so `.rsav` files never mix with the old `.json` files:
   `RoninSave.configure("user://ronin_save", 1, GAME_VERSION)`.
3. Keep the game's own `to_dict()` and its apply or `from_dict()` code. Remove the workarounds that the
   codec makes unnecessary:
   * store packed arrays as packed arrays, not base64;
   * store floats as floats, not `f:<hex>` strings or exact shadows;
   * store ints as ints, with no `int(float)` rounding on load.
4. Turn the shape checker into an `RSaveSchema`. Cross-reference checks (such as "every home index
   points at a settlement") become `check()` rules. A first step can wrap the existing checker in a
   single rule:

   ```gdscript
   RSaveSchema.dict({...}).allow_unknown_keys().check(func(d: Dictionary) -> String: return SaveCheck.problem(d))
   ```

5. Move the slot list's summary into `info["extra"]` (`{"year": 1312, "realm": "Aldmark"}`). Pass a
   thumbnail with `RoninSave.capture_thumbnail()`. The list then comes from `list_slots()`, which never
   parses a payload.
6. **Import the existing saves once**, with `RSaveStore.import_legacy` (0.2.0). Follow
   [Moving a game's own save files into Ronin Save](#moving-a-games-own-save-files-into-ronin-save)
   below, step by step. The old files are left where they are, so a player who goes back to the old
   version still has them, and a file the old loader refuses is left alone. Schema version 1 of Ronin
   Save is the game's current format. Every later change to the format is a migration step with a dry
   run.
7. Call `RoninSave.new_run()` when a new game starts, so that autosave recovery stays within one
   playthrough. Connect `recovered` and `failed` to the game's notice UI.

## Moving a game's own save files into Ronin Save

This is the procedure for every RONIN game that saves with its own code today. Do the steps in order
and do not skip one. Each step ends with a check; do not go on until it passes. When a step does not
fit the game, write down why in the game's `docs/DECISIONS.md` before doing anything else.
`examples/05_legacy_import.gd` in this repository runs the whole procedure on a small JSON save.

**What the importer does.** `RoninSave.store.import_legacy(slot_id, old_path, decode, info)` reads the
old file, runs the game's decoder on its bytes, saves the result into a Ronin Save slot, reads that
slot back and compares it with what was saved, and only then writes a line to a ledger
(`user://ronin_save/legacy_imports.json`). It never changes, moves or deletes the old file. A second
call for the same unchanged file returns `ALREADY_IMPORTED` and does nothing, so the game can call it
on every start.

### Step 1. Install Ronin Save 0.2.0 or later

1. Unzip `ronin-save-addon-0.2.0.zip` (from `builds/ronin-save/`) in the game's project folder. It
   creates `addons/ronin_save/`, with `LICENSE`, `THIRD_PARTY_NOTICES.md` and `README.md` inside: keep
   those three files.
2. Add the autoload to `project.godot`:

   ```ini
   [autoload]
   RoninSave="*res://addons/ronin_save/save_manager.gd"
   ```

3. Run `bash "$GODOT_ISO" --headless --path . --import`.

**Check:** the import exits 0 with no `SCRIPT ERROR`, and `print(RSaveStore.LIBRARY_VERSION)` in any
script prints `0.2.0` or later.

### Step 2. Configure the store before anything saves or loads

In the script that starts the game (the main scene's `_ready`, or the boot autoload), before the first
menu is shown:

<!-- guide-check: ready -->
```gdscript
RoninSave.configure("user://ronin_save", 1, GAME_VERSION)
```

* The folder must be new. Never point it at the folder of the old save files.
* Schema version 1 means "the game's save format as it is today".
* If the game sets a schema (`RSaveSchema`), set it here too, before step 4 runs.

**Check:** `RoninSave.store.root` is `user://ronin_save`, and it is not the old save folder.

### Step 3. Write the decoder

The decoder is a static function with this signature:

```gdscript
static func decode_legacy(bytes: PackedByteArray, path: String) -> Variant
```

It wraps the game's existing loader (the `load_from`, `from_json` or `load_file` named for each game
below) and returns one of two things:

* a `Dictionary`: the game state exactly as the new save code passes it to `RoninSave.save_slot`
  (normally the game's `to_dict()` after the old loader has applied the file);
* a `String` that says why the file cannot be used.

Rules for the decoder:

* It must not write, move or delete any file, and must not change the running game's state. Build the
  state in a fresh object.
* It must not print engine errors for a bad file. Use `RSaveCodec.utf8_to_string(bytes)` (null for
  bytes that are not UTF-8) and `JSON.new().parse(text)` (an error code). Do not use
  `get_string_from_utf8()` or `JSON.parse_string()`, which print errors on bad input.
* It undoes the old format's workarounds: `f:<hex>` strings back to floats, base64 back to packed
  arrays, `int(...)` on numbers that JSON turned into floats. The result holds only types that
  Ronin Save stores (API.md, "What can be saved"): no Objects, Resources or Nodes.
* If the old file is an older version of the game's format, upgrade it with the game's existing
  upgrade code inside the decoder, so the decoder always returns today's format.

<!-- guide-check: script -->
```gdscript
## Reads a save written by this game before Ronin Save. Returns the state, or why it cannot be used.
static func decode_legacy(bytes: PackedByteArray, path: String) -> Variant:
	var text: Variant = RSaveCodec.utf8_to_string(bytes)
	if text == null:
		return "%s is not UTF-8 text" % path.get_file()
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return "%s is not a JSON object" % path.get_file()
	var game := OldSaveIO.from_dict(json.data)   # the game's existing loader, unchanged
	if game == null:
		return "the old loader refused %s" % path.get_file()
	return game.to_dict()                         # what the game now passes to save_slot
```

**Check:** in a test, `decode_legacy` on a real old save returns a Dictionary, and
`RSaveDiff.equal(decode_legacy(bytes, path), <state from the old loader>.to_dict())` is true; on a few
random bytes it returns a String and prints nothing.

### Step 4. Import every old file at start

List the old files and the slot each one goes to. Manual slots keep their number (`slot_1.json` becomes
`slot-1`); the old autosave goes to `RSaveStore.AUTOSAVE_RING`, the first entry of the autosave ring,
which only works while the ring is empty, so this must run before the game writes its first autosave.

<!-- guide-check: script -->
```gdscript
const LEGACY := {
	"user://saves/slot_1.json": "slot-1",
	"user://saves/slot_2.json": "slot-2",
	"user://saves/slot_3.json": "slot-3",
	"user://saves/autosave.json": RSaveStore.AUTOSAVE_RING,
}

func import_legacy_saves() -> void:
	for old_path: String in LEGACY:
		if not FileAccess.file_exists(old_path):
			continue
		var info := {"title": old_path.get_file().get_basename()}
		var r := RoninSave.store.import_legacy(LEGACY[old_path], old_path, decode_legacy, info)
		match r.error:
			RSaveError.Code.OK, RSaveError.Code.ALREADY_IMPORTED:
				pass
			RSaveError.Code.SLOT_IN_USE:
				push_warning("legacy save %s not imported: %s" % [old_path, r.detail])
			_:
				push_warning("legacy save %s not imported: %s (%s)" % [old_path, r.error_name(), r.detail])
	RoninSave.slots_changed.emit()
```

Call `import_legacy_saves()` once, right after step 2 and before the first `list_slots()`. Fill `info`
with what the slot list should show: `"title"`, `"playtime_sec"` and `"extra"` (the summary the old
slot list showed) when the old file has them.

What each result means, and what the game does:

| Result | Meaning | What the game does |
|---|---|---|
| `OK` | Imported, read back and recorded. `r.slot_id` is the slot. | Nothing. The slot list shows it. |
| `ALREADY_IMPORTED` | This file, unchanged, was imported before (every start after the first). | Nothing. |
| `SLOT_IN_USE` | The slot already holds a Ronin Save save (the player saved in the new version, or the old file changed after its import). Nothing was written. | Nothing. Never delete the slot to make room. |
| `DECODE_FAILED` | The decoder returned a String (in `r.detail`) or no Dictionary. Nothing was written. | Log it. The old version of the game can still open the file. |
| `NOT_FOUND`, `IO_ERROR` | The file is gone or could not be read (it was tried again first). Nothing was written or recorded. | Nothing; the next start tries again. |
| `OVER_LIMITS` | The old file is larger than `store.limits.max_file_bytes`. It was not read. | Raise the limits (step 6) and import again. |
| `TOO_LARGE`, `TOO_DEEP`, `UNSUPPORTED_TYPE`, `SCHEMA_MISMATCH` | The decoder's Dictionary cannot be saved: over the limits, an unsupported type (the path is in `r.detail`), or not matching the schema. | A bug in the decoder or the schema: fix it. |
| `VERIFY_FAILED` or a damage code | The slot did not read back the same. The files just written were removed. | A bug: report it to Ronin Save with `r.detail`. |
| `INVALID_SLOT`, `INVALID_ARGUMENT`, `NEWER_SCHEMA` | A wrong slot id, decoder or `info["schema_version"]`. | A bug in the call: fix it. |

**Check:** start the game twice with a copy of a real old save folder in `user://`. The first start
imports every old file (`OK`); the second gives `ALREADY_IMPORTED` for each. The old files' SHA-256
(`FileAccess.get_sha256`) are the same before and after. `RoninSave.store.legacy_imports()` lists each
old path with its slot.

### Step 5. Leave the old files and the old loader alone

* Do not delete, move or rename the old save files in this release. A player who goes back to the old
  version still has them.
* Keep the old loader code (it is the decoder) for at least one release.
* Do not save new games in the old format any more.

**Check:** a search of the game for the old save folder finds only the `LEGACY` table and the decoder.

### Step 6. Set the limits from the largest real save

The default `RSaveLimits` cover saves up to 64 MiB, 1,000,000 values and depth 64. If the game's
largest real save is anywhere near one of these, raise that limit in step 2
(`RoninSave.store.limits.max_values = ...`). Never lower a limit below what real saves use: from 0.2.0
a save over a lowered limit is kept and reported as `OVER_LIMITS` rather than lost, but the player
cannot load it with the new limits.

When a later update must lower a limit, keep the earlier limits in the game and load every slot through
one function that handles `OVER_LIMITS` where the load is made. Do not do it in a `failed` handler:
`failed` also reports saves and copies, and for a copy `r.slot_id` is the destination slot.

<!-- guide-check: script -->
```gdscript
## The limits of game version 1.0, kept so that saves written under them still load.
static func limits_of_1_0() -> RSaveLimits:
	var l := RSaveLimits.new()
	l.max_values = 2_000_000
	return l


## Load a slot. A save over this version's limits is not damaged: it stays in its slot (OVER_LIMITS)
## and loads with the limits it was written under.
func load_game(slot_id: String) -> RSaveResult:
	var r := RoninSave.load_slot(slot_id)
	if r.error == RSaveError.Code.OVER_LIMITS:
		# r.over_limit names the limit ("max_values"...), r.meta has the save's title and playtime.
		# To ask the player first, ask here and return r if they say no.
		r = RoninSave.load_slot(slot_id, limits_of_1_0())
	return r
```

* `RoninSave.load_autosave(limits_of_1_0())` does the same for the autosave ring.
* The first load emits `failed` with `OVER_LIMITS`: a `failed` handler that shows notices can skip that
  code, which `load_game` handles.
* Until the game makes the loaded data fit the new limits, saving it again fails with `TOO_LARGE` or
  `TOO_DEEP` and writes nothing; the save on disk stays as it is.

**Check:** the game's largest test save loads with the limits the game sets.

### Step 7. Add these tests to the game

Copy one or more real old save files into the game's `tests/fixtures/legacy/` and write tests that:

1. import each fixture into a store in a test folder and get `OK`;
2. compare `r.data` with what the old loader gives for the same file (`RSaveDiff.equal`);
3. load the slot with `load_slot` and continue the game for a few ticks: the result matches the old
   loader's game (the game's own determinism or checksum test);
4. import the same file again and get `ALREADY_IMPORTED`;
5. check that the fixture's bytes did not change;
6. import a damaged copy (a few bytes cut off the end) into another slot and get `DECODE_FAILED`, with
   no file written for that slot.

**Check:** the game's whole test suite passes, and its `tests/last-run.txt` shows the new tests.

### Step 8. Record it

In the game's docs, write which old path goes to which slot, where the decoder is, the test results,
and the Ronin Save version (`RSaveStore.LIBRARY_VERSION`).

### Pitfalls

* **Every change to the schema needs a new `schema_version` and a migration step**, a tighter `check()`
  rule or range included. A save whose hashes match but whose data fails the schema of its own version
  counts as damaged (`SCHEMA_MISMATCH`): a load falls back to the backup or an autosave and, when one
  of them loads, moves the file to the quarantine, which keeps only the 8 newest.
* **Tests use their own folder:** `RSaveStore.new("user://test_<name>")` in the test, never
  `user://ronin_save`, where the player's saves are.
* **One copy of the addon in the project.** A second copy of `addons/ronin_save/` anywhere under the
  game's folder (an unzipped release in a scratch folder, an old copy) makes the import print
  `Class "RSaveManager" hides a global script class`, and the `RoninSave` autoload then fails to load.
  Unzip the release only at the top of the game's folder (step 1); put any other copy outside that
  folder, or put an empty file named `.gdignore` in the folder that holds the copy (Godot skips that
  folder and everything in it).
* **Saving runs on the calling thread:** a few milliseconds for a small save, about 100 to 150 ms for a
  world of several megabytes (docs/BENCHMARKS.md). Autosave on events or with `autosave_interval_sec`,
  not every frame.
* **`RoninSave.new_run()` is for a new game only.** A load adopts the run id of the save, so autosaves
  made after it stand in for that slot; a new run id after a load would cut them off.
* **`RoninSave.failed` reports saves, loads, copies and imports of JSON exports.** `import_legacy` emits
  no signal: step 4 emits `slots_changed` itself.

`tests/check_adoption_guide.sh` in this repository compiles the code blocks marked
`<!-- guide-check -->` above into the main scene of an empty project with the addon and the `RoninSave`
autoload, the way a game uses them, and runs them: three old files (one of them cut short), two
starts, the old files' hashes, and a load over a lowered limit through `load_game`.

## Ronin: Agent Arena

**Replaced.**

* `src/league/profile.gd` (172 lines): `save_to`, `load_from`, `slot_path`, `slot_info`, and the version
  check in `from_dict`.
* Part of `src/core/storage.gd` (57 lines): `parse_json` and the `read_int`/`read_float` helpers that
  guard values read from JSON.
* The files: the live profile `user://profile.json` and three slots `user://saves/slot_N.json`.

**Stays.** `Profile.to_dict()` and the rules for which defaults to apply. The robot scripts are text and
save as they are.

**Path.**

1. The live profile becomes the manual slot `profile`, written after each change. The three slots
   become `slot-1` to `slot-3`. A damaged profile then recovers from `profile.rsav.bak` instead of
   falling back to a fresh profile.
2. Clamped ints (`read_int(v, fallback, lo, hi)`) become `RSaveSchema.integer().between(lo, hi)`.
3. The career entries that the game drops when they are damaged can stay as game logic after the load.
4. The importer reads `profile.json` and `saves/slot_N.json` with `Profile.load_from`.

**Leave as is.** `src/league/replay_store.gd` (176 lines) writes replays as shareable JSON files and keeps
the newest 60. Replays are exports, not saves; `RSaveCodec.to_json` could make their floats exact if a
replay ever drifts.

**Size.** On the synthetic arena-shaped payload, Ronin Save writes a 3.0 KiB file (binary form,
Zstandard). Godot's `JSON.from_native` and `stringify` make 22.7 KiB of the same payload. Real
profiles found in the game's folders were 6 to 20 KB of JSON. A save takes 13.5 ms and a load 2.4 ms; most of
the save time is file-system work (see BENCHMARKS.md).

## Ronin: Empires

**Replaced** in `src/sim/save_io.gd` (557 lines):

* `_b64`, `_i32`, `_f32`, `_u8`: the base64 packing of 24 province arrays;
* `exact`/`unexact` and `EXACT_KEYS`: the `f:<hex>` floats;
* the separate zstd block for the yearly ownership snapshots (the container compresses the whole
  payload);
* `clean_slot` with `RESERVED_NAMES`, replaced by `RSaveSlotNames.from_title`;
* `save_to_file`, `load_from_file`, `list_saves` and `_peek`, which reads the first 4,096 bytes of each
  file with string searches.

**Stays.** The world is still rebuilt from the seed, and the `world_checksum` comparison stays. Keep it
in the game after `load_slot`, or as a `check()` rule. The `_check` shape checks become a schema, and
the realm and war records become `dict()` schemas.

**Path.**

1. Store `sim.owner`, `sim.pop` and the other arrays directly; they are already packed arrays.
2. Store the snapshots as a `PackedByteArray`. The container's Zstandard compresses the whole payload.
3. `Defs.SAVE_VERSION` 1 maps to schema version 1.
4. The importer calls `SaveIO.from_json` for each `user://saves/*.json` file.

**Size.** On the synthetic empires-shaped payload, Ronin Save writes a 240.8 KiB file. Godot's
`JSON.from_native` and `stringify` make 1,763 KiB of the same payload. A real Empires save that this
project measured was 1.25 MB. A save takes 105.4 ms and a load 127.8 ms.

## Ronin: Factory

**Replaced** in `scripts/sim/save_io.gd` (345 lines):

* `save_to`, which writes the slot in place;
* `load_from`;
* `slot_path`;
* `slot_summary`, which runs three regular expressions over the first 4,096 bytes;
* the `_ints` and `_copy_into` conversions back from JSON arrays.

**Stays.** `serialize` and `deserialize`: the terrain changes, building rows, runner items and cursors
that make a loaded factory continue exactly. The errors that `deserialize` collects become schema
problems.

**Path.**

1. The `_meta` block (seed, tick, charter, save time) moves to `info["extra"]` and the RSaveMeta times.
2. The `view` block can stay in the data.
3. Store the building columns as `PackedInt32Array`s.
4. The importer calls `SaveIO.load_from` on `user://saves/slot_N.json`.
5. `blueprint.gd` (its own versioned JSON for sharing) stays as it is.

**Size.** On the synthetic factory-shaped payload, Ronin Save writes a 135.9 KiB file. Godot's
`JSON.from_native` and `stringify` make 508.6 KiB of the same payload. No real Factory save was found
to measure. A save takes 64.2 ms and a load 85.5 ms.

## Ronin: Genesis

**Replaced.**

* `src/sim/save_io.gd` (78 lines): `_write_whole`, the `slot_N.json` slot files and the
  `slot_N.meta.json` sidecars (one `.rsav` holds the metadata, the thumbnail and the payload under one
  set of checksums), `slot_meta` and `latest_slot`. `list_slots(Sort.SAVED_NEWEST)[0]` replaces
  `latest_slot`.
* `SimConst.exact` (`src/sim/sim_const.gd`) for saved floats.
* The base64 layers of the grid.

**Stays at first.** `src/sim/save_check.gd` (387 lines). Its index checks (homes, civilisations,
languages, illnesses, settlements, herds, war targets, capitals, parents, disease origins) are exactly
what `check()` rules are for. Wrap `SaveCheck.problem` as one rule, then move the field and type checks
into `dict()` schemas over time. `Simulation.load_dict` stays.

**Path.**

1. Store the layers and people arrays as packed arrays. Genesis keeps its people as struct-of-arrays,
   which is the fastest case for the codec: a packed array is copied in bulk.
2. The 3,000-entry chronicle and the per-civilisation series are plain Arrays.
3. `Simulation.SAVE_VERSION` 1 maps to schema version 1.
4. The importer calls `SaveIO.load_from` on each `slot_N.json`.

**Size.** On the synthetic genesis-shaped payload (1,000,669 values), Ronin Save writes a 1,854 KiB file.
Godot's `JSON.from_native` and `stringify` make 8,971 KiB of the same payload. A real Genesis save
that this project measured was 5.0 MB of JSON. A save takes 127 ms and a load 141 ms.

## Ronin: Startup Wars

**Replaced** in `src/sim/save_codec.gd` (321 lines):

* the `exact` base64 shadow of every number, and `_collect_numbers` and `_restore_numbers`;
* the `migrate()` stub, replaced by `RSaveMigrations`;
* `save_file`, which writes in place;
* `load_file`;
* `describe`, which parses the whole file to fill the load screen.

**Stays.** `CompanySim.to_dict()`. `shape_problem` and `range_problem` become a schema, or `check()`
rules at first.

**Path.**

1. The slots `slot_1` to `slot_3` become manual slots.
2. The `autosave` slot becomes the store's autosave ring, which never overwrites a manual slot and keeps
   the last three. `main.gd` deletes the autosave when a run ends; with run ids this is no longer
   needed, because a new run's slots never recover from an old run's autosaves.
3. Company, week and cash move to `info["extra"]` for the load screen.
4. The importer calls `SaveCodec.load_file` on each old slot.

**Size.** On the synthetic startup-wars-shaped payload, Ronin Save writes a 14.4 KiB file. Godot's
`JSON.from_native` and `stringify` make 66.4 KiB of the same payload. A real save that this project
measured was 59 KB. A save takes 15.9 ms and a load 6.2 ms.

## Wave-2 games

The four wave-2 games were being built at the same time as this library, and each already has save code
of its own:

* Ronin: Beyond Earth: `src/sim/save_io.gd`;
* Ronin: Kingdoms: `scripts/sim/save_io.gd`;
* Ronin: The Last Samurai: `src/save/save_io.gd`;
* Ronin: Zero Day: `src/persist/file_io.gd`.

They are not analysed here. The common path above applies to them too.
