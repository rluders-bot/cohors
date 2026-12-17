# Cohors

A modular real-time strategy framework for Godot 4.8 .NET (2D and 3D). MIT licensed, see `LICENSE`.

This folder is the whole addon. Install it by unzipping the release package (`cohors-<version>.zip`)
into the root of your Godot project, so that it lands at `res://addons/cohors/`, then enable
**Cohors** under *Project > Project Settings > Plugins*.

Requirements: Godot 4.8 .NET and the .NET 10 SDK. The addon's C# sources are in `dotnet/`; they are
compiled into your project's assembly, so your `.csproj` must be a Godot 4.8 .NET project (build it
once after installing). Gameplay modules are in `features/`, contracts in `core/`.

## Native extension

`native/` holds the C++ kernels (pathfinding, flow fields, spatial hash, steering) as one library per
platform and target, listed in `native/cohors_native.gdextension`:

| Platform | Editor / debug export | Release export |
|---|---|---|
| Linux x86_64 | `libcohors_native.linux.template_debug.x86_64.so` | `...template_release.x86_64.so` |
| Windows x86_64 | `libcohors_native.windows.template_debug.x86_64.dll` | `...template_release.x86_64.dll` |
| macOS (universal) | `libcohors_native.macos.template_debug.dylib` | `...template_release.dylib` |

Godot picks the entry that matches the running platform and build type. If the library cannot load
(for example another CPU architecture), the C# implementations run instead in `Auto` mode (they are the reference
behaviour); a backend explicitly set to `Native` fails without the extension. macOS libraries are not signed or notarized: see the project's `docs/release.md`.

Version, policy and changes: `0.x` releases may break the API in a minor version and always list it
in the changelog (`CHANGELOG.md` in the repository).
