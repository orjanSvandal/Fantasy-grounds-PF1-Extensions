# Combat Rewind

Current version: 1.7.0

Adds optional host snapshot participants with checkpoint validation, busy checks and recovery on failed application.

[Native layout and compatibility checks](../../docs/native-layout.md)

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Combat Rewind** in PFRPG or 3.5E. Open the rewind menu from the GM Combat Tracker, a configured spell Cast action, or `/rewind`. Choose a recent initiative checkpoint. The host holds history and offers in memory. No other extension is required.

In the Cast editor, select **Activate Rewind** and use **Rewind Setup**. When Spell Targeting is enabled, **Area Targets** comes first. Rewind moves below it if needed.

## Lifecycle integration

Host extensions can [subscribe to lifecycle v1](API.md#host-lifecycle-v1) to pause when the GM opens Rewind and discard obsolete work before restoration. Each consumer must implement its own handling. Current Minion safety checks still apply. Closing approval declines the displayed request. Reopen Rewind to review any others.

## Before approving

**Only rewind between completed actions.** Pause new input on every peer. Ask players to confirm they have no outstanding actions. The host cannot inspect all remote dice, map previews or deferred callbacks.

1. Finish rolls, opposed checks, attacks, damage, saves, effects, linked actions and Cast follow-ups, including player responses. Let all results and receipts arrive. Cancel remaining manual rolls in their own windows.
2. Resolve both GM and player reactions, including children. Check `/trpending`. Let the original action finish after a decline. Use [Trigger Manager recovery](../PF1-Trigger-Reaction-Manager/README.md) only for the operation it supports.
3. Finish Full Attacks or cancel the sequence in Auto Damage (`/autofullattack stop` on the executing peer). Resolve any confirmation or new-target choice. Let already dispatched rolls finish. Release external leases. Clearing a data context alone cannot recall dice.
4. Finish or abort Minion turns (`/mcm stop`), including paused choices, maneuvers and Acrobatics. Wait for the executor's remaining work. Finish or cancel guided movement through its controller and accept or cancel native planned movement. Release temporary threat restrictions through their owners.
5. Finish or dismiss every targeting, teleport, placement and wall preview, including pending destinations and GM decisions. Finish checks started through the Skill Checks API or have their caller cancel them. Wait for independent effects and messages.

If uncertain, decline and retry when idle. The host checks observable work again at approval. A rejected request leaves gameplay and costs alone. The GM always reviews their own requests. Automatic player approval remains available standalone. With Auto Damage, Power Words, Skill Checks, Spell Targeting, Geometry Manager or Minion loaded, player requests require GM review even with Automatic selected. These providers have work the host cannot fully query. The option itself stays unchanged.

## Scope

Checkpoints cover the same tracker roster, health, effects and targets, initiative, selected resources, existing tokens and supported reaction and geometry state. Retain token IDs and open the same maps. Restore original wall panel selections before rewinding. Changes to the CT roster, some mounted states and missing records can prevent rewind. Displaced or replaced ordinary tokens still require manual placement. Wall records, map layers and native sight are outside the checkpoint.

See the [host API](API.md), [compatibility report, manual checks and provider priorities](COMPATIBILITY.md) and [changelog](CHANGELOG.md).
