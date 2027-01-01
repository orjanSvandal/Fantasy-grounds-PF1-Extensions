# Tactical scoring in 0.10.4

## Decision order

The host collects the active NPC and opponents, applies conditions, classifies native alternatives, then orders inexpensive objectives. Geo verifies attack positions and paths. Minion rechecks returned component eligibility, prices complete routines and candidate interventions, prices reaction risk, groups alternatives, orders each group and ranks its best member. Selection and execution are separate. The default automatic selector is deterministic. Optional uniform selection follows ranking. The best verified option remains selectable even at a negative score. Missing dependencies, stale positions and failed native work retain manual recovery.

## Score

One reference turn B is the largest expected ordinary native routine against synthetic AC equal to its highest bonus plus nine. Thus the best swing hits on 9+ (60%). Iterative offsets, base damage and critical profiles remain. Optional feats, precision and combat effects stay out of B. With no usable positive routine B defaults to one to keep incomplete alternatives sortable. Actual targets always use their own defenses.

For each component with adjusted attack bonus b, AC c and minimum threat face r, use h = clamp((21+b−c)/20, .05, .95). Confirmed critical probability is min(h,(21−r)/20) times the confirmation hit probability. Multiply both hit and critical mass by visibility. Mix misses, normal damage and critical damage, integrating supported modifier dice. Convolve all components. Extra precision dice enter qualifying hits once. Feat variants use the complete routine. The NPC adapter supplies role evidence and strength multiplier metadata. Auto Damage evaluates the resulting feat increments.

Let H be remaining HP including temporary HP. X is the uncapped mean after mitigation. Y = E[min(damage,H)]. The absorbing bin is H+1, so p = Pr(damage ≥ H+1). Exactly zero HP contributes no defeat probability. Missing HP has no defeat award. For a maneuver, mix the success and failure distributions before computing the defeat response.

Use fractions for all percentages. With s = 1 − Pr(fall before completing), p′ = s p and g(q) = q min(1,q/τ), utility is

    U = 100 [ s ((1−η) X + η Y)/B + K g(p′)
              + s ( Z + (T A + C E + J)/B ) − R L − P W ]

* A estimates incremental allied effective damage in the initiative window, including supported standing opportunities and losses to allied ranged attacks against prone targets. E estimates the reduction in the best enemy response. For conditions, the successful, surviving branch weights the difference. A lost move and lost full attack are represented by the same output difference. J is incremental own follow-up at the next opportunity. Current routine follow-ups are already in X and Y.
* Z starts at S times the change in position index. Ranged uses x/(x+v) where x is the nonnegative distance beyond the nearest operative enemy's reach and v its available speed, with a five-foot floor and actor speed fallback. Melee uses v/(v+c) where c is the Geo approach cost. A moving shot estimates remaining c from the footprint distance change once a route exists. Adaptive has no style term. Same-direction position, forecast defense and own follow-up benefits use the larger magnitude where they overlap. Range penalties are already in damage.
* W is the fraction of three switches made. Leaving a legal engagement for a target outside reach, leaving the previous still-available opponent and changing a still-available successful action family each cost a third. Session memory updates on completion. A previous target that is no longer attackable adds no target or family penalty.
* L = E[min(incoming,own HP)] / own HP. Incoming damage convolves each eligible opportunity distribution with zero for successful Acrobatics. The upper bin gives the chance of reaching −1. Apply the fall ceiling before ranking. The same opponent normally receives one departure opportunity per movement. CT limits also cap additional provocations.
* Raw uses survival-adjusted X. All templates price risk above tolerance. Standing adds 50s − 100(1−s) points to value a recovered move and removal of the melee disadvantage, discounted by survival. A high risk of falling can outweigh that credit. Nearest sorts by minimum verified route cost to an attack position, including the full future cost of a truncated approach. Ties use stable target identity. While prone, compare recovery scores first. Otherwise within that target use stationary full/single, step full/single, moving single and approach. Unknown damage can demote an unpriced step. Neither strict rule uses utility bonuses.

## Priority table

| Control | Values | Meaning |
|---|---|---|
| Target rule | Utility, Raw damage, Nearest | Strict ordering policy |
| Damage efficiency η | 0–100 | Share of HP-capped damage |
| Defeat value K | 0–200 | Percent of one reference turn per certain defeat |
| Defeat threshold τ | 1–100 | Probability where the quadratic response becomes linear |
| Persistence P | 0–100 | Maximum switching cost |
| Combat style | Adaptive, Melee, Ranged | Selects position index |
| Style strength S | 0–100 | Weight of a full position change |
| Route policy | Prefer safe, Calculated, Free | Prefer safe charges 100 points for an exposed route. Calculated also requests detours. Free prioritizes ordinary paths. |
| Fall tolerance | 0–100 | Subtract one point per percentage point of incapacitation probability above tolerance |
| Self protection R | 0–300 | Cost for losing all current HP |
| Teamwork T | 0–100 | Share of incremental allied output |
| Control C | 0–100 | Share of incremental enemy denial |
| Forecast | Now, Response, Next turn | Direct only, plus allies and enemy response, plus own next opportunity |

Eight independent permissions default on for single attacks, full attacks, five-foot steps, move and attack, approach, move away, melee and ranged. Visible groups defaults to 5, range 1–20. This display limit cannot reduce the automatic search budget.

| Template | Rule | η | K | τ | P | Style | S | Route | Fall | R | T | C | Forecast |
|---|---|---:|---:|---:|---:|---|---:|---|---:|---:|---:|---:|---|
| High | Utility | 100 | 95 | 60 | 6 | Adaptive | 0 | Calculated | 12 | 100 | 85 | 90 | Next turn |
| Moderate | Utility | 65 | 35 | 70 | 30 | Melee | 20 | Calculated | 15 | 100 | 35 | 40 | Response |
| Low | Utility | 15 | 8 | 85 | 75 | Melee | 20 | Calculated | 20 | 80 | 5 | 10 | Response |
| Animal | Raw | 0 | 0 | 70 | 0 | Adaptive | 0 | Prefer safe | 0 | 0 | 0 | 0 | Now |
| Mindless | Nearest | 0 | 0 | 70 | 0 | Adaptive | 0 | Free | 100 | 0 | 0 | 0 | Now |
| Rogue | Utility | 90 | 65 | 65 | 12 | Adaptive | 0 | Calculated | 10 | 110 | 70 | 65 | Next turn |
| Ranged | Utility | 75 | 45 | 70 | 15 | Ranged | 80 | Calculated | 8 | 120 | 30 | 45 | Response |
| Skirmisher | Utility | 70 | 40 | 70 | 10 | Ranged | 95 | Calculated | 12 | 110 | 30 | 45 | Next turn |
| Defensive | Utility | 85 | 35 | 75 | 25 | Adaptive | 0 | Prefer safe | 5 | 180 | 60 | 90 | Response |
| Aggressive | Utility | 35 | 55 | 60 | 10 | Melee | 55 | Calculated | 30 | 45 | 15 | 20 | Response |

Migration retains the eight permissions and choice count. The legacy effective share becomes η. K is estimated using B₀ = 10 and the sum of old damage weights. When both were zero, preset defaults apply. The melee minus ranged preference sets style and its absolute magnitude times ten sets strength. Nearest and disabled exposure preserve strict rules. Other values come from the closest preset. Review old proximity, minimum skill, preferred distance, cover, charge, precision and flank settings as they no longer have individual controls.

## Worked checks

* At 3 HP a 1d4 weapon hitting 50% with 5% confirmed double critical has X = 1.375 and Y = 1.159375. Defeat requires 4 damage. Its probability is .45/4 + .05 × 13/16 = .153125.
* High with B = 10 compares Y = 3 and p = .9 against Y = 10 and p = 0. Scores are 115.5 and 100. At p = .3 the first drops to 44.25. An Animal compares raw means alone, even if most damage would be overkill.
* Scale B and ordinary damage tenfold with unchanged probabilities and the same relative result follows. A switch from 6 to 11 effective damage at B = 10 with all three persistence indicators scores 80 against 60 for Moderate and 35 against 60 for Low.
* A safe step increasing excess range from 0 to 5 against speed 30 gains 80 × 5/35 = 11.43 points for Ranged. A lost iterative worth 2 at B = 10 costs 20 points. The step retaining the routine wins if otherwise equivalent.
* One 5 ft threatened departure on a 15 ft route costs 20 ft. At +12 vs CMD 15 the success estimate is 90%. A 30 ft route with that departure needs full speed, DC 25 and 40%. A 25% exposure to equal chances of 10 or 11 damage at 10 HP gives L = .25 and fall = .125. The High limit rejects that route.
* A Trip with 70% success, no defeat and 6 extra allied HP plus 4 denied HP contributes 100 × .7 × (.85 × 6 + .90 × 4)/10 = 60.9 High points before the lost attack, backfire and risk. An already prone target offers no Trip. Staggered targets cannot stand and attack, and may elect to fight prone. Compare that response before crediting denial.

## Bounds and approximations

One planning context owns member, effect, shot, distribution, reaction and response caches. The initial Geo request asks for 16–64 distinct rows (two per opponent for utility/raw or four for nearest, within those bounds) and up to 4096 search states per tree. More choices reuses compatible contexts. One intervention is priced per routine, considering every eligible melee slot, plus an eligible Rapid Grappler follow-up. No multi-round tree or speculative skill dispatch is used.

Forecasts compare known ordinary routines, currently available reactions, footprint bands, movement and a bounded charge check. Enemy repositioning after hypothetical moves, exact cover along future responses, unknown initiative ties, opposing resource choices, player actions already spent outside Minion and shared opportunities are estimates. Ally differences are aggregated against remaining HP instead of simulating every ally's rolls. A projected approach discounts the next attack by relative movement speeds. Grapple uses concentration against 10 + grappler CMB + available spell level, with zero for an unknown level, and a one-reference-turn spell proxy when weapon output is lower. Unknown concentration and escape probabilities use 50%. These heuristics change the ranking only.

## Sequence pricing in 0.6.0

Perform the maneuver first, charging the selected slot's iterative modifier. Skip exactly that slot in both branches. A standard-only action skips all weapon slots. The successful branch reprices every remaining eligible swing. Feint normally affects only the first melee attack. Extended feats affect further qualifying attacks. Blinded uses the native estimate of −2 AC and denied Dexterity, plus the unseen attacker bonus of 2 except against melee Blind-Fight. Prone changes melee accuracy by +4 and ranged accuracy by −4 without granting precision by itself. Mix entire distributions with weights p and 1−p for success and failure before applying utility. For example, a 70% Feint with branch means 12 and 5 gives 9.9 expected damage. Reverse Trip can further split the failure branch. The live verdict controls actual follow-ups.

## PF1 maneuver inputs

With MCM_REPLACE on (default), use recorded CT or printed CMB. Without a recorded total, omit the CMB candidate. With Weapon Finesse use the better of that total and BAB + DEX modifier + special size, independent of weapon. Compare with live ability deltas. A printed maneuver total overrides that comparison and static bonuses. Otherwise apply applicable feats once, then the slot penalty. For example CMB +11 (+15 grapple) yields +15, including Grab. Without a grapple total Grab adds 4 for initiation and maintenance. CMD 23 (27 vs. trip) raises the effective Trip difficulty by 4. Both modes still use live native effects. Do not add the ordinary weapon bonus. For example BAB 6, DEX +5, Large and recorded 9 yield 12. Improved and Greater Trip raise it to 16, or 11 for the second iterative. Native grapple processing applies temporary effects once. Feint may instead spend one melee slot. It always uses Bluff without attack or iterative adjustments and normally enables only the next melee strike. Improved Feint retains its move alternative.

With MCM_REPLACE off, use generic native CT CMB or printed CMB. When absent, derive BAB + ability modifier + special size (Fine through Colossal = −8, −4, −2, −1, 0, 1, 2, 4, 8). Tiny and smaller use Dexterity. Agile Maneuvers can substitute higher Dexterity. Do not add BAB or size again to a native total. An explicit parenthesized maneuver total replaces the generic total and maneuver feat adjustments. Otherwise Improved and Greater each add 2. Maintaining an owned grapple adds 5.

Standard weapon Trip includes the slot's enhancement or masterwork, matching Weapon Focus, eligible Weapon Finesse difference and iterative penalty. Standard Dirty Trick and Grapple do not inherit the weapon. Quick Dirty Trick alone does not activate the homebrew. Standard Feint uses Bluff against 10 + max(BAB + Wisdom modifier, Sense Motive), with −4 against nonhumanoids or −8 against animal intelligence. A confirmed mindless target excludes Feint. Unknown types and custom race names have no type penalty. Improved Feint can use the move action. Two-Weapon Feint uses the first slot in an eligible routine.

Use native CMD, including a readable specific total or +2 per additional leg versus Trip. Translate a defense difference to an opposite roll adjustment because native grapple rolls read the generic defense. Estimate ATK, @ATK, CMB, @CMB, CMD, applicable AC, conditions, ability and size changes using non-expiring queries. Average supported extra dice over their discrete distributions with the usual 5% and 95% hit bounds. Native handlers apply live effects once. For example BAB 6, STR +2 and Large give CMB 9. Weapon Finesse with DEX +5, a +2 rapier, Weapon Focus and Improved and Greater Trip give 19, or 14 on a −5 iterative. Against CMD 25 these give 75% and 50%.

## Post-ranking selection

Consider the best eligible member of each group. Preserve the nearest template's target and priority tier. Provoking shots are eligible in both modes. For best B and percentage P accept scores S with B − S ≤ |B| × P / 100. At zero only ties qualify. At −100 and 15% the floor is −115. Sample uniformly from the first X qualifying groups. Preferred maneuvers are tested against B using Z before applying X, independently of Y. No selection changes the score, dice or tactical search.

## Native sequences and round choices

For each legal sequence evaluate the same PA/DA choice in both branches. Skip the paid slot on success and failure. Price the Haste copy as a separate final swing using the original first attack, including that swing’s damage and current opening. Auto Damage owns the grant and the additional attack modifier. The neutral reference B excludes the grant. When Grapple succeeds the actor becomes bound, so remaining ordinary attacks take the native −2 and routines requiring two hands stop. Pin can grant denial and the PFRPG −4 AC adjustment.

A BAB 8 NPC activating Power Attack pays −3. A primary attack at multiplier 1 gains +6 damage and an off-hand attack at .5 gains +3. A common effect supplying −3/+3 leaves 0/+3 and 0/0 incremental adjustments respectively. The same melee ATK effect already enters native CMB. An additional CMB −1 yields −4, including the −3 once. Feint uses Bluff. Its ordinary success opens only the next eligible melee attack.

Within a plan, attack geometry and movement searches are shared across offensive choices. The diagnostic normal, touch, denied and flanking comparisons are requested only in debug mode. Actual choices always use their own effective positions. A new evaluation discards its predecessor’s caches. More continues only on compatible state. Reset is appropriate after externally controlled changes that have no observable revision, such as custom trigger eligibility.

## NPC Power Attack evidence

Minion classifies each printed component within its own native alternative before copying Haste or substituting a maneuver. Native damage and its statmult remain intact. The parser estimates statmult using total static damage, so an enhanced weapon can look two-handed. With STR 18, a +2 rapier printing +6 and a +2 dagger printing +4 leave +4 and +2 respectively. Minion supplies ×1 and ×0.5 through powerAttackMultiplier. Auto Damage computes the attack and damage adjustments. The existing step.offense annotation carries the aggregate even when a named effect supplies part of it.

Explicit role information takes priority. For positive Strength bonuses compare the first printed damage clause less identifiable enhancement, matching specialization feats, known Weapon Training groups or a listed natural enhancement against the rounded-down half, full and one-and-a-half contributions. Known two-handed weapons retain their grip. A versatile weapon requires positive evidence of two-handed use. A rapier alone gets ×1. Paired weapons use hand markers, half damage, light weapon identity and finally printed order. Double Slice preserves off-hand Power Attack. Mixed manufactured and natural melee routines default their natural components to secondary. Separate natural routines can show increased Strength damage on a bite.

Use /mcm debug on to inspect the role, multiplier and uncertain inferences. Ties, nonpositive Strength, unrecognized bonus sources, unfamiliar weapon names and unmarked hand assignments limit inference. An unidentified standalone manufactured weapon defaults to ×1. Explicit Dexterity damage and recognized agile or Fencing Grace cases avoid inferring a two-handed grip from higher Dexterity. Printed totals cannot uniquely distinguish all class features, grips or pre-applied bonuses.

## Conditional abilities

Point-Blank Shot uses Geo's effective attack and damage bonuses once in the forecast. Named CT bonuses suppress that prediction adjustment independently. Charge adds two to attack and prices movement opportunities against two less AC. The ordinary attack damage base includes Devastating Strike and Hammer the Gap, so they multiply on critical hits. Vital Strike dice and Rend use separate multiplier-one clauses.

For affected routines the convolution carries hit state per probability branch. Split out miss mass before adding landed damage, even if DR makes some hits deal zero. Merge equal hand masks, natural counters, round flags, streaks and prone states, retaining a distribution per state. A printed Trip can change later slots after the product of hit and CMB success. A paid maneuver slot cannot hit. Kill probability still uses HP plus one. The ordinary branch remains available without the state table.

## Manyshot and approaches

Let h be visible hit probability and c the visible confirmed critical probability. Let N and C be the first arrow’s normal and critical damage distributions, and W the provider’s repeated weapon distribution. Apply DR and resistance independently to each. The component distribution is (1−h) at zero plus (h−c) times the convolution of N and W plus c times the convolution of C and W. Include Deadly Aim and eligible Point-Blank Shot on each base. Exclude precision, critical multiplication and hit-only counters from W. Update hit history once. For a 50% hit, 5% confirmed critical, 5/10 first arrow, 5 second arrow and DR 2, the mean is .45×6 + .05×11 = 3.25. Against 6 HP, effective damage is 3 and defeat probability is 5%.

An approach asks Geo for a legal prefix of a path to a future attack position, once per distinct band and route policy. It consumes only movement and has no current attack outcome. Future value uses the existing horizon. A positioning-only body reach band never supplies damage. Ordinary progress precedes optional safe detour queries. The existing risk model ranks the verified routes.

### Grapple branches

A skill check uses the ordinary skill threshold without the natural 1/20 attack bounds. The skill estimate uses the listed Escape Artist modifier or native Dexterity fallback plus read-only skill and condition modifiers. The two escape rows share the same recovered output estimate, max(0, reference − best legal bound routine), multiplied by success probability. Reverse estimates the former controller's next maintenance threat. This is a one-turn estimate. Existing control is not credited again on each maintenance damage check.

Constrict adds a separate damage convolution on success. For a Grab attack the triggering mass is P(hit) × P(grapple succeeds). A later Grab cannot trigger again on a branch already holding the opponent. A failed check preserves the ordinary hit. At 10 HP with DR 3, a successful 1d8+9 Constrict yields 7–14 damage, mean 10.5, effective mean 9.25 and defeat probability 4/8. The −1 HP threshold and ordinary critical calculation are unchanged.

The free Rake pair uses the printed native attack and damage distribution. The planner combines it with the paid action using capped HP buckets. As for ordinary routines, raw output can include overkill. Cross-routine changes such as a Rend threshold reached across the free and paid parts or a reaction changing AC are approximations. Execution checks actual hit history and live legality after each component.

## Special abilities

The planner prices a clear cone or line from the caster and existing step or move destinations, up to 32 distinct position and aim pairs per plan. For save bonus B and DC D the estimate of failure is clamp((D - B - 1) / 20, 0.05, 0.95). For each rolled damage value use full damage on failure and floor(damage / 2) or zero on success. Apply known resistance and immunity to each result. Sum raw and effective means over the affected enemies. Use the selected primary enemy for defeat probability (damage greater than remaining HP). Save effects, conditional defenses and evasion can change live results. No per-target independent area rolls are dispatched by Minion.

An immediate rider adds control value based on hit chance, applicable save failure, estimated nonzero injury for injury links, known doses, and either expected ability loss capped at the plan baseline or one baseline for a new condition. No forecast of recurring saves. An existing matching disease or an onset receives no immediate benefit. Rage uses a bounded estimate of two additional points of Strength modifier across Strength-based melee hits. It omits temporary HP, AC risk and changes to accuracy. These preferences do not change printed weapon damage, kill distributions or existing critical calculations.

## Rapid Shot

Compare eligible ranged Full Attacks with and without the extra shot. Duplicate the first verified position scenario for the second slot, then evaluate the changed hit, confirmation and damage distributions for every slot, including a live Haste grant. Only the first slot can carry Manyshot. Both variants share a tactical group and Geo search, with separate attack keys for prediction. There is no fixed preference for the extra arrow.

## Energy Drain and attack replacement

For each eligible slot, expected levels equal printed levels times [hit probability + (critical multiplier − 1) × confirmed critical probability]. Hits already include criticals. Paid slots contribute zero. Branches mix in proportion to maneuver success and failure. Known protections and absent providers receive no drain credit. The score and reference scale count five points of HP capacity per expected level. This tactical approximation leaves weapon damage and HP defeat probability unchanged. It does not predict death from reaching a level threshold or the outcome of later saves.

Eligible replacements use original manufactured melee slots only. Two longsword iteratives plus a bite provide two slots. A bite and two claws provide none. A maneuver can still be a separate action. The house Finesse comparison selects recorded CMB or BAB + DEX modifier + maneuver size and applies the winning ability's live adjustment once. Both abilities can affect the opponent's CMD.
