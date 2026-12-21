# Changelog

All notable changes to Cohors are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Versioning policy (`0.x`, ADR-023)

Cohors uses [Semantic Versioning](https://semver.org/). Until `1.0.0`:

- A **minor** version (`0.N.0`) may contain breaking changes to the public surface (documented nodes,
  Resources, signals, `EventChannel`s, and the module registry APIs). Every breaking change is listed
  under **Changed** or **Removed** with what to do instead.
- A **patch** version (`0.N.P`) contains only fixes and backward-compatible additions.
- Anything not documented as public is internal and can change in any release.
- `plugin.cfg` is the source of truth for the version; a release tag is `v<version>`.
  `tools/release/check-version.sh` rejects a tag that disagrees with the files.

The release steps and the rollback path are in [docs/release.md](docs/release.md).

## [0.1.0] - Unreleased

First tagged release. Nothing was released before it, so there are no migration notes (ADR-027).

### Added

- The `addons/cohors` addon: core contracts, entities, and feature modules for 2D and 3D, with the C#
  simulation sources and the GDScript editor glue.
- A C++20 native extension (pathfinding, flow fields, spatial hash, steering) for Linux, Windows, and
  macOS; the C# implementations run when it cannot load.
- Release package `cohors-0.1.0.zip` and Windows, Linux, and macOS demo builds.
- A rolling **development build** (`dev` pre-release, `<version>-dev.<N>`) after every merge to `main`
  that changes the addon or the demos. See [docs/release.md](docs/release.md#two-channels).
- **Scale report (M7-05).** 5,000 and 10,000 units measured for the simulation tick and the 2D/3D
  MultiMesh presentation on the shared build VM (headless): tick p95 32.2 ms at 5k (budget 33.3 ms) and
  76.0 ms at 10k (report only). Frame cost, GC, and the reference hardware are not yet measured. Console
  support is **deferred**: no console export was validated.
  [Report](docs/performance/scale/README.md).

### Known gaps

- Desktop builds and macOS libraries are **not code signed and not notarized**. See
  [docs/release.md](docs/release.md#known-gaps).
