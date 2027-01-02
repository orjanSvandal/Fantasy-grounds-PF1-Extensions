# Auto Damage

Current version: 1.15.0

With Trigger & Reaction Manager 0.3.0, open **Action Links**, save the desired actions and reopen. Click **Always** on an individual row to configure a condition in Reactions. See [Conditional Action Links](src/Action-Links.md#conditional-action-links) for timing, host requirements and safe reset.

On the PFRPG Weapons row, click **Sneak Attack** to cycle **Auto**, **On**, **Next Hit** and **Off**. Configure damage in Settings. See [Combat Settings](src/Combat-Settings.md) for eligibility, one-use timing and host execution.

[Ordered Action Links](src/Action-Links.md) can run a weapon’s damage, wait for a Resource Manager v2 affliction save and immediate consequences, then continue with another action. The [provider contract](src/PF1-Auto-Damage-Action-Data-API.md#ordered-action-links-in-1110) covers NPC components, injury evidence and payment timing.

[Native layout and compatibility checks](../../docs/native-layout.md)

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 and 3.5E Auto Damage** in a PFRPG or 3.5E campaign. No other extension is required. Use Map & Geometry Manager 0.12.1 for Point-Blank Shot on all eligible weapon clauses. Linked damage retains the attack’s original target and range decision. The gear beside Extra Damage controls additional links, application and critical multiplication.

In Options choose **Auto Damage on Hit**. Ask prompts for follow-ups, Always runs them immediately, and Off disables automation. From a weapon, Cast, Damage, Effect or NPC editor, open **Action Links** to order actions, **Roll & Link** tables and optional **Affliction** rows. Links can follow hits, resolved casts, or applied damage. Full Attack can sequence linked single-target attacks and prompt to keep attacking or retarget when a target drops.

Link configuration is stored on the native action or weapon in `pf1ad_*` fields. The `PF1AD_MODE` option controls automation. Roll contexts, outstanding confirmations, and attack sequences are held in memory. `/pf1adstatus`, `/autofullattack`, and the context debugging commands help diagnose native callbacks.

The public [action data API](src/PF1-Auto-Damage-Action-Data-API.md) provides resolved-roll listeners, per-actor `LAST` records, and leases for reactions. For example, a listener can call `PF1AutoDamageData.getValue(id, sourceId, "TOTAL", targetId)` and treat `nil` as unavailable. Skill Checks can consume this data and feed successful Attack Checks into action links. See the [packaged guide](src/README.txt) for setup examples and NPC limitations. The bundled API guide refers to Lua fixtures that are absent from the original archive.

Native adapters include `ActionAttack` and health/damage callbacks, weapon and spell roll builders, `CombatManager2.parseAttackLine`, and `ActionsManager` dispatch, result and output handling. Other extensions that replace these callbacks or redirect targets can affect follow-ups or data capture.

Version 1.5.0 exposes optional [external link execution](src/PF1-Auto-Damage-Action-Data-API.md#external-links-in-150), private stored-roll seeds and a completion callback for participating work. Auto Damage has no dependency on a reaction manager.

## NPC chat

With Minion Combat Manager 0.6.1, each evaluated attack and linked damage roll shows its own PA or DA total, including any part supplied by a native effect. For example, a −5 Power Attack with a ×1.5 component shows `[PA: -5]` and `[PA: +15]`. Critical damage still uses the native rules. Unannotated NPC components remain supported.

## Combat Settings and Full Attack Builder in 1.9.0

On **Actions → Weapons**, use **Settings** for character-wide PFRPG mechanics. PA and DA show when recognized or enabled. Each feat has its own **Modify standard formula** switch. Turn it off to use standard calculations while keeping custom formulas. The effect gear opens the native editor. **+ Full Attack** creates a routine in either ruleset. Click the routine’s sword with one target selected or drag it onto a tracker entry or map token. Read-only bonuses follow the saved order and wrap across rows. Double-click a bonus or drag it to a tracker entry or map token to execute just that attack, with its modifiers and links. The sword runs the full routine. Combat Maneuver weapons use native rolls against CMD in Pathfinder. The gear opens a single ordered list for new routines and the advanced editor for existing routines. Native weapon entries remain independent.

* [Player setup and examples](src/Combat-Settings.md) covers mixed natural attacks, independent off-hand multipliers, multiple arrows, Haste and the host queue.
* [Shared combat mechanics v1](src/PF1-Auto-Damage-Action-Data-API.md#shared-combat-mechanics-v1) covers read-only evaluation, snapshots, modifiers and grants.
* [Live test checklist](src/Combat-Settings.md#live-test-checklist) covers two clients, defenses, interruption, retargeting and compatibility.

## Direct weapon damage in 1.6.4

Host-built PC weapon rolls and paired NPC damage entries can supply `[ACTION.VALUE:MELEE] = 1` without a preceding attack. Ranged damage supplies zero. An unknown mode stays missing. The [weapon reference](src/PF1-Auto-Damage-Action-Data-API.md#direct-weapon-damage-in-164) lets a reaction request a fresh attack. Trigger Manager 0.1.16 can repeat the originating weapon from either a verified attack or a direct damage reference.

## State and attack replay in 1.6.3

[Repeat verified attack](src/PF1-Auto-Damage-Action-Data-API.md#verified-attack-replay-in-161) uses the current PC weapon bonus or the verified NPC component’s first bonus. It rolls once against the explicit target and waits for linked damage before releasing the original action.

Use Trigger & Reaction Manager 0.1.13 for blocking health and related effect events. Power Words 2.2.1 adds historical conditions. See the [producer contract and configuration handover](src/PF1-Auto-Damage-Action-Data-API.md#state-change-in-160) for timing, examples and compatibility. Existing numeric minimums become [Power Words State conditions](../PF1-Trigger-Reaction-Manager/STATE-SETUP.md) on eligible routes. Standalone fallback remains available.

### Verification

Run `lua5.1 extensions/PF1-Auto-Damage/tests/mechanics.lua` and `lua5.1 extensions/PF1-Auto-Damage/tests/builder_ui.lua`. With private native references, also run `FG_NATIVE=/path/to/rulesets lua5.1 extensions/PF1-Auto-Damage/tests/native_effects.lua` for non-consuming effect queries, the PC adapter and native critical expansion.

Run `lua5.1 tests/auto_damage.lua` from the repository root. The optional `FG_NATIVE` directory enables CoreRPG's type decoder, damage decoder and health setter, plus a comparison with the 3.5E weapon control and attack builder. The integration fixture exercises real extension scripts with simulated actors, mitigation, dice, prompts and delivery. The inspected CoreRPG, PFRPG and 3.5E references announce 2026-10-06. No live Unity build has been verified for this release.

Repeat in disposable PFRPG and 3.5E campaigns and record the Unity build and installed ruleset revisions.

1. Compare standalone attacks, healing and Full Attack against a run with TRM 0.1.16, Power Words 2.3.0 and Combat Rewind 1.6.0. Include a linked PC sheet and an NPC, temporary HP, mixed damage, resistance, fortification, a critical confirmation, Cast, manual application and conversion healing. Check for one observed event per actual setter.
2. Change mitigation or heal during Before. Verify the same dice are committed once. Heal during After and compare live HP with the frozen crossing. Exercise the generic melee example, a nested AoO, a second target, target deletion, Continue, retarget and cancel.
3. Connect an owning player. Check tower privacy, Ask, automatic decline, GM Decline All, disconnect, delayed receipts and cancellation. Verify CT and PC sheet cross-link timing and that no prompts appear during restoration. Repeat a Combat Minion turn and check that it advances once.

Use compact executable choices and single-profile lookups with Resource Manager 2.2. Older providers retain their existing catalog path.

Energy Drain in PFRPG requires Resource Manager 2.3 or later with energyDrain support and an NPC executor that supplies the recognized attack profile. A hit can drain levels even without wound damage. Check the tracker for individual levels and their later saves. Resolve unsupported attacks manually. See the Energy Drain section of PF1-Auto-Damage-Action-Data-API.md for the caller requirements.
