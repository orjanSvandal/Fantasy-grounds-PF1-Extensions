# PF1 Minion Combat Manager

Current version: 0.10.4

Host automation for hostile PFRPG NPCs. This is a test build. Back up the campaign and run the [live checks](TESTING.md) before using it in play.

## Getting started

Copy the compressed extensions from `dist/` to the Fantasy Grounds data folder under `extensions/`. Remove older copies. Enable PF1 Minion Combat Manager, Map & Geometry Manager 0.12.1, Auto Damage 1.9.0 and Trigger & Reaction Manager 0.1.18. Enable Skill Checks 1.6.3 for Acrobatics and Feint. See [dependencies and integration contracts](DEPENDENCIES.md).

Set Auto Damage on Hit to **Always** for unattended turns. **Ask** waits for decisions. **Off** disables automation. Open the square-grid map on the host, use feet and check geometry with `/mgstatus`. Refresh with `/mgrefresh` after door or toggleable wall edits. Use Trigger & Reaction Manager to configure actual reactions.

Choose Manual, Semi-automatic or Fully automatic when a hostile NPC first becomes active. **Remember** saves its mode. Otherwise the choice applies once. The group checkbox applies mode, persistence and an explicitly selected template to identical hostile CT entries currently present. Matching uses the original source record, falling back to a name without instance numbering. Each caster warning is acknowledged separately. Use **M** to edit or reset control. Editing the active NPC this way stops its automation.

## Generating special abilities

Use **Auto Damage 1.12.0**, **Resource Manager 2.1.1** and **Spell Targeting 1.34.0** together for the new abilities. Older minimums elsewhere in this guide refer to ordinary combat. No new provider is needed just to load Minion.

Enable **Generate abilities on NPC add** or press **A** in a host CT entry to refresh that NPC and inspect availability. Open its CT spell list under **NPC abilities**. Use the Cast button for Breath Weapon. Clicking Damage directly bypasses the targeting, save and resource workflow. Automatic attack consequences need no extra button. They require supported Minion NPC dispatch, including in Manual mode. Commands and opt-in mechanics are in the [ability guide and verification report](Ability-Automation.md).

### Manual attacks and conditional effects

The GM adjudicates weapon reach on a supported manual attack. Tactical search and automated dispatch still require legal positions. Cover, target checks, the ranged Sneak Attack limit and rider prerequisites remain in force. A resolved hit can trigger eligible follow-ups even if ordinary reach has changed. Injury poison still requires actual injury.

A generated Stunning Fist with a known DC and uses can accompany compatible feats. Full attacks show the first qualifying unarmed slot. Flurry must identify an unarmed strike, since a weapon flurry alone is insufficient. The attempt is paid before that slot, even on a miss. More choices cycles through pages. Ctrl opens review for remembered choices. The picker labels possible automatic follow-ups separately from chosen feats. Use Resource Manager 2.1.1 to see the sampled ability dice in chat.

## NPC combat abilities

See the [ability report and rules index](Combat-Minion-Ability-Expansion-Report.md). Use Auto Damage 1.9.0 for hit receipts, Geo 0.12.1 for PFRPG and TRM 0.1.18. Enable automatic range penalties for the NPC faction for live Point-Blank Shot. Use a verified square grid and terrain data for charges.

On the host, double-click a single attack or Full Attack on a hostile NPC’s tracker entry or creature sheet with one opposing target selected. Alternatively, drag the attack onto an opposing CT entry or map token. A drop uses the receiving actor even with no target or a different preselection. A supported optional choice opens a compact dialog with expected damage and a suggested alternative. Hover for first-attack details. Choose Vital Strike only when spending an Attack action. Close or Cancel to roll nothing. Remember saves the selected combination separately for single or full attacks. Share applies the preference to the NPC identity. Hold Ctrl while double-clicking to review. Vital Strike always needs an explicit choice. Automatic riders alone need no prompt. Manual rolls retain GM modifiers. This path never advances initiative. The NPC may be out of turn. Use its CT entry or uniquely linked sheet with a matching routine and a valid map position. Marked opportunity attacks bypass optional choices. Damage clicks, unsupported routines and multiple targets normally stay native. Minion blocks recognized ability loss when a manual request cannot safely bind its rider. Provider-dispatched reactions can bypass this protection.

**Rapid Shot** remains optional for verified ordinary ranged Full Attacks. When the selected printed routine already includes Rapid Shot, manual choices keep it intact. Deadly Aim and other eligible choices remain available. Hold Ctrl while double-clicking to review a remembered choice. Tactical comparisons still include both variants when reliable.

**Energy Drain** requires Auto Damage 1.14.0 and Resource Manager 2.3.0 with PFRPG. Mark the specific attack with `plus energy drain` or `(energy drain)` and include a Special Attacks profile such as `energy drain (1 level, DC 21)`. Use the Resource Manager tracker to inspect levels and delayed saves. See [ability notes](Ability-Automation.md).

**Charge (Pounce)** appears for a Pounce-capable NPC's manual melee Full Attack even with no other optional feats or a saved choice. Check it before clicking the desired attack. The GM handles movement and charge legality. Minion gives +2 on each attack, adds the eligible printed Rake pair and applies −2 AC once for one round. It never moves the token or requires a charge route. The box always reopens unchecked, including when Remember or Share is active. Outside current reach, the estimate omits unavailable positional bonuses.

**Manyshot** applies automatically to a qualifying bow Full Attack. It uses one hit and two damage applications. Only the first arrow can crit or deal precision damage. A miss spends the opportunity. A Haste copy cannot repeat it. Check custom records for extra arrows already folded into unlabelled dice.

**Staggered** in Special Qualities supplies a permanent native condition even in Manual mode. An existing condition takes precedence. Check the actual field on imported NPCs. Creature names and undead type never grant the quality.

**Approach** in Tactics enables movement without attacking, including partial Double Moves toward distant targets. Hover to inspect the selected Geo route for Double Move, Charge or Pounce. A Staggered creature may charge up to one speed if legal. It cannot make an ordinary Full Attack, Pounce or Double Move.

See the [implementation report and live verification checklist](Live-Corrections-Report.md).

For semi-automatic or automatic turns, Move and attack permits Charge. A charge requires a legal Geo approach and an available native effect manager. Check the AC penalty, route exposure, and the chosen routine. Pounce uses a printed melee full attack. Follow-ups such as Rend are part of linked damage. Do not configure duplicate on-hit triggers or manually embed the same extra damage. Session-local hit history is invalidated by a committed Rewind. Play partially restored rounds manually.

## Selecting tactics

Choose a preset or saved custom template from the Minion Control dropdown. An unchanged selection preserves each creature’s own default. A changed template follows Remember and the identical-NPC checkbox. Unchecked Remember uses a temporary selection. Open **Tactics** beside the dropdown before choosing a control mode. The semi-automatic picker only displays actions.

Each recommendation groups the same target and native routine by action type. Stationary and five-foot-step full attacks share a group. Ordinary move-and-attack remains distinct. Click **+N** to show the N other discovered choices or **−N** to collapse. More choices continues the search and can add alternatives to earlier groups. A named feat on an action indicates activation. An already active feat stays in force.

## Reviewing a turn

Both modes use the same template, scoring, Geometry request and executor. By default Automatic selects the highest-ranked verified result within the search budget. Semi-automatic starts with five groups by default and adds **End turn**. **More choices** extends the existing ordered search. Changes to settings, combat inputs or geometry require a new plan. Search limits retain earlier confirmed options. End turn is available when no positive utility remains.

Hover over a recommendation to inspect damage, effective damage, defeat chance, cover, flanking, precision, cost and exposure. An asterisk flags an incomplete estimate. Hover also previews the route on the host map, with blue footprints and a gold destination. Enable `/mgoverlay hover` if necessary. Safe movement concerns registered departure threats only. An attack can still provoke. Conditional routes show the opponent and estimated success percentage of each required check.

Choose an action to lock it. **Manual control** and closing the picker leave initiative in place. Pause waits for a safe boundary. Finish any active prompts. Resume validates remaining work. Abort, closing the running window or `/mcm stop` leaves committed work intact. Native rolls, damage and reactions already dispatched may finish. Check chat before taking over.

## Tactics and storage

In **Tactics**, choose a template from the dropdown and edit its weights and switches. **Apply** returns the edited settings to Minion Control. You can also remember the NPC or its type. **Use automatic** saves the settings for this NPC and starts automatic play immediately at a turn-start prompt. **Save custom template** writes a reusable named copy. Reusing a custom name updates that copy. Saved NPC settings are independent snapshots. Reset individual and type overrides separately. Remembering a type removes the current NPC's individual override and leaves other individual overrides intact.

The host resolves `mcm.tactics` on the CT entry before `pf1mcm.types` by source link or normalized name, then the default. Custom presets live in `pf1mcm.custom`. Control mode and spell acknowledgement stay in `mcm.mode` and `mcm.ack`. Execution IDs and temporary choices are session-local.

See [Scoring, defaults and worked examples](SCORING.md) for the new priority table. The GM can assign any template to any creature. INT only determines the initial default. INT 16+ uses High, 10–15 Moderate, 3–9 Low, 1–2 Animal and zero or absent INT Mindless. Five specialist presets remain available.

Legacy snapshots and custom templates are converted in memory. Check the route policy, switching cost and combat style in Tactics. Saving writes schema 2 and retains the previous original in a sibling field ending in `_v1`. Old custom names colliding with new presets appear with a ` - legacy` suffix. Back up the campaign before switching versions.

## Combat actions

The planner considers replacing a melee attack with Trip, using Dirty Trick to inflict Blinded, initiating Grapple against eligible opponents, maintaining its own grapples, dealing grapple damage, pinning and using Bluff to Feint. These appear only with relevant statistics and supported native routines. Inspect the action cost and slot before selecting a recommendation. See the [provider notes](DEPENDENCIES.md) for reactions and the [acceptance checks](TESTING.md) before unattended play.

Use the campaign options under **Minion Combat Manager - Homebrew**. Existing saved values take precedence over defaults.

* **Maneuver and Feint replacements with Finesse CMB** defaults to On. This single switch preserves the existing MCM_REPLACE setting. Trip, Dirty Trick, grapple initiation and Bluff Feint can replace individual manufactured melee attacks, including iteratives and off-hand attacks. Natural attacks and extra Haste slots are excluded. Standalone maneuvers and hit-triggered Grab and Trip remain separate. Weapon Finesse compares recorded CMB to BAB + Dexterity modifier + maneuver size for all CMB checks. Turn it off for standard PF1 substitutions. Improved Feint can still use the move action. Grapple maintenance uses its own action.
* **Ignore special maneuver failure consequences** defaults to Off and suppresses reverse Trip on failure by ten. The original failed action still costs its slot. Ordinary opportunity attacks, failed maintenance and reaction processing continue.

## Checking Acrobatics

Utility templates with Calculated or Free movement consider Acrobatics automatically. Prefer safe gives exposed departures a larger cost. An eligible enemy needs a ready Trigger & Reaction movement / leave action with a native AoO cost. The mover needs a listed Acrobatics modifier or a known Dexterity score for the native untrained bonus. A safe route or five-foot step can rank ahead of the conditional route.

Use `/mcm acro on` for focused host console diagnostics and `/mcm acro off` to stop. General debugging includes these events. Both start disabled. Check the extracted modifier, template, DC estimates, conditional objective count, grouped position, selected route, verdicts and lease cleanup. See [the one-guard reproduction](TESTING.md#acrobatics-and-template-reproduction-for-040).

## Estimation and execution

- `actor.lua` and `weapons.lua` preserve native alternatives, counts, iterative bonuses and component-specific bands. Geo identifies ranged weapons and resolves native weapon records, explicit increments and maximum ranges. Minion retains melee reach and natural attack traits. Unknown melee weapons use ordinary reach. Unknown ranged increments exclude the routine. If Geo cannot establish a maximum, only the first known increment is considered. Put range information after damage, for example `Javelin +6 ranged (1d6+3) range increment 30 ft.`.
- Geo evaluates the live shot for initial priorities. The planner requests bounded tactical positions and prices each returned destination with Geo’s elevation-aware distance, Far Shot penalty, firearm Touch AC verdict and effective cover and flanking. The hover details show distance and range band. Position results are shared within a plan. Every dispatched component gets a fresh check.
- `stats.lua` convolves discrete dice and attack distributions. Natural 1 and 20, threat and confirmation, native critical multipliers, misses, concealment, unconditional DR, simple typed resistance, temporary HP and the entire routine contribute to the estimate. Hypothetical flat-footed, touch, flanking and ordinary defenses remain separate. Unknown inputs are flagged. Dice and outcome caches expire with the plan.
- For clear Sneak Attack dice, a qualifying melee flank or supported flat-footed state allows one added precision clause per hit, limited to 30 ft for ranged attacks. Precision does not multiply on a critical. The clause is attached only to a freshly parsed step delivered to Auto Damage. Concealment, supported immunities, ambiguous native extra dice, existing precision or a linked Sneak Attack effect prevent automatic additions. No global effect, independent roll or HP write is used.
- `templates.lua`, `objectives.lua` and `plan.lua` order plausible scenarios, ask Geometry for legal results and price the returned component distances, penalties, cover and flanks again. A five-foot step can precede a native full routine or single. Ordinary movement permits a single. A double move only positions. Approach uses a bounded future attack position. Away considers all opponents.
- `acrobatics.lua` estimates checks from listed Acrobatics and CMD. Half speed doubles only the relevant departure costs. The planner allocates the available extra movement in encounter order and counts shared departures once. A guard gets the full-speed modifier only if a relevant departure remains at full speed. Other transitions keep their ordinary cost. Full speed adds 10 to the DC and each additional opponent adds 2 in departure order. Only selected conditional routes roll. A failed verdict leaves that opponent's AoOs live on the same route. Success applies narrowly scoped, temporary Geometry leases.
- `executor.lua` serializes checks, validates the locked route again, executes movement, rechecks each attack and waits for Auto Damage context and reaction completion before advancing once. `turn.lua` and `ui.lua` own host events and dialogs. Use `/mcm debug on` for detailed console diagnostics and `/mcm debug off` to disable them.

## Combat modifiers

Use Auto Damage 1.8.7 or later for per-roll PA and DA chat totals, including PA on combat maneuvers. Older supported versions retain their original chat output.

The host queries CoreRPG effects with expiration disabled, passing the other actor and native attack filters. It combines ATK, DMG, AC, confirmation, typed bonuses, common conditions, concealment, immunities and simple DR or resistance with the printed attack. Queries and probability distributions are cached only for this plan. Live components get fresh eligibility checks. An unrelated DMG bonus no longer disables Sneak Attack.

Cover reduces hit probability. For each category enabled for this attacker, Geo 0.12.1 owns native application. Native partial or ordinary cover subtracts 2 or 4 from attack. The defender only adds any excess effect cover beyond the roll tag. When automatic cover is disabled, Minion supplies the missing penalty. Flanking, range penalties and firearm Touch AC each follow their own Geo option. Minion supplies only disabled categories on the freshly parsed step. Firearm Touch AC preserves Deadly Aim eligibility.

**GM modifiers.** Prepare keys or stack entries for your own rolls as usual. Minion ignores these for its automated checks, combat maneuvers, attacks and linked damage. GM reactions use normal modifiers. Choose Manual to modify the NPC’s turn by hand. Avoid third-party hooks that read the stack outside native modifier handling.

**Round choices.** A recognized feat and positive BAB let the planner compare Power Attack and Deadly Aim on complete sequences, including maneuver branches. The first relevant native dispatch installs one named, one-round numerical effect per selected feat. The shared effect covers the common bonus. Auto Damage supplies the remaining per-slot difference, including exclusions and represented amounts. Active GM effects stay in place. Aborting after activation leaves the round effect in force.

**Attack slots.** Each native alternative keeps its own printed order and matching damage. A replacement spends exactly its chosen slot. A Haste recommendation adds one copy of the original first attack at the end of a qualifying full attack, even if a maneuver replaced that original. Losing Haste cancels the unused copy. Recognized Haste labels prevent duplication. Repeated first-weapon bonuses prompt a check of the printed routine. An unlabeled extra attack already folded into an NPC stat block cannot always be distinguished from ordinary iteratives or natural attacks. Check such records manually.

## Known limitations

* No live FGU verification yet. Host-only PFRPG. Use a fresh turn with no prior manual actions. The providers cannot account for unrelated manual actions, ammunition, reloads, head switching, every special weapon rule or all movement already spent.
* Mounted combat, spells, unlisted monster abilities, multi-target allocation and campaign lethality adjustments remain manual.
* Native conditions that depend on position see the live token during planning. Geometry handles hypothetical cover and flanking. Exotic bypass combinations, global effect changes while the picker is open, unusual critical dice, unlabeled off-hand attacks and custom immunity exceptions may need manual review. Use Reset after such changes. Handedness uses explicit labels, native Strength multipliers and common weapon classifications. Auto Damage checks touch exclusions per slot. Only the common mixed bonus persists for independent attacks outside the routine.
* Estimates model supported native numbers. Conditional effects, hidden modifiers, defense substitutions, unusual damage types, precision already folded into unlabelled base dice, immunity exceptions and changes during roll reactions can alter outcomes. Verify ambiguous NPCs manually. Flanks use Geometry partner reach and supported ability checks. Range penalties are applied to fresh steps. Geo handles enabled automatic modifiers. Check independent third-party adjustments.
* Land movement assumes ordinary terrain when Geometry has no terrain data. Acrobatics excludes known difficult or unavailable terrain, observed movement restrictions and enemy-occupied spaces. Explicitly check armor, load, special terrain and conditions that the stat block omits. A missing skill, provider or verifiable AoO registration excludes that conditional option. Missing CMD gives a conservative 0% estimate. The provider still decides a selected check.
* Bounded Geometry searches can be inconclusive. Stale routes, failed checks at the API level, interrupted actions, removed targets or NPC death return control to the GM. No partial attack retry. Missing door updates require a manual Geometry refresh.
* Technical watchdogs need an asynchronous `Timer.start`. Movement allows 60 ticks without progress, other technical waits 120. Pauses and recognized prompts suspend accounting. Without timers, use `/mcm stop` for missing callbacks. Elapsed time never acknowledges an action.
* Voluntary offensive maneuvers require a native melee routine. CMB checks require usable CMB/CMD. Feint uses Bluff and its own DC. The −4 penalty requires a known nonhumanoid type. INT 1–2 uses −8 instead. Confirmed mindless targets cannot be feinted. The planner considers one intervention per routine. It can substitute Trip, Quick Dirty Trick at the first full-attack slot, Two-Weapon Feint or a permitted house-rule replacement. Improved Feint and Greater Grapple can use a move, Rapid Grappler can chain a swift damage attempt, and dropping an owned grapple is free. Direct attacks can use other native offensive feats. Arbitrary third-party action grants and simultaneous combinations of multiple optional feats are outside the supported data.
* Grapples are tracked for pairs initiated here. Damage uses a recognized light, dagger, natural or unarmed attack. Check hand availability, size categories sharing a footprint, additional legs, airborne or unusual bodies, spell levels, special senses and printed maneuver-specific bonuses. Remove a Dirty Trick condition manually if the target spends an action removing it. The planner estimates this choice. Ordinary external inputs cannot establish all these facts.
* Configure the matching TRM opportunity presets for movement, ranged attacks and standing up. Provoking maneuvers and Greater Trip still need explicit registrations. Review [missing contracts](DEPENDENCIES.md#missing-public-contracts) before using these mechanics. Verify any interrupted native action before continuing manually.

## Maneuvers and opportunity attacks in 0.6.0

In Semi-automatic use **Maneuvers** to inspect eligible sequences from all returned positions, including groups below the recommendation limit. Expand groups to see individual replacements. **Recommendations** returns to the normal ranking. **More choices** can search further. Strict movement restrictions, risk ceilings and the selected template still apply. Utility profiles include Moderate, High and Rogue. The raw and nearest profiles retain their strict policies. Sneak Attack affects the potential payoff. Same-turn Feint plus attack requires a legal cost such as Improved Feint or Two-Weapon Feint.

**Combat Maneuvers Never Provoke AoO** in **Minion Combat Manager - Homebrew** defaults to Off. Enabling it skips only Minion's maneuver provocation and its estimated cost. Independent TRM triggers on native CMB rolls still operate. Greater Trip, standing, movement and ranged shots are separate opportunities.

For ranged weapons the planner checks Geo reach at the projected firing position for each component, independently of movement. It respects exhausted CT resources, reaction restrictions and Point-Blank Master with a matching weapon in parentheses. Other unstructured exceptions need GM review. See DEPENDENCIES.md for reaction registration.

## Host controls in 0.6.0

INT 1–2 defaults to Animal. Absent INT defaults to Mindless. Individual and type settings take precedence. Use the Tactics reset controls to remove a saved assignment. Semi-automatic and Automatic advance past incapacitated actors before planning, even without a token. An entire cycle of skipped actors stops on the first repeated actor to avoid a runaway round loop. Manual mode stays manual. A staggered or disabled actor retains a limited turn. Diehard and ordinary Ferocity permit limited actions below zero unless dead or explicitly incapacitated. Limited-use Orc Ferocity needs an explicit active Ferocity condition. Manage self-damage and limited uses manually.

In the picker, **Reset** discards the current search, estimates and preview and reads the live encounter again. **Back** returns to Minion Control with the current template. Neither button spends an action or reverses manual changes. Manual spending outside Minion is not tracked. Use manual control if a manual change already used an action.

Both modes retain legal provoking actions. Stand, step and single melee attacks can be combined. Standing receives recovery credit when survival is likely. The host rechecks the actor, position, target and remaining actions after reactions. An interruption leaves initiative in place. Use /mcm debug on for technical details. Movement checks and movement suppression do not exempt a shot.

### Randomized Tactical Selection

Open host campaign options under **Minion Combat Manager - Randomized Tactical Selection**.

| Setting | Default | Meaning |
| --- | --- | --- |
| Enable randomized tactical selection | Off | Select uniformly from qualifying groups after scoring. |
| Maximum ranked choices | 3 | X, from 1 to 20. |
| Maximum score drop (%) | 15 | Y, from 0 to 100 in steps of 5. |
| Prefer combat maneuvers | Off | Use the competitive CMB pool first. Feint stays in the ordinary pool. |
| Maximum maneuver score drop (%) | 25 | Z, independent of Y, from 0 to 100 in steps of 5. |

For scores 100, 95, 88 and 83, the default enabled pool contains the first three. With maneuver preference enabled, Trip at 82 and Blind at 78 qualify even below that pool. With no qualifying maneuver the ordinary pool applies. Semi-automatic labels the choice **[Random pick]** and waits for your click. Reset draws again. Automatic executes the choice. Manual ignores these options. Use `/mcm debug on` to see pool IDs, scores and selection reasons, then `/mcm debug off`.

## Combat Rewind / Time Warp

Combat Rewind 1.6.1 is optional. Opening a host offer requests a pause. Finish pending native work first. A suspended Geo movement still blocks restoration. Declining the last offer reopens a retained decision or leaves the action paused for explicit Resume. Closing the control window still aborts. Apply or failure discards the old plan and engagement history. A failed restore always needs review.

After successful restoration, check the restored active NPC, initiative and its actual unused actions. **Only for a completely unspent turn**, after all dice and prompts have settled, open the active NPC’s **M** control and press **Re-evaluate Turn (unspent only)** or type `/mcm fresh` to start the saved mode with a new evaluation. Otherwise continue manually. Restoring does not prove a full action budget. The command is single-use for that checkpoint and actor, and expires on a turn change.

Minion checks active maneuver conditions relative to the attacker and waits for native delayed effect batches. An unconfirmed immediate effect write still interrupts the action. Verify the tracker before manually continuing.

### Natural Trip, Grab and grapple ownership

A supported hit with a printed natural attack such as bite (1d6 plus trip) or claw (1d4 plus improved grab) triggers a native check after damage. The special attack can also name the component, for example Grab (bite). An unqualified Grab entry alone never assigns a limb. Keep duplicate on-hit triggers disabled. These checks cost no slot, require no prompt, cannot provoke and do not reverse Trip on failure. A miss, invalid target for the ability or failed check leaves later legal attacks available. Grab normally requires a target no larger than the attacker. Explicit size caps such as Grab (Large or smaller) and one-size-larger exceptions require reliable size data. Unusual wording needs GM review.

The controller can maintain, damage, pin or release. Selecting an ordinary attack instead releases a Minion-owned hold first. Standalone Release ends the selected sequence. The victim can escape by CMB or Escape Artist even when pinned. Manual pairs require separate active Grappled effects with the controller as source on both actors and the same source on any Pin. Unlinked or ambiguous conditions need manual adjudication.

Maintenance uses the existing single melee routine and eligible damage profile. Rapid Grappler chains the supported damage check after successful move-action maintenance. No multiple simultaneous holds, −20 hold, grapple relocation or new movement plan after a voluntary Release. Verify nonstandard statblocks and externally managed grapples manually.

### Starting a turn in a grapple

Open **Maneuvers** to see both Escape choices when the skill provider is available. The automatic selector compares the better check against ordinary legal attacks and Reverse. A grappled victim may use a single or full routine that needs no two-handed attack. A pin prevents ordinary attacks, Rake and reversal. Escape or Reverse costs a standard action. Successful escape can offer the remaining move or standing up. Reset retains that spent standard action. Reverse changes both original effect sources and transfers maintenance to the new controller.

A printed **Constrict (1d8+9)** supplies separate, noncritical bludgeoning damage on a successful initiation (including Grab), reversal, maintenance, damage or Pin check. Successful Rapid Grappler damage checks each qualify independently. Escape alone does not trigger it. Do not register duplicate damage triggers. Only simple printed dice with an optional signed constant and physical type are recognized. An unquantified ability or a compound expression needs GM handling.

**Rake (2 claws +8, 1d4+2)** uses the two printed claws before the selected eligible stationary action against the same grapple opponent. The host must observe both grapple effects at the start of the turn. No ordinary Rake on the initial Grab turn. The Pounce exception is separate. A printed no-penalty exception immediately following the Rake clause offsets the native Grappled attack penalty. Unusual Rake counts, ambiguous repeated claws and unlinked grapples require manual review.

Manual support applies to Minion's intercepted single-target NPC routines and their hit-triggered checks. It does not intercept arbitrary third-party damage or CMB rolls. Use Semi-automatic for explicit grapple choices. Rewind clears opening eligibility and never infers a new Rake grant from a restored mid-turn position.

## Natural Rend

Use the NPC Special Attacks field, for example `rend (2 claws, 1d6+7)`. Two successful claws against the same target in one CT round add 1d6+7 to the second hit, once per attacker per round. This appears in the linked damage roll. It costs no attack and never multiplies on a critical. A missed claw leaves the count unchanged. Manual attacks must pass through the Minion NPC attack handler with a resolved target. Use `/mcm debug on` to inspect the actor, target, round, component, hit result, count and spent status in the console.

## Rock Throwing

Pair `rock +6 (1d8+10)` with `rock throwing (120 ft.)` in Special Attacks. Minion uses the listed increment for that NPC. Five increments give a maximum of 600 feet in this example. Keep the racial bonus and Strength contribution in the printed values. Geo handles penalties and Far Shot. Deadly Aim is available to eligible creatures. Full attacks use only the printed routine.

For unfamiliar ranged weapons, use a native ranged marker or a `Ranged:` heading and supply a reliable increment, for example `spore +6 ranged (1d8+10) range increment 40 ft.`. An unknown weapon type with no maximum is limited to its first increment. With no reliable increment, Minion omits the shot and logs the reason with `/mcm debug on`.

Reuse an equivalent Resource Manager 2.2 standard profile when registering a new NPC rider. Forward the source DC through the existing Auto Damage delivery override. Keep existing campaign profiles and older providers working.
