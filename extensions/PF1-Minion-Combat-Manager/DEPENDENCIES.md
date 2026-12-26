# Host integration contracts for 0.4.0

Minion Combat Manager loads at 1250. No provider changes or client requests are required.

| Dependency | Host use | Failure behavior |
| --- | --- | --- |
| [Geometry 0.9.1](../PF1-Map-Geometry-Manager/API.md) v1 | Actor, map, footprint measurement, rangedWeapon, rangedAttack, attackEligibility, tacticalSearch, continueTactical, hypothetical, isCurrent, previewPath, occupants, validatePath, executeMovement, getMovementStatus, cancelMovement, suppressThreat and releaseSuppression | Stale or unresolved priorities stop further search. Revalidate the identical raw route after owned leases change the epoch. |
| [Skill Checks 1.6.1](../PF1-Skill-Checks/src/API.md) apiVersion 1 | Optional execute with native actors, Acrobatics, CMD, opposed false and separate DC adjustments. Keep cancellation through the final callback. | Missing API disables conditional movement. Error or cancellation stops execution. A resolved false verdict permits the exposed route. |
| [Auto Damage 1.5.1](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) | PF1AutoDamageRecords.npcChoices, PF1AutoDamage.npcReady, executeNPCStep, awaitingChoice. Native attack data and linked damage go to exactly one target. | Automation needs enabled damage tracking. Wait for each context and handle problems before dispatching again. |
| [Trigger & Reaction 0.1.4](../PF1-Trigger-Reaction-Manager/API.md) v1 | subscribe, pending and query for eligible leave reactions | Respect outstanding prompts. Unknown registrations never receive a lease. |
| PFRPG with CoreRPG and shared 3.5E | Native CT turn hooks, stock Attack and Full Attack order, effects, record links and AC/HP fields | Other rulesets are outside this extension's manifest. |

Each execution has a single movement key. A successful Acrobatics verdict scopes suppression to the reactor, exact registration, mover, key and matching one-based departures. Other triggers retain normal operation. Leases are released individually when movement finishes or execution is abandoned. The original Geometry snapshot is checked before suppression. Updated execution options preserve movement type, budget, key and route. Ordinary validation then allows unsuppressed reactions.

TRM 0.1.4 has no documented reverse lookup from Geometry registrations to AoO definitions. The adapter only accepts the observed `pf1tr.<id>` convention with matching payload and a public query result confirming owner, leave eligibility and AoO cost. The adapter filters individual registrations before counting opponents. Coexisting enter, through or other reach registrations remain active. A changed convention disables those checks. No provider-private functions or data stores are called. Neither Geometry nor Auto Damage provides a complete charge action with attack bonus and a scoped AC penalty through the next turn. No native guarantee exists for arbitrary conditional Sneak Attack effects. The executor only supplies verified precision dice through the native linked damage clauses.

## Native evaluation and modifiers

Use Geo 0.9.1 host v1 `rangedWeapon` for native labels and metadata, `rangedAttack` for live or projected shots and `attackEligibility` for effective cover and flanking. The shared catalogue replaces the Minion ranged tables. Geo has no corresponding melee reach catalogue. The planner uses tactical rows directly for single components and checks mixed profiles through `hypothetical`. It rechecks geometry and modifier eligibility at execution.

The independent Geo options `PF1MG_COVER`, `PF1MG_FLANK`, `PF1MG_RANGE` and `PF1MG_FIREARM` delegate native application when set to all or the attacker’s faction. Auto Damage builds the native roll. If its label omits a custom increment after the damage text, Geo's automatic hook may lack that information. Prefer a matching native weapon record. There is no per-roll acknowledgement to detect missing metadata or a bypassed hook before dispatch. Special ammunition, scatter and misfires require GM review.

CoreRPG EffectManager queries use `bIgnoreExpire=true`, native target and filter data. Native roll handlers and defense resolution are reserved for real actions. A pure hypothetical defense API taking a proposed footprint would be needed to model every position-dependent IF or IFT clause. PFRPG remains the only supported manifest ruleset.

[Power Words 2.1.0](../PF1-Power-Words/API.md) API v1 is optional. Evaluate the BAB expression once per actor read and fall back to the NPC stat block. Standard one-round native effects use the current initiative. A reusable hand-specific effect predicate would be needed to persist different damage bonuses on unrelated AoOs with different weapons. No provider edits are included.

## Maneuvers and response estimates

The tested source combination is Geo 0.9.1, TRM 0.1.4, Auto Damage 1.5.1, optional Skill Checks 1.6.1 and optional Power Words 2.1.0. Runtime checks use public capabilities. PFRPG CMB dispatch uses ActionAttack.getGrappleRoll and ActionsManager.actionDirect with one explicit target. Auto Damage action data onResolved/offResolved, actorId and getValue identify a matching source, target, roll type and unique description. CMB requires a final RESULT. Native ActionDamageD20 grapple damage waits for DAMAGEAPPLIED. The Geo automatic attack hook accepts attack rolls only, so grapple rolls carry their own Geo cover and flank adjustment. Feint uses Skill Checks execute with Bluff and a fixed DC. Its final verdict controls native combat advantage and the existing precision adapter.

The host registers a TRM event named `mcm_provoke` with pausable phases `stand`, `maneuver` and `greaterTrip`. Source is the provoking CT actor. The maneuver target is the defender. Greater Trip uses the tripped creature as source and the tripper as target. Stand has no target. Metadata includes the execution ID and action kind when applicable. The continuation waits for registered jobs and cancellation. Register only relevant reactions with the native AoO cost, enemy relationship, reach and applicable owner restrictions. A movement-only registration does not authorize these separate provocations. Do not also configure duplicate responses on native CMB.

For departure risk TRM query checks the registration, owner, conditions and remaining resources. A relative weapon attack link selects the corresponding native weapon. In its absence, compare equipped melee attacks by expected damage against the mover. If no reliable routine is readable, assign 50% chance of ceil(20% of own remaining HP) and 50% chance of zero. This estimate never dispatches a roll or spends an AoO.

## Missing public contracts

These signatures describe proposed additions to other providers. Minion does not call them.

* `PF1AutoDamageRecords.previewLink(actor,value)` returning immutable attack, resolved damage clauses, branch conditions and completeness would expose redirected damage, Attack Checks and complex chains. listActions supplies choices only. The current estimate uses the linked weapon's native damage when readable.
* `PF1TR.api.opportunities(event)` returning eligible registered attack links, shared resource IDs, remaining counts and projected departure eligibility would allow exact shared-pool accounting and discovery without naming conventions. A corresponding stock editor event for stand, maneuver and Greater Trip would let users configure these responses without a session registration. The Minion event alone grants no free attacks.
* `PF1AutoDamage.executeCMB(source,target,action,callback)` returning the final adjusted defense, margin, verdict and complete context receipt would remove dependence on the native result description and the roll's nDefenseVal. When a provider supplies only total and verdict, duration and reverse Trip use the available CMD. Missing or ambiguous verdicts stop execution. Concealed CMB targets are excluded because the public result cannot always correlate miss chance.
* `turnResources(actor)` returning spent actions, remaining distance, grapple owner, maintenance status and reaction pools would reconcile manual actions and other extensions. Only Minion's own commitments and visible effects and counters are tracked. The current host has no universal turn ledger. Plan from a fresh NPC turn.
