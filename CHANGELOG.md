# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). The `.rsav` file format has its own version numbers
(container 1, binary form 1, JSON form 1), and any later release must keep reading files of these
versions.

## [0.1.0] - 2026-12-25

The first release.

### Added

* **Storage:** `RSaveStore`, with named manual slots, a rotating autosave ring that never overwrites a
  manual slot, metadata (title, playtime, created and saved times, game and schema versions, run id,
  the game's own summary) and optional PNG thumbnails. Slots can be listed, sorted, copied and deleted.
* **Loading with recovery:** `load_slot` falls back to an unfinished write, then to the slot's backup,
  then to the newest valid autosave of the same playthrough. Damaged files are moved to a quarantine
  folder.
* **The codec:** `RSaveCodec`, an explicit typed encoding in a binary form and a readable JSON form. Both
  round-trip every supported type exactly: float bits, ints beyond 2^53, StringName, NodePath, math
  types, typed arrays and dictionaries, and packed arrays. It refuses Objects, Callables, Signals, RIDs
  and Projections. It never calls `str_to_var` or `bytes_to_var` and never loads resources. A
  signaling NaN inside a math type or Color comes back quiet, because GDScript reads those components as
  64-bit floats.
  `value_count()` reports how many values the last encode or decode counted against the limit.
* **The `.rsav` container:** a 104-byte header with SHA-256 over the header, metadata and thumbnail, and
  another over the payload. Compression is FastLZ, Deflate, Zstandard (the measured default) or gzip.
* **Atomic writes:** `RSaveAtomicWriter` writes a temporary file and verifies it, keeps a `.bak` that
  only ever holds a checked file, and never renames onto an existing file. `RSaveFaults` hooks let tests
  stop a write at any stage.
* **Migrations and schemas:** `RSaveMigrations` with N to N+1 steps and dry runs that report every change
  (`RSaveMigrationReport`). `RSaveSchema` declares the shape of the data, with the path of every
  problem.
* **The autoload:** `RSaveManager`, with the signals `saved`, `loaded`, `recovered`, `failed`, `deleted`,
  `slots_changed` and `autosave_due`, plus playtime counting and viewport thumbnails.
* **Limits:** `RSaveLimits` bounds what a load reads and allocates. A save refuses data over the same
  limits.
* **The demo:** the archive room, with slots, a migration from version 1, a damaged file restored from
  its backup and from an autosave, a refused newer save and the JSON export.
* **Tests:** 59 tests in 9 suites, including fuzzers with recorded seeds and a test that kills a writing
  Godot process.
* **Benchmarks:** five game-shaped payloads and a value-kind benchmark. There is also a worst-case
  memory script for crafted files.
* **Docs:** API, architecture, adoption in the wave-1 RONIN games, benchmarks, decisions, security and
  verification, and four runnable examples.
