#!/usr/bin/env bash
# Builds the installable addon package (M7-04): cohors-<version>.zip with addons/cohors/ at its root,
# so unzipping it into a project root installs the addon. Source files come from git (tracked files
# only, so no import cache or stray artifacts); native binaries come from <native_dir>.
# Usage: package-addon.sh <version> <native_dir> <out_dir>
#   native_dir  directory with the built extension: cohors_native.gdextension and bin/ holding the
#               debug and release library of every platform (linux, windows, macos).
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${1:?version}"
native_dir="${2:?native dir}"
out_dir="${3:?output dir}"
# Asset Library limit: 20 MiB would be tight for native libs; GitHub release assets allow far more.
# Keep the package well below 100 MiB so it stays installable from the Asset Library download path.
max_bytes=$((100 * 1024 * 1024))

# Every platform and target the .gdextension lists must have its library, or a user on that platform
# gets an extension that fails to load.
manifest="$native_dir/cohors_native.gdextension"
[[ -r "$manifest" ]] || { echo "::error::$manifest is missing or unreadable" >&2; exit 1; }
libs="$(sed -n 's/^[a-z0-9_]\+\.[a-z0-9_.]\+ = "res:\/\/addons\/cohors\/native\/\([^"]*\)"$/\1/p' "$manifest")"
[[ -n "$libs" ]] || { echo "::error::$manifest lists no libraries" >&2; exit 1; }
missing=0
while IFS= read -r rel; do
	if [[ ! -f "$native_dir/$rel" ]]; then
		echo "::error::missing native library $rel in $native_dir" >&2
		missing=1
	fi
done <<<"$libs"
[[ $missing -eq 0 ]] || exit 1

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/addons"
git -C "$root" archive --format=tar HEAD godot/addons/cohors | tar -x -C "$stage"
mv "$stage/godot/addons/cohors" "$stage/addons/cohors"
rm -rf "$stage/godot"
cp -R "$native_dir" "$stage/addons/cohors/native"

# The addon ships its own license and README; the version inside must be the version released.
for f in LICENSE README.md plugin.cfg; do
	[[ -f "$stage/addons/cohors/$f" ]] || { echo "::error::addons/cohors/$f missing from the package" >&2; exit 1; }
done
grep -q "^version=\"$version\"$" "$stage/addons/cohors/plugin.cfg" || {
	echo "::error::packaged plugin.cfg is not version $version" >&2; exit 1; }
# Tests, benchmarks and gdUnit4 are not part of the addon folder; refuse if one slipped in.
if find "$stage/addons" -path '*/gdUnit4*' -o -name '*.trx' -o -path '*/.godot/*' | grep -q .; then
	echo "::error::the package contains test or cache files" >&2; exit 1
fi

mkdir -p "$out_dir"
zip_path="$(cd "$out_dir" && pwd)/cohors-$version.zip"
rm -f "$zip_path"
# Sorted entries, fixed timestamps and permissions make the archive reproducible from the same inputs.
python3 -I - "$stage" "$zip_path" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1:3]
names = sorted(os.path.join(d, f)[len(stage) + 1:] for d, _, fs in os.walk(stage) for f in fs)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for n in names:
        info = zipfile.ZipInfo(n, (2000, 1, 1, 0, 0, 0))
        info.external_attr = 0o644 << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(os.path.join(stage, n), "rb") as f:
            z.writestr(info, f.read())
PY

size=$(stat -c %s "$zip_path")
(( size <= max_bytes )) || { echo "::error::package is $size bytes, over the $max_bytes limit" >&2; exit 1; }
echo "Packaged $zip_path ($size bytes)"
