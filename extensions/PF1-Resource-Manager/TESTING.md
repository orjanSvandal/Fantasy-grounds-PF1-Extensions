# Verification

From `extensions/PF1-Resource-Manager` with Lua 5.1:

```sh
for ruleset in PFRPG 3.5E; do
  lua5.1 tests/run.lua "$ruleset"
  PF1_NATIVE=/tmp/fg-native-rulesets/current lua5.1 tests/run.lua "$ruleset"
done
```

Omit the second command without the private reference tree. The optional run loads selected CoreRPG and 3.5E scripts, including the actual action dispatcher, cast flow, native ability functions, AoO handler and turn-end reset. Both modes simulate the FG database, JSON round trips, timers, clients, modifiers and dice. PFRPG uses the inherited 3.5E paths with the ruleset flag set. The tests do not start Unity. Use the root build and verify commands in README.md for packaging.

## Manual Unity checklist

- [ ] In both rulesets, check a light and a dark theme with Resource Manager alone, with each of Skill Checks and Auto Damage separately, then with both. Open an individual PC weapon. Confirm Attack Check, Action Links and Resources appear in that order with absent providers skipped. Resize to minimum and wider sizes at 75%, 100%, 125%, 150% and 200%. Check label clipping, hit areas and the native attack and damage rows.
- [ ] Check the overview, resource editor and recovery rows, action links and operation rows, and all GM tabs. Verify heading, hint, numeric value, checkbox, input, selection, focus, dropdown, button and disabled-state contrast. Check the native spell editor buttons and verify unrelated windows still use their own theme styles.


Use disposable campaigns in **both** PFRPG and 3.5E. Record Unity build, ruleset versions, extensions, host and client roles, expected and observed balances and console errors. Start with only Resource Manager. Repeat with the repository extensions enabled together. Do not use production campaigns for rewind or disconnect tests.

- [ ] Open Actions on a PC and an NPC. Verify the PC button and absence of NPC tracking UI. Check narrow sheet sizing, editor overlap, list scrolling, checkboxes, themes and close/reopen.
- [ ] As GM and owner create, edit, rename and delete resources. Try one and two Combat Focus boxes. Spend to zero, try overspending, reset, increase, decrease and set current. Test a negative minimum.
- [ ] With Intelligence 18 use 3 + intmod. Expect 7. Lower to 14 and see 5. Raise before spending and see 7. Lower, spend one and raise again. Expect 4. Check class, CL, skill specialty and another resource by ID. Invalid expressions and deleted references block execution.
- [ ] Use Require >= 1 on an attack. Confirm zero blocks dice and one stays one. Check each comparison. Try a Cast that restores focus for a Swift, off-turn and on-turn.
- [ ] Combine Focus, Immediate, AoO and two Spell Points. Make each insufficient in turn. Expect a reason, no rolls and unchanged balances. Make all available and verify one charge apiece.
- [ ] Use Immediate off-turn. Advance to that PC, verify Swift is blocked, finish its turn and check the flag clears. Verify native Combat Reflexes allowance, last-use warning and Shift attack with and without an AoO link. Test the separate native tracking request once with no attached debit.
- [ ] Cast on three targets including saves and multiple sub-rolls. Expect one default debit. Cancel drag and targeting previews. Confirm no charge. Execute a hotkey made after linking. Check damage, heal and effect independently.
- [ ] Duplicate configured spells and weapons, rename resources and test the copies. Copy to a different PC. Verify missing references fail until rebound.
- [ ] Execute three iterative attacks on two targets. Check once, per full attack, three per attack, two per target and six per result. Check single-only and full-only filters, weapon damage and hit/miss rewards. Verify no repeated rewards on critical confirmation.
- [ ] Reserve the last point while an offer is pending. Try another request from the GM and owner. Decline, accept twice, expire and change native state before acceptance. Verify release, no duplicate charges and revalidation.
- [ ] Configure multiple recovery rules with reset and 1d4. Test manual, long and any available short rest, start/end of owner turn, round start, first turn after reset and combat reset. Repeat callbacks and rearrange initiative. An unconfigured resource stays unchanged.
- [ ] Connect a second player. Verify a non-owner cannot control the PC. Check the owner receives approvals, combined messages and failed requirements. Transfer ownership, disconnect during a request and compare host balances after reconnect.
- [ ] Use API examples to create a shared HD budget and individual allocations. Race two reservations, remove a pool, save, reload and check only persistent pools survive. Check definitions, balances, action links and recovery stamps.
- [ ] Take an API snapshot, modify resources, advance the tracker and restore using the documented rewind sequence. Verify silent restoration including temporary pools and no recovery, event or stale callback.
- [ ] Enable Power Words, Trigger & Reaction Manager, Auto Damage, Spell Targeting, Combat Rewind, Geometry and Skill Checks. Recheck editor placement, previews, delayed attacks and hidden rolls. Confirm no duplicate costs from follow-ups. External integrations in API.md require callers and are not automatically attached.

## Alpha release gate

Use disposable campaigns for PFRPG and 3.5E. Record Unity and ruleset builds, enabled versions, host/owner identities and chat output. No Unity session is claimed by the source tests.

- [ ] Load a prototype campaign backup. Check pf1rm.backup1, existing links and PC values. Verify an unowned player cannot use GM controls or see NPC pools. Try an ownership transfer while a command waits.
- [ ] At 80%, 100% and 150% UI scale test /pf1rm tabs, long JSON, scrolling, duplicate names, close and reopen. Register Smite Evil and a 0/1 focus on two identical NPCs. Spend, scan again, replace a token, restart and compare. Delete an NPC and check quarantine.
- [ ] Offer the last shared use concurrently to two members. Decline, re-offer and accept. Check rejected nonmember, changed definition and mixed native costs. Launch a paid three-target action twice. Check one charge and one dispatch.
- [ ] Exercise a fixed timer and a d4 timer at 1 and 4. Save and reload mid-recharge. Move initiative, reset combat, skip turns and advance with the external clock. Confirm the native tracker actually advances, samples persist and no calendar edit adds extra checks.
- [ ] Test Rustthorn at DC 13, resisted and failed second exposure at 15, then another attacker at 17. Check four, six and eight total checks minus elapsed checks. Change base DC for a distinct case. Compare 3.5E. Test simultaneous inhalation and interrupted consecutive saves.
- [ ] On a PC and an NPC apply native SAVE bonuses conditional on poison, disease and curse tags and explicit IMMUNE effects. Override a final save in TRM. Cancel, disconnect and adjudicate. Verify late callbacks cannot affect another case.
- [ ] Advance Marsh Chills several days via tracker rounds. Wait at every prompt. Cure early and confirm no later checks. Force failure of a second component, reload and acknowledge only that component. Check native STACK effects twice, timed penalty expiry and persistent damage after cure.
- [ ] Try an Auto Damage miss, full DR, temp HP absorption, a fire rider with blocked piercing, ambiguous multi-channel damage and a verified piercing injury. Only a fresh receipt may expose. Test Spell Targeting cancellation, target exemptions and timeout.
- [ ] Take paired checkpoints before and after a dose and recharge. Reject rewind during native work. Restore health, effects, receipt, cure progress and deadline together. Inject a participant restore failure and verify rollback. Check no duplicate saves, chat, triggers or effects.
- [ ] Run standalone, with each partner, then together. Check Power Words references when present and absent. Test all managed operations before distributing the Forge alpha.

## PF1 standard library

From this package run `python3 tools/catalog.py --check` and `python3 tests/catalog_data.py`. The Lua harness above also validates every executable definition, manual isolation, indexed lookups, collision precedence, host permissions, paging and repeated exposures. Run `lua5.1 ../../tests/auto_damage_resources.lua PFRPG` and repeat for 3.5E. These are simulated checks. The reference scripts used for 2.2.0 carry the 2026-10-06 CoreRPG, 3.5E and PFRPG announcements.

### Live Unity checklist

- [ ] Back up an existing campaign. With RM alone, open the GM catalog in both rulesets. Check the new library appears only for PFRPG. Confirm old examples, custom keys, existing active cases and queued work after reloading.
- [ ] Check native dark and light themes, non-default scaling, long names, scrolling reference text and keyboard editing. Try paging, clearing Find, a query with no hits and switching targets. Verify manual references never expose a target.
- [ ] Search for Dire Rat and check DC 11. Clear the filter, select standard Filth Fever at DC 12, check randomized onset, both ability effects, cure and persistent damage. Copy to a GM key, change the copy during an active infection and verify the original case stays frozen.
- [ ] Fail two Wyvern Poison exposures. Confirm immediate Constitution loss each time, DC 17 then 19, six then nine remaining periodic checks before turns advance, and no repeated effect on replay. Verify two consecutive successes cure. Check Shadow Essence drain followed by damage.
- [ ] Compare both Bloodroot and Purple Worm variants and review Liquid Leprosy and Dream Crystal Toxin as manual references. Verify unsupported effects never reach Action Links.
- [ ] With Minion and Auto Damage, generate a Giant Spider using a modified DC. Verify the host keeps that DC, a blocked hit creates no save and an injury resolves exactly once. Also try an old campaign profile, a connected client choosing a variant and a rewind with active cases. Check host/client chat, native modifiers and screen responsiveness on a large encounter.

## 2.3.0 live checks still required

Use a backup campaign. Repeat PFRPG standalone and with Auto Damage, Minion Commander, Trigger & Reaction Manager and Combat Rewind. Include a remote PC owner, another player and an NPC. Check both themes and UI scaling.

1. In round 3 deliver a no-onset round poison before, during and after the PC turn. Fail exposure. Expect immediate consequences, then the first eligible turn in rounds 3, 4 and 4 respectively. Check early owner roll, GM selection, no access from the other player, automatic last-actor fast end, NPC end and Turn Start. Check multiple due cases, reactions and Pending while advancing.
2. Repeat doses before, during and after early resolution. Check DC, immediate damage, duration, streak, cure and completed rows. Delay after resolving, return in the same round, Ready, swap initiative, skip turns, advance several rounds and reload mid-turn. Rewind to an open turn and a completed turn. Compare onset, longer intervals, diseases, custom profiles and 3.5E with previous behavior.
3. Use a host test caller from API.md until partners submit hits. Deliver Shadow Giant normal and confirmed critical hits to a PC and NPC. Include another source and DC, a repeat ID, a miss, Death Ward, IMMUNE and zero HP injury. Confirm unique active NLVL effects, cumulative native penalties and no immediate save. Inspect HP and HD manually.
4. Advance 14,399 then one tracker round. Mix success and failure and interrupt a save. Confirm separate outcomes, Retry ignoring late results, no daily permanent rolls and correct remaining time after reload. Delete a level while pending. Remove another via the panel. Edit a label, inspect and reconcile. Verify unrelated NLVL effects survive. Rewind before delivery, after delivery and after saves. Check old epochs, effects and receipts together.
5. Confirm the next automated combatant does not act on an unresolved outcome in your setup. If it can, use manual advancement and resolve early. Native turn hooks cannot enforce a cross-extension hold.
