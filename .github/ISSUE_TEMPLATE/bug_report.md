---
name: Bug report
about: A save that did not load, loaded wrong data, or a call that misbehaved
title: ""
labels: bug
---

**What happened**
What you did, what you expected, and what happened instead.

**The result object**
For a failed save or load, paste `result.error_name()`, `result.detail`, `result.recovered_from` and
`result.attempts` (print the `RSaveResult`).

**A file that shows it**
If you can, attach the `.rsav` file (and its `.bak`). Remove anything private first; `export_json` shows
what a save contains. If the file must stay private, say so and we will ask for what we need.

**Environment**
- Ronin Save version:
- Godot version (Help > About, or `--version`):
- Operating system:
- Encoding and compression settings, if you changed them:

**Security**
If this could let a crafted save harm a player (run code, use unbounded memory), do not file it here;
follow SECURITY.md instead.
