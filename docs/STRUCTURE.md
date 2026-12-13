# Cohors Repository Structure

Cohors is a Godot real-time strategy framework maintained as a monorepo. The root Godot project loads the reusable addon and the runnable 3D demo. The documentation website is a separate Node workspace.

## Top-level layout

```text
cohors/
├── addons/rts_framework/  # Reusable Godot addon
├── demo/                  # Runnable 3D consumer/demo project
├── website/               # Next.js + Fumadocs documentation site
├── docs/                  # Internal engineering docs and planning
├── .github/workflows/     # Godot and website CI/deployment
├── project.godot          # Root Godot project
├── export_presets.cfg     # Desktop export presets
├── AGENTS.md              # Repository contributor/agent guidance
└── README.md              # Repository entry point
```

## Framework addon: `addons/rts_framework/`

The current source layout is feature-oriented. The former top-level `components/`, `managers/`, and `states/` source directories do not exist; those names survive only in historical documentation and old commented plugin examples.

```text
addons/rts_framework/
├── core/
│   ├── base_component.gd
│   ├── base_manager.gd
│   ├── raycaster.gd
│   ├── rts_controller.gd
│   └── signals.gd
├── entities/
│   ├── base_entity.gd
│   ├── building_entity.gd
│   ├── resource_entity.gd
│   └── unit_entity.gd
├── features/
│   ├── camera/         # camera_controller.gd, camera_controller.tscn
│   ├── combat/         # attack, damage, melee/projectile attack resources
│   ├── command/        # command_manager.gd
│   ├── construction/   # construction_manager.gd, queue_component.gd
│   ├── resource/       # collectable_component.gd
│   ├── selection/      # selection_manager.gd, selectable_component.gd, scenes/assets
│   ├── state_machine/ # state.gd, state_data.gd, state_machine.gd
│   └── vision/         # vision manager, fog-of-war, minimap, scenes/shaders
├── plugin.cfg
└── plugin.gd
```

Keep reusable framework behavior in the addon. Feature ownership is:

| Feature | Source directory |
|---|---|
| Camera | `addons/rts_framework/features/camera/` |
| Combat and damage | `addons/rts_framework/features/combat/` |
| Command dispatch | `addons/rts_framework/features/command/` |
| Construction and queues | `addons/rts_framework/features/construction/` |
| Resource collection | `addons/rts_framework/features/resource/` |
| Selection | `addons/rts_framework/features/selection/` |
| State machine | `addons/rts_framework/features/state_machine/` |
| Vision, fog of war, minimap | `addons/rts_framework/features/vision/` |

The `core/` directory contains shared framework infrastructure; `entities/` contains the base, unit, building, and resource entity types. Do not infer a source path from an old documentation category: follow the table above or the links in the feature documentation.

## Demo: `demo/`

The root Godot project includes the existing 3D demo under `demo/`. It is a consumer and showcase of the addon, not the owner of reusable framework behavior. Keep demo-specific scenes, controllers, maps, and assets here. The planned 2D demo is a separate milestone deliverable; do not assume it exists until its task is merged.

## Published documentation: `website/`

The customer-facing documentation site is a separate Next.js/Fumadocs workspace.

- `website/content/docs/` is the source for published documentation.
- `website/content/docs/core/` documents core systems.
- `website/content/docs/entities/` documents entity types.
- `website/content/docs/features/` contains feature guides currently published (including vision).
- `website/content/docs/components/`, `managers/`, and `states/` are historical routes retained with deprecation notices; they are not the canonical source layout.
- `website/app/`, `website/components/`, `website/lib/`, and `website/public/` are website application, UI, helper, and static-asset areas.

Run website validation from `website/`: `npm ci`, `npm run typecheck`, and `npm run build`. The Pages workflow is `.github/workflows/website-pages.yml`.

## Internal documentation: `docs/`

Root `docs/` is not the published website source. It contains:

- `docs/STRUCTURE.md`: canonical monorepo and source-layout guide.
- `docs/planning/plan/`: product, architecture, roadmap, ADRs, and performance planning.
- `docs/planning/execution/`: milestone execution plans; these are canonical for task scope and dependencies.
- `docs/planning/reports/`: dated audits and evidence.
- `docs/planning/templates/`: planning and issue-refinement templates.
- `docs/tutorials/`: engineering/tutorial material retained in the repository.
- `docs/features/`: legacy/internal feature notes; verify source links before treating these as current API documentation.

### Documentation authority

| Material | Status | Authority |
|---|---|---|
| `docs/planning/plan/` and `docs/planning/execution/` | Canonical engineering plans | Authoritative for architecture decisions, milestone scope, dependencies, and acceptance criteria |
| `docs/STRUCTURE.md` | Canonical repository map | Authoritative for current workspace/source paths |
| `website/content/docs/getting-started*.md` | Canonical published onboarding | Maintained user-facing setup entry points |
| `website/content/docs/core/` and `entities/` | Published reference pages | Current published reference, subject to the implementation caveats on each page |
| `website/content/docs/features/` | Canonical published feature guides where present | Feature-specific setup and limitations |
| `website/content/docs/components/`, `managers/`, and `states/` | Historical/deprecated | Retained for existing links; not the source-of-truth architecture |
| `docs/features/` and `docs/tutorials/` | Historical/internal reference | Useful context, but implementation and current plans take precedence |

## Runtime and signal baseline

This is a source-inspection baseline, not a claim that a fresh runtime session was executed for this documentation task. The dated audit at `docs/planning/reports/2026-12-12-monorepo-audit.md` explicitly records that it did not run the Godot editor, demo, tests, or builds; no captured runtime log was available to attribute additional warnings.

- `addons/rts_framework/core/rts_controller.gd` connects `SelectionManager.units_selected` and `CommandManager.command_issued` in `_ready()`. Their handlers only call `print_debug`; the issue refinement identifies these as legacy/dead debug connections scheduled for removal in M1-10. Do not remove or change them in M0-06.
- The same controller can call `push_warning("units_selected signal already connected")` or `push_warning("command_issued signal already connected")` if the corresponding signal is already connected when `_ready()` runs. These are conditional code paths, not warnings confirmed in a captured demo log.
- The addon plugin's old custom-type registration examples referenced removed `components/`, `managers/`, and `states/` paths. The examples are comments only; M0-06 updates those comments to the current feature paths but does not enable registration. M0-07 owns registration behavior.
- The audit also records the current Godot 4.4 project / Godot CI 4.3 mismatch and the absence of the planned .NET project, test suite, and benchmark harness. These are toolchain/planning gaps, not runtime warnings, and remain owned by their respective M0 tasks.

Do not fix runtime warnings or change signal behavior in this documentation task. Record new reproducible warnings with the exact engine build, scene, reproduction steps, and log text in the relevant follow-up issue.

## Validation boundaries

| Change area | Primary validation |
|---|---|
| `website/**` | From `website/`: `npm ci`, `npm run typecheck`, `npm run build` |
| `addons/rts_framework/**` | Pinned Godot editor import, addon/API tests, compatibility checks |
| `demo/**` | Godot import, scene boot, integration/regression tests |
| Root config, shared docs, workflows | Run checks for each affected workspace |
| Future .NET/native work | Pinned Godot .NET build, .NET tests, CMake/godot-cpp build, native tests and equivalence checks |

The legacy Godot export workflow is not evidence that the planned Godot 4.8 .NET, test, native, or demo-boot gates are complete. See `docs/planning/plan/07-audit-checklist.md` and `docs/planning/execution/M0-foundation.md`.
