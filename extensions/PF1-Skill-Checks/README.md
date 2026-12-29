# Skill Checks

Current version: 1.6.4

[Native layout and compatibility checks](../../docs/native-layout.md)

Host extensions can [execute a check and receive its final result](src/API.md) without opening the editor. Run the API regression from the repository root with `lua5.1 extensions/PF1-Skill-Checks/tests/public_api.lua`.

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Skill Checks** in PFRPG or 3.5E. Use **Attack Check** next to the weapon attack count or Cast attack modifier to configure a dice or static check against a DC or opposed roll, including optional success effects. Use **Skill Checks** in Options or `/skillcheck` for a one-off check. CMB and CMD are Pathfinder-only. See the [packaged guide](src/README.txt) for Feint, reverse actors, formulas, and legacy settings.

Saving a Cast Action check selects **Attack Check** in the native Attack selector. Choose **None** to disable the attack phase or a native option to make that attack. Choose **Attack Check** again to use the saved check.

Use **+ Term → Dice** on Roll or Against. With **Formula** and **Static DC**, `AC | Skill(Ride) + 1d20` uses the higher of static AC and the final native Ride check. Explicit dice replace the automatic d20 in Formula mode.

Settings and success effects are stored on native actions in `pf1attackcheck`; the editor uses draft nodes. Feint uses effect fields on the Combat Tracker. The GM handles the target side of opposed checks. Run `/pf1checkstatus` for diagnostics.

Auto Damage is optional. Its 1.4.0+ action data API enables Stored Roll values such as `SELF.DICE` and `TARGET.TOTAL` in an active linked action. A previously saved Stored Roll check needs the provider to resolve. Auto Damage can also process successful Attack Check action links.

Native adapters wrap `ActionAttack.getRoll` and `checkAttackDefense`, actor defense, weapon roll builders, Spell Manager action/build/text methods, and `ActionsManager` roll/targeting and result handlers. The package exposes script globals for internal UI and coordination. See the [bundled reuse terms](src/LICENSE.txt) before redistribution.
