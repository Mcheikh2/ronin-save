# Roadmap

This list is a plan, not a promise. It is ordered by what users of 0.2.0 are most likely to need.
0.2.0 (2026-12-26) added the legacy importer and kept saves over lowered limits; see CHANGELOG.md.

## Next (0.3)

* **Adoption in the RONIN games.** Move the games to Ronin Save as described in docs/ADOPTION.md
  ("Moving a game's own save files into Ronin Save", with `import_legacy`). Startup Wars or Agent Arena
  are the smallest. Fix whatever the real use shows.
* **Saving in the background.** Encode on the main thread, then compress and write on a
  `WorkerThreadPool` task, with one write per slot at a time. Nothing has been tested from threads yet.
* **Faster JSON-form float encoding.** The encoder tries up to three texts per float. It could try the
  shortest first and stop at the first that reads back exactly. Today a float in a plain Array costs
  about 8 to 13 microseconds in the JSON form.
* **A slot-list UI example.** A small, themable scene that lists slots with thumbnails, for games to copy.

## Later

* **Signed saves.** An optional HMAC with a key the game provides, for games that want to detect
  edits, with the limits of a key stored on the player's machine stated plainly.
* **Encryption** as an optional payload transform, after signing.
* **Other storage backends.** A store interface so a game can keep slots somewhere other than files
  (for example a platform's cloud save), with the same recovery rules.
* **Tests on Linux and macOS.** The CI workflow is written but has not run. The rename behaviour that
  the writer works around is specific to Windows, and other systems may differ in other ways.
* **An editor dock** for looking at `.rsav` files and running dry runs from the editor. That would be the
  first reason for a `plugin.cfg`.

## Not planned

* Saving Objects, Nodes or Resources directly. A game saves the plain data they hold, which is what
  keeps loading safe.
* Loading Godot resources (`.tres`, `.res`) as saves.
