# Host integration contracts for 0.10.4

Auto Damage 1.8.7 adds optional roll annotations. At dispatch Minion passes the active evaluated item under `step.offense.powerAttack` or `step.offense.deadlyAim`. Its signed attack and damage totals include native effects. Only the existing deltas enter numerical execution. For CMB the host calls `PF1AutoDamage.annotateNPC(roll, mechanics)` when available. Older providers ignore these fields and keep the previous chat output.

Minion Combat Manager loads at 1250. Automated operation requires the host capabilities below. Manual control remains available without automation providers.

| Dependency | Host use | Failure behavior |
| --- | --- | --- |
| [Geometry 0.12.1](../PF1-Map-Geometry-Manager/API.md) v1 | Actor, map, footprint measurement, rangedWeapon, rangedAttack, attackEligibility, tacticalSearch, continueTactical, hypothetical, isCurrent, previewPath, occupants, validatePath, executeMovement, getMovementStatus, cancelMovement, suppressThreat and releaseSuppression | Stale snapshots invalidate plans. A bounded inconclusive result can leave other goals unvisited. Revalidate the identical raw route after owned leases change the epoch. |
| [Skill Checks 1.6.3](../PF1-Skill-Checks/src/API.md) apiVersion 1 | Optional execute with native actors, Acrobatics, CMD, opposed false and separate DC adjustments. Keep cancellation through the final callback. | Missing execute or rollScopeVersion 1 disables conditional movement and Feint. Error or cancellation stops execution. A resolved false verdict permits the exposed route. |
| [Auto Damage 1.9.0](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) | PF1AutoDamageMechanics v1, PF1AutoDamageData roll identity and closure, PF1AutoDamageRecords.npcChoices, PF1AutoDamage.npcReady, executeNPCStep, awaitingChoice. Native attack data and linked damage go to exactly one target. | Automation needs enabled damage tracking. Wait for each context and handle problems before dispatching again. |
| [Trigger & Reaction 0.1.18](../PF1-Trigger-Reaction-Manager/API.md) v1 | subscribe, pending and query for eligible leave reactions | Respect outstanding prompts. Unknown registrations never receive a lease. |
| PFRPG with CoreRPG and shared 3.5E | Native CT turn hooks, stock Attack and Full Attack order, effects, record links and AC/HP fields | Other rulesets are outside this extension's manifest. |

Each execution has a single movement key. A successful Acrobatics verdict scopes suppression to the reactor, exact registration, mover, key and matching one-based departures. Other triggers retain normal operation. Leases are released individually when movement finishes or execution is abandoned. The original Geometry snapshot is checked before suppression. Updated execution options preserve movement type, budget, key and route. Ordinary validation then allows unsuppressed reactions.

TRM 0.1.18 has no documented reverse lookup from Geometry registrations to AoO definitions. The adapter only accepts the observed `pf1tr.<id>` convention with matching payload and a public query result confirming owner, leave eligibility and AoO cost. The adapter filters individual registrations before counting opponents. Coexisting enter, through or other reach registrations remain active. A changed convention disables those checks. No provider-private functions or data stores are called. Geo certifies the charge route. Minion commits the AC effect and adjusts the selected melee attack slots. No native guarantee exists for arbitrary conditional Sneak Attack effects. The executor only supplies verified precision dice through the native linked damage clauses.

## Native evaluation and modifiers

Use Geo 0.12.1 host v1 `rangedWeapon` for native labels and metadata, `rangedAttack` for live or projected shots and `attackEligibility` for effective cover and flanking. The shared catalogue replaces the Minion ranged tables. Geo has no corresponding melee reach catalogue. The planner uses tactical rows directly for single components and checks mixed profiles through `hypothetical`. It rechecks geometry and modifier eligibility at execution.

The independent Geo options `PF1MG_COVER`, `PF1MG_FLANK`, `PF1MG_RANGE` and `PF1MG_FIREARM` delegate native application when set to all or the attacker’s faction. Auto Damage builds the native roll. If its label omits a custom increment after the damage text, Geo's automatic hook may lack that information. Prefer a matching native weapon record. There is no per-roll acknowledgement to detect missing metadata or a bypassed hook before dispatch. Special ammunition, scatter and misfires require GM review.

CoreRPG EffectManager queries use `bIgnoreExpire=true`, native target and filter data. Native roll handlers and defense resolution are reserved for real actions. A pure hypothetical defense API taking a proposed footprint would be needed to model every position-dependent IF or IFT clause. PFRPG remains the only supported manifest ruleset.

[Power Words 2.3.0](../PF1-Power-Words/API.md) API v1 is optional. Read NPC BAB first. Only missing BAB needs the optional [SOURCE.BAB] lookup. Standard one-round native effects use the current initiative. A reusable hand-specific effect predicate would be needed to persist different damage bonuses on unrelated AoOs with different weapons.

## Maneuvers and response estimates

The reference source combination is Geo 0.12.1, TRM 0.1.18, Auto Damage 1.9.0, optional Skill Checks 1.6.3 and optional Power Words 2.3.0. Runtime checks use public capabilities. PFRPG CMB dispatch uses ActionAttack.getGrappleRoll and ActionsManager.actionDirect with one explicit target. Auto Damage action data onResolved/offResolved, actorId and getValue identify a matching source, target, roll type and unique description. CMB requires a final RESULT. Native ActionDamageD20 grapple damage waits for DAMAGEAPPLIED. The Geo automatic attack hook accepts attack rolls only, so grapple rolls carry their own Geo cover and flank adjustment. Feint uses Skill Checks execute with Bluff and a fixed DC. Its final verdict controls native combat advantage and the existing precision adapter.

The host registers a TRM event named `mcm_provoke` with pausable phases `stand`, `maneuver` `greaterTrip` and `ranged`. Source is the provoking CT actor. The maneuver target is the defender. Greater Trip uses the tripped creature as source and the tripper as target. Stand has no target. Metadata includes the execution ID and action kind when applicable. The continuation waits for registered jobs and cancellation. Register only relevant reactions with the native AoO cost, enemy relationship, reach and applicable owner restrictions. A movement-only registration does not authorize these separate provocations. Do not also configure duplicate responses on native CMB.

For departure risk TRM query checks the registration, owner, conditions and remaining resources. A relative weapon attack link selects the corresponding native weapon. In its absence, compare equipped melee attacks by expected damage against the mover. If no reliable routine is readable, assign 50% chance of ceil(20% of own remaining HP) and 50% chance of zero. This estimate never dispatches a roll or spends an AoO.

## Missing public contracts

These signatures describe proposed additions to other providers. Minion does not call them.

* `PF1AutoDamageRecords.previewLink(actor,value)` returning immutable attack, resolved damage clauses, branch conditions and completeness would expose redirected damage, Attack Checks and complex chains. listActions supplies choices only. The current estimate uses the linked weapon's native damage when readable.
* `PF1TR.api.opportunities(event)` returning eligible registered attack links, shared resource IDs, remaining counts and projected departure eligibility would allow exact shared-pool accounting and discovery without naming conventions. A corresponding stock editor event for maneuver and Greater Trip would let users configure these responses without a session registration. The Minion event alone grants no free attacks.
* `PF1AutoDamage.executeCMB(source,target,action,callback)` returning the final adjusted defense, margin, verdict and complete context receipt would remove dependence on the native result description and the roll's nDefenseVal. When a provider supplies only total and verdict, duration and reverse Trip use the available CMD. Missing or ambiguous verdicts stop execution. Concealed CMB targets are excluded because the public result cannot always correlate miss chance.
* `turnResources(actor)` returning spent actions, remaining distance, grapple owner, maintenance status and reaction pools would reconcile manual actions and other extensions. Only Minion's own commitments and visible effects and counters are tracked. The current host has no universal turn ledger. Plan from a fresh NPC turn.

## Ranged opportunities in 0.6.0

Geo squares and threats with the mover context supply geometric reach at each firing footprint. The threat map is planar. Threat estimates can include unregistered guards. At execution Minion rechecks the live position and publishes the optional TRM v1 mcm_provoke / ranged phase before each threatened shot with eligible responders. Source is the shooter and target is the intended victim. Register session entries for the ranged phase with an enemy source filter, native AoO cost and destination source. The engine filters candidate IDs to one eligible registration per threatening owner, waits for the continuation and revalidates before dispatch. A matching native attack / before AoO already found by query takes precedence for that owner. Never register both routes for a rule that needs roll metadata unavailable until native dispatch.

TRM 0.1.18 offers separate Movement, Ranged Attack and Stand Up from Prone presets. Configure each needed preset explicitly. No movement preset grants an attack on another event. Without a matching registration no new attack is launched. Native attack / before pauses at resolution, after the roll. Independent CMB hooks cannot reliably distinguish automatic opportunities from unrelated reactions. A future TRM API could accept an action-scoped provocation tag and a suppression flag specific to that tag, preserving other attack and CMB hooks. Minion never disables global reach or native event handlers.

## 0.6.0 host selection and native boundaries

No changes to provider APIs. Internal Lua seam `MCMSelector.choose(ranked, cfg, draw)` takes a dense ranked array of eligible group representatives, settings {enabled, count, below, prefer, maneuver} and an optional integer draw(n) returning 1 through n. Returns the original action or nil, reason, ordinary pool and preferred pool. No actor writes. Objects belong to one plan only. Reset replaces that plan. Host only, no network endpoints.

Inspected 3.5E CombatManager2 CT initialization, ActorManager35E health and defense, ActionAttack.getGrappleRoll/modAttack and CoreRPG effect filters for PFRPG. A pure native previewCMB(source,target,weapon,slot,kind,position) returning breakdown, included bonuses and defense would remove ambiguity in printed totals, anonymized weapons, unusual ability substitutions, custom feats, conditional effects and mixed weapon slot penalties. Current estimates infer slot penalties from relative native bonuses when explicit penalties are absent. A provider exposing the actual remaining uses of limited negative-HP abilities would be needed to automate those exceptions. Geo does not expose a tactical goal requiring a non-provoking firing square. Minion checks returned Geo footprints including tied steps and farther positions within the bounded search. No guarantee of discovering every safe position.

## Host rewind integration v1

At tabletop init Minion subscribes by identity to [Combat Rewind lifecycle v1](../PF1-Combat-Rewind/API.md#host-lifecycle-v1) and unsubscribes on close. Offers are tracked by ID. Opening detaches configuration and safe paused views. An outstanding movement, skill, dice or reaction gate keeps its ordinary guards. The last cancellation restores the selection or paused control. The committing notification invalidates the executor owner, its continuations, leases, temporary assignments, cached tactics and target memory. Replay under isRestoring cannot launch automation. Failure stops for review. Completion checks the live active path and round, then waits for host confirmation via /mcm fresh, which checks both again. No CT mutation or initiative advance is issued from the lifecycle listener.

**Public query** `MCMRun.rewindStatus() -> ready, reason`. Feature-test the function after initialization. Dot call, no arguments. Host only, read-only, synchronous and valid only at call time. Pending native contexts return false even after a manual abort. Otherwise returns true when no Minion execution is live or its decision/continuation is parked for a rewind and can be invalidated safely. Otherwise returns false and the stage string, or false and "host only" on a client. This covers the current Minion execution. A consumer must retain its own preflight for provider jobs, already dispatched work after manual abort, remote dice, GM windows and player decisions. Recheck immediately before applying. Never use readiness to infer remaining actions. Combat Rewind checkpoints do not include Minion's action ledger.

## Movement and standing with Geo 0.12.1

Geo safe search excludes registered threats. A registration may serve another event or a zero-cost notification. Prefer safe templates also inspect a bounded conditional search for TRM registrations. MCMDanger.query checks each relevant departure against TRM movement/leave, owner, eligibility and positive AoO cost. Unknown registrations and exposed linked partners cannot certify a safe route. A safe label concerns registered movement opportunities only. A shot, a stand and other reactions have independent gates.

Geo's conditionalExposure belongs to search. Passing the predicate into execution previously hid departures from TRM when no check could be made. MCMRun validates the original snapshot, clears that predicate and validates the same path again. Only successful Acrobatics leases apply. The movement hook consumes height-qualified movementExposure per member. A legal step retains type step and its exemption. Moving five feet normally can provoke. General Leave and State events remain enabled. No change to Geo is needed for this reproduction.

TRM's opportunity("stand",id,ownerPath,link) uses the existing mcm_provoke/stand phase registered in MCMTurn.onTabletopInit. MCMRun.execute declares the stand while Prone still applies and waits for the reaction continuation. After validation MCMResolve.stand removes Prone through EffectManager.removeCondition and execution charges the move action. Do not infer another stand from the effect change.

## Acrobatics integration limits

Skill Checks manager_pf1_attack_checks.lua runPublicCheck initializes targetmod to zero and adds defenseModifier once. getDefense adds this to the native getCMD result. The Minion integration fixture checks DC 15 and 25 through that adapter. Live defense effects can change native CMD. Use /mcm acro on to compare the planned DC, request and final verdict. The earlier whole-route speed flag could charge +10 to every guard when only some departures exceeded the budget. No additional +10 was reproduced on a fully slowed route.

Geo 0.12.1 grid.lua MGGrid.placement returns "occupied footprint" for hostile overlap. A future host contract would need an opt-in traversal predicate in tacticalSearch, validatePath and executeMovement, plus a failed entry stop at the prior legal anchor and a reaction gate. Minion cannot authorize overlap. Its DC arithmetic includes the occupied-space +5 for validation only. Only departures in the selected route are known. Checks made manually earlier in the round have no shared ledger.

## Native effect lifecycle

CoreRPG scripts/manager_effect.lua EffectManager.addEffectByTable returns the new effect node after a synchronous host write. It returns nil for invalid inputs, rejected writes, client requests and delayed additions. CoreRPG scripts/manager_actions.lua locks modifiers with startDelayedUpdates and releases them with endDelayedUpdates. The latter drains the queue and raises onEffectDelayedUpdateComplete. Minion waits at the action boundary if this batch is open. The synchronous path still requires the returned node. A wrapper dropping that return would violate the immediate host contract. No Remove Effects source or runtime trace was available to establish whether it does so. Never retry an unconfirmed write.

Native condition queries for maneuver eligibility use the acting opponent as rTarget so CoreRPG EffectQueryManager can resolve targeted entries and IFT components. Global action restrictions remain actor-only. Recheck before provoking, dispatching and applying the result. A concurrent application stops a pending redundant declaration or avoids a duplicate write on completion.

## Native maneuver calculations

PFRPG inherits 3.5E manager_combat2.lua CT grapple and cmd initialization. MCMCMB.base supplies a base modifier and stat to ActionAttack.getGrappleRoll. ActionsManager.actionDirect uses a single explicit target. ActionAttack.modAttack applies ATK, CMB, opposing modifiers, conditions, ability and size effects. Planning reads non-expiring effects and compares the same ability choices. The native CT does not identify every bonus folded into a custom total. Prefer explicit maneuver totals when storing exceptions. Skill Checks handles actual Bluff and Acrobatics modifiers. Feint never calls the grapple roll builder.

For stand declarations, Minion queries the registered opportunity link once per plan. The executor uses CoreRPG EffectQueryManager.getEffectsDataByText when available to compare Prone record identities on either side of the reaction. Native removeCondition can remove a standalone Prone entry. A composite effect still granting Prone requires GM review. An in-place rewrite of the same record without a distinct condition transition may be indistinguishable.

## Offensive mechanics and roll ownership

Use Auto Damage 1.9.0 or later with mechanics v1. The read-only snapshot correction from 1.8.3 is included. For each source, target and mode, `snapshot` reads non-expiring effect facts. Minion substitutes the native effect-only concealment value to exclude manual keys. `evaluate` receives printed clauses, NPC role evidence, BAB, requested round choices and effective geometry. Only returned increments enter the distribution or freshly parsed dispatch step. `evaluateRoutine` supplies the Haste grant. No PC builder, resource ledger or persistent NPC routine is involved.

The host uses CoreRPG `ActionsManager.applyModifiers` after targeting, with the native skip-stack argument and private modifier key access limited to that synchronous invocation. Keys set inside the handler, including Geo cover, remain available there. The stack stays intact. Manual calls enter the ordinary handler, including nested reactions. After the call, the engine functions are restored even on errors. A bound context alone does not authorize a roll. Minion matches its root, then same-source confirmation, miss chance, mirror and damage descendants. `PF1AutoDamageData.getRollContext` identifies the live roll and `onContextClosed` retires ownership. The manual key state is never stored in a pending callback.

Skill Checks can defer launch until after `execute` returns. For optional Acrobatics and Feint, require API v1 and `rollScopeVersion == 1`. Match the per-request `rollScope` through the public native roll field `sPF1SkillScope`. Skill verdict and local action closure must both arrive. Cancellation discards the association and invokes the returned handle. Older providers leave the two actions unavailable. No guess based on the next roll or a timer is used.

A target-specific CMB verdict or grapple damage receipt can precede other linked work. Capture values during `onResolved`, detach that listener and wait for successful final closure of that exact context. Ordinary attacks still use `executeNPCStep` completion. Pending owned contexts also prevent rewind readiness and starting another automation. The existing explicit fresh-turn operation remains restricted to confirmed unspent turns.

These guarantees cover the inspected CoreRPG/PFRPG paths. Third-party modifiers read before targeting, direct stack reads outside the native handler, replacement handlers, remote rolls and unassociated child rolls require independent verification. A missing required API, changed entry point at preflight or missing owned roll context stops automation. A runtime preventing the Shift override while Shift is down requires Manual control. No per-turn modifier reset is used.

## 0.8.1 host ability integration

Minion consumes PF1AutoDamage.npcVerdictVersion() == 1 and the optional third argument to executeNPCStep's existing callback. Missing verdict support blocks automation for affected hit-dependent NPCs and leaves manual CT clicks native. The existing mechanics API remains v1. Auto Damage 1.9.0 is the tested build. Use Geo's automatic range option for the attacker. The query reports entitlement independently of whether automatic live bonuses are enabled. Geo 0.12.1 keeps the PFRPG hooks. No Geo, TRM, Skill Checks or Rewind modifications are required.

### Native entry and lifecycle contracts

The host extends the existing actionAttack function on ct_attack.value and npc_combat_creature.atk / fullatk. Native damage, clients and unsupported requests delegate unchanged. A tagged native drag carries an opaque request ID. CoreRPG CombatDropManager.handleActionDropEvent supplies the explicit actor through ActionsManager.actionDrop. Minion chains the previous handler, including Auto Damage, for all other drops. Matching uses CombatManager2.parseAttackLine and PF1AutoDamageRecords.npcChoices. The host job pins one CT target and rechecks each slot. Choices remain under mcm.manual_single and mcm.manual_full on the CT entry or NPC type. /mcm stop cancels future dispatch. Already issued native rolls may finish.

CombatRecordManager's single NPC post-add callback is chained after CombatManager2.onNPCPostAdd. Existing CT rows use CombatManager.getAllCombatantNodes. EffectManager.hasCondition uses bIgnoreExpire and addEffectByTable supplies a zero-duration condition. The isolated registry is in scripts/qualities.lua. Remove one registration to disable future processing of that quality. No handler deletes saved conditions.

### Manyshot and route display

Require PF1AutoDamageMechanics.extraDamageVersion == 1 and damageApplications(step) for Manyshot. Append one {application="separate", critical=false} weapon repeat to step.extraDamage. Capture weaponDamage before hit-only riders if needed. PF1AutoDamage.executeNPCStep(source,target,step,true,callback) returns one final receipt. Geo and Auto Damage retain ownership of linked Point-Blank Shot via MGAttack.linkDamage, including delayed rolls. Minion does not call that handoff itself.

Geo previewPath accepts normal, double and step. Use normal display for the exact points of a Charge or Pounce. Only execution uses the original charge profile, target and budget. No new public API, persisted attack records, resource integration or changes to other packages.

### Hit-triggered checks

MCMSpecial.followHits uses the final Auto Damage verdict for one native slot. MCMResolve uses ActionAttack.getGrappleRoll, PF1AutoDamageData.onResolved and onContextClosed. Manual and automated receipts have separate marker namespaces. Minion retains the existing CT fields mcm.holding, grip, held and pin. Escape rechecks live effect identities before removing the pair. No provider changes or new trigger registrations are required.

### 0.9.0 grapple execution

Host-only PFRPG. No new provider or campaign setting. Escape Artist requires the optional PF1SkillChecks API v1 with rollScopeVersion 1. Minion supplies the native actors, skill name, CMD defense and the printed CMD difference via defenseModifier. The callback verdict is authoritative. Missing support leaves CMB available. EffectManager.setEffectSource changes the two existing CT records in place for Reverse. Without that function Reverse is unavailable.

Printed Constrict uses ActionDamageD20.getRoll and the existing native dispatch and PF1AutoDamageData resolution and closure barriers. Rake uses PF1AutoDamageRecords.npcChoices and PF1AutoDamage.executeNPCStep, with Geo validation and the usual native attack completion callback. No polling, resource hooks or extra trigger registrations. No changes to public APIs. The turn-start pair is host-local, invalidated on combatant removal, next activation, shutdown and Rewind commitment.

Natural Rend uses the Auto Damage v1 NPC verdict to commit hit history only after completion. With `extraDamageVersion == 1`, Minion supplies a combined, non-critical explicit damage link to `executeNPCStep`. The printed weapon stays separate from the bonus for reaction replays. Older verdict-capable builds retain the embedded non-critical clause fallback.

Rock Throwing uses Geo's existing `rangedWeapon` and `rangedAttack` with `kind="thrown"`, `increments=5` and the NPC increment. PFRPG forwards the attack label to Geo, so the detached roll label carries explicit range increment text. The original CT line and printed numbers remain unchanged. Geo handles enabled range penalties. Automated dispatch retains its existing numeric fallback when the Geo range option is off. Manual rolls respect the GM's Geo options.

## Optional ability generation and host API contracts

Minion 0.10.0 adds no required dependency for ordinary weapon attacks. For special abilities see [the guide](Ability-Automation.md). This release adds no new cross-extension Minion service. The four scripts below are host implementation modules. Persisted CT paths and private records are not public APIs.

| Consumer | Public provider and capability | When absent |
|---|---|---|
| MCMGeneration, MCMWeapons | [Auto Damage 1.12.0](../PF1-Auto-Damage/src/Action-Links.md) with PF1AutoDamageLinks.consequenceVersion 1, save and route. PF1AutoDamage.executeNPCStep receives step.riders and optional step.noWeaponDamage. | Generate review status for dependent actions. Exclude recognized unsupported ability-loss clauses from automation. Check manual native rolls. |
| MCMGeneration, MCMActive, MCMModes | [Resource Manager 2.1.0](../PF1-Resource-Manager/API.md) API_VERSION 2, resolveImmediate, listDefinitions, defineAffliction, getAfflictions, registerResource, bindAction, getAvailability, newActionId, reserveUse, commitUse, cancelUse and dispatchPaid | No local substitute for charges, saves, progression or payments. Recheck A after installing or removing providers. |
| MCMActive | [Spell Targeting 1.34.0](../PF1-Spell-Targeting/API.md) PF1SpellTargetRules.directionalTargets and PF1SpellTargeting.castNative. Geo getMap, getActor and cover. PF1AutoDamageCasts.executeTracked(path,ids,dispatch,done) supplies the owning context to dispatch and waits for all gates. | No unattended breath casts. |
| MCMGeneration | PF1TR.api.register/remove for optional session reminders, PF1SkillChecks.execute for Escape Artist | GM handles these separately. |
| MCMTurn | Existing Combat Rewind lifecycle, including invalidation and reminder reconciliation | No independent restoration mechanism. |

Auto Damage appends trusted programmatic rows to the native hit sequence. Resource Manager accepts an injury exposure only with provider proof. Minion never fabricates proof or calls a periodic poison handler. Action identity, trigger suppression, linked damage, saving throws and resource state remain with their providers. Refresh regenerates descriptions without replaying deliveries.

With Resource Manager 2.2, registration first checks campaign profiles with
`listDefinitions(true)`. For a new rider, `matchDefinition(profile)` can supply a
standard key and `overrides.baseDC` for the Auto Damage link. The fallback is the
existing generated profile registration. See the [host catalog API](../PF1-Resource-Manager/API.md#host-catalog-api).

## 0.10.3 detached host adapter

Feature-test `MCMGeneration.prepareNPCStep`. Call on the host with a live CT NPC actor, one original PF1AutoDamageRecords.npcChoices step and its exact native line, before creating a damage route. It returns a disposable copy with enabled generated riders and corrected HP clauses, or nil and a reason. Abort unsupported ability loss. Never substitute the active CT node. Use a fresh step per attack and after restoration. A second call with the same prepared step and CT source is idempotent. The caller owns target binding, dispatch and completion. This helper does not schedule a roll or register a global hook. Current external reaction and replay callers do not invoke it. See [provider requirements](Rapid-Shot-Report.md).

## Energy Drain in 0.10.4

Host PFRPG requires [Auto Damage 1.14.0](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) with PF1AutoDamageLinks.energyDrainVersion 1 and [Resource Manager 2.3.0](../PF1-Resource-Manager/API.md) with hasCapability("energyDrain"). Manual and tactical executors pass the marked slot's unscaled step.energyDrain (levels, dc, criticalMultiplier) to PF1AutoDamage.executeNPCStep. A drain-only step sets noWeaponDamage. The detached prepareNPCStep adapter supplies the same data. No Minion save, effect, extra damage child or deduplication ledger is created.

Wait for the final callback and inspect any reported problem before continuing. Review incomplete installations in Resource Manager before manual correction. A provider that dispatches an original unannotated link without using the prepared step cannot infer this profile. Minion does not intercept external programmatic dispatch globally.
