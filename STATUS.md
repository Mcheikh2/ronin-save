# Ronin Save (T07) - status

Updated 2026-12-26 by the wave-3 hygiene agent. Status: **usable**. Version **0.2.0**, tested on
Windows 11 with Godot 4.5.1, in the editor binary and inside a Windows release export. The independent
review gave 0.1.1 the verdict **verified-with-issues**; 0.2.0 fixes its medium issue and three of its
low ones (VERIFICATION.md, "Wave 3 improvements").

## Where it stands

* The library in `addons/ronin_save/` is complete for 0.2.0: slots and the autosave ring, the typed
  codec in a binary and a JSON form, the `.rsav` container with two SHA-256 hashes, Zstandard by
  measurement, atomic writes, recovery, migrations with dry runs, schemas, limits, the `RoninSave`
  autoload with signals, and now an importer for a game's own save files.
* A save over a limit that a game update lowered is now `OVER_LIMITS`, not damage: it keeps its slot,
  is never quarantined or pruned, the slot list shows it, and `load_slot(id, with_limits)` loads it with
  the earlier limits. A briefly locked save is read again instead of falling back to its backup; every
  Windows reserved name is refused; the demo's stamps no longer hide the shelf labels. Each fix has a
  test that failed on 0.1.1.
* For the ten RONIN games: `RSaveStore.import_legacy` moves a save file the game wrote with its own
  code into a slot, through the game's own decoder, once, read back and compared before it is recorded,
  and never changes the old file. docs/ADOPTION.md has the step-by-step guide ("Moving a game's own save
  files into Ronin Save", with a list of pitfalls); `examples/05_legacy_import.gd` shows it.
  `tests/check_adoption_guide.sh` compiles the guide's code into an empty project with the addon and
  runs it (11 checks pass); three deliberately broken copies of the guide each make it fail.
* `addons/ronin_save/` carries LICENSE, THIRD_PARTY_NOTICES.md and README.md, so a game that copies
  only that folder keeps them.
* The public API is compatible with 0.1.x (additions only). The file format did not change, and 0.1.1
  reads the files 0.2.0 writes (checked).
* Tests: **85 passed, 0 failed** (`tests/last-run.txt`, 2026-12-26 02:12), the guide check 11 of 11,
  and (at 00:59, on `2657e14`) the same 85 inside a
  Windows release export (made with the committed `export_presets.cfg`), where the five examples and the
  demo also ran.
* Benchmarks: docs/BENCHMARKS.md, now with two runs inside the release export (every load 11 to 38%
  faster than in the editor binary). The worst cases of crafted files are in SECURITY.md.
* Screenshots: 01 to 09 recaptured for 0.2.0, and three new terminal captures (`wave3-*`), all in
  `docs/screenshots/`.
* Release: `builds/ronin-save/` in the RONIN workspace holds the 0.2.0 addon zip and source zip, built
  with `git archive` from the final commit, with `BUILD.txt` (commit, commands, checks) and
  `SHA256SUMS.txt`. The addon zip was installed into an empty project and the five examples ran there.

## Open issues (all low)

* Files written before 0.2.0 record no value count or depth, so the slot list shows them as OK when
  only `max_values` or `max_depth` was lowered below them; a load then gives `OVER_LIMITS` and keeps
  them.
* An intact save that no longer passes the game's schema at the same schema version still counts as
  damage (`SCHEMA_MISMATCH`); only a game that changes its schema without raising `schema_version`
  meets it. Left to the maintainers.
* `list_slots` costs some tens of microseconds more per entry (two more metadata keys).
* A crafted thumbnail can make Godot's PNG decoder print errors; duplicate keys in hand-edited JSON are
  accepted.

## Not verified

Linux, macOS, Android, iOS and the web; a debug export; other Godot versions, double precision and C#;
worker threads; power loss; the CI workflow (written, never run: it needs a remote, which is the user's
decision); use in a real game; the demo played by a person.

## Next steps

1. The RONIN games move to Ronin Save with `import_legacy`, following docs/ADOPTION.md.
2. Run the tests on Linux and macOS (the CI workflow is written but has never run).
3. Saving in the background on a worker thread (ROADMAP.md).
