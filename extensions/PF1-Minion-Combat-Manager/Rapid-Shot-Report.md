# Minion Combat Manager 0.10.3

Reviewed main at fea7b9b. This is a PFRPG host update. No provider was changed. The tests use native script references and simulated hosts. Fantasy Grounds itself was not run.

## Attack selection

[Rapid Shot](https://aonprd.com/FeatDisplay.aspx?ItemName=Rapid%20Shot) was treated as part of printed attacks. There was no optional routine to compare. In src/scripts, abilities.lua and catalog.lua register the feat. actor.lua (read) calls weapons.lua (rapidShots, rapidAlternative) before binding abilities. Compare the original printed slots, excluding a separately granted Haste slot. Require an eligible same-weapon ranged Full Attack, known BAB, ordinary iterative progression and consistent available single-attack evidence. A repeated top attack alone proves nothing. For example, BAB +6 with single +12 and full +10/+10/+5 on the same native damage component supports removing the printed shot and restoring +12/+7. The reverse transformation adds the second +10. Printed damage stays unchanged.

Supported cases include longbows, shortbows, their composite forms, hand or light crossbows with matching Rapid Reload, shuriken and suitable Quick Draw thrown attacks. Reload uncertainty, mixed weapons, conflicting bonuses, unexplained repeats, conflicting extra attack annotations and unsupported special rolls retain their printed routine. Debug output gives the reason. Explicit Rapid Shot text is supporting evidence. No ammunition ledger is added.

objectives.lua (variants) reuses the verified geometry per weapon. plan.lua (price, rank, routine) keeps both options grouped and revalidates the chosen temporary sequence on dispatch. ui.lua labels printed selections. Every shot including granted Haste takes the same −2. Manyshot stays on slot one even after a miss. Deadly Aim remains a separate shared offensive choice. In the +12/+7 fixture, +10/+10/+5 wins against AC 14 and loses against AC 30. Auto Damage executes the selected native slots through executeNPCStep.

## Manual attack routing

manual.lua (source, entry, offer, dispatch, pick, intercept) formerly required active CT identity at admission and dispatch. This skipped the popup and the step preparation that removes ability dice from weapon HP clauses. Saved poison links could still be routed independently by Auto Damage. Use the source of the native CT or sheet control and explicit drop target or single selected opponent. Resolve a sheet by unique link only. Check live CT identity on dispatch. No initiative change is required. Shift or ATT_OPP marks a reactive manual roll, bypassing optional choices while retaining bound mandatory consequences. An unrelated pending reaction is not proof of roll origin. Normal manual modifiers and existing execution, restoration and cancellation barriers remain in force. One manual job at a time, no overlapping Minion automation, hostile CT source and valid same-map target are required. Recognized unsafe ability loss is blocked rather than dispatched as HP through this entry.

windows.xml declared nextChoices before its anchor was calculated. Cancel now precedes More choices. The fixture checks declaration order, pagination, visibility and cancellation.

## Provider work outstanding

**Auto Damage.** manager_auto_damage.lua dispatchNPC and links.lua npc accept prepared riders. A resolved attack notification is too late to remove HP dice. Provide an optional pre-route NPC step preparation hook for native, linked and replay attacks, or invoke the documented MCMGeneration.prepareNPCStep adapter in generation.lua before building the damage route. Supply the exact source CT actor, native line, component spans and intact original damage clauses. Preserve noWeaponDamage and riders, reject unsafe loss, merge saved links once, and await consequences in the parent context. Replay currently skips link assembly. Distinguish a new counterattack from replaying the same delivery.

**Trigger & Reaction Manager.** manager.lua calls repeatAttack and executeLink directly. These do not enter Minion's native UI delegates. Preserve source and target CT IDs, original component, reaction identity and parent context through the Auto Damage route above. Never invoke the popup. No extra trigger contract is needed if Auto Damage can reconstruct that data. Automated AoOs and counters that bypass Minion remain unverified and may still inflict incorrect HP damage. The detached adapter test is not an end-to-end reaction test.

**Energy Drain is recognition only.** catalog.lua (energy, scan, energyCount), actor.lua (entries) and weapons.lua associate fixed levels and DC from Special Attacks only with marked damage spans. A hit grants the printed count, a confirmed critical normally doubles it, a threat alone does not, and a miss gives zero. No immediate save, effect, bonus HP damage or ledger is emitted. Unclear profiles require review. The Shadow Giant's chain, two slams and rock each carry one level, DC 21. A touch without weapon damage also parses. Adjudicate this manually for now.

**Resource Manager 2.2.0.** consequences.lua validate supports ability changes, native conditions and damage. resolveImmediate and affliction.lua expose do not implement a separate removal or permanence decision per level. PFRPG data_common.lua declares NLVL. Native 3.5E manager_action_attack, manager_action_skill, manager_action_save, manager_action_ability and manager_action_spell consume positive level penalties. This alone does not provide a timed level lifecycle. Do not emulate it with ability drain or a temporary Minion effect.

Proposed optional RM v2 operation, not present today, using existing game clock, save pipeline, receipts and rewind support:

```lua
rm.applyNegativeLevels({
  deliveryId = stableAttemptTargetRiderId, contextId = parentId,
  attackId = componentAttemptId, source = sourceCT, target = targetCT,
  profile = { kind = "energyDrain", levels = 1, criticalMultiplier = 2,
              save = "fortitude", dc = 21, delay = { amount = 24, unit = "hour" } },
  verdict = { hit = true, critical = confirmed }
}, onApplied)
```

- Auto Damage submits once on the final hit even without HP injury. RM scales once from the unscaled profile. Persist identity across reloads. Return the same receipt for repeated IDs. Distinct iteratives need distinct IDs. Reject stale restoration epochs and check immunities, negative energy protection and death ward before applying anything.
- Return a receipt ID or validation error. Complete once, possibly inline, after immediate effects and reactions, with status applied, immune, cancelled or error, delivery ID, level IDs and reason. Do not keep a combat action open for 24 hours.
- Store independent level IDs, durable actor identities, original DC, application and due game times, temporary or permanent status and owned native effect IDs. Verify stacking of positive NLVL counts. Remove only the appropriate owned contribution. Account for HP maximum/current reduction, death threshold and source temporary HP under applicable PF1 rules without duplicating native adjustments.
- At 24 game hours roll one Fortitude save per remaining temporary level. Success removes that level, failure makes it permanent without reapplying penalties. Expose GM inspection, retry, removal, permanence correction and orphan recovery. Restore clocks, receipts, ownership and pending saves together on rewind.
- Acceptance tests must cover protected targets, normal and confirmed critical delivery, repeated callbacks, zero HP injury, independent saves with opposite outcomes, early manual removal, reload, time jumps and rewind before and after a save. None of those lifecycle tests can pass through the current API.

## Verification and live checklist

Automated checks include 33 Lua test files plus Resource Manager and Auto Damage integration on both PFRPG and 3.5E references, Power Words checks and native layout validation. tests/fixtures/live.lua runs through tests/tactics.lua. It exercises the native parser, CT and sheet clicks and drops, inactive sources, opportunity marking, mixed and pure loss, poison, duplicate preparation, Rapid Shot variants and Energy Drain metadata. No new hook, timer or path search was added. Runtime performance was not measured in FGU.

1. Open a hostile archer's CT and sheet Full Attack on and off turn. Test selected targets and both drop destinations, Cancel, remembered preferences, Ctrl review and a list longer than four. Check the console and theme layout.
2. Compare manual, semi and automatic arrows against low and high AC. Check printed repeats, Haste, Manyshot first miss, Deadly Aim and Point-Blank Shot. Confirm no extra on a single attack.
3. Test Shadow touch, mixed Constitution drain and poison during another actor's turn. Verify affected actor, HP, effects and final reaction completion. Rewind a pending attack and confirm no late duplicate.
4. Test provider-dispatched AoO and counterattack separately after provider wiring. Until then inspect damage manually. Check Energy Drain review only, with no automatic level or immediate save.
