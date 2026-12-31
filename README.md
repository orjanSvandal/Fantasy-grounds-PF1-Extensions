# Fantasy Grounds PF1 Extensions

Community extensions for Fantasy Grounds Unity, primarily for Pathfinder 1st Edition and D&D 3.5E. Each extension has its own source, version, changelog, and installable package.

| Package | What it adds |
| --- | --- |
| [Auto Damage](extensions/PF1-Auto-Damage/README.md) | Links attacks, casts, damage and dice-table outcomes to follow-up actions. |
| [Combat Rewind](extensions/PF1-Combat-Rewind/README.md) | Captures recent initiative snapshots and lets the group rewind selected combat state. |
| [Map & Geometry Manager](extensions/PF1-Map-Geometry-Manager/README.md) | Provides square-grid queries, reach profiles, host overlays and combat movement previews. |
| [PF1 Minion Combat Manager](extensions/PF1-Minion-Combat-Manager/README.md) | Runs hostile NPC turns on the PFRPG host with GM selection or Mindless control. |
| [Power Words](extensions/PF1-Power-Words/README.md) | Adds stat conditions, formulas and Cast triggers to effects. |
| [PF1 Resource Manager](extensions/PF1-Resource-Manager/README.md) | Tracks PC and NPC resources, gates native actions and resolves round-based afflictions. |
| [Skill Checks](extensions/PF1-Skill-Checks/README.md) | Adds configurable Attack Checks, opposed rolls and success effects. |
| [Spell Targeting](extensions/PF1-Spell-Targeting/README.md) | Previews spell areas on maps and lets users confirm targets before casting. |
| [Trigger & Reaction Manager](extensions/PF1-Trigger-Reaction-Manager/README.md) | Configures actor reactions, prompts, usage and explicit overrides. Supports optional action links and Active Reach. |
| [Wall Draw](extensions/PF1-Wall-Draw/README.md) | Draws and manages map walls using Spell Targeting's placement API. |
| [Wall Art](extensions/PF1-Wall-Draw/modules/PF1-Wall-Art/README.md) | Supplies wall images in a companion asset module. |

## Installation

Download the package from [GitHub Releases](https://github.com/orjanSvandal/Fantasy-grounds-PF1-Extensions/releases) when available, or build it locally. Open the data folder from the Fantasy Grounds launcher. Place `.ext` files in `extensions/` and `PF1-Wall-Art.mod` in `modules/`. Remove previous copies of the same package to avoid duplicate entries. Select the desired extensions when loading the campaign. Enable Spell Targeting when using Wall Draw.

## Development

With Python 3.10+ and the Lua 5.1 compiler on PATH, run:

```sh
python tools/build.py build all
```

Packages appear in `dist/`. Each extension's source is under `extensions/<package>/src/`; the Wall Art module lives under the Wall Draw project. See [build and release instructions](docs/development.md), the [integration overview](docs/integration.md), and [AGENTS.md](AGENTS.md).

The repository's [MIT license](LICENSE) covers original code subject to the package-specific reuse terms and third-party notices explained in the [licensing inventory](docs/licensing.md).
