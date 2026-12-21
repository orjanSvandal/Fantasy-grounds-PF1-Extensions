# Host integration contracts for 0.3.2

Minion Combat Manager loads at 1250. No provider changes or client requests are required.

| Dependency | Host use | Failure behavior |
| --- | --- | --- |
| [Geometry 0.8.1](../PF1-Map-Geometry-Manager/API.md) v1 | Actor, map, footprint measurement, rangedWeapon, rangedAttack, attackEligibility, tacticalSearch, continueTactical, hypothetical, isCurrent, previewPath, occupants, validatePath, executeMovement, getMovementStatus, cancelMovement, suppressThreat and releaseSuppression | Stale or unresolved priorities stop further search. Revalidate the identical raw route after owned leases change the epoch. |
| [Skill Checks 1.5.0](../PF1-Skill-Checks/src/API.md) apiVersion 1 | Optional execute with native actors, Acrobatics, CMD, opposed false and separate DC adjustments. Keep cancellation through the final callback. | Missing API disables conditional movement. Error or cancellation stops execution. A resolved false verdict permits the exposed route. |
| [Auto Damage 1.5.1](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) | PF1AutoDamageRecords.npcChoices, PF1AutoDamage.npcReady, executeNPCStep, awaitingChoice. Native attack data and linked damage go to exactly one target. | Automation needs enabled damage tracking. Wait for each context and handle problems before dispatching again. |
| [Trigger & Reaction 0.1.4](../PF1-Trigger-Reaction-Manager/API.md) v1 | subscribe, pending and query for eligible leave reactions | Respect outstanding prompts. Unknown registrations never receive a lease. |
| PFRPG with CoreRPG and shared 3.5E | Native CT turn hooks, stock Attack and Full Attack order, effects, record links and AC/HP fields | Other rulesets are outside this extension's manifest. |

Each execution has a single movement key. A successful Acrobatics verdict scopes suppression to the reactor, exact registration, mover, key and matching one-based departures. Other triggers retain normal operation. Leases are released individually when movement finishes or execution is abandoned. The original Geometry snapshot is checked before suppression. Updated execution options preserve movement type, budget, key and route. Ordinary validation then allows unsuppressed reactions.

TRM 0.1.4 has no documented reverse lookup from Geometry registrations to AoO definitions. The adapter only accepts the observed `pf1tr.<id>` convention with matching payload and a public query result confirming owner, leave eligibility and AoO cost. The adapter filters individual registrations before counting opponents. Coexisting enter, through or other reach registrations remain active. A changed convention disables those checks. No provider-private functions or data stores are called. Neither Geometry nor Auto Damage provides a complete charge action with attack bonus and a scoped AC penalty through the next turn. No native guarantee exists for arbitrary conditional Sneak Attack effects. The executor only supplies verified precision dice through the native linked damage clauses.

## Native evaluation and modifiers

Use Geo 0.8.1 host v1 `rangedWeapon` for native labels and metadata, `rangedAttack` for live or projected shots and `attackEligibility` for effective cover and flanking. The shared catalogue replaces the Minion ranged tables. Geo has no corresponding melee reach catalogue. The planner uses tactical rows directly for single components and checks mixed profiles through `hypothetical`. It rechecks geometry and modifier eligibility at execution.

The independent Geo options `PF1MG_COVER`, `PF1MG_FLANK`, `PF1MG_RANGE` and `PF1MG_FIREARM` delegate native application when set to all or the attacker’s faction. Auto Damage builds the native roll. If its label omits a custom increment after the damage text, Geo's automatic hook may lack that information. Prefer a matching native weapon record. There is no per-roll acknowledgement to detect missing metadata or a bypassed hook before dispatch. Special ammunition, scatter and misfires require GM review.

CoreRPG EffectManager queries use `bIgnoreExpire=true`, native target and filter data. Native roll handlers and defense resolution are reserved for real actions. A pure hypothetical defense API taking a proposed footprint would be needed to model every position-dependent IF or IFT clause. PFRPG remains the only supported manifest ruleset.

[Power Words 2.1.0](../PF1-Power-Words/API.md) API v1 is optional. Evaluate the BAB expression once per actor read and fall back to the NPC stat block. Standard one-round native effects use the current initiative. A reusable hand-specific effect predicate would be needed to persist different damage bonuses on unrelated AoOs with different weapons. No provider edits are included.
