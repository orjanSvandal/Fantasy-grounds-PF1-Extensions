# Verification and runtime test plan

## Reproducible checks

Run from the repository root with Lua 5.1 and Python 3.10+.

```sh
lua5.1 tests/smoke.lua
lua5.1 tests/reactions.lua
lua5.1 tests/reaction_targets.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 tests/reactions.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/pause.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/pause.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/editor.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/editor.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/conditions.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/conditions.lua
lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/mounted.lua
FG_NATIVE=/tmp/fg-native-rulesets/current lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/mounted.lua
lua5.1 extensions/PF1-Map-Geometry-Manager/tests/mounted.lua
python3 tools/build.py validate all
python3 tools/build.py build all
python3 tools/build.py verify all
```

The FG_NATIVE commands are optional and require private local references. The third command loads the native shared 3.5E onAttack comparison with simulated actors, dice and delivery. CI uses a mock comparison. Both paths use the actual Attack Check, stored-roll and Auto Damage dispatcher scripts. The regression fixture observes the damage **builder** being invoked on a hit and suppressed on a miss. It does not apply live damage. Simulations cover successful, tied and failed Ride checks, natural threat, fumble, PFRPG CMB, concurrent targets, host save changes, missing providers, delayed completion, actor ownership, prior choices, usage, nested jobs, duplicate responses and recovery. Mock geometry checks service calls and exact transitions without implementing a grid.

The local pause fixture runs the GM manual window script and the Auto Damage dispatcher with simulated dice landing, chat delivery, CT, windows and a damage dispatch counter. Its private mode uses CoreRPG resolution and the shared 3.5E attack comparison and AoO handler. It also exercises the merged Geometry 0.9.1 registry and executor with a simulated token write. The fixture runs separately from the repository CI suite.

The extension-local editor test simulates control visibility, picker ordering and filtering, saved selections and range calculations. Private mode loads both rulesets’ ability lists and the actual shared ability bonus function. This fixture runs separately from CI.

The extension-local conditions fixture loads the real Power Words 2.1.0 expression API with simulated actors and DB services. It covers API absence, incompatible versions, saved values, picker availability, valid false results, errors, client rejection, exact pass-through of a future expression to a stub provider, PC and NPC HD, ranks, BAB, HP, missing roles, and mixed legacy and new filters. With FG_NATIVE it also loads the CoreRPG native query, parsing and D20 predicate scripts with PFRPG and 3.5E data, simulated effects, and traps for writes and effect expiration. The pause fixture simulates incoming damage with a conflicting client verdict, using CoreRPG's damage receipt handler in private mode and stubs for decoding, Power Words and HP application. These checks run separately from CI.

Reference announcements inspected for CoreRPG, 3.5E and PFRPG are dated 2026-10-06. No Fantasy Grounds executable or live Unity version was tested. No reference files belong in the package.

### Performance

The last section of tests/reactions.lua uses os.clock, five friendly actor IDs and 100 hostile IDs. Measurements are illustrative standalone Lua CPU time on the cloud machine. Empty checks include a loop and an assertion. No provider reads are allowed there. Typical measurements were about 0.12–0.18 microseconds for an empty bucket or 105 disabled, exhausted or unrelated reactions, 3–13 microseconds to replace a local entry, 110–155 microseconds for a full event with five eligible automatic jobs and 105 unrelated registrations, 50–65 microseconds for a movement notification and 45–65 microseconds for a nested pair. Repeat on target hardware. These do not include FGU DB/network, actual geometry calculations, rendering, or human response time.

## Manual FGU acceptance, outstanding

Use copies of two campaigns, one per supported ruleset. Record the FGU build, ruleset dates, extension versions, options, role, console errors and observed chat order. Repeat steps 1–5 with only this package, then add each optional provider separately before the complete set.

With both light and dark themes, compare the list, editor, picker and prompt with Auto Damage. Check pale text on dark panels, dark text in light fields, checked and unchecked icons, hover, typing, cycling and pressed buttons. Check long prompt summaries and descriptions. Verify the character sheet button follows its native theme. Repeat without Auto Damage or Spell Targeting loaded.

Open the trigger picker. Verify the separate Original action column, attack timings in order, legacy phase searches and normal full-width action links. Cycle every range mode. Confirm Select stat appears next to Skill ranks only. Select an ability and a caster class, switch back, reopen and verify all three choices persist. Change the ability score and check a target at the new range boundary. Switch from Do not modify to Conditional and back. Confirm both outcome headings stay centred above their respective controls and disappear with them. Check default and scaled UI.

Check **PF1 Trigger & Reaction Manager** in the selector. Use an existing attack / before Ask entry with Manual resolution and Consume an attack of opportunity. With Auto Damage Always, have the GM roll against a CT target. Wait at both windows. Check for no attack chat, damage or completion before Continue unchanged. Confirm that the CT increments once at Confirm. Repeat with Decline All, a manually applied AC bonus, a second preliminary reaction, a player decision, a missing target and GM recovery. Verify no duplicate result or cost. Check beforeRoll separately as a notification.

With Geometry 0.9.1 compare executor movement with manual drags. Check pre-departure suspension, committed enter, no duplicate leave after decline, five-foot steps, teleport, a large mover and interruption after dropping the mover. Check cancellation and shutdown with an unanswered offer.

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

### Condition editor and host acceptance in FGU, outstanding

Repeat on PFRPG and 3.5E. Use an owned level 10 PC with 40 maximum HP, a second player PC with six Ride ranks, and an undead NPC with 9 HD on the CT. Connect the second player. Load Power Words 2.1.0 and Trigger & Reaction Manager 0.1.7. Use Ask with no usage limit and decline each prompt unless specified.

1. Open an existing reaction. Confirm its legacy damage, condition, required or forbidden rows still display and behave as before. Check Native Condition and Power Words Condition in Add condition on damage, attack and a turn event. Only Native Condition needs the subject selector. Save, reopen and duplicate. Check the original text on both records.
2. On the level 10 owner choose damage / apply with Target Self. Add Owner `IF: prone; IFT: TYPE(undead)`. Give the owner Prone. Deal damage directly from the undead NPC. Expect a prompt before HP changes. Decline, verify a single application, then target a different PC or remove Prone and expect no prompt. Repeat with Source `IF: TYPE(undead); IFT: prone` and Target `IF: prone; IFT: TYPE(undead)`.
3. Add an effect named Sentinel with a single-use expiration option. Test `IF: CUSTOM(Sentinel)` on a manual event twice, declining both times. Verify the effect remains unchanged. Try `IF: !UNKNOWN(test)` and `IF: prone; ATK: 5`. Expect a GM error, no offer and no added effects.
4. Restore the Owner native row from step 2 and add `[SOURCE.HD] > [OWNER.HD] - 5`. Keep Prone. Nine NPC HD pass, five fail. Restore nine and remove Prone to check AND. Use the two PCs as source and owner to repeat the HD comparison with known levels. Try `[SOURCE.BAB] > [OWNER.BAB]` and `[SOURCE.HD] >= [TARGET.HD] * 2` against the sheet values.
5. Keep only `[SOURCE.RANKS:Ride] > 5`. Have the connected player deal damage to the owner. Six ranks pass. Change to five before confirmation and verify host revalidation prevents execution. Repeat at five and expect no prompt or error. An NPC with only a Ride bonus should produce an unavailable-value diagnostic.
6. At 21 HP use `[OWNER.HP] < [OWNER.HPMAX] * 0.5` and deal three damage. Expect no offer for apply. Reset HP, change to final and repeat. Expect an offer at 18 HP. Test a trigger without a target, such as round start, with `[TARGET.HD] > 0` or Source `IFT: !prone`. Check missing-role errors and normal continuation. Try `[SOURCE.HD] >` for invalid syntax.
7. Reload without Power Words. Verify the picker omits Power Words Condition, saved text remains visible with Needs API v1, and a matching event produces a GM diagnostic without a prompt or resource spend. Check native-only and legacy reactions still run. Reload with Power Words and repeat without editing the saved row.

### Rider and mount verification

Automated Lua coverage uses Geometry 0.9.1's token fixture, live API scripts and simulated map. It checks overlapping and unrelated allies, two separate pairs, swapping either partner, dismount with retained selection, removal, joint teleport, negative filters, missing provider or method, saved options, role-based targeting and range, round exhaustion and reset. The movement harness counts one offer per exposed member, a single offer when one member is excluded, one shared completion and zero step offers. The list fixture checks the disabled preset, action picker invocation and saved fields. The existing pause fixture covers native AoO spending and cancellation. The link fixture runs the preset against 24 with Ride 28, 24 and 19 using Auto Damage and Skill Checks. Private reference mode also tests mounted IF/IFT and real Power Words comparisons. These extension-local tests run separately from repository CI.

**Live FGU checks still required** on both rulesets with a GM and a player.

1. Put two riders, two mounts, another ally and an attacker in the CT. Overlap tokens without activating the link. Create the preset from the rider sheet. Check the disabled row, the action picker and all dropdown labels. Link Ride as documented. Enable it. Attack the overlapping ally and verify silence.
2. Activate both pairs through Geometry. Repeat the 24 vs 28, 24 and 19 attack cases above on the current mount. Attack the other mount and unrelated ally. Check decline, a second hit that round after use, and reset at round start. Change mounts while a prompt is open. Confirm the stale choice cannot spend a use or override a hit.
3. Change riders, dismount, reselect, teleport the pair together, split it through Geometry, remove each token or CT record and reload. Verify the live status at each step. Compare a mounted native condition, a Power Words comparison and a linked action targeting the active partner. Check a range boundary using a large mount.
4. Move the pair past a defender with active reach, two native AoOs and the documented leave configuration. Decline one offer and accept the other. Verify target, one CT charge and one token move. Repeat with only one exposed member, one remaining AoO, a five-foot step, teleport, cancellation and a manual drag. Check for duplicate offers after commit.
5. Reload without Geometry, then with a version lacking mountedStatus. Verify hidden new controls, preserved saved keys, no partner-dependent executions, and ordinary non-mounted reactions. Restore Geometry and recheck after map reload.

## 0.1.6 stabilization

The standalone pause harness hides ipairs, select and unpack for Trigger Manager. The editor harness checks Always and Miss switching. Run tests/reactions.lua for mailbox rotation, nested GM recovery, session-local absence, target-specific comparison and stored Ride totals. Also run lua5.1 extensions/PF1-Skill-Checks/tests/public_api.lua from the repository root.

Manual verification still required in PFRPG and 3.5E with two clients.

1. Load prior Ask, hit, miss and unrestricted provisional definitions. Open Add Trigger with and without Geometry. Confirm blank creation, cancellation without a new record and disabled Mounted Combat with a Ride link.
2. Use the defensive setup in README. Attack from the host with a total of 24 against AC 20. Check for a blind pause before comparison and damage. Try Ride 28, 24, 19 and decline. Expect only 28 to negate this hit. Check native natural 1 and 20, AC bonuses, concealment, confirmation, unrelated targets and a subsequent unrestricted attack.
3. Give two players multiple Ask entries, including limited uses. Use /trpending and /trdeny PROMPT ROW. Confirm the old window closes, stale replies have no effect and the other player remains pending. Test /trdenyplayer and /trdenyall with nested actions. Verify one resume per action, unchanged AoO and uses and no disclosure of hidden totals.
4. Toggle /traway on PLAYER, disconnect, reconnect, toggle off and restart the session. Confirm only future Ask decisions for that owner are declined while enabled. Test GM-only prompts, save choices, automatic actions and removed actors.

## State foundation in 0.1.7

From the repository root run `lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/state.lua`. Repeat with FG_NATIVE pointing to the private rulesets to substitute CoreRPG's actual applySetHealthDefault. The harness simulates actors, DB notifications, networking, status and effect queries. It toggles the existing rewind flag on the real accessor in an isolated fixture. It exercises a simulated sequence, not Auto Damage Full Attack. The threshold test uses a custom condition callback, not a Power Words expression.

Check both native rulesets in FGU with a GM, an owned PC and another client. These steps require live testing.

1. Load an existing CT with no state definitions. Add and delete NPCs, relink the PC and reload. Expect no restore or import reactions. Use the temporary watchers in README on an active actor. Confirm one Ask per changed property and no unexpected first event.
2. Edit wounds, max HP, temporary HP and nonlethal on the CT. Check linked PC synchronization and actor status. Verify unknown source in /trpending. Apply damage, healing and absorption. Check raw HP separately from temporary HP and verify distinct committed changes. Repeat with Auto Damage disabled and enabled.
3. With effect and condition watchers in separate trials, add Prone, toggle active/disabled, add a second copy and delete each. Check only real membership changes for condition watchers. Verify secret labels and totals do not appear on remote clients.
4. With Combat Rewind 1.4.2 restore a checkpoint containing changed health and effects. No restore asks should appear. Confirm the next real change has the restored baseline. Repeat without Rewind.
5. Use the sample producer from STATE.md with a host test extension. Check Before cancellation, changed proposals, late replies, GM decline/away, nested healing during After, two targets, actor removal, disconnect and recovery. Check exactly one next-step call after all children. Verify existing attack, mounted Ride, movement and AoO tests separately.

## State configuration in 0.1.9

Run tests/auto_damage.lua and the package tests/editor.lua, conditions.lua, mounted.lua, pause.lua and state.lua with Lua 5.1 from the repository root. Repeat with FG_NATIVE pointing at the private ruleset root. Run tests/history.lua from the Power Words directory. The cross-package harness loads actual Auto Damage, Trigger Manager and Power Words scripts without global ipairs. The editor tests simulate controls and DB reload. The integrated test uses the Add Trigger handler, a mocked Geometry query boundary and native dice and targeting doubles. It exercises a real NPC sequence, including alternate target selection after a heal, saved percentage conversions, idempotency, named Prone, exact attack labels, weapon replay, a Prone attack with a live HP guard, reach and AoO, and effect membership. Native reference runs substitute selected ruleset functions only.

Manual checks required on both PFRPG and 3.5E, including a remote player and GM:

1. Back up a campaign with 0, 50 and 51 percent links, including Roll & Link and a legacy shortcut. Upgrade, reload twice and inspect the generated rows. Verify one approval per executable record. Apply 4 against 5 ordinary plus 3 temporary HP. Check 0 and 50 fire once, 51 skips. Edit one expression. Test with and without optional providers, hidden rolls and a disabled rule.
2. Run all [five recipes](STATE-SETUP.md). Reopen the picker, condition and target fields in different themes. Confirm values, After-only manual options and missing API diagnostics. Interrupt a native proposal, change mitigation, then verify committed values and a single continuation. Repeat restoration and actor setup tests above.
3. Test host PC and NPC Full Attacks, a client-only attack, a second mapped enemy, hidden, blocked, distant and multiple selections. Inspect the original weapon or NPC attack and remaining sequence, including a nested check, another reaction, GM denial and a concurrent Combat Minion turn. Verify one use on launch, no use on invalid selection and no repeated swing.
4. Add Prone directly, through an unrelated effect and after an actual Trip. Only adjudicate Greater Trip manually. Verify no implicit manoeuvre evidence. Check an active reach boundary, two eligible guards and the native AoO tracker.

## Source weapon repeat in 0.1.14

The cross-package tests exercise actual dispatch and historical conditions with simulated Unity services. Repeat the following live in both rulesets with a GM and owning client.

1. Reopen a saved @attack and a new Cleaving Finish. With two identically named weapons, compare a linked melee hit, a direct melee roll, direct ranged damage and generic damage. Check paired NPC components, misses, nested reactions and Full Attack resumption. Verify Round 1, no AoO charge and unchanged thresholds.
2. Compare the list, Use CT / map selection and Manual CT selection. Test minimum reach, elevation at and above the maximum, a mounted pair, large footprints, doors, cover, hidden or removed tokens and movement immediately before damage. Confirm the original is excluded. Submit multiple targets and decline via GM. Check no spend or duplicate resume. Check /trdebug on for unavailable map or source diagnostics.
3. Repeat without Geometry and with older Auto Damage. No direct key means no direct repeat. Existing verified attacks should work with manual targeting.

## Verified repeat in 0.1.13

Run `lua5.1 tests/reaction_targets.lua` for the real Geometry index, coverage queries, prompt model, dialog and mailbox with simulated tokens and controls. Run `tests/auto_damage.lua` with and without FG_NATIVE for the sequence and PC bonus comparison. See the [runtime review and live checklist](../../docs/runtime-hotfix-review.md).

Run lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/opportunities.lua from root for simulated picker, save, host filters, decline and execution. In Unity test an enemy departure versus a five-foot step, a ranged versus melee roll and a Minion stand versus manual deletion of Prone. Verify the actor remains prone during the response, the original action continues once and decline leaves the native AoO count unchanged. Repeat without Minion and without Geometry.

### Elevation with Geometry 0.11.0

Run `lua5.1 tests/reaction_targets.lua` from the repository root. The simulated map exercises a 10 ft minimum and maximum, adjacent elevated enemies, overlapping Large bodies, departures, ranged attacks and standing up.

Live PFRPG and 3.5E checks remain pending. On a 5 ft grid set the reactor's minimum and maximum to 10 ft. Put an adjacent enemy at 0, +10 and +15 ft in turn. Only +10 should appear in Other enemy in reach or provoke for a normal departure, ranged attack or declared Stand Up. Repeat with a Large enemy two squares away at -5, -15 and -20 ft. Expect the first two only. Check a step, total cover and a blocked effect line separately. Verify declining costs nothing and movement resumes once on both host and client.

### Conditional Action Links, 0.3.0

From the repository root run `lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/external.lua` and `lua5.1 extensions/PF1-Trigger-Reaction-Manager/tests/pause.lua`. The former uses real Power Words and TR with a simulated DB and provider. It covers exact identity, per-target delivery, draft cancellation and save, enable/delete, missing references, phase selection, percentage boundaries, early unknowns, nested events, decline, limits and replay. The latter also exercises the native split with an injected weapon resolver, held completion and higher priority parry. Set FG_NATIVE for the private ruleset harness. The provider is a fixture, not a released Auto Damage adapter.

Live checks still required after the provider ships

1. In both primary rulesets test host NPC and owned PC, at normal and enlarged UI scale. Check Save, Cancel, close, reopen and the damage timing picker. Verify the label and existing editor controls remain readable.
2. Confirm direct deletion blocks a link, reordering preserves IDs, copies stay inert, and reload plus Combat Rewind restore bindings without firing. Repeat without the provider and without Power Words.
3. Use two links on one attack, an identical weapon name on another, two full attack swings, a miss and a critical. Verify one child per eligible link and one native result. Repeat with defender reactions, a disconnected player and GM decline.
4. Check the three damage barriers against actual target HP with resistance, temporary HP and healing. Check an area cast with two targets and mixed saves and SR. Inspect chat privacy, target lists and per-target lease completion.
