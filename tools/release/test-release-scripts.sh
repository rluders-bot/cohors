#!/usr/bin/env bash
# Tests for the release helpers (M7-04): version agreement, release notes, and package layout.
# Needs no engine. Usage: test-release-scripts.sh
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
here="$root/tools/release"
failures=0
ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }
expect_ok()   { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else fail "$n"; fi; }
expect_fail() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then fail "$n"; else ok "$n"; fi; }

version="$("$here/check-version.sh")" || { echo "FAIL - files disagree on the version"; exit 1; }
ok "version files agree ($version)"
expect_ok   "matching tag accepted"  "$here/check-version.sh" "v$version"
expect_fail "mismatching tag rejected" "$here/check-version.sh" "v9.9.9"
expect_fail "tag without v rejected"   "$here/check-version.sh" "$version"

notes="$("$here/release-notes.sh" "$version" rluders/cohors)"
[[ "$notes" == *"blob/v$version/CHANGELOG.md"* ]] && ok "release notes link the changelog" || fail "release notes link the changelog"
expect_fail "release notes fail for an unknown version" "$here/release-notes.sh" 9.9.9

# Package layout with fake native libraries (no binaries are committed).
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
native="$work/native"; mkdir -p "$native/bin"
cp "$root/native/godot_extension/cohors_native.gdextension" "$native/"
sed -n 's/^[a-z0-9_]\+\.[a-z0-9_.]\+ = "res:\/\/addons\/cohors\/native\/\(.*\)"$/\1/p' "$native/cohors_native.gdextension" |
	while read -r lib; do echo fake > "$native/$lib"; done
if git -C "$root" ls-files --error-unmatch godot/addons/cohors/README.md >/dev/null 2>&1; then
	"$here/package-addon.sh" "$version" "$native" "$work/out" >/dev/null 2>&1 && ok "package builds" || fail "package builds"
	zip="$work/out/cohors-$version.zip"
	listing="$(python3 -I -c "import sys,zipfile;print(*zipfile.ZipFile(sys.argv[1]).namelist(),sep=chr(10))" "$zip" 2>/dev/null)"
	for f in addons/cohors/plugin.cfg addons/cohors/LICENSE addons/cohors/README.md \
		addons/cohors/native/cohors_native.gdextension; do
		grep -qx "$f" <<<"$listing" && ok "package has $f" || fail "package has $f"
	done
	grep -q '^addons/cohors/native/bin/libcohors_native\.macos\.template_release\.dylib$' <<<"$listing" \
		&& ok "package has the macOS release library" || fail "package has the macOS release library"
	grep -qv '^addons/cohors/' <<<"$listing" && fail "everything is under addons/cohors/" || ok "everything is under addons/cohors/"
	"$here/package-addon.sh" "$version" "$native" "$work/out2" >/dev/null 2>&1
	cmp -s "$zip" "$work/out2/cohors-$version.zip" && ok "package is reproducible" || fail "package is reproducible"
	for platform in macos linux windows; do
		mkdir -p "$work/hold"
		mv "$native/bin/"*"$platform"*release* "$work/hold/"
		expect_fail "package fails when the $platform release library is missing" \
			"$here/package-addon.sh" "$version" "$native" "$work/out3"
		mv "$work/hold/"* "$native/bin/"
	done
	mv "$native/cohors_native.gdextension" "$work/manifest.bak"
	expect_fail "package fails without the native manifest" "$here/package-addon.sh" "$version" "$native" "$work/out4"
	mv "$work/manifest.bak" "$native/cohors_native.gdextension"
else
	echo "skip - package tests need the addon README committed"
fi
exit $((failures > 0))
