# Verification

## Local checks

From the repository root with Lua 5.1 and Python 3.10 or newer run

```sh
lua5.1 tests/smoke.lua
lua5.1 tests/map_geometry_perf.lua
lua5.1 tests/reactions.lua
lua5.1 tests/minion.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/acrobatics.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/tactics.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/effects.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/modifiers.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/redesign.lua
python3 tools/build.py validate PF1-Minion-Combat-Manager
python3 tools/build.py build PF1-Minion-Combat-Manager
python3 tools/build.py verify PF1-Minion-Combat-Manager
```

With FG_NATIVE set, also run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/attack.lua "$FG_NATIVE"`.

## Acrobatics and template reproduction for 0.4.0

Run the tactical fixture above. It loads the real TRM registry and reach adapter, Geo movement and suppression, and Skill Checks public execution and completion. The skill roll, CT, token writes and attack results are simulated. With FG_NATIVE set, it also exercises the CoreRPG combo box and selection scripts using a simulated widget.

1. In a PFRPG test campaign put a hostile NPC at (5,5), a friendly guard at (4,5) and a second friendly target at (9,5) on clear five-foot squares. Use a speed of 30 ft, a melee single attack, Acrobatics +12 and guard CMD 15. Give the guard high AC and the second target low AC.
2. Enable a TRM movement / leave reaction on the guard with source Enemy, target All, Active reach against source, one native AoO cost and an available CT AoO. Also enable an unrelated movement / enter trigger. Run `/mcm acro on` and open the host console.
3. Check the selected template is visible before clicking. Open the list, scroll to Skirmisher and the last saved template, then select Rogue. In Tactics select Utility and Calculated movement. Apply and choose Semi-automatic. Expand alternatives or request more if needed. Pick the 15 ft conditional move and attack against the second target. Expect a 20 ft cost for one threatened departure and 90% before selection and no skill roll until selection.
4. Restore the original state between attempts. With unmodified rolls a 3 or higher succeeds. Verify suppression of only the guard’s leave AoO on departure 1, original route execution and release. A 1 or 2 fails. Verify the normal AoO opportunity remains, resolve it and check the same route continues if legal. Try Automatic with the same settings. If Automatic prefers another action, inspect the priority log with `/mcm debug on`.
5. Remove the leave reaction, exhaust AoOs, remove the modifier and its ability score, or choose Prefer safe separately. Check rejection reasons and no check. Restore the initial setup and try `Acrobatics + 12` and a target-only Prone filter. Verify no false restriction. Turn off logging with `/mcm acro off` and `/mcm debug off`.

## Geo 0.8.1 acceptance checks for 0.3.1

The tactical fixture uses real Geo queries with simulated actors and dispatch inputs. It checks one live lookup per weapon and target, stepped positions, height, maximum range, both firearm types, Far Shot, Deadly Aim and independent option ownership. Perform these additional checks in a live PFRPG campaign.

1. Put a target with AC 26 and touch AC 10 at 25 ft from a pistol user. Compare the stationary shot and a step to 20 ft. Expect normal AC at 25 ft and touch AC at 20 ft. Raise the target and compare the hover prediction with Geo. Check a revolver at 100 and 105 ft. Reject a stationary pistol shot at 105 ft.
2. Compare the second increment with and without Far Shot. Expect a penalty of 1 and 2 respectively. Switch automatic range and firearm options independently between None, Enemy Only, Ally Only and All. Check exactly one adjustment, correct defense and one linked damage roll. Repeat with cover, Deadly Aim and an iterative routine.
3. Save a custom template through Tactics beside the initial dropdown. Select it for identical NPCs, reopen the configuration and verify persistence. Confirm the action picker has no Tactics button. Expand alternatives, hover paths and select a step and shot.

Set FG_NATIVE to a private directory containing CoreRPG and 3.5E subdirectories to additionally exercise the shared CT parser and native comparisons. Reference announcements inspected for CoreRPG, 3.5E and PFRPG were dated 2026-10-06. Keep native files outside the repository. The five-orc fixture exercises the real geometry service, controller and Auto Damage contexts in both modes. It simulates CT, token writes, native results including a critical confirmation, and delayed HP application. A separate integration fixture exercises the Auto Damage and reaction wrappers with a delayed health application.

## Startup regression

The tactical fixture loads Minion scripts without Lua globals and restores them before the first weapon lookup. In FGU, remove older copies, start a PFRPG campaign with 0.4.0 and confirm the startup announcement appears without an MCMWeapons error. Check a longbow and a longspear on successive NPC turns.

## Dialog and route regression checks

- Confirm the launcher shows PF1 Minion Combat Manager. Try light and dark themes. Check all dialogs, both checkbox states and hovered, pressed and idle buttons. Verify the host-only CT button remains readable.
- In Semi-automatic, hover over different paths, a stationary attack and End turn. Verify blue intermediate footprints and a gold destination on the host only. Try a large creature, pan and zoom, switch pages, close the picker, and change initiative. Confirm no stale highlights, token movement, changes to existing targets or new player overlays. Stage a separate GM test route and check that it returns after leaving a choice.
- Use a creature with speed 30 ft, reach 5 ft, a single attack and a multi-component melee Full Attack. Position the target 10 ft away. Run the ordinary single move and the five-foot step on separate turns. Verify the latter commits exactly one step and waits for each component and damage. Test with a registered departure AoO. Check the step exemption and ordinary move warning. Repeat with difficult terrain, speed 5 ft and a more distant target. The step should disappear.

## Live FGU procedure (pending)

Record FGU version, ruleset dates, versions of all enabled extensions, host/client roles, timer availability and console errors. Use a disposable campaign and a connected player. Check startup versions and keep a copy of chat and the host debug log.

1. Open a fresh square-grid map. Add two friendly PCs, a friendly NPC, a neutral NPC, and five numbered hostile Orc Barbarians from one record with speed, reach, Attack and Full Attack. Put the orcs consecutively in initiative. Give each a clear path to an enemy within one move and leave enough room for their footprints. Select an unrelated existing target for each orc. Set Auto Damage to Always.
2. At the first orc choose Fully automatic, Remember and apply to identical NPCs. Verify five distinct execution IDs, independent legal targets according to the template, confirmed movement, single attack after movement, damage once per qualifying hit, and one advancement per orc. Check the next PC remains active. Verify no player sees automation controls. Repeat after reload and then in Semi-automatic using M before the round. Verify selection never carries between orcs.
3. Test Manual, Reset, unchecked Remember across two rounds, different source records with similar names, missing source links and a caster. Confirm the exact warning appears once after acknowledgment. Check friendly, neutral and PC turns including a hostile PC. Close the picker and try Manual control separately. Neither should advance. Test End turn.
4. Start adjacent with a multi-component natural routine and iterative attacks. Compare with manual CT rolls. Check critical confirmation, concealment, misses, one linked damage per hit and a delayed application. Test a known ranged increment standing and after moving into range. Use an unknown ranged weapon with no range and confirm no guessed shot. Try a large creature, a blocked shot, a sealed nearest opponent and a double move. Check no attack after a double move.
5. Register movement and ranged reactions. Compare safe detour, exposed-only path, cover and pending threats. Confirm Mindless uses normal routes. Hold a player prompt and Auto Damage Ask longer than two minutes, then resolve each. Check no early advance, duplicate reaction or damage. Pause during timed movement, again during a full attack and during a reaction. Resume and abort separately. Check completed steps and rolls never repeat.
6. Remove a token, move a target after selection, block a route, close a map, delete a target, kill the actor during a reaction, and manually change initiative during a roll. Confirm no further automated work on the old turn. Disable each dependency separately and verify manual combat. Simulate lost and repeated notifications in Lua. Verify timeout with timers and manual recovery without them.
7. In separate 3.5E and PFRPG campaigns check the shared providers alone and together with Trigger & Reaction Manager. Compare ordinary host and player attack clicks, dragged attacks, Full Attack, prompts and native HP changes against baseline. Minion Combat Manager should only be enabled for PFRPG.

## Tactical acceptance checks for 0.3.0

The package fixture runs real Geometry and Auto Damage alternative expansion against simulated records and callback providers. It prints CPU time averaged over five plans with eight opponents and four routines. This does not measure FGU rendering, networking or campaign performance.

1. Start in Semi-automatic. Check the initial template for an animal, a rogue, an archer and a standard combatant. Save a custom preset with two suggestions. Remember for the type, override one creature, reload, reset the individual then the type. Verify precedence, unrelated records and future Auto turns. Cancel editing and close the picker separately.
2. Photograph the first recommendation. Restore the same state and compare automatic selection with debug enabled. Try More choices twice, then change AC, movement speed, the weapon row and Geometry. Verify compatible searches extend and stale suggestions cannot execute. Force a search limit and check higher-priority uncertainty is reported.
3. Compare single, iterative, ranged full and natural routines against different AC, temporary HP, DR, concealment, cover and range increments. Verify mixed reach at the exact destination. Confirm that a double move never attacks. Check the manual charge preview never dispatches.
4. Use a rogue with Sneak Attack +2d6 absent from the CT attack. Test a flank, Flat-Footed, Uncanny Dodge, concealed and immune targets and ranged shots at 30 and 35 ft. Inspect the native damage clauses on a confirmed critical, on each hit and with a separate DMG precision effect. Verify one precision contribution at most. Check that no prediction touches the target or rolls dice.
5. Give two enemies independent TRM movement leave AoOs. Use known Acrobatics and CMD. Compare normal safe, exposed, slowed-departure and full-speed routes. Verify the second opponent gets +2 DC and full speed adds 10. No roll before choosing. Let a reaction override the apparent verdict. Check final success, mixed success, cancellation and an error. Verify the same route, unrelated triggers, independent suppression, step exemption and subsequent movers.
6. Pause during each check, between checks, on movement and during linked damage. Resume or abort, delete a reactor, disable timers and change initiative. Verify completed work never repeats, owned leases are released and technical failure never advances. Disable Skill Checks and verify ordinary movement still works.

Live FGU results are pending. Do not treat parser fixtures, Lua mocks or archive verification as a tabletop run.

## 0.3.0 modifiers and grouping

Run `FG_NATIVE=/path/to/private/reference lua5.1 extensions/PF1-Minion-Combat-Manager/tests/effects.lua` for the CoreRPG query fixture. It uses the native parser, conditional evaluation and stacking with simulated actors, condition predicates and targeting. Writes and expiration are forbidden. The tactical fixture also checks feat scoring, hand-specific bonuses, group limits, template persistence and separate Geo settings.

For a comparable benchmark use the same Geometry 0.7.0 and four real routines in both versions. The original mock parser counted each "or" as a weapon. Strip those separators in the old fixture too. Three interleaved five-plan runs with eight opponents and 432 objectives gave median times of 30.9 ms before and 22.9 ms after in this workspace. This synthetic fixture has no live native effect-query cost. Timing varies between runs.

Live checks still required in FGU:

1. Give a hostile NPC ATK: 100 and DMG: 100 separately, then give one target AC: -50. Compare normal, touch and flat-footed estimates, targeted IF/IFT, typed bonuses, single-use effects, DR, resistance, concealment and immunity. Hover and expand repeatedly. Confirm no consumption or chat until dispatch.
2. Compare partial and ordinary cover with automatic cover and flank set separately to none, foe and all. Inspect native rolls for exactly one penalty or bonus. Test manual keys and defender COVER effects.
3. Compare low and high AC with BAB +8, a greataxe, one-handed and off-hand attacks, primary and secondary natural weapons and a longbow. Confirm the chosen effect expires next turn. Test pre-existing effects, mixed routines, Mindless and touch exclusions.
4. Check flanking and denied Dexterity with Sneak Attack, unrelated DMG, existing precision, Uncanny Dodge, Improved Uncanny Dodge and ranged distance. Verify one precision contribution per eligible hit even on a critical.
5. Select a saved template from the dropdown on the initial dialog, use Remember and group settings, then repeat for a single turn. Expand the first full-attack group, hover alternative routes, select a non-primary choice and test pause, resume and abort.

## 0.4.0 tactics and maneuver acceptance

Run the redesign fixture with the other checks. Its provider receipts, skill verdicts, CT and effect writes are simulated. The tactical fixture uses real Geo algorithms. No result here establishes that native host OOB receipts, desktop controls or multiplayer prompts worked in a running campaign.

1. Back up a 0.3 campaign. Open a saved custom template, verify permissions and visible groups, inspect the conversion notice, save it and reload. Test both type and individual overrides on an animal and a mindless NPC. Verify all five default INT bands before overrides.
2. Compare exact 0 HP and −1 results. Repeat the examples in SCORING.md, then add a large ATK, AC or DMG effect. Force a costly detour to a physically nearer target. Verify Mindless selects the lower path cost. Confirm Animal never crosses a registered threat to improve raw damage. Compare first recommendations in both modes and test a low search budget.
3. Use a humanoid with known CMB, two melee slots, Bluff and Sneak Attack. Compare Trip in slots one and two. Add melee and ranged allies before and after the target in initiative. Check Prone, Staggered, both together, Grappled, Pinned, Dazed and Stunned. Apply Staggered during the first attack. No new action may appear after the full-round commitment.
4. With both options off, fail Trip by ten and inspect the reverse condition. Repeat with each option separately and together. Confirm Dirty Trick is limited to Blinded. Check the duration against the native margin, then repeat with Greater and Quick Dirty Trick. Check the registered mcm_provoke callbacks described in DEPENDENCIES.md before relying on nonmovement AoOs.
5. Compare Feint with Improved, Greater, Two-Weapon and Improved Two-Weapon Feint. Check next melee hit eligibility, missed first attacks, critical precision and skill verdict changes. Pause before resolution and abort during a second attempt. Stale callbacks must leave initiative and actions alone.
6. Compare a known spellcaster, a fighter and a creature with only spell-like abilities. Initiate Grapple against the caster. Verify owner-specific effect removal, maintenance, pin, Greater Grapple move cost and Rapid Grappler follow-up. Delay and duplicate the native damage receipt. Check a failed maintenance, external escape and manual CT removal.
7. With a Speed 30 mover leave two threats on one 5 ft transition. It costs 10 ft total. Add 25 ft of clear movement and verify the +10 DC and unchanged route. Compare a 0% chance, missing equipment, a linked weapon and exhausted AoO resources. Check only successful registrations and transitions receive leases.

Three interleaved runs of five plans each on the same eight-opponent, four-routine scenario measured 38.9, 32.8 and 35.2 ms/plan for 0.3.2 and 40.8, 38.4 and 36.5 ms/plan for 0.4.0. Median CPU time rose about 9% while objectives fell from 432 to 309. Timings vary by map and machine. The fixture excludes the desktop and expensive native result callbacks.

## 0.4.1 live checks pending

1. Use Rogue and Moderate with one visible recommendation. Open Maneuvers, expand a low-scoring choice and inspect both damage branches. Check ordinary Feint versus Improved and Two-Weapon Feint. Fail and succeed at each and verify only legal attacks receive precision.
2. Select a second-slot Trip or Dirty Trick with the replacement option. Verify CMB rolls first using the penalized bonus and only the remaining attack is dispatched. Compare Blind-Fight, normal vision and blindsight. Check mixed melee/ranged routines against Prone.
3. Register maneuver and ranged reactions as described in DEPENDENCIES.md. Try two guards with one exhausted, a matching Point-Blank Master, a safe step, and an exposed departure followed by a threatened shot. Toggle Homebrew. Verify initiative waits for each offered reaction and no guard receives duplicate offers for one provocation.
4. On light and dark themes inspect all six collapsed dropdowns at opening, after selection and after reopening saved settings. Check custom templates and list scrolling.

## 0.5.0 live verification still required

1. Host PFRPG with a connected player. Check Semi and Automatic on a sequence of unconscious, dying, SKIPTURN, stunned and dead actors followed by a staggered actor. Test pending reactions, a whole inactive round, zero HP, Diehard and manual control.
2. Compare the chat CMB breakdown with a sheet roll for Trip, Blind and Grapple. Use the rapier example in SCORING.md, a tiny attacker, Agile Maneuvers, effect dice, typed AC, alternate CMD, a second iterative and both replacement settings. Verify one application of each modifier and maneuver-first ordering. Compare Feint to Bluff.
3. Check multiple guards, large footprints, a wall, safe step, melee fallback, Point-Blank Master, exhausted AoOs and Acrobatics followed by a shot. Check explicit GM provocation and TRM completion.
4. Check INT 1, 2 and missing, overrides, Back, Reset after manual movement and changed effects, route previews and reopening with multiple themes.
5. Verify host options persistence, debug pools, Reset, explicit GM overrides, automatic choices, pause and abort. Check that connected players see no GM controls.

## Rewind host lifecycle

Run tests/redesign.lua in this package from the repository root and the Combat Rewind tests/rewind.lua fixture. In live FGU open overlapping GM and player offers during selection, cancel in both orders and check for a single restored view. Open during a roll, wait for damage and decline. Resume explicitly. Verify a live Geo movement still blocks preflight. Commit with the same actor and a different round, ensure no replay attack and confirm /mcm fresh only with an unused turn. Repeat with rollback, a delayed prior callback and a change of active actor before confirmation. No automated session constitutes a live check.

## Live departure and standing checks for 0.5.2

1. Register Movement AoO and a separate zero-cost Leave trigger on the same guard. Give a Rogue high Acrobatics and a destination with terrain cost 2. Walk out of reach without an eligible check. Expect one movement offer before the token commits. Apply Prone during the prompt and verify no further movement, attack or automatic advance.
2. Repeat on ordinary terrain with a legal step. Expect no movement AoO and retain the general Leave notification. Compare an ordinary five-foot move. A shot at the destination has independent exposure.
3. Try Defensive with steps disabled. A live movement AoO lowers the score without hiding the route. Disable only the AoO registration and verify the general Leave trigger still fires along the accepted route. Repeat after pausing and changing the guard's resources.
4. Enable Stand Up from Prone. Declare a stand and inspect the prompt while Prone is present. Resolve once and verify one removal and one move cost. Move the actor during the prompt and verify interruption.

## Movement and restoration

- With two distinct threatened departures costing 5 ft each, a 15 ft allowance and CMD 15 guards, verify DC 15 then 27. At 20 ft allowance expect 15 then 17. Confirm skill chat and /mcm acro on agree. A failed check must retain the route and leave only the relevant opportunities active.
- Restore an unused turn, open M and use Re-evaluate Turn once. Confirm a fresh selection with the current map. Check that a repeated command, other actor, changed round and outstanding reaction cannot restart the turn.

### Conditions and effect timing

Use a composite effect with Prone and Blinded, then an inactive copy and a condition targeted to only one attacker. Compare both attackers' menus, also changing conditions during a maneuver reaction. Check one application at most. Run the same Power Attack with native effects alone and with Remove Effects enabled. Record the addon version, full console message, delayed-update state, effect count and native roll modifier. Verify no duplicate Power Attack or lost linked damage.

### House rule and native comparison

1. Check a fresh campaign and a saved MCM_REPLACE Off campaign. Verify the other homebrew options remain independent. With the rule on, use BAB 6, DEX 20, Large, recorded CMB 9 and Weapon Finesse with a greatclub. Expect base 12. Compare standard and replacement rolls against a known CMD, then add Improved Dirty Trick and try a −5 iterative. Test STR, DEX, size, positive and negative ATK and CMB changes individually.
2. Try a Human PC, a custom race, an outsider, an INT 2 elephant and a mindless creature. Expect Bluff adjustments 0, 0, −4, −8 and no Feint. Replace slot three of a three-attack routine. Verify one Bluff check before two attacks and only the first qualifying melee hit attempt gets ordinary Feint advantage. Repeat on failure, with Improved Feint as a move and with replacements off.
3. For the native comparison fixture, set FG_NATIVE to the private ruleset root and run tests/effects.lua from this extension using Lua 5.1 from repository root. It calls the real effect query, ability, grapple roll builder and modifier handler with simulated host services.

### Standing against reach

Put a prone speed 30 melee NPC 10 ft from a guard with 10 ft reach. Enable TRM Stand Up from Prone. Verify the stand, step and standard attack row at full HP and one HP, with a single visible group. Compare the risk tooltip. Decline the opportunity and verify exactly one move action, a step without a departure AoO and a single attack. Repeat with a new Prone record, stagger or incapacitation during the prompt. Verify no stale step or attack, no initiative advance and readable chat. Inspect the original and new Prone entries before resuming manually.

## 0.6.0 release checks

Use `FG_NATIVE` pointing to the authorized private ruleset root for the modifier, effect, parser and provider tests. Also run the Auto Damage context and mechanics fixtures and Skill Checks public API fixture. These fixtures simulate engine calls.

In a disposable live PFRPG campaign, in priority order, verify the following.

1. Install the versions in DEPENDENCIES. Arm +7, cover, concealment, advantage and critical damage. Open Semi, hover, Reset and More. Confirm identical deterministic scores and unchanged tokens, effects and keys. Execute an attack through confirmation and delayed linked damage. Only actual Geo cover and CT modifiers should apply. Interleave a manual GM reaction and verify the prepared entries work there. Repeat with Shift, Abort and an interrupted path.
2. With timers active, interleave a manual skill check and a scheduled Feint or Acrobatics check. Check only the manual roll uses the stack. Exercise failure, success, cancelled reaction and a delayed final verdict. Confirm the same route and only successful departure leases.
3. Use a BAB 8 NPC with primary, off-hand and ranged alternatives. Compare active numerical PA/DA with new activations. Test ATK −1 and CMB −1 separately and together. Trip in slot one with Haste, remove Haste before the grant and repeat with a labeled extra attack. Check one native roll and paired damage per remaining slot. Verify failure never applies the opening and target defeat ends the routine.
4. Delay a child reaction to a maneuver or grapple damage. Check initiative, Pause, Abort and rewind readiness before and after closure. Decline a rewind, commit another, then re-evaluate only a confirmed unspent turn. Run five identical NPCs in both modes with a connected client. Check grouped rows, hover, template values, scale and themes.
5. Disable Skill Checks, then use an older Auto Damage separately. Check skill choices disappear, incompatible automation reports its dependency and Manual still works.

### Power Attack component roles (0.6.2)

With Auto Damage 1.8.7 and /mcm debug on, select Power Attack for a BAB +8 STR 18 ranger using +2 rapier +12/+7 melee (1d6+6) and +2 dagger +12/+7 melee (1d4+4). Verify +6 damage on each rapier and +3 on each dagger in preview, chat and actual noncritical damage. Repeat with Double Slice and printed dagger +6, then Haste and a maneuver replacing slot one. Verify the extra rapier still receives +6. Move and make a single rapier attack, then reset and compare with the full routine. Check a dragon with bite, claws, wings and tail for distinct bonuses and check ambiguous low Strength with diagnostics enabled. These runtime checks remain pending.

## 0.7.0 ability checks

Run tactics.lua and redesign.lua from this package with Lua 5.1 and FG_NATIVE as the first argument. The tactics fixture runs both ordinary and ability-heavy planning, including a read-only provider and deterministic winner assertion. Run tests/auto_damage.lua for real verdict publication through simulated native dispatch. Use tests/reactions.lua as the entry point for its shared-state fixtures. Review the [ability report](Combat-Minion-Ability-Expansion-Report.md) for the lookup matrix and timing method.

### Live checklist (pending)

1. Use a backed-up PFRPG campaign with Auto Damage 1.9.0 Always, Geometry 0.12.1 and TRM 0.1.18. Repeat with Ask. Confirm that the GM can still drag, edit text and click damage. Check manual and automatic modifiers with one GM bonus armed. Compare a single click, double-click, Ctrl review, Close and Cancel at 100% and 150% UI scale under two themes. Test shared and individual preferences with two identical CT NPCs. Check a PC and a client get no dialog.
2. Give a troll rend (2 claws, 1d8+9). Test hit/miss, miss/hit, two hits, 3+ hits, two separate CT actions, a delayed critical confirmation, concealment, DR to zero, two targets and two rounds. Inspect each actual damage clause and HP. Try Rending Fury and Improved Rending Fury. Check that no extra attack is rolled. Test Hammer the Gap hit-hit-miss-hit with the second critical.
3. Use an eligible STR 18 two-weapon fighter with a rapier and an off-hand dagger. Reverse the printed order. Expect one 1d10+6 rider on the qualifying hit, none across targets, and no extra Double Slice damage. Repeat with PA, Haste, paid slot and a missed confirmation.
4. Test each Vital Strike tier with a 2d6 weapon, PA, flaming, DR and Sneak Attack. Expect 2, 4 or 6 additional d6 even on a critical. Devastating Strike adds a multiplying 2, 4 or 6. Decline the Attack action on an AoO. No Vital Strike on full or charge.
5. Charge at 5, 10, 30 and 60 feet of movement with speed 30. Try corners, difficult terrain, allies in the lane, elevated blockers, partial sight, reach weapons, exhaustion, stagger, a trip during movement, Pause, Resume and Abort. Inspect +2 and AC -2 through the next turn. Test pounce with and without explicit rake (2 claws +8, 1d4+2). Verify ordinary Full Attack stays unchanged.
6. Test bite plus trip against standing, prone, immune, flying and oversized targets, with and without a preconfigured reaction. Disable duplicate custom triggers. Check successful and failed CMD rolls, no reverse Trip, no maneuver AoO, and the timing of Prone versus remaining attacks.
7. Compare Point-Blank Shot at 30 and 35 ft, with elevation and a ranged critical, named effects and Geo automatic range enabled. Test target death, two queued callbacks, an interrupted or cancelled sequence and Rewind open, cancel, commit and failed restore. No stale dispatch or automatic fresh turn.

## 0.8.0 live corrections

Run `lua5.1 extensions/PF1-Minion-Combat-Manager/tests/tactics.lua "$FG_NATIVE"` from the repository root. The included fixtures/live.lua uses private native parser scripts when the argument points to the authorized references. The fallback uses simulated parser rows. The suite exercises the XML functions, simulated drops, real Geo planning and detached Auto Damage mechanics. Run Auto Damage tests/damage_applications.lua and Geo tests/attack.lua for the linked damage contract. See the [release checklist](Live-Corrections-Report.md) for in-client checks.

## 0.8.1 live checks

1. Run a wolf bite as a single, Full Attack and first slot before a claw in all three modes. Force miss, hit, failed check by ten and success. Expect one Trip per eligible hit, no prompt, reverse Trip or provoking event. Repeat against Prone, flying and oversized targets.
2. Pounce with Grab on one claw only. Verify legal subsequent bites and omission of prohibited two-handed attacks. Repeat with Improved Grab, a larger opponent, an explicit size exception and Freedom of Movement.
3. Compare +11 (+15 grapple) and CMD 23 (27 vs. trip) in debug and chat, with effects and both replacement settings. Expect +15 before live modifiers and +20 on eligible maintenance. Check native generic CMD compensation.
4. On the next turn compare maintain, damage, pin, release and ordinary attacks. Test Greater Grapple and Rapid Grappler success and failure. Escape from the other side, including a pin and a source-linked external pair. Preserve unrelated conditions.
5. Delay a reaction, pause, abort and rewind across the check. Confirm no duplicate checks, damage or initiative changes and verify restored CT ownership before re-evaluation.

## 0.9.0 grapple verification in live PFRPG

1. Use a source-linked pair with CMB +9, CMD 18 and Escape Artist +22, then +1. Compare manual selection and automatic choice. Repeat pinned, with SKILL and Dexterity effects, a specific grapple CMD and Skill Checks disabled. Failed checks preserve the effects. After escape, Reset must not offer a standard action or double move.
2. Compare a dagger full attack, natural attacks and a two-handed weapon against Escape and Reverse. Pin excludes attacks and reversal. Check both effect paths before and after reversal, then verify the new controller can maintain on its next turn.
3. Use bite plus Grab and Constrict (1d8+9) in all three modes. Force misses, failed and successful checks, DR, a critical bite and a delayed damage reaction. Expect one noncritical squeeze per successful check. Test Pin, damage plus squeeze and two independent Rapid Grappler checks. Stop on defeat.
4. Use Rake (2 claws +8, 1d4+2) with and without Pounce. Test the initial Grab turn, the next activation, a second manual click, explicit penalty exemption and a broken grip. Check attack history, native modifiers and one pair only.
5. Pause, abort and attempt Rewind during a pending roll. After a committed restoration check ownership and confirm no obsolete roll resumes. Test host and connected player reactions. Automated fixtures do not establish live FGU compatibility.

## 0.9.1 manual Pounce

With one active hostile Pounce NPC and no optional feats, double-click Full Attack from the CT and linked NPC sheet. Repeat by dragging each onto a token and CT entry with no preselection. Verify one dialog each time and Charge (Pounce) off. Cancel, then repeat with Remember, Share and Power Attack. Check +2 on each selected charge attack, one AC −2 effect lasting one round, and just the eligible printed Rake pair. Try adjacent and distant targets without moving. Reopen and confirm no charge or extra claws on unchecked execution. Single attacks and ranged routines should have no box. Verify semi-automatic and automatic Pounce still require Geo charge paths.

## 0.9.2 natural Rend

In PFRPG, set SA to `rend (2 claws, 1d6+7)` and Full Attack to `2 claws +8 melee (1d4+5)`. Use a healthy target, no other damage bonuses or DR, and Auto Damage enabled. Test a CT click, sheet drop, semi-automatic and automatic turns in fresh rounds. Also try `bite +8 (1d6+5), 2 front claws +8 (1d4+5)`.

- Verify the second successful claw on one target includes 1d6+7. On a confirmed critical expect 2d4+10 plus 1d6+7. Verify one damage application, no extra attack and no advance before reactions resolve.
- Miss, switch targets, then return using individual claws. Only successful same-target claws count. Repeat after spending Rend, then advance a round and verify it becomes available again.
- Rewind with a pending receipt. Confirm no delayed damage or stale count. Check `/mcm debug on` for the component names and final verdicts if the live statblock differs.

## 0.9.3 Rock Throwing

1. On a PFRPG host, pair `rock +6 (1d8+10)` and `rock +6/+1 ranged (1d8+10)` with SA `rock throwing (120 ft.)`. Check CT and sheet clicks and targeted drops, semi-automatic selection and automatic execution. With no other modifiers, verify +6 and 1d8+10 in the first band.
2. Test 120, 125, 600 and 605 feet. Expect stationary range penalties 0, −2 and −8, then no stationary shot. Check moving into range, then repeat with 60 ft. and Far Shot. Verify Deadly Aim is offered instead of Power Attack.
3. Remove the increment and check the debug explanation. Verify an unfamiliar ranged attack with an explicit increment, a javelin and a longbow. Check reactions and linked damage completion on each Full Attack component.

## 0.10.0 generated abilities

Run from the repository root with FG_NATIVE pointing to the private reference root.

```sh
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/catalog.lua
lua5.1 extensions/PF1-Minion-Combat-Manager/tests/tactics.lua "$FG_NATIVE"
lua5.1 tests/auto_damage.lua "$FG_NATIVE"
(cd extensions/PF1-Resource-Manager && PF1_NATIVE="$FG_NATIVE" lua5.1 ../../tests/auto_damage_resources.lua PFRPG)
```

The last check runs real catalog recognition, resource registration and two injury exposures with simulated injury evidence and native save transport. See [the prioritized live checks](Ability-Automation.md#live-fantasy-grounds-checklist) before campaign use.

## 0.10.1 live checks

1. Confirm automatic search still requires movement at 15 feet for a 5-foot bite. Manually hit from there with a spider and a wolf. Verify one injury save or one Trip, then repeat against blocked injury and Prone. Check extended reach, cover and ranged precision at 30 and 35 feet.
2. With Resource Manager 2.1.1 compare Shadow Strength damage, drain and periodic poison dice with each actual effect. Repeat a secret roll with a player connected. Check dose DC, extra duration, cure and rewind.
3. Refresh a monk with printed uses and DC. Try both native origins and clicking or dropping a single, a full attack and an explicitly unarmed Flurry. Add Power Attack and Vital Strike, check More choices, Remember and Ctrl review. Miss the declared slot. Check one use spent and no transfer. Repeat on step, move, charge and automated turns.
4. Inspect conditional descriptions and hover text against immune and ordinary targets, with a replaced attack slot and interrupted full attacks. Check narrow windows and theme scaling.

## 0.10.3

Run tests/tactics.lua from the repository root with the authorized native reference root as its argument. The [release checks](Rapid-Shot-Report.md) distinguish host simulations, live tests and tests awaiting provider support.

## 0.10.4 live PFRPG checks

1. Install Auto Damage 1.14.0 and Resource Manager 2.3.0. Test a marked slam, pure touch and unmarked weapon against living, undead and Death Ward targets in all modes. Include CT and sheet drops, out-of-turn attacks and marked AoOs. Verify one level on a hit, two on confirmed critical, none on a miss and no HP damage for a pure touch. Check independent saves after 24 game hours, reaction completion and rewind.
2. Drag mwk composite longbow +6/+6 (1d8+1/x3) with printed single +8, Rapid Shot and Deadly Aim. Verify exactly two attacks with Deadly Aim on or off, one activation, no second Rapid Shot penalty and no lost dialog. Clear remembered choices first.
3. Check BAB +6, recorded CMB +9, STR 14, DEX 20 and Weapon Finesse on a Medium NPC. With STR: 2, DEX: 4, ATK: -1 and CMB: 1, expect +13 on the first attack and +8 on the second, with no weapon bonus added.
4. Inspect grouped Trip and Feint choices for longsword +11/+6/+1, rapier +11/+6 and dagger +11, bite with two claws, and longsword +11/+6 with bite +6. Expect 3, 3, 0 and 2 eligible replacements. Confirm one consumed slot and normal independent Grab and Trip on a hit.
