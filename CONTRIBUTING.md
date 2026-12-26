# Contributing

Thank you for helping. Ronin Save is a small library whose main promise is robustness, so changes come
with tests, and file format changes come with fixtures.

## Set up

You need Godot 4.5.1 or a later 4.5 release (the official build). Nothing else.

```sh
git clone <this repository> ronin-save
cd ronin-save
godot --headless --path . --import        # registers the RSave* class names; run it after adding a class
godot --headless --path . -s res://tests/run_tests.gd
```

The suite took 34 to 81 seconds on the reference machine, depending on how busy its disk was. It prints
one line per test, writes `tests/last-run.txt`, and exits with the number of failures. Run one suite
with `-- --only=codec` (or `container`, `atomic`, `schema`, `migration`, `store`, `limits`, `legacy`,
`manager`, `demo`, `fuzz`, `package`). Open the project in the editor and press F5 to see the demo.

A change to the code of docs/ADOPTION.md, "Moving a game's own save files into Ronin Save", also
needs `bash tests/check_adoption_guide.sh`, which compiles and runs the guide's marked code blocks in an
empty project with the addon (it uses `$GODOT`, or `godot` on the PATH).

## What a change needs

* **Typed GDScript.** Give every variable and function a type, as the existing code does.
* **No engine messages.** The library must not make Godot print errors on any input, apart from the three
  engine messages listed in SECURITY.md. Report problems through `RSaveResult` or the codec's `error` and
  `error_detail`.
* **A test for every behaviour you add or fix.** Tests live in `tests/test_*.gd`, one suite per area.
  Each test method starts with `test_` and uses `ok`, `same` and `code` from `tests/test_case.gd`. Any
  engine error during a test fails it. A test may `await` frames of the running scene tree, as the
  demo's input test does.
* **Fixed seeds** for anything random, and print the seed and the count in a `note()`.
* **Docs** in the same change: `docs/API.md` for a public API change, `ARCHITECTURE.md` for a format or
  flow change, `CHANGELOG.md` always.

## File format changes

The `.rsav` layout and the value tags in `codec.gd` are a file format that players' saves depend on.

* Never renumber a tag or reuse a header field.
* A new value type gets a new tag. A new header field goes after byte 104 and raises the container
  version.
* Add a fixture written by the new format to `tests/fixtures/`, and keep every old fixture loading.
* Explain the change in `docs/DECISIONS.md`.

## Benchmarks

If a change can affect speed, run `godot --headless --path . -s res://tests/bench.gd` before and after,
on the same machine, and put both numbers in the pull request. Do not edit `tests/bench-last-run.txt`
by hand.

## Pull requests

* Keep each pull request to one subject.
* Fill in the template: what changed, why, how it was tested.
* By contributing, you agree that your contribution is licensed under the MIT licence of this project.
* Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting bugs

Use the bug report template. A save file that shows the problem helps most. Remove anything private
from it first; the JSON export (`export_json`) shows what a save contains. Report security problems
privately, as [SECURITY.md](SECURITY.md) explains.
