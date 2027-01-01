# PF1 Minion Combat Manager 0.10.4 — NPC ability automation

**Host test build for PFRPG.** This report covers the changes since `f69541a`, including the provider contracts in `300d065`. The tests used Lua 5.1, selected native ruleset functions, a simulated database and simulated roll transport. No live Fantasy Grounds Unity session was run. Back up the campaign before testing.

## What the GM gets

Install the four updated extensions in place of earlier copies. Retain the existing Geometry, Trigger & Reaction and Skill Checks dependencies for combat. Use Auto Damage **Always** for unattended attacks. The four-file update is not a complete installation for a new campaign.

**Generate abilities on NPC add** defaults to On. Generation runs after native NPC setup. For an existing CT entry, the host can press **A** beside **M** or run `/mcm abilities` for the active NPC. The report in chat lists handlers, review reasons and available resources. A manual NPC can use the generated CT spells and supported attack riders without handing over its turn.

Inspect **NPC abilities** in the CT copy's spells. Use **Cast** for the linked save and damage. A standalone damage button bypasses the cast, its save and its payment. Existing module records are unchanged. The host can edit a generated spell in place. Its stable record is reused on refresh. An edited breath action that fails the structural check remains available for GM review and drops out of automatic planning. To rebuild it, deliberately remove just the generated CT spell and refresh. Preserve any desired edits first. A matching manually created spell is left in place for manual use.

| Active NPC command | Meaning |
|---|---|
| `/mcm abilities disable breath` | Stop Minion using this definition. This leaves any native spell or effects accessible to the GM. |
| `/mcm abilities enable breath` | Recheck the definition and providers. Use the same syntax with other reported identifiers. |
| `/mcm abilities family poison Giant spider` | Give related creatures a common family label before exposure. Identical mechanics and label share a definition. Changing DC or consequences makes a distinct profile. The same command accepts disease. |
| `/mcm abilities dose poison VIAL_ID hit` | Use a real source resource ID for an applied poison. Spend on a hit even when injury is blocked. Use `delivery` instead of `hit` to require delivery. Use `/mcm abilities dose poison clear delivery` to remove the override. |
| `/mcm abilities enable rage`, then `/mcm abilities use rage` or `/mcm abilities use calm` | Confirm classic PF1 pre-rage statistics, then start or stop the mode. Enabling also allows the planner to consider it. |
| `/mcm abilities enable smite`, then `/mcm abilities use smite` | Choose one confirmed evil target first. GM confirms a swift action is unused. |
| `/mcm abilities escape` | GM requests Escape Artist on the active Web victim. Reserve the full round in manual play. Only success removes that exact Web. |
| `/mcm abilities enable fear` or `/mcm abilities enable gaze` | Opt into reaction reminders. Check the victims before using the native save. |
| `/mcm abilities enable trample` or `/mcm abilities enable swallow` | Confirm the assisted workflows described below. |

Commands that perform manual work do not advance initiative or reconcile other actions the GM has taken outside Minion. Finish or cancel pending work before refreshing. Use Reset in the chooser after changing the battlefield. Turning off generation on add does not delete existing records.

## Recognition and execution matrix

The host reads the CT entry, linked NPC, attack components, features, defensive fields and available descriptive text. English labels and explicit values are important. A matching spell name alone is review information and cannot establish a weapon rider. The parser supports a single profile per kind. Inspect custom text, competing profiles and imported formats before play.

| Handler and example | Generated or automatic behavior | Scope and limits |
|---|---|---|
| Poison, disease. `Poison (Ex) Bite—injury; save Fort DC 14; frequency 1/round for 6 rounds; effect 1d2 Str damage; cure 1 save.` | Attack-specific Auto Damage Affliction link. Delivery uses the matching component or explicit attack association. Resource Manager handles the save, cases, dose stacking, cure and expiration. | Simple injury or contact, regular intervals, supported onset and consequences. Mixed stages, missing parameters, inhalation, ingestion and other exceptional exposure require GM configuration. Use separate family labels for unrelated agents. |
| Direct ability loss. `touch +5 melee (1d6 Strength damage)` | Ordered immediate effects for all six abilities. Supports damage, drain and timed penalties, fixed or dice amounts and a shared explicit negating save or no save. Removes the corresponding HP dice from a detached step. | Simple printed clauses and numeric plus clauses. No independent affliction, restoration ledger, derived disability or death at score thresholds. Inspect native manual fallbacks if a provider is absent. |
| Breath Weapon. `breath weapon (30-ft. cone, 6d6 fire, Reflex DC 17 half, usable every 1d4 rounds)` | Native Cast, save, linked typed damage, directional targeting and resource binding. Manual, semi and automatic. | Single typed cone or line with half or negates and explicit recovery, daily uses or at will. Additional payloads, mixed elevations and other shapes require GM review. |
| Classic Rage. `rage (6 rounds/day)` | Confirmed native Strength, Constitution, Will and AC effect. First payment on activation, then one per new own round. Stopping applies fatigue for twice the rounds used. Optional melee alternatives. | Confirm printed stats exclude Rage. No Greater, Mighty or unchained variants. Incapacitation checked at upkeep. Review HP changes and early interruption manually. |
| Smite Evil. `smite evil 1/day (+3 attack, +6 damage, +3 deflection)` | Manual targeted effect, one debit, guard against duplicate active Smite. | Fixed printed bonuses only. GM manages swift cost, exceptional first hits, DR bypass, expiry and removal. No automated target or usage decision. |
| Stunning Fist. `stunning fist (4/day, DC 15)` | Optional declaration on the first unarmed strike. Pays before resolution, including a miss. On hit, Fortitude negates a one-round Stunned effect. | Once per round. Checks known immunities and existing Stunned. The first eligible printed unarmed strike is marked by slot in a multiattack. Full attacks and Flurry can combine it with Power Attack. More choices cycles through pages. No substitute conditions or arbitrary later-slot declaration. |
| Web. `web +7 ranged touch (entangled)` and `web (8/day, 50 ft., Escape Artist DC 14, 6 hp)` | Uses the native attack, standard 10-foot increment with five bands, size and existing Entangled guards, one use and immediate condition. | Requires an explicit ranged touch attack. GM handles destruction, Strength escape, nets, anchoring and map terrain. No physical web layer. |
| Trample. `trample (2d8+12, DC 20)` | After movement and defense adjudication, one victim at a time. Use the generated Reflex half Cast for a victim taking the save. Use full Damage instead for a victim taking the qualifying AoO. | GM determines legal route, smaller victims, per-victim order, once per round and defense choice. No autonomous movement through occupied opponents or area spell substitution. |
| Frightful Presence and gaze with range, save and DC | Native manual save. Optional Trigger Manager reminder before owner attacks or on enemy turn start with gaze range and sight filters. | GM checks activation, HD, immunity period, fear tiers, aversion, eyes, active gaze cost and consequences. No automatic failed saves, immunity timer or unconditional gaze attack. |
| Swallow Whole. `swallow whole (1d6 acid, AC 12, 8 hp)` | Semi-automatic Maneuvers choice for a smaller victim already in a confirmed bite hold at turn start. Rechecks ownership, resolves the grapple, bite damage and applicable Constrict. Replaces the owned grip with a source-linked Swallowed, Grappled and ongoing damage effect after success. | Requires Minion's tracked bite Grab. No simultaneous Rake, pinned victim, custom size limits or mixed internal damage. GM handles containment, ongoing damage timing, cutting free, escape and removal. |
| Fast healing, regeneration, SR and Staggered | Records printed healing, suppression text or SR where present. Native mechanics and existing Staggered handler retain ownership. | No second healing clock, resistance roll or suppression calculation. Check unusual regeneration bypasses manually. |
| Existing martial and natural features | Inventory includes Power Attack, Deadly Aim, Sneak Attack, Vital Strike, Manyshot, Grab, Trip, Rend, Two-Weapon Rend, Constrict, Pounce, Rake and Rock Throwing. | Existing routine recognition, printed damage, history, grapple, range and completion rules remain authoritative. |

## Implementation and provider ownership

- Minion `scripts/catalog.lua` scans detached data. `generation.lua` manages CT definitions, spell records, links, review and registrations. Refresh uses stable IDs under the CT copy. It does not grant another use or reroll a recharge. `weapons.lua` binds riders to copied components. `manual.lua` and `executor.lua` use the existing shared sequence and wait for the same completion barriers.
- Auto Damage **1.12.0** accepts trusted component riders and an explicit flag to omit weapon HP damage. Existing Action Links retain their order. An existing matching affliction key is not appended again. A primary injury receipt gates an injury exposure. A miss, blocked injury or unrelated damage cannot supply that proof. Tracked native casts wait for target gates and context closure. No second damage queue runs in Minion.
- Resource Manager **2.1.0** owns action identity, reservations, payment, recharge sampling, native saves and ordered consequences. The new immediate API uses a durable delivery receipt without creating a recurring case. Ability damage, drain and penalty use labeled STACK effects. No base score writes. Minion reads current cases and definitions. It never schedules poison ticks or counts progression itself.
- Spell Targeting **1.34.0** exposes a detached directional target query using its existing geometry. Committed automated casts submit explicit actors to the native cast path. Geometry supplies position, cover and movement. Trigger Manager owns reaction decisions. Skill Checks owns the Escape Artist verdict. No runtime changes to those three providers, Power Words or Combat Rewind. A Power Words test fixture gained a missing context closure callback.
- Turn changes, cancellation and rewind invalidate pending escape callbacks. Restoration suppresses generation, invalidates old execution, and reconciles session reminders. Existing resource and cast providers remain responsible for their own state. A pending player prompt across a real restore is a live verification item.

## Tactical behavior and performance

Existing ranking, grouped alternatives and GM choice remain in use. Breath competes with ordinary attacks at the current square and reusable step or move destinations. The planner checks up to 32 distinct origin and aim pairs. It rejects known bystanders, ambiguous cover, noncoplanar scenes, missing saves, unsupported actions or unavailable resources. Targets, action fields and payment are checked again before dispatch. The picker lists affected creatures, DC, availability and estimates. Movement previews reuse routes. For an interactive area preview use the native manual targeting interface. There is no projected cone overlay on tactical hover.

For each victim, estimate save failure as clamped (DC − bonus − 1) / 20, bounded to 5–95%. Mix damage on failure and half or zero on success, including resistance and immunity. Sum raw and HP-capped means. Defeat uses the primary victim reaching −1 HP. Example: 6d6 fire at DC 17 versus Reflex +6 gives 50% save success and a mean of 15.625 before defenses. Native execution resolves individual saves, Evasion and effects. The estimate does not reproduce all conditional modifiers.

Attack rider control value uses hit, immediate delivery and save probabilities. Ability loss is capped at the planning baseline. A new supported condition can contribute one baseline before probability weighting. Injury uses nonzero damage as a proxy during planning only. Long-term affliction damage, full immunity interactions, future expenditure and multiple-dose forecasts are omitted. Rage estimates added Strength damage on eligible hits and omits AC, accuracy and HP changes. There is no general spellcasting policy.

Five paired Lua runs compared the baseline archive to the implementation during integration. Median CPU time per plan in this workspace, excluding a live renderer and network, was as follows.

| Simulation | Baseline | Updated | Search and decision |
|---|---:|---:|---|
| Eight opponents, four routines, five recommendations | 21.8 ms | 22.0 ms | 309 objectives in both |
| Ability encounter | 28.8 ms | 31.6 ms | 297 objectives, same Pounce target and score 203.420835 |
| New breath fixture | — | Functional check | 12 placements, 43 objectives, 23 candidates. Semi and automatic matched on Breath Weapon and target. |

The ability fixture was about 10% slower. These are small sampled comparisons, not a guaranteed frame budget. No extra independent pathfinder was added. Detached save bonuses, target damage estimates, known doses and case lists are reused within planning. Repeated evaluation does not sample recharge.

## Verification and remaining work

All 11 packages passed repository validation. Four updated packages passed build and archive verification. The combined run included 33 standalone Lua suite entries plus Resource Manager and Auto Damage integration under simulated PFRPG and 3.5E, Power Words API, history and selective saves, and native layout checks for 443 PFRPG, 438 shared 3.5E and 24 5E window orders. Layout reference checks do not extend Minion support beyond PFRPG.

All seven Minion suite entries passed. Coverage includes recognition, component association, generated record reuse, edit guards, resource checks, delayed saves, one use per declaration, explicit and stale callbacks, friendly fire, native links, existing movement, modifiers, reactions, grapples, rewind and tactical selection. The cross-provider spider fixture fed parsed profiles into the real Resource Manager catalog and Auto Damage link dispatcher using simulated wound evidence. Blocked injury caused no save. Two failed exposures produced one two-dose case at DC 16 from DC 14. Different base DCs got different keys. Immediate saved and unsaved effects created no additional affliction case.

Priorities for remaining development are ordered traversal through eligible occupied squares with per-victim reaction or defense results for Trample, source-specific fear immunity and gaze defense decisions, and shared containment and escape state for Swallow Whole. Autonomous tactics for these cases are incomplete. No flight or three-dimensional movement changes were made.

## Live Fantasy Grounds checklist

1. **Injury and loss first.** Use two numbered Giant Spiders and a different-DC variant. Check miss, DR-blocked damage, energy rider only, successful and failed saves, second dose, cure and expiry. Check Shadow damage without HP loss and multiple ordered effects. Repeat using manual CT and sheet dispatch, Semi and Automatic.
2. **Payment and barriers.** Generate a dragon twice. Edit an action and refresh. Cancel targeting, then use Cast against two defenders with delayed player saves, resistance, Evasion and a reaction. Verify one recharge sample, one payment, no early advance and readiness after the exact number of rounds. Move an ally into the cone after planning. Test a line, an obstruction and an elevated token.
3. **Rewind and reload.** Restore before and after poison, recharge, Rage upkeep, pending Web escape and a held victim. Verify balances, effects, timing, single reminders and no duplicate delivery or stale roll. Re-evaluate explicitly. Test missing providers in a disposable campaign.
4. **Choices and UI.** Check CT controls under narrow and themed layouts, resource messages, manual targeting, Reset, Back, More, End Turn, Pause and Abort. Check Stunning Fist on miss, save and immunity, Web size and escape, Rage fatigue and target isolation for Smite.
5. **GM-assisted cases.** Check both Trample defenses, immunity and aversion decisions, bite hold established this turn versus previous turn, damage while swallowed, exit and removal. Check native regeneration suppression and fast healing exactly once. Repeat ordinary Pounce, Rake, Rend and giant rock attacks.

## Energy Drain

The 0.10.3 recognition-only limitation is superseded. With the [required providers](DEPENDENCIES.md), a marked hit can deliver levels even when all weapon damage was absorbed. A drain-only touch has zero predicted weapon damage. Auto Damage handles confirmed criticals and delivery once per attempt, then waits for Resource Manager's receipt. Each level has its own delayed Fortitude save. No immediate save is requested. The existing rewind and callback guards still apply. Inspect the tracker after restoration.

Verify missing providers, ambiguous data, explicit immediate saves, variable level counts and unusual exceptions manually. A disabled Energy Drain entry is respected. Unmarked attacks do not inherit drain from another attack in the line.
