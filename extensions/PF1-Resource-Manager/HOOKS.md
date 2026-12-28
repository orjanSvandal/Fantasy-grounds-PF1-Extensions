# Ruleset integration and limits

Inspected private reference copies stamped **2026-10-06**, CoreRPG release 8, 3.5E release 19 and PFRPG release 1.1. PFRPG imports 3.5E, which imports CoreRPG. No version of the Unity executable has been tested here. No native code or third-party art is included.

## Hook inventory

| Native surface | Use |
| --- | --- |
| char_actions_details, char_weapon_editor_main and power_action_editor_cast, _damage, _heal, _effect | XML joins. Open separate PC overview and link windows |
| CharManager.getWeaponAttackRollStructures and getWeaponDamageRollStructures | Wrap the native builders to tag the source weapon path |
| ActionCast, ActionAttack, ActionDamageD20, ActionHealD20 and ActionEffect getRoll, ActionSpell.getCLCRoll and ActionSpellSave.getSaveVsRoll | Propagate the weapon tag or the nodeAction from SpellManager.getSpellAction into scalar roll metadata |
| ActionsManager.actionRoll and getTargetingGroups | Chain dispatch after direct, hotkey or drop targeting. Cache resolved groups for that dispatch, check host approval and pass through the original batch. Unconfigured rolls pass through |
| GameManager.addEventFunction for onAttackPostResolve and chained default onActionPostResolve via getMultiKeyFunction/setMultiKeyFunction | Observe the attack outcome after native resolution and count other initial roll slots |
| ActionAttack.onPostAttackResolve | Avoid a second native Shift/ATT_OPP notification when the configured action manages an AoO cost. Attack modifiers and unrelated attacks remain native |
| ActorManager.resolveActor, getCreatureNode, getCreatureNodeName, isPC, getCTNode, ActorManager35E.getAbilityScore and getAbilityBonus | Resolve ownership paths, native abilities, modifiers, level and BAB. Named class, spell class and skill values come from classes, spellset and skilllist |
| CombatManager.isActive, CT immediate, aoo, aoomax, ActionAttack.handleApplyAoO and notifyApplyAoO | Shared Swift/Immediate flag, synchronous AoO debit and optional asynchronous tracking request |
| CombatManager.setCustomTurnStart, setCustomTurnEnd, setCustomRoundStart, setCustomCombatReset and CT_ROUND | Add host recovery callbacks. They leave CombatManager2 turn handling in place |
| GameManager.getFunction/setFunction for onActorRest | Chain the registered ActorManager35E.rest and only recover after success |
| DB.addHandler/removeHandler, getOwner, isOwner, OOBManager.registerOOBMsgHandler and Comm.deliverOOBMessage | Refresh open views, receive owner commands and return replies. Timer.start, when supported, expires holds and pending requests |

## Native action economy

Swift and Immediate both read and set the single CT immediate field. There is no separate Swift counter or native payment function in these references. CombatManager2.onTurnEnd clears immediate. An off-turn Immediate therefore blocks the next Swift until the owner finishes that turn. Swift requires active=1. Other eligibility rules, such as being flat-footed, remain with the GM.

CombatManager2.resetAoO sets the per-turn maximum including Combat Reflexes. Availability reads aoomax minus aoo less holds. Synchronous costs call ActionAttack.handleApplyAoO directly on the host and verify the increment. The native handler issues its own exhaustion warning. Resource Manager does not replace the tracker reset or cap unlinked native attacks.

The native post-attack request is ActionAttack.notifyApplyAoO. The optional requestAoOTracking API queues this message alone and temporarily holds one use until a counter update or 15-second timeout. Success means submission only. Neither a tracker update nor a timeout proves which message was applied. Do not retry blindly, combine it with synchronous payment or call it after an ordinary opportunity attack. No native prompt to select a weapon or launch an AoO was found. To roll an opportunity attack use the native modifier and attack controls. For a configured AoO debit the link controls the charge, including conditional timing.

## Failure and compatibility boundaries

- Host validation, aggregate holds and a single serialized ledger write protect custom changes inside Resource Manager. Native fields are read again on commit. If a handler throws, the manager tries to restore the original fields. No Fantasy Grounds transaction covers CT writes, chat, DB observers, other extensions, dice dispatch and network delivery together. A failure after dispatch starts can leave committed costs. Check the tracker and balances before retrying.
- The gate runs after native targeting and before modifier application or rolling. Input capture, native counters changed by a button before dispatch, targeting observers and independently executing extensions are outside it. Spell Targeting intercepts actionDirect earlier for previews. Cast sub-rolls launched separately are independent actions. Direct calls to roll, special drop helpers, pre-existing untagged shortcuts, roll builders that discard metadata and other custom replacements can bypass the gate.
- The first roll identifies one configured source per native batch. Full attack means multiple rolls from one weapon. Hit includes critical results and Miss includes fumbles. This observes the original attack against defense. Later confirmation, concealment, spell failure, save and damage application results have no universal correlated completion event. Use explicit API phases for later outcomes. Unresolved manual dice can outlive the timeout.
- Host data lives in pf1rm.ledger. PCs receive pf1rmview mirrors. The UI writes pf1rmlinks on the action or weapon. Database copies retaining child fields keep links. Regenerating actions or copying records without custom fields can lose links. A character export alone does not export the host ledger. Keep campaign backups. Persistent pools are cleaned up by their caller.
- Host requests derive the PC from the DB path and compare its owner to the current user. The bridge accepts no arbitrary host transaction. It rereads link configuration. Players have normal FG edit rights to their own actions. Targets and results reported by a player are trusted as in native client rolls. This is not an anti-cheat boundary. Reconnects, lost acknowledgements and changing ownership during dispatch require GM review.
- Recovery uses actual rest callbacks and tracker reset as the end boundary. There is no distinct reliable combat-start/end pair in these references. Round jumps follow the callbacks actually fired. Missing Timer.start disables automatic expiration. Explicitly release abandoned reservations. Campaign reload clears pending state. Session receipts are retained to suppress retries.
- Load order 1080 places the integration before other repository action adapters. The extension does not install triggers, targeting, damage absorption or rewind behavior. Power Words v1 resolveStat is used only when explicitly selected. The optional PF1CombatRewind.isRestoring() flag suppresses synchronous recovery during an existing rewind. Restoring the resource ledger requires the explicit snapshot API. Other extensions are unchanged and their combined Unity behavior remains unverified.
