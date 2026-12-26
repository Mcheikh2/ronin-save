#!/usr/bin/env bash
# tests/check_adoption_guide.sh [work-folder]
#
# Compiles and runs the code of docs/ADOPTION.md, "Moving a game's own save files into Ronin Save", the
# way a game uses it. The code blocks marked <!-- guide-check: ready --> (statements for the start of the
# game) and <!-- guide-check: script --> (functions and constants) are copied verbatim into the script of
# the main scene of an empty project, which has this repository's addons/ronin_save/ and the RoninSave
# autoload. A small harness around them, not from the guide:
#   * writes three old save files as an old version of a game left them (one of them cut short);
#   * starts the game twice: the first start imports two files, refuses the cut one and writes the
#     ledger; the second start writes nothing;
#   * checks the old files' SHA-256 before and after, the slots' data and titles, and the autosave;
#   * lowers max_values below an imported save and loads it with the guide's load_game().
# The game's own loader is a stand-in (OldSaveIO below). Prints one line per check, then
# "guide check: N passed, M failed", and exits 0 only when every check passed and Godot printed no
# error and no warning other than the guide's own for the cut file. Guide code that does not compile
# stops the check after the import, with the parse error and exit 1.
#
# Godot 4.5: $GODOT_ISO (the RONIN studio's wrapper, which keeps user:// inside the work folder) when it
# is set, else $GODOT, else godot on the PATH. Outside the studio, user:// is Godot's usual folder for
# the project "Ronin Save guide check".
# The work folder (default: scratch/guide-check, which .gitignore ignores) is deleted and made again.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="${1:-$repo/scratch/guide-check}"
guide="$repo/docs/ADOPTION.md"

if [ -e "$work" ] && [ -n "$(ls -A "$work" 2>/dev/null)" ] && [ ! -e "$work/.guide-check" ]; then
  # Never delete a folder this script did not make.
  echo "check_adoption_guide: $work is not empty and was not made by this script; give a new folder" >&2
  exit 2
fi
rm -rf "$work"
mkdir -p "$work/project/addons" "$work/tmp"
: > "$work/.guide-check"
# Inside a Godot project (the default folder is in this one), keep the editor from importing the copy of
# the addon: a second set of RSave* class names would break the project's own scripts.
: > "$work/.gdignore"
work="$(cd "$work" && pwd)"
export TMP="$work/tmp" TEMP="$work/tmp" TMPDIR="$work/tmp"
proj="$work/project"

if [ -n "${GODOT_ISO:-}" ]; then
  godot_cmd=(bash "$GODOT_ISO")
  export RONIN_GODOT_HOME="$work/godot-home"
else
  godot_cmd=("${GODOT:-godot}")
fi
limit=()
if command -v timeout > /dev/null 2>&1; then limit=(timeout 300); fi

# The marked blocks, verbatim.
awk -v ready="$work/ready.part" -v script="$work/script.part" '
  { sub(/\r$/, "") }
  /^<!-- guide-check: (ready|script) -->$/ { kind = $3; armed = 1; next }
  armed && /^```gdscript$/ { inside = 1; armed = 0; blocks++; next }
  inside && /^```$/ { inside = 0; print "" > (kind == "ready" ? ready : script); next }
  inside { print > (kind == "ready" ? ready : script) }
  END { print blocks " marked blocks" > "/dev/stderr" }
' "$guide"
[ -s "$work/ready.part" ] && [ -s "$work/script.part" ] || { echo "check_adoption_guide: no marked blocks in $guide" >&2; exit 2; }

cp -r "$repo/addons/ronin_save" "$proj/addons/"

cat > "$proj/project.godot" <<'EOF'
config_version=5

[application]

config/name="Ronin Save guide check"
run/main_scene="res://boot.tscn"
config/features=PackedStringArray("4.5")

[autoload]

RoninSave="*res://addons/ronin_save/save_manager.gd"

[editor]

import/use_multiple_threads=false
EOF

cat > "$proj/boot.tscn" <<'EOF'
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://boot.gd" id="1_boot"]

[node name="Boot" type="Node"]
script = ExtResource("1_boot")
EOF

# A stand-in for a game's own loader of its old JSON saves.
cat > "$proj/old_save_io.gd" <<'EOF'
class_name OldSaveIO
extends RefCounted
## Stand-in for a game's own loader (tests/check_adoption_guide.sh).


class Game:
	extends RefCounted
	var day := 0
	var gold := 0
	var party: Array[String] = []

	func to_dict() -> Dictionary:
		return {"day": day, "gold": gold, "party": party.duplicate()}


static func from_dict(d: Dictionary) -> Game:
	if not d.has("day") or not d.has("gold"):
		return null
	var g := Game.new()
	g.day = int(d["day"])
	g.gold = int(d["gold"])
	for who in d.get("party", []):
		g.party.append(str(who))
	return g
EOF

{
  cat <<'EOF'
extends Node
## Made by tests/check_adoption_guide.sh: the code blocks of docs/ADOPTION.md marked guide-check,
## verbatim, with a harness (_check_guide and the helpers at the end) that is not part of the guide.

const GAME_VERSION := "2.0.0"


func _ready() -> void:
EOF
  while IFS= read -r line; do
    if [ -n "$line" ]; then printf '\t%s\n' "$line"; fi
  done < "$work/ready.part"
  printf '\t_check_guide.call_deferred()\n\n\n'
  cat "$work/script.part"
  cat <<'EOF'

# ------------------------------------------------------------------- harness (not from the guide)

const OLD := "user://saves"
var _passed := 0
var _failed := 0


func _check_guide() -> void:
	var want_1 := {"day": 12, "gold": 340, "party": ["Ines", "Tomas"] as Array[String]}
	var want_auto := {"day": 13, "gold": 351, "party": ["Ines"] as Array[String]}
	_put(OLD + "/slot_1.json", "{\"day\": 12, \"gold\": 340, \"party\": [\"Ines\", \"Tomas\"]}")
	_put(OLD + "/slot_2.json", "{\"day\": 3, \"gold\"")
	_put(OLD + "/autosave.json", "{\"day\": 13, \"gold\": 351, \"party\": [\"Ines\"]}")
	var old_sums := _sums(OLD)
	_expect(RoninSave.store.root == "user://ronin_save", "step 2: the store's folder is user://ronin_save")

	import_legacy_saves() # the first start
	var listed := {}
	for e in RoninSave.list_slots(RSaveStore.Sort.SLOT_ID):
		listed[e.slot_id] = e.status_name()
	_expect(listed == {"autosave-0": "OK", "slot-1": "OK"}, "first start: slot_1.json and autosave.json imported, the cut slot_2.json not (%s)" % str(listed))
	var ledger := RoninSave.store.legacy_imports()
	_expect(ledger.size() == 2 and str((ledger.get(OLD + "/slot_1.json", {}) as Dictionary).get("slot")) == "slot-1"
		and str((ledger.get(OLD + "/autosave.json", {}) as Dictionary).get("slot")) == "autosave-0",
		"the ledger lists the two imports (%s)" % str(ledger.keys()))
	var one := RoninSave.load_slot("slot-1")
	_expect(one.ok and RSaveDiff.equal(one.data, want_1), "slot-1 holds what the decoder returned (%s)" % str(one.data))
	_expect(one.meta != null and one.meta.title == "slot_1", "with the title step 4 gives (%s)" % (one.meta.title if one.meta != null else "-"))
	var auto := RoninSave.load_autosave()
	_expect(auto.ok and auto.slot_id == "autosave-0" and RSaveDiff.equal(auto.data, want_auto), "load_autosave continues from autosave.json (%s, %s)" % [auto.error_name(), str(auto.data)])

	var store_sums := _sums(RoninSave.store.root)
	import_legacy_saves() # the second start
	_expect(_sums(RoninSave.store.root) == store_sums, "second start: no file of the store changed (%d files)" % store_sums.size())
	_expect(_sums(OLD) == old_sums, "the three old files are byte for byte as before")

	# Step 6: a later update lowers max_values below the imported slot-1.
	var values: int = one.meta.payload_values if one.meta != null else 0
	RoninSave.store.limits.max_values = values - 1
	var refused := RoninSave.load_slot("slot-1")
	_expect(refused.error == RSaveError.Code.OVER_LIMITS and refused.over_limit == "max_values",
		"max_values lowered to %d: load_slot gives OVER_LIMITS on max_values (%s %s)" % [values - 1, refused.error_name(), refused.over_limit])
	var loaded := load_game("slot-1")
	_expect(loaded.ok and RSaveDiff.equal(loaded.data, want_1), "load_game loads it with limits_of_1_0() (%s)" % loaded.error_name())
	_expect(_sums(RoninSave.store.root) == store_sums, "and no file of the store changed")
	RoninSave.store.limits = RSaveLimits.new()

	print("guide check: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(_failed)


func _expect(condition: bool, what: String) -> void:
	if condition:
		_passed += 1
		print("ok    " + what)
	else:
		_failed += 1
		print("FAIL  " + what)


func _put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## {path: SHA-256} of every file under dir.
func _sums(dir: String) -> Dictionary:
	var out := {}
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		out[dir.path_join(f)] = FileAccess.get_sha256(dir.path_join(f))
	for sub in d.get_directories():
		out.merge(_sums(dir.path_join(sub)))
	return out
EOF
} > "$proj/boot.gd"

cd "$proj"
set +e
"${limit[@]}" "${godot_cmd[@]}" --headless --path . --import > "$work/import.txt" 2>&1
import_code=$?
set -e
if [ "$import_code" -ne 0 ] || grep -qE "^(SCRIPT ERROR|ERROR)" "$work/import.txt"; then
  # The guide's code does not compile (or the import failed): a run would only wait for the time limit,
  # because a main scene without its script never quits.
  grep -E -A1 "^(SCRIPT ERROR|ERROR)" "$work/import.txt" || true
  echo "check_adoption_guide: the import failed or printed errors (exit $import_code), see $work/import.txt"
  exit 1
fi
# The checks run in one deferred call and end with quit(); --quit-after stops a run that never gets
# there (a script error at run time) after a few hundred frames instead of the time limit.
set +e
"${limit[@]}" "${godot_cmd[@]}" --headless --path . --quit-after 600 > "$work/run.txt" 2>&1
run_code=$?
set -e

cat "$work/run.txt"
problems=0
unexpected="$(grep -E "^(SCRIPT ERROR|ERROR|WARNING)" "$work/run.txt" | grep -v "^WARNING: legacy save user://saves/slot_2.json not imported: DECODE_FAILED" || true)"
if [ -n "$unexpected" ]; then
  echo "check_adoption_guide: unexpected engine messages:"
  echo "$unexpected"
  problems=1
fi
if ! grep -qE "^guide check: [0-9]+ passed, 0 failed$" "$work/run.txt" || [ "$run_code" -ne 0 ]; then
  echo "check_adoption_guide: the guide's code did not pass (exit $run_code)"
  problems=1
fi
if [ "$problems" -eq 0 ]; then echo "check_adoption_guide: OK"; fi
exit "$problems"
