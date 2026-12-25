# Architecture

Ronin Save is plain typed GDScript in `addons/ronin_save/`. It has no GDExtension and no editor plugin.
This page covers the layers, the file format, the JSON form, the write path and the recovery chain. The
public API is in [docs/API.md](docs/API.md), and the reasons behind each choice are in
[docs/DECISIONS.md](docs/DECISIONS.md).

## Layers

```mermaid
flowchart TD
    game[Game code] --> manager["RSaveManager: autoload, signals, playtime, run id"]
    game --> store
    manager --> store["RSaveStore: slots, autosave ring, recovery, listing, copy, export"]
    store --> codec["RSaveCodec: typed binary form and exact JSON form"]
    store --> container["RSaveContainer: .rsav header, SHA-256, compression"]
    store --> writer["RSaveAtomicWriter: tmp, verify, .bak, rename"]
    store --> migrations["RSaveMigrations and RSaveMigrationReport: v1 to v2 to v3, dry run"]
    store --> schema["RSaveSchema: declared shape, checked after every decode"]
    store --> meta["RSaveMeta, RSaveSlotInfo, RSaveThumbnail, RSaveSlotNames"]
    store --> result["RSaveResult and RSaveError: one result per call, player messages"]
    writer -.test hooks.-> faults[RSaveFaults]
    container --> limits[RSaveLimits]
    codec --> limits
```

| Script | Class | Role |
|---|---|---|
| `codec.gd` | `RSaveCodec` | Encodes and decodes values. It refuses Objects, Callables, Signals, RIDs and Projections. It never calls `str_to_var` or `bytes_to_var`, and never loads resources. |
| `container.gd` | `RSaveContainer` | The `.rsav` file: header, metadata, thumbnail, payload, hashes, compression and size limits. |
| `atomic_writer.gd` | `RSaveAtomicWriter` | The write path. It always leaves a complete save on disk. |
| `store.gd` | `RSaveStore` | Slots, the autosave ring, loading with recovery, listing, copying, deleting, dry runs, and JSON export and import. |
| `save_manager.gd` | `RSaveManager` | A `Node` to use as an autoload: signals, playtime counting, run ids, viewport thumbnails. |
| `migrations.gd`, `migration_report.gd` | `RSaveMigrations`, `RSaveMigrationReport` | Ordered N to N+1 steps, and the change records of a dry run. |
| `schema.gd` | `RSaveSchema` | A declared shape: types, ranges, sizes, keys and custom checks. |
| `meta.gd`, `slot_info.gd`, `thumbnail.gd`, `slot_names.gd` | `RSaveMeta`, `RSaveSlotInfo`, `RSaveThumbnail`, `RSaveSlotNames` | What a slot list shows, PNG thumbnails and safe file names. |
| `result.gd`, `errors.gd` | `RSaveResult`, `RSaveError` | The result object of every call, the error codes and the player messages. |
| `diff.gd` | `RSaveDiff` | Exact equality, the first difference, and change lists. Dry runs and tests use it. |
| `limits.gd`, `faults.gd` | `RSaveLimits`, `RSaveFaults` | Size limits against hostile files, and fault injection for tests. |

## The `.rsav` file

```text
offset size field (little-endian)
  0     8   magic 89 52 53 41 56 45 0D 0A  ("\x89RSAVE\r\n": catches 7-bit and line-ending damage)
  8     2   container version (1)
 10     2   header size (104 in version 1; a later version may append fields and keep this layout)
 12     1   payload encoding: 1 binary, 2 JSON
 13     1   compression: 0 none, 1 FastLZ, 2 Deflate, 3 Zstandard, 4 gzip
 14     2   flags (0)
 16     4   schema version of the game's data
 20     4   metadata length
 24     4   thumbnail length (PNG; 0 when there is none)
 28     4   payload length as stored
 32     4   payload length after decompression
 36     4   reserved (0)
 40    32   SHA-256 of the stored payload
 72    32   SHA-256 of header bytes [0, 72) and [104, header size), the metadata and the thumbnail
104     -   metadata (the binary form of a small Dictionary: title, kind, playtime, times, versions, run id)
  -     -   thumbnail (PNG)
  -     -   payload (binary or JSON form, maybe compressed)
```

One of the two hashes covers every byte, and the file length must equal the header size plus the three
section lengths. A truncated file, an appended byte or a flipped bit is therefore caught before anything
is decoded. The test suite flips every bit of a file and cuts it at every length. To list slots, the store
reads only the header, metadata and thumbnail (`Read.HEAD`). It can also stream the payload through
SHA-256 without decoding it (`Read.CHECK`). When compression would not make the payload smaller, it is
skipped and recorded as none.

## The binary form

The payload starts with a version byte and the build's `real_t` width (4 or 8). Then each value is one
tag byte followed by its body:

* nil, false and true are the tag alone.
* An int is 8 bytes.
* A float is 8 bytes: the exact IEEE-754 bits.
* String, StringName and NodePath are a u32 length and strict UTF-8.
* The math types store their components at the `real_t` width. Color stores 4 float32 values.
* Array and Dictionary are a u32 count and then the elements. Typed Arrays and typed Dictionaries also
  record their element types.
* Each packed array is a u32 count and then its raw little-endian elements.

When decoding, the codec:

* checks every length against the bytes that remain,
* refuses unknown tags,
* counts values against `RSaveLimits.max_values` before it allocates anything,
* limits the nesting depth.

So a hostile file cannot make it allocate gigabytes or recurse without end.

## The JSON form

The readable form round-trips exactly. It is used by `RSaveContainer.Encoding.JSON` and
`RSaveStore.export_json`. Godot's own `JSON` does not round-trip exactly. `JSON.parse_string` returns
integers as floats, and many doubles change, even through `JSON.from_native` (see
`research/ronin-save.md` in the RONIN workspace). This is real output of `RSaveCodec.to_json` (only the
long base64 text is cut):

```json
{
	"ronin_save_json": 1,
	"real_width": 4,
	"value": {
		"price": 0.85,
		"sum": 0.30000000000000004,
		"playtime": {"float": 760.0},
		"subnormal": {"float": "5e-324 (0x0000000000000001)"},
		"neg_zero": {"float": "-0 (0x8000000000000000)"},
		"nan": {"float": "nan (0x7ff8000000000000)"},
		"inf": {"float": "inf (0x7ff0000000000000)"},
		"big_int": {"int": "9007199254740993"},
		"cell": {"Vector2i": [7, 4]},
		"tint": {"Color": [0.5, 0.25, 1.0, 1.0]},
		"region": {"StringName": "marsh"},
		"names": {"Array[String]": ["Ines", "Mara"]},
		"counts": {"Dictionary[String, int]": {"rope": 2, "lamp": 1}},
		"by_id": {"Dictionary": [[1, "first"], [2, "second"]]},
		"layer": {"PackedInt32Array": [1, 2, 3]},
		"big_layer": {"PackedInt32Array": "AAAAAAAA...AAAA"}
	}
}
```

The rules:

* **Ints.** An int within +/-2^53 is a bare number. A larger int is tagged and written as text.
* **Floats.** A float is bare when it is not a whole number and its shortest text reads back to the same
  bits. A whole float is tagged with `.0`, so it stays a float. Any other float is tagged as
  `"<decimal> (0x<bits>)"`: NaN with its payload, -0.0, the infinities, and the subnormals and other
  values that Godot's reader does not read back exactly. The reader checks that the text and the bits
  agree.
* **Dictionaries and Arrays.** An untyped Dictionary with String keys is a bare object, unless its only
  key reads as a tag. An untyped Array is a bare array. A Dictionary with any other keys is a list of
  `[key, value]` pairs.
* **Everything else** is tagged with its Godot type name.
* **Packed arrays.** A PackedByteArray is always base64. The other packed arrays become base64 when they
  hold more than 256 elements.
* **Reading back.** A bare whole number reads as an int and any other bare number reads as a float.

## The write path

```mermaid
sequenceDiagram
    participant S as RSaveStore
    participant W as RSaveAtomicWriter
    participant D as Disk
    S->>S: check the schema, encode, compress, hash, pack
    S->>W: write(path, bytes)
    W->>D: write path.tmp, flush, close
    W->>D: read path.tmp back, compare byte for byte
    alt the current file passes its checks
        W->>D: remove the old path.bak, rename path to path.bak
    else the current file is damaged
        W->>D: move it to quarantine/
    end
    W->>D: rename path.tmp to path
```

No step renames onto an existing file. Reports from reading the engine source say that on Windows
Godot's rename deletes the target first, which would make such a rename non-atomic; the research probes
did not test that timing directly. Between any two steps, one of these is on disk:

* a complete, checked save under `path`,
* a complete, checked save under `path.bak`,
* a complete `path.tmp`, which the next load or save finishes.

The kill test starts a second Godot process that saves in a loop and kills it at random moments. After
each kill it waits until the process has released its files, then loads. Every load succeeded. The guarantee covers a crash or a kill, not a power cut: GDScript cannot call
`fsync`.

## The recovery chain

```mermaid
flowchart TD
    A[load_slot] --> B{"slot file passes every check, migration and schema?"}
    B -- yes --> OK[return the data]
    B -- "newer schema or container" --> NEWER["refuse with NEWER_SCHEMA; the file is left alone"]
    B -- "missing or damaged, and a .tmp exists" --> T{".tmp passes?"}
    T -- yes --> TMP["move the damaged file aside, finish the rename, load it"]
    T -- no --> K
    B -- "any other failure" --> K{".bak passes?"}
    K -- yes --> BAK["move a damaged slot file to quarantine, copy the backup back, load it"]
    K -- no --> R{"a valid autosave of the same run id?"}
    R -- "yes, newest first" --> AUTO["move a damaged slot file aside, load the autosave"]
    R -- no --> FAIL["fail with the error; list other runs' autosaves as alternatives"]
```

Every load returns an `RSaveResult` with:

* the data and the player message,
* `recovered_from`,
* every file tried, in order (`attempts`),
* what was moved to the quarantine folder,
* when nothing could be recovered, the valid autosaves of other runs (`alternatives`), which the game may
  offer.

Only damage moves a file aside: the codes in `RSaveError.DAMAGE`, which include a schema mismatch inside
a file whose hashes hold, and `TOO_LARGE` and `TOO_DEEP` (so lowering the limits in an update can move a
big save aside: SECURITY.md). A newer file, a missing file or a failed migration never moves. The
quarantine keeps the `keep_quarantined` files (8 by default) moved there most recently, by the time
written in each name, and deletes older ones. A load never writes migrated data back. It only
finishes an interrupted rename or copies a good backup back under the slot's name. The game writes the
migrated data in the current version the next time it saves.

## The autosave ring

`autosave()` writes to `autosave/autosave-N.rsav`, where N runs from 0 to `autosave_count - 1` (3 by
default). It picks the first missing entry, else a damaged one, else the one with the lowest sequence
number. With two or more entries it never overwrites the newest autosave, and it never touches a manual
slot. Entries that hold a save of a newer schema or container (left by a later build of the game) are
passed over; only when every entry holds one does the autosave fail with `NEWER_ON_DISK`. Every autosave records the run id, so recovery uses only autosaves of the same playthrough.
`load_autosave()` loads the newest valid autosave and falls back to older ones and then to their backups.

## Migrations and schemas

A game registers one step per version with `migrations.add(1, "label", callable)`. A step receives a
deep copy of the data. It returns the new Dictionary, or a String that says why it cannot migrate. After
decoding and migrating, the store checks the data against `store.schema`, an `RSaveSchema`. Data that
does not match is refused with the path of each problem. `dry_run()` runs the steps, records the changes
and checks the schema, but writes nothing. It returns an `RSaveMigrationReport`.

## Threads and processes

Everything runs on the calling thread. On the reference machine, a 1.1 MB campaign saves in about 105 ms
and loads in about 128 ms (docs/BENCHMARKS.md). Nothing in this release has been tested from worker
threads. A store keeps no state between calls except its settings, but two writes to the same slot at
the same time would race on the file system.

The same goes for two processes. A load can meet a slot in the middle of another process's rename and
fail with `IO_ERROR` (could not open). The kill test saw exactly this when it loaded before a killed
writer had really ended: on Windows, `OS.is_process_running()` turns false as soon as `OS.kill()`
returns, and the process can still finish a rename after that. An `IO_ERROR` never moves a file aside.
Use one store per save folder, in one process.
