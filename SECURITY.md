# Security

## Supported versions

| Version | Supported |
|---|---|
| 0.2.x | yes |
| 0.1.x | no: update to 0.2.x, which reads the same files |

## Reporting a vulnerability

Please do not post the details of a vulnerability in a public issue. If the repository host offers
private vulnerability reports (on GitHub: **Security** > **Report a vulnerability**), use that. If it does
not, open an issue that only says you have a security report, and a maintainer will arrange a private
channel. Include the Godot version, the platform and, if you can, a save file or a script that shows the
problem.

## The threat model

A save file is untrusted input. Players edit their saves, share them and download other people's.
Disks, sync tools and antivirus programs damage or truncate files, and other programs write into the
save folder. Ronin Save is built so that whatever bytes are in the save folder, loading them can:

* **not run code.**
  * The codec never calls `str_to_var` or `bytes_to_var` and never loads a resource. In Godot, those
    can build objects, and a loaded resource can carry a script that runs.
  * The codec reads only its own value tags and refuses Objects, Callables, Signals, RIDs and
    Projections.
  * `RSaveThumbnail` checks a thumbnail's PNG structure before Godot's decoder sees it. It does not
    check the compressed image data (see "Engine messages" below).
* **not crash the game or load wrong data.** Every call returns an `RSaveResult`. The tests feed the
  loader:
  * every single-bit flip and every truncation of a file;
  * 50,000 mutated files and 10,000 mutants with recomputed checksums;
  * 240 garbage compressed streams;
  * 300 damaged slot folders;
  * hand-made hostile inputs.

  None crashed. No damaged file loaded data other than what was saved. Of the 10,000 mutants with
  recomputed checksums, 311 decoded to other data that still matched the schema, which is the
  "deliberate edits" case below. None loaded data that breaks the schema (docs/VERIFICATION.md).
* **not make the game allocate without bound.** Every length is checked against `RSaveLimits` before the
  part concerned is read, decompressed or allocated (see below).
* **not lose the player's other saves.** A damaged file is moved to a quarantine folder rather than
  deleted. The folder keeps the `keep_quarantined` (8) most recently quarantined files, so a long run
  of failures deletes the oldest of them. Only a file proven damaged goes there: a save of a newer
  version or over the limits stays in its slot. A newer save is never overwritten unless the game asks.

### What it does not protect against

* **Deliberate edits.** The SHA-256 hashes detect damage and casual edits. They are not a signature: a
  player who recomputes them can change their own save. A modified save still has to decode and pass
  the game's schema, so the result is a well-formed save with different values. Games that need
  tamper-proof saves (for online rankings, for example) must sign them on a server. Ronin Save has no
  encryption or signing in this version.
* **Power loss.** GDScript cannot call `fsync`. The write order keeps a good save on disk through a crash
  or a killed process, but after a power cut the operating system may not have written the newest
  bytes. The loader then detects the damage and falls back to the backup.
* **Privacy.** Saves are not encrypted. Do not put secrets in them.

## Memory and time a crafted file can cost

Damaged files fail on their hashes before anything is decompressed or decoded. To get further, a file
needs correct hashes, so it must be crafted on purpose. These are the worst cases built so far, each
loaded through `RSaveStore.load_slot` in a fresh Godot process at the default limits
(`tests/worst_case_memory.gd`, output in `tests/worst-case-memory-last-run.txt`, 2026-12-25, Ryzen 9
7900X, Godot 4.5.1):

| Crafted file | File size | Peak memory of the load (Godot's count) | Time |
|---|---|---|---|
| one string of 33,000,000 characters (Godot stores 4 bytes per character) | 1,399 bytes | +256 MB | 96 ms |
| 999,000 empty Dictionaries | 852 bytes | +162 MB | 2.3 s |
| 999,000 empty Arrays | 853 bytes | +101 MB | 2.0 s |
| 650,000 Transform3D values | 3,313 bytes | +83 MB | 4.3 s |

An earlier run that day measured the same memory peaks and shorter times (117 ms, 2.1 s, 1.7 s and
2.9 s); other programs were running on the machine, so the times vary.

The memory column is Godot's own count of what it allocated (`OS.get_static_memory_peak_usage()`
minus the use before the load), not the operating system's view of the process. The independent
review (VERIFICATION.md) also read each load process's peak private bytes from Windows: 304, 244, 181
and 126 MB for the four files, against 63 MB for a process that loaded a tiny save, so about +241,
+181, +118 and +63 MB. That count is only filled in by builds with debugging enabled, such as the
editor binary used here; an exported release game reports 0.

The files are small because Zstandard compresses repeated bytes very well. The payload limit (32 MiB
after decompression) and the value limit (1,000,000) bound these cases. A game on a small device, or one
that loads saves from strangers, can lower them:

```gdscript
RoninSave.store.limits.max_payload_bytes = 8 * 1024 * 1024
RoninSave.store.limits.max_values = 200_000
```

A save also refuses data over the same limits, so lowering them can never make the game write a file it
cannot load. Lowering them in an update affects saves already on disk. Before 0.2.0, a file over the
new limits failed with `TOO_LARGE` (or `TOO_DEEP`), which counted as damage: a load fell back to an
older backup or autosave and moved the newer file to the quarantine, where pruning deleted it later.
Since 0.2.0 such a file gives `OVER_LIMITS`: the load stops there, nothing is moved, the slot list
shows `Status.OVER_LIMITS`, and the game can load it once with the earlier limits
(`load_slot(id, earlier_limits)`). The size check comes after the hash checks, so a damaged file is
still found to be damaged, except inside the payload of a file over `max_file_bytes`, which is never
read: that file is kept, and a load with larger limits finds the damage. A file over the limits is
never loaded with the store's own limits, whatever its header claims. Set the limits before release;
in an update, raise them rather than lower them.

## Engine messages on crafted input

On damaged or hostile input the library itself prints nothing; it reports through `RSaveResult`. Three
engine messages can still appear on the console, and all need a file with valid hashes (or a document
given to `import_json`):

* Godot's Deflate and gzip decoders print `Condition "err != 1"` for a broken stream inside a file whose
  payload hash is valid. The default compression, Zstandard, prints nothing.
* Godot's JSON parser prints the warning `Exponent too high` for a number with an exponent beyond
  +/-511 in a JSON-form payload or in a document given to `import_json`.
* Godot's PNG decoder prints a warning and errors (`IDAT: incorrect header check`,
  `Condition "!success" is true`) when the game decodes a thumbnail whose structure is valid but whose
  compressed image data is broken. A load never decodes thumbnails; `RSaveThumbnail.decode()` and
  `to_texture()` do, and return null.

In every case the load or the decode still fails or succeeds cleanly. A JSON string holding an escaped
NUL (`\u0000`), which Godot's JSON parser would report and replace, is refused before the parser sees it.

## Paths

Slot ids are checked before they become file names (`RSaveSlotNames`). An id has no path separators,
no leading or trailing dot, no characters that Windows refuses and no device name (Microsoft's full
list since 0.2.0, superscript forms and spaces before the dot included), so it cannot point outside the
store's folder. A store writes only inside its own `root` folder. The exceptions for reading are
`read_file`, `dry_run_file` and `import_legacy`, which read the path that the game passes;
`import_legacy` only reads it, bounded by `max_file_bytes`, and hands the bytes to the game's own
decoder.
