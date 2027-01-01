# PF1 Resource Manager

Current version: 2.3.0

Pathfinder poisons with no onset and a one-round frequency now offer a save on the victim's next turn, even in the exposure round. Use **Resources → Poison saves** or let the turn end. See the [turn and restoration guide](GUIDE.md#pathfinder-poison-turns).

The [Energy Drain API](API.md#pathfinder-energy-drain) accepts final hit deliveries from host code and tracks each native negative level through its own 24-hour save. Current Minion Commander and Auto Damage still need a delivery integration. Keep using manual adjudication for attacks they have not submitted.

In PFRPG, the GM can search 527 poisons and 122 diseases from the **Catalog** tab of `/pf1rm`. The [catalog notes](CATALOG.md) cover source checks, automated profiles, manual rulings and the [Open Game License](src/OGL.txt).

The host displays ability damage, drain and temporary penalty dice using the native chat message for the affected actor. The displayed faces are the ones used for the STACK effect. No new action is dispatched. Fixed amounts keep the ordinary effect message.

Host integrations can now request one immediate save and an ordered set of consequences through [resolveImmediate](API.md#immediate-consequences). Adds host registrations, phase tickets, recharge, a GM panel, serial afflictions with tagged saves and native effects, partner receipts and coordinated rewind. API v2 supersedes the unpublished prototype.

Resources shares the Weapons commands and follows Action Links in weapon, Cast and Damage editors. With Auto Damage installed, update both extensions together. Each also works alone.

[Native layout and compatibility checks](../../docs/native-layout.md)

Standalone Fantasy Grounds Unity extension for PFRPG and 3.5E. The GM and character owner can track pools on a PC, gate native rolls and automate recovery. NPCs have no added resource sheet. Extensions can use the host API for arbitrary pools and delayed action costs.

Copy `PF1-Resource-Manager-v2.3.0.ext` from `dist/` to the Fantasy Grounds data folder under `extensions/`. Enable **PF1 Resource Manager** when loading the campaign. No other extension is required. Back up the campaign before the first tabletop test.

Use `/pf1rm` as GM for the combatant, resource, affliction and pending-work panel. This alpha uses native round progression and requires no calendar extension. The five sample profiles are original examples. The design report in ARCHITECTURE.md records earlier proposals. The guide and API describe the shipped behavior.

## Quick start

1. Open a PC's **Actions** tab. Use **Resources** below the Weapons heading and choose **New resource**.
2. Enter Combat Focus, set Maximum to 2, check Checkboxes and save. Click a box to change the count by one. Use **Edit** to change its definition or **Reset** to return to its initial value.
3. Open a weapon editor and select **Resources**. Add an operation, choose Combat Focus, select Require, choose >= and enter 1. Save. An attack with zero focus now stops before dice dispatch.
4. Add a separate Cast row on an ability to Consume Swift and Restore 1 Combat Focus. Both operations use Before. Place the PC on the combat tracker and try the ability during its turn.

[User guide and formulas](GUIDE.md) · [API v2 and integration examples](API.md) · [Native hooks and limitations](HOOKS.md) · [Test checklist](TESTING.md) · [Changelog](CHANGELOG.md)

## Build

From the repository root with Lua 5.1 and Python 3.10 or later:

```sh
python3 tools/build.py build PF1-Resource-Manager
python3 tools/build.py verify PF1-Resource-Manager
(cd extensions/PF1-Resource-Manager && lua5.1 tests/run.lua)
```

The extension uses only ruleset-provided controls and original scripts. The private rulesets are optional inputs to additional tests and never enter the archive. Compatibility is based on source inspection and simulated tests. Live Unity verification is outstanding.
