---
title: Getting started
description: What Cohors is today, what you need, and how to run it.
---

Cohors is an open-source framework for building real-time strategy games in Godot. It targets
Godot 4.8 .NET, desktop and consoles, and both 2D and 3D games.

> **Pre-release.** Cohors has no release yet. The code on `main` is a GDScript prototype that is being
> replaced module by module, without backward compatibility, until the first release (`0.1.0`).
> Read [Prototype status](./prototype-status) before relying on anything, and follow the
> [Roadmap](./roadmap) for what lands next.

## Requirements

- **Godot 4.8 .NET** (the .NET build, not the standard build). The C# tier makes the .NET build
  mandatory.
- **.NET 10 SDK** or newer.
- From milestone M2 on, a C++20 toolchain and CMake to build the native extension yourself (prebuilt
  binaries arrive with the first release).
- Desktop: Windows, Linux, or macOS. Browser and mobile are not supported.

## Run the demo

1. Clone the [repository](https://github.com/rluders/cohors).
2. Open `godot/project.godot` in Godot 4.8 .NET.
3. Run the project. It opens the demo launcher, a list of [feature demos](./demos) with a 2D and a 3D
   button each. Today it lists the Sandbox; its 3D scene is the prototype scene.

## Use it in your own project

Not yet. Until `0.1.0` every public type may change or disappear between commits, and the editor
plugin registers no node types. The first release ships an installable addon package and a
step-by-step install guide on this site. The package contains only the addon folder
(`addons/cohors/`): no website, docs, or tooling. Do not add the whole repository to your project.

## Try a development build

Every merge to `main` that changes the addon or the demos starts a build, and when it succeeds it
publishes a [development build](https://github.com/rluders/cohors/releases/tag/dev): the addon package
`cohors-<version>-dev.<N>.zip`, the three desktop demos, and `SHA256SUMS`. It replaces the previous
development build, is not tested by hand, may break at any time, and has no support or upgrade
guarantees; the desktop demos are unsigned. Use it to try a change before it is released.

1. Delete `addons/cohors/` from your Godot 4.8 .NET project, if it is there.
2. Unzip the package into the project root, build the C# assembly once, and enable *Cohors* under
   *Project > Project Settings > Plugins*. `addons/cohors/build-info.txt` names the version and
   commit you installed.

To go back to a stable version, once one is published: first download the package of the
[latest release](https://github.com/rluders/cohors/releases/latest), then delete `addons/cohors/`,
unzip the package into the project root (not into `addons/cohors/`), and rebuild the C# assembly.

## Where to go next

- [Architecture](./architecture) — how the framework is designed.
- [Demos](./demos) — the technical feature scenes and what each shows.
- [Roadmap](./roadmap) — milestones and current status.
- [Prototype status](./prototype-status) — what exists today and what replaces it.
