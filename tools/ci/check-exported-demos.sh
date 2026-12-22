#!/usr/bin/env bash
# Check that the demo launcher discovers every demo inside an exported pack (#300).
# Usage: GODOT=/path/to/godot check-exported-demos.sh <game.pck> [project_dir: default godot]
set -euo pipefail

pack="$(realpath "${1:?exported .pck}")"
project_dir="${2:-godot}"
probe="$(realpath "$(dirname "$0")/check-exported-demos.gd")"
expected=$(find "$project_dir/demo" -mindepth 2 -maxdepth 2 -name demo_entry.tres | wc -l)
# Run outside the project so res:// is the pack, not the source tree.
cd "$(mktemp -d)"
"${GODOT:?set GODOT to the pinned Godot .NET editor}" --headless --main-pack "$pack" -s "$probe" -- "$expected"
echo "Exported pack lists all $expected demos"
