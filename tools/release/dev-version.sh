#!/usr/bin/env bash
# Prints the version of a development build (#284): <base>-dev.<N>.
# <base> is the numeric core of the plugin.cfg version (0.1.0 for 0.1.0 or 0.1.0-rc.1). While the
# stable tag v<base> exists, the patch is raised (0.1.0 -> 0.1.1), so a development build never sorts
# below the stable release it follows. <N> is an always-increasing build number (the workflow run
# number); it orders development builds of the same base.
# Needs the stable tags in the clone (CI checks out with fetch-depth: 0).
# Usage: dev-version.sh <build_number> [repo_dir: default this repository]
set -euo pipefail
number="${1:?build number}"
repo="${2:-$(cd "$(dirname "$0")/../.." && pwd)}"
[[ "$number" =~ ^[1-9][0-9]*$ ]] || { echo "::error::build number '$number' is not a positive integer" >&2; exit 1; }

version="$(sed -n 's/^version="\([^"]*\)"$/\1/p' "$repo/godot/addons/cohors/plugin.cfg")"
core='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$'
[[ "$version" =~ $core ]] || { echo "::error::plugin.cfg version '$version' is not SemVer" >&2; exit 1; }
major="${BASH_REMATCH[1]}" minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"

tags="$(git -C "$repo" tag --list 'v*')" || { echo "::error::cannot list the tags of $repo" >&2; exit 1; }
while grep -qxF "v$major.$minor.$patch" <<<"$tags"; do
	patch=$((patch + 1))
done
echo "$major.$minor.$patch-dev.$number"
