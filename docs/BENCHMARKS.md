# Benchmarks

Every number on this page comes from one run of each script on the machine below. The raw output is
committed next to the scripts: [`tests/bench-last-run.txt`](../tests/bench-last-run.txt) and
[`tests/bench-value-kinds-last-run.txt`](../tests/bench-value-kinds-last-run.txt).

| | |
|---|---|
| Machine | AMD Ryzen 9 7900X (12 cores, 24 logical), Windows 11 Pro |
| Engine | Godot 4.5.1-stable (official build, single precision), headless |
| Date | 2026-12-25 |
| Commands | `bash "$GODOT_ISO" --headless --path . -s res://tests/bench.gd` (40.8 s), then `-s res://tests/bench_value_kinds.gd` |
| Method | Each time is the median of 7 runs after one warm-up run, measured with `Time.get_ticks_usec()` around the call. Sizes are in KiB (1,024 bytes). |
| Compression levels | Godot's project defaults: Zstandard level 3 without long-distance matching, Deflate -1, gzip -1 |

Other agents were building their own projects on the same machine at the time, so treat small
differences (under about 10%) as noise. The file-system numbers include Windows' file cache, which was
warm.

## The payloads

The data is synthetic, built from fixed seeds. Each payload copies the shape of one wave-1 game's save:
the field names, array lengths and value kinds come from that game's save code and from real save
files in its folder.

| Payload | Shape | Values | Binary form | Ronin JSON form | Godot JSON* | Real save of the game |
|---|---|---|---|---|---|---|
| genesis-like world | 256 x 160 grid of 10 float32 and 2 byte layers; 8,192 people as 31 parallel packed arrays; 96,030 history ints; 3,000-entry chronicle; 47 series of 1,241 floats; 33 civilisations, 33 languages, 144 settlements | 1,000,669 | 3,921.1 KiB | 5,154.1 KiB | 8,971.1 KiB | 5.0 MB JSON |
| empires-like campaign | 208 provinces as 24 packed arrays; 29 realms of about 50 fields; 192 x 192 relation, truce, alliance and pact matrices; armies, routes; 2,700-entry chronicle; war log | 248,925 | 1,149.1 KiB | 1,372.4 KiB | 1,763.0 KiB | 1.25 MB JSON |
| factory-like base | 2,500 buildings as rows of 15 values with inventories; 3,000 changed terrain tiles; 6,000 belts and 8,000 belt items; research, a 100-line log, statistics | 86,843 | 603.2 KiB | 451.4 KiB | 508.6 KiB | none found |
| startup-wars-like company | about 60 numbers; 5 weekly histories of 432 values; 40 staff; rivals; 89 news items | 3,470 | 37.1 KiB | 80.3 KiB | 66.4 KiB | 59 KB JSON |
| arena-like profile | 6 bot scripts, career numbers, unlocked arenas, 50 recent matches | 657 | 19.0 KiB | 21.3 KiB | 22.7 KiB | 6 to 20 KB JSON |

\* `JSON.stringify(JSON.from_native(data))`, which is not exact: it rounds floats to about 15 digits.
"Values" counts every array element, dictionary key and value, and packed-array element.

## Codec: encode and decode (ms)

| Payload | Encode binary | Decode binary | Encode JSON form | Decode JSON form | Godot `from_native` + `stringify` |
|---|---|---|---|---|---|
| genesis-like | 55.21 | 82.80 | 310.99 | 177.48 | 363.50 |
| empires-like | 82.26 | 119.30 | 200.14 | 80.99 | 92.75 |
| factory-like | 49.05 | 74.13 | 139.19 | 62.28 | 39.51 |
| startup-wars-like | 2.85 | 3.81 | 29.10 | 3.80 | 2.38 |
| arena-like | 0.98 | 1.86 | 1.78 | 1.29 | 0.68 |

## Compression: size and time

The binary form of each payload was compressed with each of Godot's modes. Every result was checked to
decompress to the same bytes.

| Payload | FastLZ | Deflate | Zstandard | gzip |
|---|---|---|---|---|
| genesis-like | 2,436.0 KiB (62.1%), 10.01 / 4.90 ms | 1,886.4 KiB (48.1%), 162.82 / 9.54 ms | **1,854.0 KiB (47.3%), 11.70 / 3.89 ms** | 1,886.4 KiB (48.1%), 157.07 / 11.11 ms |
| empires-like | 346.9 KiB (30.2%), 1.87 / 1.07 ms | 233.4 KiB (20.3%), 16.90 / 2.11 ms | **240.4 KiB (20.9%), 1.77 / 0.66 ms** | 233.4 KiB (20.3%), 17.41 / 2.41 ms |
| factory-like | 252.4 KiB (41.8%), 0.90 / 0.59 ms | 140.1 KiB (23.2%), 18.89 / 1.13 ms | **135.6 KiB (22.5%), 2.08 / 0.80 ms** | 140.1 KiB (23.2%), 19.99 / 0.95 ms |
| startup-wars-like | 19.5 KiB (52.4%), 0.04 / 0.01 ms | 14.2 KiB (38.1%), 0.99 / 0.06 ms | **14.0 KiB (37.8%), 0.08 / 0.02 ms** | 14.2 KiB (38.2%), 1.00 / 0.07 ms |
| arena-like | 4.2 KiB (22.1%), 0.01 / 0.00 ms | 2.7 KiB (14.1%), 0.10 / 0.01 ms | **2.7 KiB (14.2%), 0.03 / 0.01 ms** | 2.7 KiB (14.2%), 0.11 / 0.02 ms |
| **all five** | 3,058.9 KiB (53.4%), 12.84 / 6.58 ms | 2,276.7 KiB (39.7%), 199.71 / 12.86 ms | **2,246.8 KiB (39.2%), 15.66 / 5.39 ms** | 2,276.8 KiB (39.7%), 195.58 / 14.55 ms |

Each cell gives the size, the ratio to the uncompressed binary form, and the compress / decompress times.

**Decision: Zstandard is the default** (`RSaveStore.compression`). Over all five payloads it is the
smallest. On the one payload where Deflate is smaller (empires-like), it is within 3%. In total it
compressed about 12.5 times faster than Deflate and gzip, and it decompressed the fastest. FastLZ
compressed a little faster but made files 36% larger in total. The decision is also recorded in
[DECISIONS.md](DECISIONS.md).

The JSON form compresses well too. With Zstandard it came to 2,081.7, 273.6, 150.6, 26.9 and 2.7 KiB for
the five payloads: 0 to 92% more than the binary form.

## The store: a whole save and load (ms)

`save_slot` does everything a game's save does:

* check the schema (none is set here), encode, compress, hash and pack;
* check the previous file and keep it as the `.bak`;
* write the `.tmp`, read it back and compare, then rename.

`load_slot` reads, checks both hashes, decompresses and decodes, and then the data was compared with
the original. It was identical in all ten cases.

| Payload | Binary: save | Binary: load | Binary: file | JSON form: save | JSON form: load | JSON form: file |
|---|---|---|---|---|---|---|
| genesis-like | 109.89 | 123.58 | 1,854.4 KiB | 358.50 | 212.47 | 2,082.1 KiB |
| empires-like | 97.79 | 117.47 | 240.8 KiB | 219.25 | 95.55 | 274.0 KiB |
| factory-like | 62.62 | 70.33 | 135.9 KiB | 159.46 | 68.60 | 151.0 KiB |
| startup-wars-like | 13.26 | 6.84 | 14.4 KiB | 50.05 | 6.74 | 27.3 KiB |
| arena-like | 10.85 | 2.44 | 3.0 KiB | 12.02 | 1.94 | 3.1 KiB |

The arena-like save shows the fixed cost of the safe write path. The codec and compression take about
1 ms of its 10.85 ms. The rest is file-system work on Windows: creating, flushing, reading back and
renaming the `.tmp`, checking the old file and moving it to `.bak`.

**Listing:** 20 slots and 3 autosaves of the empires-like campaign, each with a 320 x 180 thumbnail.
Reading the headers, metadata and thumbnails took 15.20 ms. Also streaming every payload through
SHA-256 took 32.53 ms.

## What each kind of value costs (ms)

From `tests/bench_value_kinds.gd`, which explains the totals above:

| Value | Bytes (binary) | Encode binary | Decode binary | Encode JSON form | Decode JSON form |
|---|---|---|---|---|---|
| 20,000 ints in an Array | 180,018 | 15.07 | 18.18 | 35.03 | 16.78 |
| 20,000 ints in a PackedInt64Array | 160,018 | 0.01 | 0.04 | 4.14 | 5.92 |
| 20,000 floats in an Array | 180,018 | 13.69 | 19.63 | 252.31 | 26.91 |
| 20,000 short Strings in an Array | 208,908 | 42.02 | 55.27 | 68.35 | 23.78 |
| 3,000 Dictionaries of 3 ints | 150,018 | 34.91 | 46.10 | 56.33 | 25.55 |
| 2,700 chronicle entries (7 fields and a sentence) | 598,308 | 75.19 | 108.03 | 130.98 | 67.23 |
| 192 x 192 PackedFloat32Array + PackedInt32Array | 294,941 | 0.04 | 0.14 | 9.15 | 12.48 |

What this means for a game:

* **Put large numeric data in packed arrays.** GDScript walks Arrays and Dictionaries one element at a
  time, roughly 1 to 3 microseconds per element. A packed array is copied in bulk: 20,000 ints cost
  0.04 ms to decode packed against 18 ms in an Array.
* **Floats in plain Arrays are slow to write in the JSON form,** about 12 microseconds each. For each
  float the encoder searches for the shortest text that reads back to the same bits. Packed float arrays
  with more than 256 elements are written as base64 and are fast. The binary form, which is the
  default, has no such cost.
* **The JSON form decodes text and dictionaries faster than the binary form.** Godot's C++ JSON parser
  builds the strings and dictionaries, and the codec only checks and converts them. The empires-like
  campaign loaded 19% faster in the JSON form and the factory-like base about as fast, but both saved
  2.2 to 2.5 times slower.

## Reproducing

```sh
source tools/env.sh                      # from the RONIN workspace; sets GODOT_ISO
cd godot-addons/ronin-save
bash "$GODOT_ISO" --headless --path . --import
bash "$GODOT_ISO" --headless --path . -s res://tests/bench.gd
bash "$GODOT_ISO" --headless --path . -s res://tests/bench_value_kinds.gd
```

Outside the RONIN workspace, use your own Godot 4.5 binary in place of `bash "$GODOT_ISO"`. The
benchmark writes its slots under `user://ronin_save_bench` and deletes them at the end.
