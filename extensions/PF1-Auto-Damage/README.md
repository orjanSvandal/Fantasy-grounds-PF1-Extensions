# Auto Damage

Current version: 1.5.0

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 and 3.5E Auto Damage** in a PFRPG or 3.5E campaign. No other extension is required.

In Options choose **Auto Damage on Hit**. Ask prompts for follow-ups, Always runs them immediately, and Off disables automation. From a weapon, spell Cast, or Damage editor, open **Action Links** and choose a linked action or a **Roll & Link** dice table. Links can follow hits, resolved casts, or applied damage. Full Attack can sequence linked single-target attacks and prompt to keep attacking or retarget when a target drops.

Link configuration is stored on the native action or weapon in `pf1ad_*` fields. The `PF1AD_MODE` option controls automation. Roll contexts, outstanding confirmations, and attack sequences are held in memory. `/pf1adstatus`, `/autofullattack`, and the context debugging commands help diagnose native callbacks.

The public [action data API](src/PF1-Auto-Damage-Action-Data-API.md) provides resolved-roll listeners, per-actor `LAST` records, and leases for reactions. For example, a listener can call `PF1AutoDamageData.getValue(id, sourceId, "TOTAL", targetId)` and treat `nil` as unavailable. Skill Checks can consume this data and feed successful Attack Checks into action links. See the [packaged guide](src/README.txt) for setup examples and NPC limitations. The bundled API guide refers to Lua fixtures that are absent from the original archive.

Native adapters include `ActionAttack` and health/damage callbacks, weapon and spell roll builders, `CombatManager2.parseAttackLine`, and `ActionsManager` dispatch, result and output handling. Other extensions that replace these callbacks or redirect targets can affect follow-ups or data capture.

Version 1.5.0 exposes optional [external link execution](src/PF1-Auto-Damage-Action-Data-API.md#external-links-in-150), private stored-roll seeds and a completion callback for participating work. Auto Damage has no dependency on a reaction manager.
