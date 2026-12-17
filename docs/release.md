# Releases and the `0.x` package

A tagged commit produces a **draft** GitHub release with the addon package and three desktop demo
builds (M7-04). The workflow is [`release.yml`](../.github/workflows/release.yml); the helper
scripts are in [`tools/release/`](../tools/release).

`tools/release/test-release-scripts.sh` tests the helpers (version agreement, release notes, package layout
and reproducibility); `Godot CI` runs it on every pull request.

## What a release contains

| Asset | Content |
|---|---|
| `cohors-<version>.zip` | The addon package: `addons/cohors/` (sources, C# modules, license, README, native extension). |
| `cohors-demo-<version>-linux-x86_64.zip`, `-windows-x86_64.zip`, `-macos-universal.zip` | Desktop exports of the demo launcher (`godot/demo/`). |
| `CHANGELOG.md`, `SHA256SUMS` | The changelog at the tag and checksums of every zip. |

The release notes are the changelog section for the version plus links to the full changelog and the
install guide.

## Versioning policy

SemVer with `0.x` until `1.0.0` (ADR-023, [CHANGELOG.md](../CHANGELOG.md)): breaking changes are
allowed in minor versions and listed in the changelog. The version lives in
`godot/addons/cohors/plugin.cfg`; `godot/project.godot` (`config/version`),
`godot/RTSFramework.csproj` (`<Version>`), the macOS `application/short_version` and
`application/version` in `godot/export_presets.cfg`, and the `## [version]` heading in `CHANGELOG.md`
must equal it. `native/CMakeLists.txt` (`project(... VERSION)`) takes only numeric components, so it
carries the numeric core (`0.1.0` for `0.1.0-rc.1`). The tag is `v<version>`. A suffix such as
`-rc.1` makes the GitHub release a pre-release.

## Release steps

1. In one PR: set the version in the places above, change `## [x.y.z] - Unreleased` to the
   date, and make sure the changelog lists every user-visible change. Run
   `tools/release/check-version.sh` locally.
2. Merge it; make sure `Godot CI` is green on `main`.
3. **Rehearse before tagging.** Run *Actions > Release > Run workflow* on `main` and wait for every
   job to pass, in particular the Windows and macOS native builds and the macOS export, which `Godot
   CI` does not cover (the first release must not be their first run). Download the `release-assets`
   artifact and spot-check it. Fix any failure in a PR and rehearse again.
4. Tag and push, with `V` set to the version being released (the commands stop if `V` is empty):
   `git tag -s "v${V:?set V}" -m "Cohors $V" && git push origin "v$V"`.
5. The `Release` workflow checks that tag and files agree, builds and tests the native extension on
   Linux, Windows, and macOS, runs the GDScript and C# tests with the extension, packages the addon,
   runs the clean-install check, exports the three desktop builds, and creates the draft release.
6. Open the draft, download the package and one desktop build, then **publish**. Publishing is manual.
7. Optional: submit the package to the Godot Asset Library (see below).

To rehearse without a tag, run the workflow by hand (*Actions > Release > Run workflow*): everything
runs and the assets are uploaded as the `release-assets` workflow artifact, but no release is created.

**Reproducible from a clean checkout.** The workflow uses only the repository, the pinned toolchain
([`setup-toolchain.sh`](../tools/ci/setup-toolchain.sh), checksum-verified), and the pinned
godot-cpp and Catch2 tarballs (SHA-256 in `native/CMakeLists.txt`). The package zip has sorted
entries and fixed timestamps; the compiled libraries are not bit-for-bit reproducible across
toolchain updates.

## Install the package

1. Unzip `cohors-<version>.zip` into the root of a Godot 4.8 .NET project, so that
   `addons/cohors/plugin.cfg` exists.
2. Build the C# assembly once (*Build* in the editor, or `dotnet build`). The addon ships its C#
   sources; they are compiled into the project's own assembly, so the `.csproj` needs to be a Godot
   4.8 .NET project on .NET 10.
3. Enable *Cohors* under *Project > Project Settings > Plugins*.

**Clean-install check.** `tools/release/clean-install-check.sh <zip>` creates an empty project,
installs the package, builds the C# assembly, imports headless, and runs the demo launcher; the
release job runs it before exporting.

## The native extension, per platform

`addons/cohors/native/cohors_native.gdextension` lists one library per platform and build type under
`native/bin/`, built by the `native` jobs on a matching runner (Linux x86_64, Windows x86_64, macOS
universal): `template_debug` for the editor and debug exports, `template_release` for release
exports. Godot selects the entry from the running platform and build type; nothing is configured by
hand. Exports keep the matching library next to the game (the export presets no longer exclude
`addons/cohors/native`). If the extension fails to load, the C# kernels run instead in `Auto` mode; a backend set to `Native`
fails when the extension is missing (ADR-026, ADR-028). Native binaries are never committed: `godot/addons/cohors/native/` is git-ignored and the
package script refuses to build when any listed library is missing.

## Asset Library notes

The package is a plain zip with `addons/cohors/` at its root, the layout the Asset Library installer
expects. Before submitting, check the current limits at the Asset Library guidelines: the package
script fails above 100 MiB, and a Library entry needs the repository URL, the tag as version, the
MIT license, and the Godot version (4.8). Submission is a manual step by a maintainer; this task
does not automate it.

## Rollback

- **Before publishing:** delete the draft release and the tag
  (`git push --delete origin "v${V:?set V}" && git tag -d "v$V"`, with `V` set to the version of the failed
  draft), fix, and tag again. Cancel any run of that tag still in progress first; the draft step also
  refuses a tag that no longer points at the commit the run built.
- **After publishing, a bad release:** mark it as a pre-release or delete it on GitHub so the
  "latest" link moves back, then release a patch (`0.1.1`) with the fix and a changelog entry under
  **Fixed**. Do not move or reuse a published tag: users and the Asset Library cache by tag.
- **Users:** reinstall the previous `cohors-<version>.zip` over `addons/cohors/` (delete the folder
  first) and rebuild the C# assembly.
- If the Asset Library entry was submitted, edit it to the previous tag.

## Known gaps

- **No code signing, no macOS notarization.** The Windows `.exe` is unsigned (SmartScreen warns on
  first run). The macOS app and its native `.dylib` are unsigned and not notarized: Gatekeeper blocks
  the first launch; users must right-click *Open* or run `xattr -dr com.apple.quarantine <app>`.
  Signing needs an Apple Developer account and certificates, which the project does not have. Unsigned
  builds boot, so this does not block the release.
- The macOS export is produced on Linux and has not been run on Apple hardware by this pipeline.
- Consoles, Steam, and other stores are out of scope.
