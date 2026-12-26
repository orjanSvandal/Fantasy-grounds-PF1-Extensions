# Combat Rewind

Current version: 1.4.2

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Combat Rewind** in PFRPG or 3.5E. Open the rewind menu from the GM Combat Tracker, a configured spell Cast action, or `/rewind`. Rewind to one of the available recent initiative snapshots. The host can approve requests, with Ask and Auto choices in Options.

The host holds recent history and pending offers in memory. Snapshots capture selected combat state including initiative, health, effects, token position and spell resources. Cast configuration uses `pf1rw_*` fields, approval uses `PF1RW_APPROVAL`, and player requests use a character-sheet field and out-of-band messages. The snapshot is limited to the fields implemented in `manager_rewind_state.lua`.

The extension wraps `CombatManager.onInitChangeEvent`, `CombatManager.onTurnStartEvent` and `SpellManager.onSpellAction`, and observes Combat Tracker round and active updates. It registers its own rewind result handler. No other extension is required. Spell Targeting excludes rewind Cast actions via `pf1rw_cast`. No public extension API is documented. Test overlapping initiative and resource handlers on a disposable campaign.

## Host restoration query

From 1.4.2, optional observers can call `PF1CombatRewind.isRestoring()` on the host. It returns true during synchronous checkpoint application, rollback and turn-start replay. The query exposes no snapshots and does not cover dice or callbacks delivered later. Combat Rewind has no dependency on Trigger & Reaction Manager.
