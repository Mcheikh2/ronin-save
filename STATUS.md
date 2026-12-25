# Ronin Save (T07) - status

Updated 2026-12-25. Status: **usable**. Version 0.1.0, tested on Windows 11 with Godot 4.5.1 only.

## Where it stands

* The library in `addons/ronin_save/` is complete for 0.1.0: slots and the autosave ring, the typed
  codec in a binary and a JSON form, the `.rsav` container with two SHA-256 hashes, Zstandard by
  measurement, atomic writes, recovery, migrations with dry runs, schemas, limits and the `RoninSave`
  autoload with signals.
* Tests: **59 passed, 0 failed** (`tests/last-run.txt`, 15:53), and again in fresh clones
  (`docs/VERIFICATION.md`), including the release commit (`builds/ronin-save/BUILD.txt`). Four fuzzers
  with fixed seeds, every single-bit flip, writes stopped at every stage, a writer process killed at
  random moments, and the demo driven by real key and mouse events.
* The demo (the archive room) runs headless and windowed. 9 demo captures and 2 terminal captures are in
  `docs/screenshots/`.
* Benchmarks are in `docs/BENCHMARKS.md`, and the worst cases of crafted files in `SECURITY.md`.
* Release: `builds/ronin-save/` in the RONIN workspace holds the addon zip and the source zip, built with
  `git archive` from the final commit, with `BUILD.txt` and `SHA256SUMS.txt`. The addon zip was
  unzipped into an empty project, and the examples ran there.
* Everything that was run, and what was not, is in `docs/VERIFICATION.md`.

## Not verified

Linux, macOS, mobile and the web; exported games (no export templates here); other Godot versions,
double precision and C#; worker threads; power loss; the CI workflow; use in a real game.

## Next steps

1. Move one wave-1 game to Ronin Save (docs/ADOPTION.md); Startup Wars or Agent Arena are the smallest.
2. Run the tests on Linux and macOS (the CI workflow is written but has never run).
3. Saving in the background on a worker thread (ROADMAP.md).
