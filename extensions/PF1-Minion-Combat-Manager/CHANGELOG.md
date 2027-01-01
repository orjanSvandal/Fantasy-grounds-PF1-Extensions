# Minion Combat Manager changelog

## 0.10.4

- Route marked Energy Drain components through Auto Damage 1.14.0 and Resource Manager 2.3.0, including pure touches, manual drops and marked opportunities. Score expected levels separately from weapon damage.
- Recognize unmarked bows through Geo. Keep printed Rapid Shot fixed in manual choices while retaining Deadly Aim and independent modifiers.
- Restrict individual maneuver and Feint substitutions to manufactured melee weapon slots, including iteratives and off-hand attacks. Preserve standalone actions and natural follow-ups.
- Verify the existing Finesse CMB selection with simultaneous STR, DEX, ATK and CMB effects against native PFRPG attack scripts.

## 0.10.3

- Compare ordinary and Rapid Shot Full Attacks using shared positions and separate ordered slots. Preserve uncertain printed routines.
- Bind manual options and ability loss to the source CT record across initiative. Fix Cancel and More initialization order.
- Recognize printed Energy Drain for GM review only. Resource Manager 2.2.0 cannot manage the delayed per-level lifecycle.
- Add a detached NPC step preparation adapter for provider integrations. External replay and reaction dispatch still need provider wiring.

## 0.10.2

- Reuse an equivalent Resource Manager 2.2 standard profile when registering a new NPC rider. Forward the source DC through the existing Auto Damage delivery override. Keep existing campaign profiles and older providers working.

## 0.10.1

- Keep native manual NPC attacks and their riders together outside normal reach. Retain tactical reach validation and live defensive checks.
- Bind Stunning Fist to the first qualifying unarmed component in singles, Full Attacks and Flurry. Support combined feat choices and manual paging.
- Show eligible conditional riders in tactical descriptions. Resource Manager 2.1.1 displays sampled ability dice.

## 0.10.0

- Add host CT ability generation, the A refresh control and per-NPC review, enable and disable commands. Preserve source records and existing native actions.
- Integrate Auto Damage ordered riders with Resource Manager for injury poison, disease, immediate ability loss, Web and Stunning Fist.
- Add resource-aware native Breath Weapon casts and bounded area tactics. Add opt-in classic Rage, assisted Smite Evil, Trample, fear, gaze and Swallow Whole. See Ability-Automation.md for exact limits and live tests.

## 0.9.3

- Classify Rock Throwing from NPC Special Attacks and the matching attack component. Pass its individual increment and five thrown bands to Geo. Keep the printed attack and damage unchanged.
- Carry custom range increments to Geo on native rolls in manual and tactical modes. Use Deadly Aim for thrown rocks and preserve explicit melee alternatives.
- Recognize ranged headings for unfamiliar weapons. Report unresolved range data in tactical diagnostics and retain the first-band limit when the maximum is unknown.

## 0.9.2

- Match natural Rend from Special Attacks against qualified claw names and comma-separated natural Full Attack components. Preserve the original CT text.
- Attach the printed damage as a non-critical, combined Auto Damage link on the qualifying attempt. A replay of the weapon does not inherit the rider. Keep the same target and round limits in planning and execution.
- Log resolved Rend counts under /mcm debug on. Add native parser and damage regressions for manual and both tactical modes.

## 0.9.1

- Always offer an unchecked Charge (Pounce) box for eligible manual melee Full Attacks, including CT and NPC sheet clicks and targeted drops. Remember stores only the ordinary feat choice.
- Reuse Charge bonuses, the one-round AC penalty and the matching printed Pounce/Rake sequence. The GM handles manual movement. Automatic and semi-automatic route checks are unchanged.

## 0.9.0

- Compare Escape Artist and CMB against grapple CMD, reverse an unpinned grapple in place, and re-evaluate only the remaining move after escape.
- Include printed Constrict in hit and check branches. Serialize each native damage receipt, including maintenance damage and Rapid Grappler follow-ups.
- Allow a printed Rake pair once against the same opponent held at turn start. Preserve Pounce and reject stale or already consumed grants.
- Keep legal attacks while grappled and release-and-attack for the controller. Avoid repeatedly scoring control already gained.

## 0.8.1

- Resolve printed Trip and Grab (including Improved Grab) after a qualifying hit even when a Full Attack has already committed the action budget. Separate manual and automated native result markers.
- Respect maneuver-specific CMB and CMD totals in forecasts and rolls. Account for Grab once, restrict later attacks while grappled and retain the original reaction and damage barriers.
- Consider noncasters for Grapple, track both sides by effect identity and offer release or CMB escape, including from a pin.

## 0.8.0

- Separate ordinary and double approaches from attack generation, retain legal routes alongside Charge and recover unvisited targets after a bounded search stops. Show Charge and Pounce paths through Geo's normal preview.
- Route host NPC sheet and CT attacks through the same manual choice and receipt handling, including targeted token and tracker drops. Resolve distinct printed full attack lines before relying on CT row order.
- Add automatic Manyshot on the original first bow slot with Auto Damage 1.9.0. Share hit probability, apply defenses separately and keep one history event. Use Geo 0.12.1 for linked Point-Blank Shot.
- Reconcile the explicit Staggered special quality on NPC add, startup and completed Rewind. Respect existing native conditions and restricted charges. Preserve a legal move when only the standard action remains.

## 0.7.0

- Share host NPC ability recognition, component history and conditional damage across tactical attacks and eligible manual CT double-clicks. Add Vital Strike tiers, Devastating Strike, Rend, Two-Weapon Rend, Rending Fury and Improved Rending Fury, Hammer the Gap and printed natural plus Trip. Add Geo Charge and Pounce with explicit paired Rake. Include Geo Point-Blank Shot in predictions.

## 0.6.2

- Determine NPC Power Attack multipliers from individual native components, known damage bonuses and weapon roles. Correct paired weapons including Double Slice, preserve iterative and Haste roles, and flag ambiguous evidence in debug output. Auto Damage continues to calculate and annotate the modifiers.

## 0.6.1

- Pass each executed component’s active feat totals to Auto Damage 1.8.7 for PA and DA chat annotations. Include Power Attack on native CMB rolls. Older providers retain their existing output.

## 0.6.0

- Require Auto Damage 1.8.4 for automation. Use its detached mechanics for offensive feats, precision and Haste, with one ordered copy of each native alternative. Use Skill Checks 1.6.3 for optional Acrobatics and Feint.
- Price maneuvers together with round choices and remaining attacks. Support body reach when the replaced weapon cannot reach. Keep a Haste copy of the original first attack and discard a lost grant.
- Isolate manual modifier keys and stack for owned rolls, including delayed skill rolls and linked damage. Keep manual reactions independent. Wait for matching native verdicts and final context closure before continuing.
- Share effective geometry with ally estimates. Refresh cached plans on relevant edits, skip diagnostic-only forecasts in normal play and check the remaining live slot at dispatch. Preserve the existing templates, settings, picker, reaction and rewind workflows.

## 0.5.7

- Use registered standing attack links in risk estimates. Protect newly applied Prone records during standing reactions.
- Verify interruption recovery after renewed knockdown, incapacitation, lost standard actions and interrupted Geo paths.

## 0.5.6

- Default the saved MCM_REPLACE switch to On. Use recorded CMB and the better Weapon Finesse alternative for all house-rule CMB checks, preserving iterative costs, maneuver bonuses and native effects.
- Recognize PC races, explicit creature types and animal or mindless targets for Feint. Allow Bluff to replace a melee slot and keep Improved Feint as a move action.
- Include supported native skill adjustments in predictions. Test against native grapple roll and effect code.

## 0.5.5

- Check targeted and conditional effects with the acting opponent before proposing and committing maneuvers. Avoid duplicate conditions after reactions.
- Wait for CoreRPG delayed effect updates before continuing. Preserve immediate write failure detection and discard stale callbacks.

## 0.5.4

- Charge half-speed departures once and determine full-speed DC per opponent. Show planned speed and DC and log the actual Skill Checks result.
- Add a host Re-evaluate Turn button to the active NPC control for restored unspent turns. Share the /mcm fresh safeguards.

## 0.5.3

- Rank provoking actions in both modes. Keep legal stand, step and standard attack combinations available, including against reach weapons.
- Value standing relative to incapacitation probability. Recheck remaining actions, target and position after standing.
- Explain expected movement and action interruptions in chat and retain technical diagnostics.

## 0.5.2

- Remove the conditional search predicate before executing the locked route, including when terrain rules preclude an Acrobatics check. Only successful scoped leases suppress departures.
- Check strict paths against eligible registered movement opportunities and preserve other Leave notifications. Keep rider and mount exposure separate.
- Recheck movement eligibility after interruptions, carry the Geo State context through resume and verify the standing location after the TRM gate.

## 0.5.1

- Subscribe to Combat Rewind host lifecycle v1. Park safe decisions, invalidate execution and history before restoration, block replay automation and require fresh-turn confirmation.
- Expose a read-only host preflight query for Minion execution.

## 0.5.0

- Read default intelligence independently of map and attack availability. Honor existing template overrides.
- Skip incapacitated actors at turn entry, after pending reactions. Retain limited actions at zero HP and for supported negative-HP exceptions.
- Add Reset and Back to the Semi-automatic picker. Offer optional uniform random recommendations after ranking.
- Exclude provoking shots from unattended selection and check live exposure again before each shot.
- Share PF1 CMB base calculations between prediction and native dispatch, including weapon substitutions, special size, feat and CMD adjustments. Keep Feint on Skill Checks.

## 0.4.1

- Expose eligible maneuver groups below the recommendation limit and retain uncertain damage estimates for review. Expand native stat fallbacks.
- Resolve replacements first and price both outcome branches, including Blind-Fight and mixed attacks.
- Add the default-off maneuver provocation option and position-specific ranged opportunity checks through Geo and TRM.
- Share a dark collapsed dropdown frame and explicit foreground across both windows.

## 0.4.0

- Replace the raw-weight priority table with normalized tactical utility, a -1 HP defeat boundary, path-cost and raw-damage policies, engagement memory and ten editable templates. Migrate earlier saved templates on read.
- Price exposed departures, native weapon threats, residual lethal risk, standing, combined conditions, allied initiative and enemy response. Charge Acrobatics only on threatened departures and remove minimum skill thresholds.
- Evaluate Trip, Dirty Trick (Blinded), spellcaster Grapple, maintenance, damage, pinning and Feint in the common pipeline. Add two independent opt-in house rules and an optional TRM opportunity event.
- Rank verified groups before truncation. Recheck remaining action availability during execution. Keep provider failures distinct from budget limits.
- Add simulated coverage and document approximations, outstanding live checks and missing provider contracts.

## 0.3.2

- Keep eligible Acrobatics routes when the same guard also registers unrelated triggers. Restrict successful suppression to verified departure AoOs.
- Read spaced skill modifiers and distinguish actual conditions from mentions in effect filters.
- Add optional host Acrobatics diagnostics and a one-guard regression covering successful and failed checks.
- Set and refresh the initial template selection explicitly. Open the list upward with six visible rows and native scrolling.
- Supply the PFRPG ruleset flag in the Minion turn fixture for Geo 0.8.1.

## 0.3.1

- Require Map & Geometry Manager 0.8.1. Use its shared ranged catalogue, elevation-aware distance, maximum range, Far Shot and firearm Touch AC verdicts.
- Cache repeated shots per plan, reuse tactical results and revalidate native attacks. Respect automatic range, firearm, cover and flanking options independently.
- Select built-in and saved templates from a dropdown. Move Tactics beside it in Minion Control and remove it from the action picker.

## 0.3.0

- Use non-expiring native effect queries for targeted and conditional modifiers, typed stacking, mitigation, critical confirmation, concealment and precision eligibility.
- Use Geometry attack eligibility and delegate live cover and flanking independently according to the attacker options.
- Rank Power Attack and Deadly Aim alternatives across complete routines. Apply one-round named effects only at attack execution.
- Group recommendations before applying the choice limit and add a template selector to Minion Control.
- Reuse effect snapshots, dice distributions and routine estimates within a plan. Correct the benchmark's mock alternative parser.

## 0.2.1

- Build the weapon catalogue on first use so startup succeeds when FGU loads scripts before exposing Lua globals.
- Test Minion script loading with globals unavailable and verify subsequent weapon lookups.

## 0.2.0

- Share template-driven tactical search and continuation between both automated modes. Add seven editable defaults, custom presets and NPC or type overrides.
- Classify native weapon routines and estimate hits, confirmations, effective damage, defeat and qualifying precision dice with discrete distributions.
- Present ranked recommendations, movement and attack risk, route previews and optional Acrobatics checks. Resolve checks through Skill Checks and scope Geometry leases to successful departures.
- Extend the turn executor with locked route validation, cancellation, pause boundaries, native precision clauses and diagnostics. Charge remains a manual action.
- Add simulated tactical tests, a planning benchmark and provider documentation.

## 0.1.1

- List the extension as PF1 Minion Combat Manager. Bundle fixed high-contrast dialog frames, labels, buttons and checkboxes.
- Show the selected route on the GM map while hovering over a movement choice.
- Offer a legal five-foot step and native melee Full Attack alongside the ordinary move and single attack in Semi-automatic.

## 0.1.0

Initial PFRPG test release. Added host CT configuration, native attack extraction, bounded geometry planning, GM selection, Mindless control, a shared execution state machine, pause and cancellation, diagnostics and simulated checks.
