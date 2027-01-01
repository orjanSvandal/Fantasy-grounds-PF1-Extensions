# PF1 Trigger & Reaction Manager

Current version: 0.3.0

Host reactions can reserve and commit Resource Manager v2 costs. Discarded managed saves and damage requests enter GM review.

[Native layout and compatibility checks](../../docs/native-layout.md)

Preview for Fantasy Grounds Unity with PFRPG and 3.5E. The automated checks use Lua, native source references and simulated tabletop services. Live host/client testing is outstanding. Start with a disposable campaign. [Public API and architecture](API.md) · [Verification and tabletop test plan](TESTING.md)

## Install and try it

Build with `python3 tools/build.py build PF1-Trigger-Reaction-Manager` or use the matching release asset. Put the single .ext in the Fantasy Grounds data folder under extensions. Remove older copies. Enable **PF1 Trigger & Reaction Manager** when loading the campaign. Check for the 0.3.0 announcement.

1. Put the character in the Combat Tracker (CT). Open the character sheet's **Combat → Reactions** window. The GM can also activate an NPC and use `/trmanage`. NPC entries belong to that CT instance. PC definitions persist on the character.
2. Add a reaction, name it and leave Automatic unchecked for Ask. Choose **manual / test**, **All** for both relationships and no link. Set a round limit of one. Choose Conditional, success → miss, failure → unchanged. Enable it.
3. As GM, run `/trtest hit 24`. Tick the reaction and choose Save Choices. The prompt stays open. Decline All and repeat. Confirm the saved Yes. In the GM manual reaction window, resolve the action and click **Success**. Expect one final test MISS. Use Reset before repeating.
4. Edit or copy the record to make real reactions. Copies start disabled. Up and Dn change tie order. Higher priority goes first. Del removes that entry. Refresh reloads remaining uses. GM Reset affects the shared pool if configured.

## External Action Links

A cooperating provider can open the existing editor for an individual weapon or spell link. Save a new draft to bind it. Cancel or close to discard. Existing edits are live. Linked Action rows also appear in Reactions. Source, origin and execution target belong to the link. Edit the target relationship, conditions, geometry, usage, priority and Automatic setting normally. For damage choose **Trigger...** to change timing. Only After resolution can supply applied damage.

Deleting or disabling a trigger must leave the provider route blocked until explicitly restored. Duplicate the source link in its own extension. The [provider contract](API.md#external-action-links-v1) and [Auto Damage implementation prompt](AUTO-DAMAGE-HANDOFF.md) describe the required integration. Auto Damage 1.14.0 does not implement the adapter or its Always/Conditional controls.

## State changes

With Auto Damage 1.6.4, the host hands matching setter and effect observations to the action for a single blocking State publication. Other observations keep their existing timing. Choose **Trigger...** and search for State. See the [five setup recipes and migration notes](STATE-SETUP.md). See the [Auto Damage producer contract](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md#state-change-in-160).

Use the [host integration guide](STATE.md) for producer-controlled Before and After decisions. Use **Add condition → Power Words State** with Power Words 2.2.1 to compare history and live data. Native CT observations are After notifications. Existing attack and damage gates retain their own timing. No state event rewrites an already applied result.

For a temporary Ask entry, activate a CT actor and use GM `/trstate health hp`, `/trstate health temp`, `/trstate health status`, `/trstate effect` or `/trstate condition Prone`. Change the actor's fields and inspect `/trpending` before answering. A new test replaces the previous definition. Resolve pending prompts first. Use `/trstate off` to stop. The command does not make the changes itself.

With Combat Rewind, use **1.4.2 or later** for automatic suppression. Older versions expose no restoration flag. Neither extension requires the other.

## Optional services

| Provider | Function and fallback |
| --- | --- |
| Auto Damage 1.6.4 | Required for automated links. Enable its Ask or Always setting. Off or absent leaves manual resolution. Its own prompts govern subsequent links. |
| Skill Checks 1.4.11 | Supplies Attack Check and opposed comparisons. Configured checks require this provider. Ordinary links and manual decisions work separately. |
| Map & Geometry Manager v1 | Tested with the 0.11.0 scripts on a simulated map. Needed for movement, distance, sight, effect and reach. Missing, pending and invalid geometry never pass a required test. |
| [Power Words 2.2.1, API v1](../PF1-Power-Words/API.md) | Enables **Power Words Condition** and **Power Words State**. Other conditions work independently. |
| Spell Targeting | Optional. Cast processing stays with the existing hooks. |

## Trigger catalogue

Click **Trigger** and choose when to react. The left column lists distinct timings in play order. The **Original action** column explains what happens at that timing. Ask and Automatic control how you respond and do not change the timing.

| Original action | What it means |
| --- | --- |
| Continues | You can react while the action proceeds. |
| Waits for reactions | This action waits for decisions and execution. Other targets and unrelated rolls can proceed. |
| Already resolved | The result is final. A reaction can respond to it without changing it. |
| Only guided moves wait | Movement run by Map & Geometry Manager can pause. A manual drag has already moved the token. |

For a host attack, choose **After rolling, before defence** to hold chat and let the GM adjust AC. Choose **Hit or miss before chat** to test the provisional outcome and allow an explicit override. You can still search by the original family and phase IDs in the table below.

| Family | Phases and limitations |
| --- | --- |
| attack | **before** pauses host resolution after dice land, before AC comparison, attack chat, completion and Auto Damage. **beforeRoll** is the earlier notification at dice dispatch. **preliminary** holds a targeted host comparison before final delivery. Match hit or miss. A threat counts as hit. final observes native ApplyAttack after publication, including client-originated attacks. |
| cmb | As attack for PFRPG grapple/CMB. Ordinary 3.5E grapple has no comparable preliminary verdict. |
| confirmation, concealment | Host before notification and final stage observation. A failed confirmation can still leave a hit. A threat's attack publication is separate from confirmation and miss chance. No override of those follow-ups. |
| save | before on the rolling host. With a DC, preliminary holds the host's ApplySave before success/failure output, evasion and damage state. Roll chat may already exist. final follows application. A host save without DC only has roll notifications. The saving actor is source and spell origin is target. |
| skill, ability, initiative, resistance, spell failure | Host before, rolled (holds result handler), final after handler. No roll rewriting. Initiative final indicates dispatch of the CT update. |
| spell | casting holds the host's Cast result handler. final means that handler returned. Other rolls in the same Cast may run separately. |
| damage, healing | Host before roll. apply holds host health application, including incoming notices. final follows the native application handler. Roll chat and prior defences may already have run. No undo. |
| movement | move for committed movement. enter and leave use footprint square deltas. through requires entry and later departure on the same exact path. One offer per reaction per phase per movement sample. With Geometry executor movement, leave can pause before departure. Native drags and other phases are notifications. |
| combat | turnStart, turnEnd, roundEnd and roundStart. Round end is inferred at the following native round start above round one. Bulk advances have native callback granularity. Reset, rest and clearing the CT are ambiguous combat boundaries, so there is no combat start/end trigger. |
| effect, health | added, removed on the CT actor. changed on observed current HP changes, status on health state observations including dying/dead. The initial observed update establishes a baseline. |
| manual | test supports hit, miss, success, failure and cancel with synthetic defence 20. |

The host has no general pre-resolution callback for dice resolved on a client. Roll on the host for either attack pause. Player-owned reactions to that host roll can still be confirmed remotely. Untargeted attacks, custom Attack Check comparisons and already completed actions cannot be intercepted as ordinary preliminary attacks. Client-local skill checks, spells and initiative may never reach the host as roll events. Never depend on a notification to prevent consequences.

## Filters and conditions

The reaction owner is the character whose entry is being evaluated. Source performs the triggering action. Target receives it. Self matches the same CT identity, Ally a different actor in the same known faction, Enemy the friend/foe pair, All any actor or no actor. Neutral and unknown factions are never assumed hostile. On movement, effects, health and turns the changed actor is source. Round events have neither actor. Use All for absent roles.

Conditions are ANDed. Add condition lists applicable keys. Enter text without quotes. Use the subject selector for actor tests. Remove conditions that no longer fit after changing triggers. Unsupported or missing data fails closed. Debug distinguishes missing metadata from a negative comparison.

| Key | Value |
| --- | --- |
| attack, critical | melee, ranged or cmb. For resolved attacks use normal, threat or critical. |
| result, originalResult | hit, miss, success or failure as applicable. The main outcome filter uses the current verdict unless Use original result is checked. |
| skill, save, level, damage | Native skill or save name, exact spell level from the action path, or one native damage clause type. |
| hp, ranks | Current HP at or below a number, or a rank requirement such as Ride>=5. NPC bonuses are not ranks. |
| required, forbidden, condition | Effect text present, effect text absent, or a native condition present on the selected actor. |
| actor, status | Exact CT or PC record path, or native health status string for a health event. |
| Native Condition | A native conditional expression such as `IF: prone; IFT: TYPE(undead)`. |
| Power Words Condition | A comparison such as `[SOURCE.RANKS:Ride] > 5`. Actors are named inside the expression. |

### Native Condition

Use **Add condition → Native Condition** on any trigger. Choose the subject and type a predicate or an uppercase `IF:` or `IFT:` clause. A bare predicate implies `IF:`. Separate clauses with a semicolon to require all of them. Inside a clause, use native uppercase `AND` and `OR`, comma alternatives and `!` negation. For example, `IF: prone OR CUSTOM(Sentinel); IFT: TYPE(undead)` requires the subject to be prone or have the Sentinel effect text, and the opposing actor to be undead. Keep effect actions, bonuses, dice and ELSE branches out of this field.

| Subject | IF tests | IFT tests |
| --- | --- | --- |
| Owner | Reaction owner | Event source. If absent or the owner, use the event target. |
| Source | Event source | Event target |
| Target | Event target | Event source |

IFT also swaps the actor used for comparisons by the predicate. Subject selection never changes the reaction action's target. An event can have no target. Only use clauses that have the actors they need. An absent IFT actor fails even for `IFT: !prone`.

The current ruleset provides predicate names, descriptors and comparisons. For example, try `IF: SIZE(>=large) AND !prone` or `IF: ALIGN(chaotic evil)`. Use `CUSTOM(...)` for arbitrary effect text. `RANGE` follows native token rules and `TAG` uses the event's native action tags when supplied. These queries read the current state without installing effects or expiring uses. The older **condition** row still accepts a single condition name.

### Power Words Condition

With Power Words API v1 loaded, choose **Add condition → Power Words Condition** on any trigger. Type one comparison into the value field. The expression names its own roles. `OWNER` is the reaction owner, `SOURCE` is the event source and `TARGET` is the current event target. Only reference actors present at this phase. The [Power Words API](../PF1-Power-Words/API.md) defines the expression language, statistics and missing-value behaviour.

| Expression | Test |
| --- | --- |
| `[SOURCE.HD] > [OWNER.HD] - 5` | Compare source Hit Dice to a threshold based on the owner. |
| `[SOURCE.RANKS:Ride] > 5` | Require more than five actual ranks. |
| `[SOURCE.BAB] > [OWNER.BAB]` | Compare base attack bonuses. |
| `[OWNER.HP] < [OWNER.HPMAX] * 0.5` | Require the owner to be below half HP. |
| `[SOURCE.HD] >= [TARGET.HD] * 2` | Require at least twice the target's Hit Dice. |

For **damage received by the owner**, choose Damage, **Before applying to HP**, Target **Self** and Source **All**. Add Native Condition on Owner with `IFT: TYPE(undead)` and the first Power Words example. Both must pass for the same incoming damage event. HP comparisons here see pre-damage HP. Use **After resolution** to check updated HP.

The host evaluates each reached row when offering and rechecking reactions. A false result simply skips the reaction. Missing actors, unknown native predicates, invalid expressions, unavailable values and provider errors block the reaction and generate a local GM diagnostic. Repeated identical errors on a row are suppressed until a successful evaluation or edit. Use `/trdebug on` for individual skips. With the API absent or incompatible, the picker omits the new Power Words option. Existing rows show **Needs API v1**, retain their text and block execution until corrected or the provider returns.

## Rider and mount

Use [Geometry Manager API v1](../PF1-Map-Geometry-Manager/API.md#mounted-combat) with mountedStatus, tested with version 0.9.1. Activate the pair through Geometry first. The host reads the active relationship again on each eligibility check. A retained selection after dismount and tokens occupying the same squares do not qualify. Changing mounts, transferring a token, teleporting or reopening the campaign follows the current Geometry status. A rider has at most one active mount and a mount at most one rider.

- **Event source** and **Event target** can match **Owner mount** or **Owner rider**, or the corresponding partner of the other event actor. For example, Enemy → Owner mount restricts an attack to the current mount regardless of its faction. **Not my mount** excludes that mount. Src and tgt mean source and target. Exclusions require a mapped base and an actual actor to compare. A known dismounted base has no matching partner.
- **Subject**, **Action target** and **Range to** offer the mount or rider of Owner, Source or Target. Range still starts at the reaction owner. Native Condition tests the selected partner with IF and the base actor with IFT. For example, select Owner mount and enter `IF: wounded; IFT: !prone`.
- **Power Words Condition** also accepts the six additional roles, for example `[OWNER_MOUNT.HP] < [OWNER_MOUNT.HPMAX] * 0.5` or `[SOURCE_RIDER.HD] > [TARGET.HD]`. See the [role table](API.md#rider-and-mount).
- If the Geometry API is absent, new mounted options are hidden. A saved selector displays **Needs Geo** and keeps its stored key. A required missing partner blocks the reaction. Existing explicit actor filters remain fixed. No migration or automatic retargeting of older reactions occurs.

### Always and a defensive check

For an attack, choose **After rolling, before defence (Always)** or select **Always** from the provisional Hit / Miss selector. This switches to the blind gate. Switching between these timings clears result handling. Existing **Any result** on a provisional attack still runs after comparison. Remove incompatible result or critical conditions when changing timing.

For Defensive Rider, start with **Add Trigger → Blank reaction**, choose Ask, Enemy source and Self or Owner mount target. For Self, restrict to mounted use if required with an appropriate condition. Choose Always, **Raise AC to check**, destination Event source and one linked Skill Checks Ride action on the rider. Use the same Stored Roll setup below, with no damage or side effects. The numerical check total applies even if the linked comparison fails. The attack total supplied at this stage excludes adjustments calculated later by the ruleset. The prompt omits the total and result. The check itself may report its comparison after acceptance.

The native host attack uses the higher of effective AC and the designated check total for this target. A natural 20 and critical confirmation still follow native rules. The sheet is unchanged. Unavailable numeric results leave AC unchanged. With manual resolution the GM can adjust AC before continuing. The gate cannot hide dice shown by a 3D client or pause an attack already resolved on another machine.

### Mounted Combat preset

1. On the rider, create a Skill Checks weapon action for a normal **Ride** skill roll. Set its opponent to **Stored Roll**, choose **TARGET.TOTAL** and set the target modifier to **+1**. Turn off that weapon's own damage link. Enable Auto Damage and Skill Checks.
2. In Reactions choose **Add Trigger → Mounted Combat**. The preset starts disabled and opens the ordinary action picker. Select the rider's configured Ride action. Leave **Return verdict from** on Linked record for a direct check. Verify the link and enable the reaction. The preset does not create or inspect the Ride formula. Without a working automatic link, use the existing manual workflow.
3. On a host-resolved preliminary attack hit against the active mount, the rider gets an Ask prompt once available. The action targets **Event source**, the attacker, whose original total Auto Damage supplies to TARGET.TOTAL. A fixed DC succeeds on equality, so adding one requires Ride to exceed the integer attack total. Success changes the attack to miss. Failure leaves it unchanged. Accepting and starting the check costs one use per round even on failure. Declining costs nothing.

An attack of 24 against AC 20 is negated by Ride 28. Ride 24 or 19 leaves the original hit. Native rules determine the preliminary verdict, including threats and fumbles. Only an intercepted host attack can be changed. An already published client attack cannot be paused retroactively.

### Movement opportunities

Use the AoO templates under Add Trigger or configure the fields manually. Geometry's shared movement can expose the rider, the mount, both or neither. Each exposed actor is a distinct event source. One executor step waits for the individual leave decisions in CT path order. The combined exposure never creates an extra offer. The native AoO budget is shared by all reactions of that defender and Once per source still distinguishes the two moving actors. Steps and teleports follow Geometry's exceptions. Manual drags have already moved.

## Range and resources

Choose owner → source, target or supplied location. A location needs a map and a grid position. Static uses Base as maximum. BAB, skill ranks, ability modifier, character level and caster level use floor(Base + statistic × Rate). **Skill ranks** shows **Select stat**. **Ability modifier** shows **Select ability** with the six current modifiers. **Caster level** shows **Select class** for the exact spellset row. The editor remembers each choice independently and reads the current value during eligibility checks. For example, Base 5 plus Dexterity modifier +3 times Rate 2.5 gives a maximum of 12 map units. The rate accepts fractional decimal text. Unlimited removes the maximum. Minimum, sight and line of effect are independently optional. Active reach queries occupied cells against the service's reverse index. Geometry uses map units and whole footprints. Service sight excludes lighting and fog. Reopen the image and use provider refresh after map edits, then `/trsync`. Trigger Manager requests indexing for registered non-friendly combatants too. Unknown jumps cannot produce reliable intermediate threats.

Positive limits combine. Zero removes that limit. Day resets on successful native long rest of that actor or GM reset, never at combat start. Round resets on native round start. Turn counts from one owner turn start to the next. Once per source remembers each triggering actor separately and clears at each active CT turn start. For multiple entries sharing a restriction, use the same pool name and matching limits on one owner. Pools share counters by period. AoO uses the CT's aoo and aoomax and the native host receipt. Its reset belongs to the ruleset. Do not manually mark an additional opportunity attack for the same reaction.

No prompt spends a use. Launch reserves resources, validates the link and commits once at dispatch. A declined, invalidated or failed preflight releases the reservation. A miss still costs a use. An explicitly manual Ask entry starts when the confirmed choice reaches the front of the queue. Automatic entries without a link and fallbacks for missing providers wait for the GM to choose Start reaction. Counters and saved choices persist on the host. Live continuations cannot survive a reload.

## Pausing an attack for a manual reaction

Choose **attack / before**, leave Automatic off and select **Manual resolution**. Existing before entries use this pause automatically. Have the GM roll against a CT target. The dice land, then the prompt shows **Action paused**. The player prompt withholds the attack total at this stage. Decline to continue without spending. Tick the reaction and click **Confirm** to begin when eligible. The host applies any configured cost, including one native CT AoO.

The GM gets a **Manual reaction** window. Make any manual adjustments, such as applying an AC effect, then click **Continue unchanged**. The ruleset compares the attack once using the current defence. Only the final result reaches attack chat and ordinary hit links. For a direct hit or miss change, use **attack / preliminary** and configure Replace result or Conditional. If both phases match, the preliminary decision follows the before decision for that same roll.

Closing the manual window skips an unstarted job or continues without an override after start. Spent costs remain. The GM can also use the recovery commands below. A manually rolled follow-up is a separate native action. Avoid marking it as an additional opportunity attack when the reaction has already paid that cost.

## Actions, results and prompts

Action link searches Auto Damage choices by actor and action name. Choose Self, Allies, Enemies or All actors. A player can browse actions on owned characters. The GM can browse all accessible combatants. The selected action owner executes with that actor's statistics. A different executor requires a GM grant for the exact reaction, executor and link. Relative action IDs survive renaming. Re-select deleted actions. The reaction owner pays costs.

For **Other enemy in reach**, configure Geometry’s active reach profile for the weapon. Choose **Repeat source weapon attack** to use a linked hit or attributed direct weapon damage. The host lists visible enemies in the reaction window and checks the selected enemy again at launch. A single enemy is preselected without changing the checkbox. Choosing a target ticks its row and displays the selection beside the list. Confirm is still required. **Use CT / map selection** checks the owner’s current native targets instead. Tick the reaction and confirm in Ask mode. See the [Cleaving Finish setup](STATE-SETUP.md#1-cleaving-finish).

Action target is independent of source/target filters. Choose reaction owner, event source, event target, original targets, no target, or the executor's manually selected CT targets at confirmation. Original targets use the supplied group or the current target when only one is available. Multiple targets dispatch one link each. Damage requires a target. Overrides require one target and a single designated verdict.

**Do not modify** is the default. **Replace result** accepts only a compatible verdict. **Conditional** reveals the aligned **On success / hit** and **On failure / miss** columns for separate mappings. Use Return verdict from to choose a particular weapon attack or Attack Check in a chain. It defaults to the linked record. Unknown, multiple or incompatible verdicts leave the last valid result intact. A miss cancels a pending critical threat. Hit cannot promote a fumble or bypass outstanding concealment. No native cancel, reroll, redirect, total or defence edits are offered. A valid attack change adds a REACTION marker to native result details.

Ask rows are grouped per controller. Check each Yes independently. Unticked means No. Confirm submits, Decline All or closing declines. Save Choices updates per-user, per-record defaults without confirming. Reset to No clears them. First use defaults to No. Automatic reactions bypass this prompt. The GM gets NPC and offline-owner decisions. Player summaries suppress private values, hidden actors and defence. Keep the CT still while responding. The host rechecks eligibility after selections and each result. New matches may be offered. Higher-priority automatic actions can remove the need for later prompts.

## GM commands and recovery

| Command | Purpose |
| --- | --- |
| /trhelp, /trmanage | List commands or manage active actor. Players can manage their current owned character. |
| /trstatus, /trreactions, /trdebug on or off | Capabilities, registry, IDs, counters and event diagnostics. Debug defaults off. |
| /trpending, /trcontext ID, /trprompt ID | Inspect waiting contexts or open GM copies of outstanding prompts. First valid response wins. Use after disconnect. |
| /trbegin ID, /trresult ID verdict | Start a manual reaction and return success, failure, hit, miss or unchanged. |
| /trdecline ID, /trabort ID | Decline outstanding offers, or abandon the running reaction. Already dispatched effects and costs remain. |
| /trresume ID, /trcancel ID | Skip remaining reactions and continue with the last valid verdict, or request cancellation where supported. Recover children first. |
| /trreset REACTION [period] | Reset day, round, turn, once or all four. Native AoO remains under CT control. |
| /trdeny PROMPT ROW | Decline one numbered choice from /trpending. The remaining prompt gets a new key. Unsaved selections reset to saved defaults. |
| /trdenyplayer PLAYER | Decline all current prompts for this exact player name. |
| /trdenyall | Decline all current player prompts. GM decisions and started jobs stay open. |
| /traway on PLAYER, /traway off PLAYER | Automatically decline future Ask decisions for that owner until switched off or the session ends. Use /trdenyplayer for existing prompts. Automatic actions are unaffected. |
| /trallow REACTION [off] | Grant the configured cross-actor link or revoke it. Review the record before granting. |
| /trtest [result] [total], /trsync | Simulate an event using active actor and first CT target, or restore geometry registrations. Test links can spend real resources and execute real actions. |
| /trstats, /trstats reset | Read or reset session event and queue counts. |

If an action appears stuck, check chat and Auto Damage prompts, then inspect pending children. Resolve or abort them before resuming a parent. Recovery discards future decisions for finished contexts. It cannot retract dice, damage or effects already submitted. A missing actor may force discarding the native continuation. Never retry a partially executed link automatically. A missing or late provider receipt can require separate provider recovery. No timeout auto-accepts a player's choices.

## Configuration examples

All examples use the same editor. None creates an exception in the engine.

* **Mounted Combat** — Use the [preset and Ride setup](#mounted-combat-preset).
* **Attack of Opportunity** — movement / leave, Enemy → All, Ask, native AoO and Once per source. Link a weapon attack against Event source. Share a pool across alternative movement attacks. For leave and through, Active reach against the source uses the departing footprint. Geometry executor moves use the registered exposure for that transition. Step and teleport do not spend ordinary movement AoOs. The provider rechecks the path after a pause. A missing or dying/dead mover interrupts continuation. Native drags have no pre-move hook or special movement type.
* **Automatic Spellcraft** — spell / casting, Enemy → All, Automatic. Link a Spellcraft Attack Check with a suitable configured DC against Event source. Limit by spell level if desired. Leave result handling off.
* **Counterattack** — attack / preliminary, miss, Enemy → Self, melee, Ask. Link a weapon attack back at the source. Leave the original verdict unchanged.
* **Defensive reaction** — attack / preliminary, hit, Enemy → Self. Require an effect such as Guarding. Link a configured defensive check against the attacker. Only success changes the result to miss.
* **Saving throw reaction** — save / preliminary, failure, Self → All, save Reflex. Link a check against the reaction owner. Map a hit to success and leave failure unchanged.
* **Turn-start action** — combat / turnStart, Self → All, Automatic. Link a Cast targeting the owner. A turn-start notification does not hold CT advancement.

### Opportunity presets

With Geometry enabled, open Combat → Reactions → Add Trigger and choose an AoO. Select **your own melee weapon attack**, or leave manual resolution. Check the active Geometry reach profile, remaining CT opportunities and any owner restrictions before enabling the disabled Ask row. Each targets the provoking enemy, consumes one native AoO on launch and costs nothing on decline.

* **Movement** uses Leave reach with once per mover per active turn, shared across Movement AoO rows. Guided moves can wait. Manual drags are observations.
* **Ranged Attack** uses the host attack gate after rolling and before comparison with attack = ranged. It can react to a shot at anyone. Client-only rolls without a host gate and weapon-specific exemptions require table adjudication.
* **Stand Up from Prone** requires the Minion Commander stand event. It waits while the actor is still prone. Ordinary removal of Prone and unsupported manual stands make no offer.
