# Third-party notices

Ronin Save itself is MIT licensed (see LICENSE). The library in `addons/ronin_save/` contains no
third-party code or assets and has no runtime dependency except the Godot engine.

Since 0.2.0, `addons/ronin_save/` also carries a copy of `LICENSE` and its own
`THIRD_PARTY_NOTICES.md` (and a short `README.md`), so a game that copies only that folder keeps the
licence and the notices. The copy of `LICENSE` is byte-identical to the one at the root (a test,
`tests/test_package.gd`, checks it).

## Bundled with the demo (not part of the addon)

### IBM Plex Mono

* Files: `demo/fonts/IBMPlexMono-Regular.woff2`, `IBMPlexMono-Medium.woff2`, `IBMPlexMono-Bold.woff2`
* Copyright 2017 IBM Corp., with Reserved Font Name "Plex"
* Licence: SIL Open Font License 1.1, full text in `demo/fonts/OFL.txt`
* Source: the npm package `@ibm/plex-mono` 2.5.0 (https://github.com/IBM/plex). It was fetched on
  2026-12-25 with `npm pack @ibm/plex-mono@2.5.0` and unpacked by hand; no install scripts ran.
  * Package tarball SHA-256: `55b5ffcfcd5e9db36ef2070b2b07a573434ca02c6f3be2b921c0b88fff29acad`
  * `IBMPlexMono-Regular.woff2` SHA-256: `ba204497f16b6d334cee9d1e963a831b73e3a56e1d6300a8489d18df7214b350`
  * `IBMPlexMono-Medium.woff2` SHA-256: `33faf307fa6031fb4062276d7320a6d632de890cbb347576fd80cfa01077bc25`
  * `IBMPlexMono-Bold.woff2` SHA-256: `ea576f38d05cc44cca48c45314984beb8cc1d2b886f58e1dce99f15dc344eb1d`
* The font files are unmodified.

## Studio tooling in the repository (not part of the addon)

### RoninCapture

`addons/ronin_capture/ronin_capture.gd` is the RONIN Labs screenshot helper, copied unchanged from the
studio's shared tools. The demo uses it only when it is started with `--ronin-shots=<folder>`, to save
real in-engine screenshots. It is RONIN Labs code under the same MIT licence. Games that use Ronin Save
do not need it.

## Not bundled

* **Godot Engine** 4.5.1 (MIT, https://godotengine.org) is needed to run the library, the demo and the
  tests. It is not included here.
* The **Contributor Covenant** 2.1 text in CODE_OF_CONDUCT.md is used under CC BY 4.0
  (https://www.contributor-covenant.org).
