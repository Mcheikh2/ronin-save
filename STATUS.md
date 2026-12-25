# Ronin Save (T07) - status

Updated 2026-12-25 by the independent review (verify agent, wave 2). Status: **usable**. Version 0.1.1,
tested on Windows 11 with Godot 4.5.1 only. Review verdict: **verified-with-issues** (VERIFICATION.md).

## Where it stands

* The library in `addons/ronin_save/` is complete for 0.1.1: slots and the autosave ring, the typed
  codec in a binary and a JSON form, the `.rsav` container with two SHA-256 hashes, Zstandard by
  measurement, atomic writes, recovery, migrations with dry runs, schemas, limits and the `RoninSave`
  autoload with signals.
* The review reproduced 0.1.0 from a fresh clone (59 of 59 tests, the examples, the demo, the
  benchmarks and the worst-case script), then found and fixed seven defects, each with a test that
  failed before the fix: JSON-form strings with control characters, a newer autosave blocking the
  ring, `copy_slot` over a newer container, quarantine pruning deleting the file just quarantined,
  `from_title` of device names with a dot, playtime counted during pauses, and an escaped NUL in JSON.
* Tests: **61 passed, 0 failed** (`tests/last-run.txt`, 17:04), and again in a fresh clone of the
  fixed code. Four fuzzers with fixed seeds, every single-bit flip, writes stopped at every stage, a
  writer process killed at random moments, and the demo driven by real key and mouse events.
* The demo (the archive room) runs headless and windowed. 9 demo captures, 2 terminal captures and 2
  review captures are in `docs/screenshots/`.
* Benchmarks are in `docs/BENCHMARKS.md`, and the worst cases of crafted files in `SECURITY.md` (now
  with the operating system's figures beside Godot's own count).
* Release: `builds/ronin-save/` in the RONIN workspace holds the 0.1.1 addon zip and source zip, built
  with `git archive` from the review's final commit, with `BUILD.txt` and `SHA256SUMS.txt`. The 0.1.0
  zips rebuild byte for byte from commit `37de36c`.

## Open issues

* Medium: lowering `RSaveLimits` in a game update makes saves already over the new limits count as
  damaged (documented; behaviour unchanged).
* Low: a transient `IO_ERROR` on a slot file falls back to the older backup; a few Windows reserved
  names (`COM0`, `LPT0`, `COM¹`...) are not refused; a crafted thumbnail can make Godot's PNG decoder
  print; duplicate keys in hand-edited JSON are accepted; the demo's stamps hide part of a shelf label.

## Not verified

Linux, macOS, mobile and the web; exported games (no export templates here); other Godot versions,
double precision and C#; worker threads; power loss; the CI workflow; use in a real game; the demo
played by a person.

## Next steps

1. Decide whether files over the limits should count as damage (VERIFICATION.md, open issues).
2. Move one wave-1 game to Ronin Save (docs/ADOPTION.md); Startup Wars or Agent Arena are the smallest.
3. Run the tests on Linux and macOS (the CI workflow is written but has never run).
4. Saving in the background on a worker thread (ROADMAP.md).
