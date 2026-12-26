# Benchmarks

Every number on this page comes from one run of each script, on the final code, on the machine below.
The raw output is committed next to the scripts: [`tests/bench-last-run.txt`](../tests/bench-last-run.txt)
and [`tests/bench-value-kinds-last-run.txt`](../tests/bench-value-kinds-last-run.txt). A capture of the
first run is [docs/screenshots/11-benchmark.png](screenshots/11-benchmark.png).

| | |
|---|---|
| Machine | AMD Ryzen 9 7900X (12 cores, 24 logical), Windows 11 Pro |
| Engine | Godot 4.5.1-stable, the official editor binary (`Godot_v4.5.1-stable_win64_console.exe`, single precision), headless. The editor binary keeps Godot's debug features on. An exported release build, which turns them off, was not measured: export templates are not installed here. *Later (2026-12-26): two runs inside a Windows release export are at the end of this page.* |
| Date | 2026-12-25, 15:10 and 15:11 local time |
| Commands | `bash "$GODOT_ISO" --headless --path . -s res://tests/bench.gd` (46.4 s), then `-s res://tests/bench_value_kinds.gd` |
| Method | Each time is the median of 7 runs after one warm-up run, measured with `Time.get_ticks_usec()` around the call. Sizes are in KiB (1,024 bytes). |
| Compression levels | Godot's project defaults: Zstandard level 3 without long-distance matching, Deflate -1, gzip -1 |

Other agents were building their own projects on the same machine at the time. Each script had also
been run about an hour earlier, on code that differed only in how values are counted. Between the two
runs the times moved by up to about 36% in either direction, and the sizes were identical. So compare
times within one run, as the decision below does, and treat differences under about a third as noise.
The file-system numbers include Windows' file cache, which was warm.

## The payloads

The data is synthetic, built from fixed seeds. Each payload copies the shape of one wave-1 game's save:
the field names, array lengths and value kinds come from that game's save code and from real save
files in its folder.

| Payload | Shape | Elements | Limit count | Binary form | Ronin JSON form | Godot JSON* | Real save of the game |
|---|---|---|---|---|---|---|---|
| genesis-like world | 256 x 160 grid of 10 float32 and 2 byte layers; 8,192 people as 31 parallel packed arrays; 96,030 history ints; 3,000-entry chronicle; 47 series of 1,241 floats; 33 civilisations, 33 languages, 144 settlements | 1,000,669 | 50,707 | 3,921.1 KiB | 5,154.1 KiB | 8,971.1 KiB | 5.0 MB JSON |
| empires-like campaign | 208 provinces as 24 packed arrays; 29 realms of about 50 fields; 192 x 192 relation, truce, alliance and pact matrices; armies, routes; 2,700-entry chronicle; war log | 248,925 | 51,265 | 1,149.1 KiB | 1,372.4 KiB | 1,763.0 KiB | 1.25 MB JSON |
| factory-like base | 2,500 buildings as rows of 15 values with inventories; 3,000 changed terrain tiles; 6,000 belts and 8,000 belt items; research, a 100-line log, statistics | 86,843 | 59,507 | 603.2 KiB | 451.4 KiB | 508.6 KiB | none found |
| startup-wars-like company | about 60 numbers; 5 weekly histories of 432 values; 40 staff; rivals; 89 news items | 3,470 | 3,470 | 37.1 KiB | 80.3 KiB | 66.4 KiB | 59 KB JSON |
| arena-like profile | 6 bot scripts, career numbers, unlocked arenas, 50 recent matches | 657 | 657 | 19.0 KiB | 21.3 KiB | 22.7 KiB | 6 to 20 KB JSON |

\* `JSON.stringify(JSON.from_native(data))`, which is not exact: it rounds floats to about 15 digits.

"Elements" counts every array element, dictionary key and value, and packed-array element. "Limit
count" is `RSaveCodec.value_count()`, the count that `RSaveLimits.max_values` (1,000,000) bounds: there
a packed array counts as one value, except that each string of a PackedStringArray counts. The largest
payload uses 6% of the limit.

## Codec: encode and decode (ms)

| Payload | Encode binary | Decode binary | Encode JSON form | Decode JSON form | Godot `from_native` + `stringify` |
|---|---|---|---|---|---|
| genesis-like | 64.66 | 95.77 | 401.45 | 209.35 | 399.52 |
| empires-like | 86.15 | 128.60 | 227.70 | 91.94 | 100.50 |
| factory-like | 58.05 | 77.92 | 166.85 | 72.10 | 41.04 |
| startup-wars-like | 3.92 | 5.18 | 42.26 | 6.56 | 3.78 |
| arena-like | 1.20 | 1.73 | 2.44 | 1.33 | 0.67 |

## Compression: size and time

The binary form of each payload was compressed with each of Godot's modes. Every result was checked to
decompress to the same bytes.

| Payload | FastLZ | Deflate | Zstandard | gzip |
|---|---|---|---|---|
| genesis-like | 2,436.0 KiB (62.1%), 9.09 / 4.85 ms | 1,886.4 KiB (48.1%), 169.47 / 9.93 ms | **1,854.0 KiB (47.3%), 12.24 / 3.67 ms** | 1,886.4 KiB (48.1%), 169.69 / 10.63 ms |
| empires-like | 346.9 KiB (30.2%), 1.66 / 1.18 ms | 233.4 KiB (20.3%), 17.16 / 2.20 ms | **240.4 KiB (20.9%), 1.49 / 0.83 ms** | 233.4 KiB (20.3%), 17.33 / 2.44 ms |
| factory-like | 252.4 KiB (41.8%), 1.27 / 0.82 ms | 140.1 KiB (23.2%), 20.64 / 0.85 ms | **135.6 KiB (22.5%), 1.40 / 0.68 ms** | 140.1 KiB (23.2%), 21.27 / 0.97 ms |
| startup-wars-like | 19.5 KiB (52.4%), 0.04 / 0.03 ms | 14.2 KiB (38.1%), 0.98 / 0.06 ms | **14.0 KiB (37.8%), 0.07 / 0.03 ms** | 14.2 KiB (38.2%), 0.95 / 0.06 ms |
| arena-like | 4.2 KiB (22.1%), 0.02 / 0.01 ms | 2.7 KiB (14.1%), 0.17 / 0.02 ms | **2.7 KiB (14.2%), 0.04 / 0.01 ms** | 2.7 KiB (14.2%), 0.16 / 0.03 ms |
| **all five** | 3,058.9 KiB (53.4%), 12.08 / 6.88 ms | 2,276.7 KiB (39.7%), 208.42 / 13.06 ms | **2,246.8 KiB (39.2%), 15.24 / 5.22 ms** | 2,276.8 KiB (39.7%), 209.40 / 14.12 ms |

Each cell gives the size, the ratio to the uncompressed binary form, and the compress / decompress times.

**Decision: Zstandard is the default** (`RSaveStore.compression`). Over all five payloads it is the
smallest. On the one payload where Deflate is smaller (empires-like), it is within 3%. In total it
compressed about 13.7 times faster than Deflate and gzip, and it decompressed the fastest. FastLZ
compressed a little faster in total but made files 36% larger. The earlier run gave the same order.
The decision is also recorded in [DECISIONS.md](DECISIONS.md).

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
| genesis-like | 127.27 | 140.53 | 1,854.4 KiB | 421.24 | 231.45 | 2,082.1 KiB |
| empires-like | 105.40 | 127.79 | 240.8 KiB | 258.11 | 94.47 | 274.0 KiB |
| factory-like | 64.20 | 85.46 | 135.9 KiB | 190.50 | 76.38 | 151.0 KiB |
| startup-wars-like | 15.92 | 6.15 | 14.4 KiB | 54.60 | 7.89 | 27.3 KiB |
| arena-like | 13.54 | 2.36 | 3.0 KiB | 13.27 | 1.14 | 3.1 KiB |

The arena-like save shows the fixed cost of the safe write path. The codec and compression take about
1.3 ms of its 13.54 ms. The rest is file-system work on Windows: creating, flushing, reading back and
renaming the `.tmp`, checking the old file and moving it to `.bak`.

**Listing:** 20 slots and 3 autosaves of the empires-like campaign, each with a 320 x 180 thumbnail.
Reading the headers, metadata and thumbnails took 15.45 ms. Also streaming every payload through
SHA-256 took 33.55 ms.

## What each kind of value costs (ms)

From `tests/bench_value_kinds.gd`, which explains the totals above:

| Value | Bytes (binary) | Encode binary | Decode binary | Encode JSON form | Decode JSON form |
|---|---|---|---|---|---|
| 20,000 ints in an Array | 180,018 | 10.01 | 13.99 | 23.28 | 12.11 |
| 20,000 ints in a PackedInt64Array | 160,018 | 0.01 | 0.04 | 3.18 | 3.85 |
| 20,000 floats in an Array | 180,018 | 11.63 | 15.11 | 161.10 | 15.97 |
| 20,000 short Strings in an Array | 208,908 | 41.74 | 59.40 | 71.85 | 21.55 |
| 3,000 Dictionaries of 3 ints | 150,018 | 35.97 | 50.10 | 59.24 | 22.33 |
| 2,700 chronicle entries (7 fields and a sentence) | 598,308 | 77.97 | 102.19 | 130.30 | 56.20 |
| 192 x 192 PackedFloat32Array + PackedInt32Array | 294,941 | 0.04 | 0.14 | 9.40 | 9.58 |

What this means for a game:

* **Put large numeric data in packed arrays.** GDScript walks Arrays and Dictionaries one element at a
  time, roughly 0.5 to 3 microseconds per element. A packed array is copied in bulk: 20,000 ints cost
  0.04 ms to decode packed against 14 ms in an Array.
* **Floats in plain Arrays are slow to write in the JSON form,** about 8 microseconds each in this run
  (13 in an earlier one). For each float the encoder searches for the shortest text that reads back to
  the same bits. Packed float arrays with more than 256 elements are written as base64 and are fast.
  The binary form, which is the default, has no such cost.
* **The JSON form decodes text and dictionaries faster than the binary form.** Godot's C++ JSON parser
  builds the strings and dictionaries, and the codec only checks and converts them. The empires-like
  campaign loaded 26% faster in the JSON form and the factory-like base 11% faster, but they saved 2.4
  and 3.0 times slower.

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

## Inside an exported release build (added 2026-12-26, 0.2.0)

`tests/bench.gd` also ran twice inside a Windows release export of the project, made with the
committed `export_presets.cfg` ("Windows Desktop") and Godot's official 4.5.1 release template, on the
0.2.0 code: at 00:54 and at 01:00 on 2026-12-26, started through `tools/godot-iso.sh`. Same machine,
still shared with other agents' builds, so the noise described at the top applies. The editor-binary
column is the 0.1.0 run above; in the editor binary, 0.2.0 saved and loaded within the noise of 0.1.1
(VERIFICATION.md, "Wave 3 improvements"). Times in ms, median of 7 runs each:

| Payload | Editor binary (above), save / load | Release export, run 1 | Release export, run 2 |
|---|---|---|---|
| genesis-like world | 127.27 / 140.53 | 116.10 / 113.67 | 105.96 / 100.36 |
| empires-like campaign | 105.40 / 127.79 | 89.18 / 101.07 | 69.29 / 83.62 |
| factory-like base | 64.20 / 85.46 | 62.34 / 61.98 | 63.78 / 67.43 |
| startup-wars-like company | 15.92 / 6.15 | 15.15 / 4.86 | 14.66 / 3.84 |
| arena-like profile | 13.54 / 2.36 | 11.84 / 1.77 | 15.05 / 2.09 |
| `list_slots`, headers only / also every payload hash | 15.45 / 33.55 | 13.72 / 32.83 | 12.53 / 29.93 |

In both runs every load was faster than in the editor binary, by 11 to 38%, and the two largest
payloads also saved 9 to 34% faster; the other saves moved within the noise (from 13% faster to 11%
slower). Sizes and compression ratios were the same, apart from 0.1 KiB more on the factory-like and
arena-like files, which carry the two metadata keys 0.2.0 adds. A run inside an export does not write
`tests/bench-last-run.txt`, so these figures are copied from the run logs. To repeat it:

```sh
bash "$RONIN_ROOT/tools/godot-export.sh" <a clean clone> "Windows Desktop" <out>/RoninSave.exe release
GODOT=<out>/RoninSave.exe RONIN_GODOT_HOME=<scratch>/.godot-home bash "$GODOT_ISO" --headless -s res://tests/bench.gd
```
