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
6. **Import the existing saves once.** On the first start of the new version, for each old `.json` slot:
   * read it with the game's existing loader (keep that code for at least one release);
   * if it loads, call `save_slot(id, state, {"title": ..., "extra": ...})`;
   * leave the old file where it is.

   A player who goes back to the old version still has the old saves, and a file the old loader refuses
   is left alone. Schema version 1 of Ronin Save is the game's current format. Every later change to the
   format is a migration step with a dry run.
7. Call `RoninSave.new_run()` when a new game starts, so that autosave recovery stays within one
   playthrough. Connect `recovered` and `failed` to the game's notice UI.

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
