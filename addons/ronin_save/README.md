# Ronin Save 0.2.0

Versioned, checked and recoverable save files for Godot 4.5, in typed GDScript, by RONIN Labs.

* Licence: MIT, in `LICENSE` in this folder. Notices: `THIRD_PARTY_NOTICES.md` in this folder.
* Use: register `res://addons/ronin_save/save_manager.gd` as an autoload (named `RoninSave`), or
  create an `RSaveStore` yourself. There is no plugin to enable.
* Version in code: `RSaveStore.LIBRARY_VERSION`.
* Documentation, examples, tests and the change log live in the Ronin Save repository, not in this
  folder: README.md, docs/API.md, docs/ADOPTION.md (moving a game's own save files to Ronin Save with
  `RSaveStore.import_legacy`), CHANGELOG.md and SECURITY.md.
