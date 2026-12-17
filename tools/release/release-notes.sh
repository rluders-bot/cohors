#!/usr/bin/env bash
# Writes the release notes for a version: its CHANGELOG.md section plus links to the full changelog
# and the install guide (M7-04). Usage: release-notes.sh <version> [repo: default rluders/cohors]
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${1:?version}"
repo="${2:-rluders/cohors}"

section="$(awk -v v="$version" '
	$0 ~ "^## \\[" v "\\]" { on = 1; next }
	on && /^## / { exit }
	on { print }
' "$root/CHANGELOG.md")"
[[ -n "${section//[[:space:]]/}" ]] || { echo "CHANGELOG.md has no notes for $version" >&2; exit 1; }

cat <<NOTES
$section

---

- Full changelog and the \`0.x\` versioning policy: https://github.com/$repo/blob/v$version/CHANGELOG.md
- Install: unzip \`cohors-$version.zip\` into your Godot 4.8 .NET project root, then follow
  https://github.com/$repo/blob/v$version/docs/release.md#install-the-package
- Desktop builds are the demo launcher, **unsigned and not notarized** (see docs/release.md).
NOTES
