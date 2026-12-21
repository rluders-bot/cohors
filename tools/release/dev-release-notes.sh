#!/usr/bin/env bash
# Writes the release notes of the rolling development build (#284): a warning, the version, commit
# and build date, the changes since the last stable tag (the recent merges while there is none), and
# how to install and go back to a stable version. Needs the history and tags (fetch-depth: 0).
# Usage: dev-release-notes.sh <version> <commit_sha> <build_date> [repo: default rluders/cohors]
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${1:?version}"
commit="${2:?commit sha}"
date="${3:?build date}"
repo="${4:-rluders/cohors}"

commit="$(git -C "$root" rev-parse --verify --quiet "$commit^{commit}")" || {
	echo "::error::commit ${2} is not in this clone" >&2; exit 1; }
short="$(git -C "$root" rev-parse --short=7 "$commit")"
# The newest stable tag (no pre-release suffix) that the commit contains.
stable="$(git -C "$root" tag --merged "$commit" --list 'v[0-9]*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 || true)"
if [[ -n "$stable" ]]; then
	heading="Changes since $stable"
	range="$stable..$commit"
	max=100 # the rest is behind the compare link
	total="$(git -C "$root" rev-list --first-parent --count "$range")"
	more="https://github.com/$repo/compare/$stable...$commit"
else
	heading="Recent changes (there is no stable release yet)"
	range="$commit"
	max=30
	total="$(git -C "$root" rev-list --first-parent --count "$range")"
	more="https://github.com/$repo/commits/$commit"
fi
changes="$(git -C "$root" log --first-parent --max-count="$max" --format='- %s (%h)' "$range")"
[[ -n "$changes" ]] || changes="- No changes since $stable."
(( total > max )) && changes+=$'\n'"- … $((total - max)) older changes: $more"

cat <<NOTES
> [!WARNING]
> **Development build, not a release.** Built automatically from \`main\` after every merge and
> **not tested by hand**. It may break at any time, has no support and no upgrade guarantees, and
> the desktop demos are **unsigned and not notarized**. For anything you depend on, use the
> [latest stable release](https://github.com/$repo/releases/latest).

| | |
|---|---|
| Version | \`$version\` |
| Commit | [\`$short\`](https://github.com/$repo/commit/$commit) |
| Built | $date |

## $heading

$changes

## Install

1. Delete \`addons/cohors/\` from your Godot 4.8 .NET project, if it is there.
2. Unzip \`cohors-$version.zip\` into the project root, build the C# assembly once, and enable
   *Cohors* under *Project > Project Settings > Plugins*
   ([install guide](https://github.com/$repo/blob/$commit/docs/release.md#install-the-package)).
3. \`addons/cohors/build-info.txt\` names the version and commit you installed.

To go back to a stable version, delete \`addons/cohors/\` again, unzip the package of the
[latest stable release](https://github.com/$repo/releases/latest) in its place, and rebuild the C#
assembly. A development build is replaced by the next one: nothing older is kept.
NOTES
