# Ronin Save (T07) - status

Updated 2026-12-25. Status: **incomplete** (just started).

## Plan

1. Research competitors and Godot persistence pitfalls (research/ronin-save.md).
2. Typed codec: explicit binary encoding and a readable JSON form, exact round trip (float bits).
3. Container: magic, format version, schema version, lengths, SHA-256 of header+meta and of payload.
4. Compression: measure Godot's modes on payloads modelled on the five wave-1 games; pick a default.
5. Atomic writer: temp file, flush, read back and verify, previous file to .bak, rename; fault hooks.
6. Store: manual slots, rotating autosaves, metadata, thumbnails, list/sort/copy/delete.
7. Migrations (steps, dry run, fixtures of every version) and declared schemas.
8. Recovery: .bak, then newest valid autosave of the same run; quarantine damaged files.
9. Tests, fuzzing (count and seed recorded), benchmarks.
10. Autoload manager with signals; archive-room demo; RoninCapture tour; termshots.
11. Docs (README, API, ADOPTION, ARCHITECTURE, SECURITY, BENCHMARKS) and release zip.

## Next steps

- Research, then engine probes for Godot 4.5.1 behaviour (rename on Windows, JSON floats, Logger).
