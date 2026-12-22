#!/usr/bin/env bash
# Tests for the release helpers (M7-04): version agreement, release notes, and package layout, and
# the development build helpers (#284): version computation, stamping, and release notes.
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

# Development builds (#284). Each scenario runs in a throwaway repository holding a copy of the
# helpers, so the tags and commits it needs never touch this one.
semver_lt() { # <a> <b>: SemVer 2.0 precedence, a < b
	python3 -I - "$1" "$2" <<'PY'
import sys
def key(v):
    core, _, pre = v.partition("-")
    ids = [(0, int(i), "") if i.isdigit() else (1, 0, i) for i in pre.split(".")] if pre else []
    return [int(x) for x in core.split(".")], (0, ids) if pre else (1, [])
sys.exit(0 if key(sys.argv[1]) < key(sys.argv[2]) else 1)
PY
}
expect_ok   "semver: a pre-release sorts below its release" semver_lt 0.1.0-dev.5 0.1.0
expect_fail "semver: a release does not sort below its pre-release" semver_lt 0.1.0 0.1.0-dev.5
mini_repo() { # <dir> <plugin.cfg version>: a repository with the helpers and one commit
	mkdir -p "$1/godot/addons/cohors" "$1/tools"
	cp -R "$here" "$1/tools/release"
	printf '[plugin]\n\nversion="%s"\n' "$2" > "$1/godot/addons/cohors/plugin.cfg"
	git -C "$1" init -q
	git -C "$1" add -A
	mini_commit "$1" "First change"
}
mini_commit() { # <dir> <subject>
	git -C "$1" -c user.name=t -c user.email=t@invalid -c commit.gpgsign=false commit -q --allow-empty -m "$2"
}
expect_version() { # <name> <expected> <dev-version.sh args...>
	local n="$1" want="$2" got; shift 2
	got="$("$@" 2>/dev/null)"
	[[ "$got" == "$want" ]] && ok "$n ($got)" || fail "$n: got '$got', want '$want'"
}
dev="$work/dev"; mini_repo "$dev" 0.1.0
expect_version "dev version without a stable tag" 0.1.0-dev.7 "$dev/tools/release/dev-version.sh" 7
git -C "$dev" tag v0.1.0-rc.1
expect_version "dev version ignores a pre-release tag" 0.1.0-dev.7 "$dev/tools/release/dev-version.sh" 7
git -C "$dev" tag v0.1.0
expect_version "dev version after the stable tag takes the next patch" 0.1.1-dev.8 "$dev/tools/release/dev-version.sh" 8
expect_ok "dev version sorts above the stable release it follows" \
	semver_lt 0.1.0 "$("$dev/tools/release/dev-version.sh" 8)"
git -C "$dev" tag v0.1.1
expect_version "dev version skips every released patch" 0.1.2-dev.9 "$dev/tools/release/dev-version.sh" 9
mkdir -p "$work/rc"; mini_repo "$work/rc" 0.2.0-rc.1
expect_version "dev version uses the numeric core of a pre-release" 0.2.0-dev.3 "$work/rc/tools/release/dev-version.sh" 3
expect_ok "later dev builds sort higher" semver_lt "$("$dev/tools/release/dev-version.sh" 9)" "$("$dev/tools/release/dev-version.sh" 10)"
expect_ok "dev builds sort below the release of their base" semver_lt "$("$work/rc/tools/release/dev-version.sh" 99)" 0.2.0
for bad in 0 -1 abc 07; do
	expect_fail "dev version rejects build number '$bad'" "$dev/tools/release/dev-version.sh" "$bad"
done

# Release notes: changes since the last stable tag, or the recent merges while there is none.
mini_commit "$dev" "Second change"
notes="$("$dev/tools/release/dev-release-notes.sh" 0.1.2-dev.9 HEAD 2026-01-02T03:04Z rluders/cohors)"
sha="$(git -C "$dev" rev-parse HEAD)"
[[ "$notes" == *"## Changes since v0.1.1"* && "$notes" == *"Second change"* && "$notes" != *"First change"* ]] \
	&& ok "dev notes list the changes since the stable tag" || fail "dev notes list the changes since the stable tag"
[[ "$notes" == *"Development build, not a release"* && "$notes" == *"unsigned and not notarized"* ]] \
	&& ok "dev notes carry the warning" || fail "dev notes carry the warning"
[[ "$notes" == *"\`0.1.2-dev.9\`"* && "$notes" == *"/commit/$sha)"* && "$notes" == *"2026-01-02T03:04Z"* ]] \
	&& ok "dev notes name version, commit and date" || fail "dev notes name version, commit and date"
[[ "$notes" == *"cohors-0.1.2-dev.9.zip"* && "$notes" == *"releases/latest"* ]] \
	&& ok "dev notes explain install and the way back" || fail "dev notes explain install and the way back"
notes="$("$work/rc/tools/release/dev-release-notes.sh" 0.2.0-dev.3 HEAD 2026-01-02T03:04Z)"
[[ "$notes" == *"Recent changes (there is no stable release yet)"* && "$notes" == *"First change"* ]] \
	&& ok "dev notes list recent merges without a stable tag" || fail "dev notes list recent merges without a stable tag"
expect_fail "dev notes fail for an unknown commit" "$dev/tools/release/dev-release-notes.sh" 0.1.2-dev.9 0000000 x

# Stamping a clone of this repository: every version file agrees and the package carries it.
if git -C "$root" ls-files --error-unmatch godot/addons/cohors/README.md >/dev/null 2>&1; then
	clone="$work/clone"
	git clone -q "$root" "$clone"
	rm -rf "$clone/tools/release"; cp -R "$here" "$clone/tools/release"
	dv=9.8.7-dev.42
	expect_fail "stamp rejects a version that is not a dev version" \
		"$clone/tools/release/stamp-version.sh" 9.8.7 "$sha" 2026-01-02T03:04Z
	before="$(git -C "$clone" rev-parse HEAD)"
	"$clone/tools/release/stamp-version.sh" "$dv" 0123456789abcdef 2026-01-02T03:04Z --commit >/dev/null 2>&1 \
		&& ok "stamp succeeds" || fail "stamp succeeds"
	expect_version "stamped files agree on the dev version" "$dv" "$clone/tools/release/check-version.sh"
	grep -q '^project(cohors_native VERSION 9.8.7 ' "$clone/native/CMakeLists.txt" \
		&& ok "stamp gives CMake the numeric core" || fail "stamp gives CMake the numeric core"
	[[ "$(git -C "$clone" rev-parse HEAD^)" == "$before" && -z "$(git -C "$clone" status --porcelain -- godot native CHANGELOG.md)" ]] \
		&& ok "stamp records one local commit" || fail "stamp records one local commit"
	"$clone/tools/release/package-addon.sh" "$dv" "$native" "$work/dev-out" >/dev/null 2>&1 \
		&& ok "dev package builds" || fail "dev package builds"
	dzip="$work/dev-out/cohors-$dv.zip"
	cfg="$(python3 -I -c "import sys,zipfile;print(zipfile.ZipFile(sys.argv[1]).read('addons/cohors/plugin.cfg').decode())" "$dzip" 2>/dev/null)"
	grep -qx "version=\"$dv\"" <<<"$cfg" && ok "dev package plugin.cfg carries $dv" || fail "dev package plugin.cfg carries $dv"
	info="$(python3 -I -c "import sys,zipfile;print(zipfile.ZipFile(sys.argv[1]).read('addons/cohors/build-info.txt').decode())" "$dzip" 2>/dev/null)"
	[[ "$info" == *"version=$dv"* && "$info" == *"commit=0123456"* && "$info" == *"date=2026-01-02T03:04Z"* ]] \
		&& ok "dev package has build-info.txt" || fail "dev package has build-info.txt"
	# The macOS runner has BSD sed: no in-place edit without a suffix, no GNU regex extensions.
	# Approximate it with a sed that refuses -i and runs GNU sed in POSIX mode.
	if real_sed="$(command -v sed)" && "$real_sed" --posix q </dev/null >/dev/null 2>&1; then
		shim="$work/posix-sed"; mkdir -p "$shim"
		cat > "$shim/sed" <<SHIM
#!/usr/bin/env bash
for a in "\$@"; do [[ "\$a" == -i* ]] && { echo "sed: -i is not portable" >&2; exit 1; }; done
exec "$real_sed" --posix "\$@"
SHIM
		chmod +x "$shim/sed"
		posix_clone="$work/posix-clone"
		git clone -q "$root" "$posix_clone"
		rm -rf "$posix_clone/tools/release"; cp -R "$here" "$posix_clone/tools/release"
		PATH="$shim:$PATH" "$posix_clone/tools/release/stamp-version.sh" "$dv" 0123456789abcdef 2026-01-02T03:04Z >/dev/null 2>&1 \
			&& ok "stamp works with a POSIX-only sed (macOS)" || fail "stamp works with a POSIX-only sed (macOS)"
		grep -qx "application/short_version=\"$dv\"" "$posix_clone/godot/export_presets.cfg" \
			&& grep -qx "application/version=\"$dv\"" "$posix_clone/godot/export_presets.cfg" \
			&& ok "POSIX stamp sets both macOS export versions" || fail "POSIX stamp sets both macOS export versions"
	else
		echo "skip - POSIX sed check needs GNU sed --posix"
	fi
	expect_ok "stamping a clone leaves this checkout alone" "$here/check-version.sh"
	[[ ! -e "$root/godot/addons/cohors/build-info.txt" ]] && ok "no build-info.txt in this checkout" || fail "no build-info.txt in this checkout"
else
	echo "skip - dev package tests need the addon README committed"
fi
exit $((failures > 0))
