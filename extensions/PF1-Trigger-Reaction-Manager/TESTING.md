# Verification and runtime test plan

## Reproducible checks

Run from the repository root with Lua 5.1 and Python 3.10+.

```sh
lua5.1 tests/smoke.lua
lua5.1 tests/reactions.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 tests/reactions.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/pause.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/pause.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/editor.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/editor.lua
python3 tools/build.py validate all
python3 tools/build.py build all
python3 tools/build.py verify all
```

The FG_NATIVE commands are optional and require private local references. The third command loads the native shared 3.5E onAttack comparison with simulated actors, dice and delivery. CI uses a mock comparison. Both paths use the actual Attack Check, stored-roll and Auto Damage dispatcher scripts. The regression fixture observes the damage **builder** being invoked on a hit and suppressed on a miss. It does not apply live damage. Simulations cover successful, tied and failed Ride checks, natural threat, fumble, PFRPG CMB, concurrent targets, host save changes, missing providers, delayed completion, actor ownership, prior choices, usage, nested jobs, duplicate responses and recovery. Mock geometry checks service calls and exact transitions without implementing a grid.

The local pause fixture runs the GM manual window script and the Auto Damage dispatcher with simulated dice landing, chat delivery, CT, windows and a damage dispatch counter. Its private mode uses CoreRPG resolution and the shared 3.5E attack comparison and AoO handler. It also exercises the merged Geometry 0.2.0 registry and executor with a simulated token write. The fixture runs separately from the repository CI suite.

The extension-local editor test simulates control visibility, picker ordering and filtering, saved selections and range calculations. Private mode loads both rulesets’ ability lists and the actual shared ability bonus function. This fixture runs separately from CI.

Reference announcements inspected for CoreRPG, 3.5E and PFRPG are dated 2026-10-06. No Fantasy Grounds executable or live Unity version was tested. No reference files belong in the package.

### Performance

The last section of tests/reactions.lua uses os.clock, five friendly actor IDs and 100 hostile IDs. Measurements are illustrative standalone Lua CPU time on the cloud machine. Empty checks include a loop and an assertion. No provider reads are allowed there. Typical measurements were about 0.12–0.18 microseconds for an empty bucket or 105 disabled, exhausted or unrelated reactions, 3–13 microseconds to replace a local entry, 110–155 microseconds for a full event with five eligible automatic jobs and 105 unrelated registrations, 50–65 microseconds for a movement notification and 45–65 microseconds for a nested pair. Repeat on target hardware. These do not include FGU DB/network, actual geometry calculations, rendering, or human response time.

## Manual FGU acceptance, outstanding

Use copies of two campaigns, one per supported ruleset. Record the FGU build, ruleset dates, extension versions, options, role, console errors and observed chat order. Repeat steps 1–5 with only this package, then add each optional provider separately before the complete set.

With both light and dark themes, compare the list, editor, picker and prompt with Auto Damage. Check pale text on dark panels, dark text in light fields, checked and unchecked icons, hover, typing, cycling and pressed buttons. Check long prompt summaries and descriptions. Verify the character sheet button follows its native theme. Repeat without Auto Damage or Spell Targeting loaded.

Open the trigger picker. Verify the separate Original action column, attack timings in order, legacy phase searches and normal full-width action links. Cycle every range mode. Confirm Select stat appears next to Skill ranks only. Select an ability and a caster class, switch back, reopen and verify all three choices persist. Change the ability score and check a target at the new range boundary. Switch from Do not modify to Conditional and back. Confirm both outcome headings stay centred above their respective controls and disappear with them. Check default and scaled UI.

Check **PF1 Trigger & Reaction Manager** in the selector. Use an existing attack / before Ask entry with Manual resolution and Consume an attack of opportunity. With Auto Damage Always, have the GM roll against a CT target. Wait at both windows. Check for no attack chat, damage or completion before Continue unchanged. Confirm that the CT increments once at Confirm. Repeat with Decline All, a manually applied AC bonus, a second preliminary reaction, a player decision, a missing target and GM recovery. Verify no duplicate result or cost. Check beforeRoll separately as a notification.

With Geometry 0.2.0 compare executor movement with manual drags. Check pre-departure suspension, committed enter, no duplicate leave after decline, five-foot steps, teleport, a large mover and interruption after dropping the mover. Check cancellation and shutdown with an unanswered offer.

1. Confirm one startup line per session. Add an owned PC, allied mount, second owned PC and hostile NPC to the CT. Use the Combat sheet button and /trmanage on the active NPC. Verify no overlap at minimum sheet width, default and scaled UI, including the Geometry reach controls. Change names, copy, disable, reorder and delete entries. Reopen and reload the campaign. Verify PC persistence, NPC instance scope and owner-only editing.
2. Create 30 entries. Scroll and edit the last one. Search for attack, save and leave. Confirm incompatible phases and overrides are absent. Add and remove AND conditions, including missing metadata. Check labels and selector persistence. Verify unsupported provider warnings.
3. Give one player two Ask entries for manual / test and a second player one. Run /trtest hit 24. Verify one prompt per user. Save opposite choices, reorder records, decline, repeat, confirm and reset. Confirm saved preferences do not execute. Close a prompt. Disconnect before replying, inspect /trpending and use /trprompt ID as GM. Verify stale replies and a new controller cannot accept the old user's decisions.
4. Submit manual success, failure and unchanged. Use /trabort before begin and after begin. Verify usage commits only once after begin. Use /trdecline, /trresume and test-only /trcancel. Remove an actor while waiting. Verify no retries or duplicate chat. Test GM hidden rolls, tower, invisible NPC and SHRR/REVL options from a separate client.
5. Combine shared day 3, round 1, owner turn 1, once per source and AoO. Decline then accept. Compare native CT aoo/aoomax including Combat Reflexes, Shift and NPC tracking. Next active turn clears source memory, owner start resets turn and native AoO, new round resets round. New combat must preserve daily usage. Test blocked rest, long rest and GM reset. Add/remove effects and change HP across dying/dead thresholds.
6. With Auto Damage Always and Ask, search weapon and Cast links, filter by faction and confirm each target policy. Verify GM grants and revocation. Rename then remove a link. Check missing Skill Checks cannot silently launch an ordinary attack. Try a two-stage chain with a different final roll, a circular link and a missing designated result.
7. Follow the Mounted Combat example in README. Set AC 20 and an enemy host attack total 24. Hold the result while the rider decides. Ride 28 should show a single final MISS with reaction marker and no damage. Ride 24 or 19 leaves HIT and one normal damage path. Repeat with natural 1, natural 20, a lower threat range, confirmation on/off, concealment and multiple targets. Verify unrelated targets resume independently. Compare client-rolled attacks for notification only.
8. Repeat with PFRPG CMB vs CMD, ordinary 3.5E grapple, a DC save including evasion and a client save. Confirm correct native outcome and Auto Damage save branch. Test host skill, ability, initiative, targeted Cast, resistance, damage, healing and fortification. Pause at health apply and check HP before and after. Enable Power Words and Spell Targeting and compare normal Cast, preview and ONCAST behavior against baseline.
9. React to a linked Ride skill with another check or roll. Complete the child first. Verify original total 24 in /trcontext and unchanged SELF/TARGET values, including a zero. Test a missed counterattack with default handling. Change HIT to MISS before another selected HIT-only reaction and confirm no second cost. Test a new MISS-only offer, an ancestor loop and GM recovery from nested waits.
10. With Geometry v1, configure two independent leave reactions for a friendly guard. Test large footprints, minimum and fractional ranges, two caster rows, blocked sight/effect, disabled and pending reach, token removal, map reopen and /trsync. Enter only, leave, then traverse an exact path with endpoints outside. Use provider traceMovement to supply a known path if the engine only supplies endpoints. Check unknown jumps do not invent exposure. Exhaust one reaction, confirm the other stays registered, reset and repeat.
11. Remove each optional provider and retest manual handling. Disable TRM and repeat ordinary attacks, checks, Full Attack, Cast and links. Compare a 105-combatant encounter with no entries, disabled/exhausted records, unrelated entries and several eligible entries. Measure actual tabletop latency separately from standalone costs.
