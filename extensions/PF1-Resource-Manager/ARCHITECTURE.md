# PF1 Resource Manager · Resources and afflictions
> Historical design proposal. For the shipped API and revised timing, effect and integration decisions see API.md and README.md.

**Architecture for review · no runtime changes**

Baseline [main at 4166df8](https://github.com/orjanSvandal/Fantasy-grounds-PF1-Extensions/tree/4166df8e7719e853e3fbb86dba54cb8c1963ac07) · Resource Manager 1.0.1 · Public API v1

## Recommendation

Keep one independently installable extension. Extend the existing ledger for **resources** and add a separate **affliction** engine. Share actor resolution, host writes, game time, event delivery and checkpoint capture. A breath weapon needs a deadline and a payment receipt. A poison needs an ordered series of exposure and periodic saves, each with consequences. Treating those as the same kind of counter would make retries, cures and rewind ambiguous.

**Smallest useful release.** Give Minion Combat Manager (MCM) three capabilities on PFRPG. It can register a limited-use ability repeatedly without refilling it, declare a breath attack once and read its next usable round, and submit a verified exposure for an identified poison or disease. A GM can perform the same tasks without MCM. Start with Greenblood Oil, Wyvern Poison and Filth Fever, native saves, PC ability damage and an explicit GM completion path for unsupported consequences. Require GM confirmation of injury when only a hit or a damage acknowledgement is available. Keep 3.5E resource compatibility and make the PF1 poison policy opt-in outside PFRPG.

**Review decisions.** Approve additive API v1 capabilities, one host commit per paid phase, a GM-controlled elapsed-time fallback and a GM review queue for uncertain external results. Approve automatic injury delivery only after an authoritative damage contract exists. Require paired checkpoint support before advertising rewind of new state. The [stages and acceptance tests](#delivery-order-and-regression-gates) separate these milestones.

[Resources](#resource-management) · [Afflictions and poison rules](#affliction-management) · [Execution](#execution-delegation) · [Lifecycle and rewind](#lifecycle-time-and-rewind) · [Integrations](#integration-responsibilities) · [Delivery plan](#delivery-order-and-regression-gates)

## What exists on main

| Surface inspected | Reuse | Gap that matters |
| --- | --- | --- |
| [Public API](API.md), [manager.lua](src/scripts/manager.lua), [rules.lua](src/scripts/rules.lua), [formula.lua](src/scripts/formula.lua) | Host planning, aggregate debits, reservations, live revalidation, cached dice within a reservation, native Swift/Immediate and AoO, bounded expressions, change listeners | `saveResource` requires a PC. `createResourcePool` allocates a new ID every call. No stable registration key, ready time, exclusive recharge reservation or committed-use history across reloads |
| [execution.lua](src/scripts/execution.lua), [hooks.lua](src/scripts/hooks.lua), [bridge.lua](src/scripts/bridge.lua) | Timed groups, scope, scalar roll tags, single native dispatch gate, owner-checked PC requests | Gate is PC-only. It identifies a batch by its first roll. `before` spends at dispatch and `success` means dispatch returned. Neither denotes earlier declaration or a final save. Initial roll × target slots cannot model suppressed saves, delayed children or definitive injury |
| [store.lua](src/scripts/store.lua), [recovery.lua](src/scripts/recovery.lua) | Host JSON in `pf1rm.ledger`, epoch IDs, PC mirrors, permanent/temporary pools, rest and tracker callbacks, per-round stamps | Saving encodes all permanent records. Combat start is inferred, tracker reset ends it. Round jumps, cooldowns and calendar intervals need distinct handling. Current recovery exits early without resource rows |
| [Windows](src/campaign/windows.xml) and [guide](GUIDE.md) | PC overview, numeric/checkbox presentation, configuration, action links and manual recovery | No GM view of registered CT abilities, afflictions, pending requests or clock corrections |
| [Resource snapshots](src/scripts/manager.lua), [Rewind 1.6.3](../PF1-Combat-Rewind/API.md) | RM can snapshot its ledger, cancel holds and replace state silently. It checks `isRestoring()`. Rewind has host lifecycle v1 | No checkpoint registration or automatic restoration of RM state. RM's existing restore exits its own suppression scope. Neither deferred dice nor previously sent network messages are undone |

The reviewed private reference revision was `f9716c270b56aed886355a9bb6a1c0ecca48d11c`. CoreRPG release 8, 3.5E release 19 and PFRPG release 1.1 all report 2026-10-06. The manifests show PFRPG importing 3.5E and 3.5E importing CoreRPG. Native file names below refer to that revision. No private ruleset material is distributed. This is source inspection and simulated baseline testing, with no live Unity claim.

## Ownership and shared infrastructure

| Owner | Authoritative responsibility |
| --- | --- |
| Resource service | Definitions, balances, requirements, payment phases, holds, reset rules, recharge deadlines, committed receipts |
| Affliction service | Catalog, resolved variants, active instances, exposure ordering, onset, save progression, cure, consequences to request, expiration |
| Shared host infrastructure | Validate identities, serialize edits, persist plain data, index due work, route final results, publish after commit, restore silently |
| Native ruleset or one chosen execution provider | Roll and apply saves, damage or effects. Supply correlated completion evidence. Respect reaction gates and native modifiers |
| MCM or other consumer | Recognize abilities, generate Spells records, choose actions and targets, validate tactical eligibility, establish delivery evidence, dispatch one ability |
| GM | Approve overrides and uncertain outcomes, advance unobservable time, reconcile outstanding work and manage campaign definitions |

No second scheduler extension, general turn budget, damage resolver or NPC parser is needed. Keep provider calls behind small adapters. No consumer writes RM's private fields.

### Identity

- Resolve actors with `ActorManager.getCTNodeName(actor)`. Pair the full CT path with a host-issued persistent incarnation ID on the entry. Validate both before every deferred action. Ensure copied CT entries get distinct IDs. Replacing a token or moving maps changes neither key. Two instances of one bestiary record remain separate. Never use display name, token ID, initiative or an NPC library path as ownership.
- Retain v1 PC sheet owners and IDs. A live PC CT binding resolves sheet balances through its verified link, with no cloned balance. Require a specific CT entry for turn and native action checks. Registered NPC abilities use CT ownership. Shared pools use an explicit pool owner and pool ID with authorized members. A link references that same balance.
- When an actor leaves the CT, suspend its jobs, invalidate routing and retain state for GM disposition. For an ongoing PC disease, retain the verified sheet identity and allow off-tracker GM time updates. Rebind only to a unique verified link or with GM confirmation. Quarantine NPC state on deletion or path reuse. Source removal alone does not cure a victim. Freeze source facts needed at exposure and mark unavailable live modifiers for review.

### Persistence and events

Extend the existing JSON document additively. Keep `records`, `combat` and legacy IDs. Add `schema`, optional definition keys and cooldown fields on managed rows, `bindings`, `catalog` (custom entries only), `afflictions`, `clock` and a small `operations` section for unsettled work and replay protection. Build registration and due indexes on load. Keep packaged definitions immutable and freeze the effective rules in active instances. Keep callbacks, actor objects, token references, windows and ordinary reservations out of serialized data.

Migrate missing fields lazily. Validate before writing, retain a recovery copy on first migration, fail closed on unknown newer schemas and never reinitialize unreadable data to empty. Preserve temporary pool lifetime and existing PC mirrors. Old snapshots restore only their known fields through an explicit compatibility path. Never silently clear newer domains when reading a v1 snapshot. Back up before upgrading, since an older writer would discard unknown keys.

Publish immutable copies after the durable transition. Preserve `registerResourceChangeListener` and its existing balance fields. Add `subscribeState(key, fn)` and `unsubscribeState(key)` for availability, exposure, progress, cure, expiry and review. Events carry event ID, operation/action ID, owner or target, source, resource or instance ID, revision, reason and before/after summaries. Queue follow-ups outside the write lock. Reject recursive writes, suppress replay and restore notifications, and redact hidden data. Only the GM receives full NPC records. A player can request actions for a verified owned PC through the existing restricted bridge. The host resolves definitions, prices and actors afresh.

## Resource management

### Proposed records and API

All new signatures in this report are **proposals**. Retain `PF1ResourceManager.API_VERSION == 1` and feature-detect `registeredResources`, `recharge`, `afflictions` and `stateEvents` separately. Host calls use dot syntax. Preserve the existing `{ok, reason}` envelope and receipt fields. Add stable error codes such as `unavailable`, `cooldown`, `stale`, `conflict`, `unverified` and `review`. Return detached records.

```lua
-- Proposed MCM registration. ct is the verified actor's CT path.
local rm = PF1ResourceManager
if not rm or rm.API_VERSION ~= 1 or not rm.hasCapability("registeredResources") then
    return "GM review"
end
local breath = rm.registerResource(ct, "mcm:dragon:breath", {
    name="Breath Weapon", maximum=1, initial=1, minimum=0,
    cost=1, spendAt="declare",
    recharge={amount="1d4", unit="round", restore="reset"}
})
local smite = rm.registerResource(ct, "mcm:smite-evil", {
    name="Smite Evil", maximum=3, initial=3, cost=1,
    spendAt="declare", rules={{event="long"}}
})
if not breath.ok or not smite.ok then return "GM review" end
local status = rm.getAvailability(ct, breath.id, {actor=ct})
-- status.ready, value, available, maximum, cost, blockedUntil, remaining, unit
```

Separate the stable provider key from the generated row ID and any generated spell DB path. Use an immutable ability key across regeneration. Map aliases sharing a breath recharge to one row. Persist provider revision, GM overrides, evaluated balance, next eligible instant, sampled interval, last use ID and state revision. Unspecified minimum is zero. Existing formulas supply maximum, initial, cost and recovery. Use 0/1 with checkboxes for Martial Focus, integer uses for Stunning Fist and Smite Evil, and shared rows for Ki or Spell Points. A Rage consumer submits one tick per active owner turn with that turn's ID.

| Proposed call | Semantics |
| --- | --- |
| `registerResource(owner,key,spec)` | Create once. Identical re-registration returns the same ID and revision with no write, roll, restore or event. Changed input returns a diff and conflict until explicitly updated |
| `updateResource(owner,id,patch,expectedRevision)` | Validate and merge, preserve spend and active deadline. Clamp excess on explicit capacity reduction. No automatic increase, reroll or application of a changed initial value. Reject incompatible changes under a hold. Preserve GM overrides |
| `getAvailability(owner,id,context)` | Read only, including holds, minimum, current cost and deadline. Return a cost range or conservative upper bound for random costs. Never sample dice during planning |
| `reserveUse(request)`, `commitUse(ticket,phase)`, `cancelUse(ticket)` | Thin layer over v1 reserve/commit/cancel for one execution. Expand configured costs and acquire a cooldown lock in the same plan. Revalidate on acceptance |
| `adjustRecharge(owner,id,change,expectedRevision)` | GM sets remaining time or explicitly clears the deadline. Keep balance independent. A distinct combined GM reset can clear both atomically |

Keep v1 `restoreResource`, `setResource`, `resetResource`, `recover` and `transact`. Resetting a balance alone must not clear an active deadline. Enforce readiness and recharge in the shared planner for managed debits, including v1 calls and native links. A direct v1 amount means exact units. Configured ability pricing belongs to the use request. Prevent an operation from expanding the same price twice.

### One purchase per execution

```lua
-- executionId is allocated once by the host and travels with every child.
local hold = rm.reserveUse({
    actor=ct, actionId=executionId, source=abilityPath,
    uses={{owner=ct,id=breath.id}}, operations=extraRequirements
})
if not hold.ok or not hold.reserved or hold.duplicate then return hold end
if cancelled then return rm.cancelUse(hold.ticket) end
local payment = rm.commitUse(hold.ticket, "declare")
if not payment.ok or not payment.committed or payment.duplicate then return payment end
dispatchAbilityOnce(executionId) -- caller, using the paid execution binding
```

1. Give preview a pure availability check. Reserve after selection if a prompt can pause. Hold debits and the exclusive recharge right. Leaving a targeting window, declining an offer or invalidating the actor releases unpaid holds. A hold is never proof of payment.
2. Classify each cost as `declare` (irrevocable announcement, before outcome), `dispatch` (v1 Before), or an explicit qualifying result. Choose exactly one charging point. A missed attack or resisted effect still spends a declaration cost. Keep conditional debits held until the corresponding final outcome and release unused ones. A dispatch return is insufficient evidence for a hit.
3. Manual GM use, a bound NPC Spells action and MCM automation enter the same host gate. Bind the generated action path to actor, stable key and revision. Pass an opaque execution ID to native rolls. Verify the binding against the host's ticket before allowing the already-paid dispatch once. Roll metadata alone cannot authorize free use. Allow several child results but only one initial launch. Unbound PC actions retain their original behavior. If a manual route bypasses the gate, require the GM Use command and flag the bypass.
4. Key receipts by execution, phase and intended scope. Check the operation fingerprint, including owner and resource IDs. A retry returns the prior result, a conflicting payload fails. Never deduplicate by name or time proximity. A genuinely new use gets a fresh ID. Keep v1 private phase keys isolated.
5. At commit recheck actor, revision, price, native fields and all balances. Sample recharge **once** after validation. Stage balance, deadline, sample and receipt together in one host ledger replacement. No event before success. Failed validation changes nothing. Release locks on all terminal paths. This is atomic for RM data in one committed phase. Native counters, chat, network delivery and dice have no common rollback boundary. Retain existing best-effort native compensation and require GM reconciliation after ambiguous failures. Never automatically repay a declared cost.

**Recharge convention.** With a cost of one, capacity one and `restore="reset"`, use on round 10 and a roll of 3 gives readiness on the actor's turn in round 13. A roll of 1 means next round. Use a monotonic combat round coordinate plus the actor's turn boundary, independent of initiative sorting. A fixed cooldown uses a number in place of the die. A separate deadline-only gate can block a daily pool without replenishing it. Apply due restoration once, even when a GM changes the balance first. Do not refill on rescan, rest, combat reset or reload unless a rule explicitly does so. Encounter refill uses an explicit start or end rule. Daily uses may reset on approved long rest or a configured day boundary, with a single chosen authority.

## Affliction management

### Rules verified for Pathfinder 1E

The sources for this design are the Core Rulebook [Afflictions][aff], [Poison][poison] and [Damage Reduction][dr] rules, the Bestiary [Poison][monster] and [Breath Weapon][breath] entries, and Jason Bulmahn's March 22, 2011 Paizo design-team clarification [I Drank What? An FAQ on Poison][faq]. Direct access to Paizo was unavailable. I read the [archived FAQ body][archive] including scenarios A–C, and the pinned PSRD rules transcription. The FAQ resolves the important difference between the DC of a **new exposure** and that of an **ongoing save**.

1. **Establish delivery.** A hit can consume a weapon coating without infecting the victim. DR that completely negates the injury negates the usual injury poison and injury disease. Confirm the qualifying injury after defenses, applicable immunity and specific exceptions. An energy rider or a nonzero aggregate damage value alone cannot prove it. Contact, ingestion and inhalation require their own delivery evidence. Resolve breath-holding and similar exclusions before submitting an inhaled dose.
2. **Find an identical active poison.** Index by victim incarnation, canonical poison family ID and normalized effective rules. Include base DC, save, onset, frequency, duration, effect and cure profiles. Exclude source creature, current stacked DC, elapsed time and translated label. Two spiders inflicting identical venom share one instance. A different printed DC or frequency creates a separate variant even under the same name. Normalize aliases explicitly. A GM adjusting the live DC does not rename the poison.
3. **Serialize exposures.** Each distinct injury or contact delivery permits one dose at a time. Order separate attacks by delivery sequence, even in one round. Deduplicate by delivery ID. An open save blocks the next exposure to that same variant until its result is committed. Include pending onset in the contracted state. Cured, expired and negated doses do not count.
4. **Roll before changing state.** For base DC B and n active doses, one incoming dose faces **B + 2n**. If resisted, discard only the incoming dose. Preserve the existing DC, remaining duration, cure progress and next due time. An exposure success does not count as an ongoing cure save. Initial resistance avoids a new affliction even when its cure requires more successes.
5. **On failed exposure**, add the dose. Each dose beyond the first adds **+2** to the ongoing DC and **half the original listed duration** to the remaining duration. Preserve time already elapsed. Never multiply the current remaining duration by 1.5 or restart the clock. Without onset, apply the failed-save consequence immediately, including on additional failed exposures. The exposure does not consume a scheduled periodic save.
6. **Simultaneous inhaled or ingested doses.** For one verified group of k identical incoming doses, make one save at B + 2(n + k − 1). Success avoids the group. Failure accepts all k with one failed-save effect, subject to onset. Separate deliveries are separate checks. Do not batch attacks simply because they share a round.
7. **Periodic saves.** For N active doses the ongoing DC is B + 2(N − 1). The total finite duration is D + (N − 1) × D/2, where D is the original listed duration. One schedule and one unchanged cure condition cover all doses. For a per-round poison the victim may save during their own turn. If they delay, resolve immediately before delay. Offer a due save at turn start, allow GM timing through the turn and require resolution before leaving or delaying. Do not grant another tick on re-entry.
8. **Onset and cure.** Roll exposure immediately even with onset. A failed contraction starts onset, with no ordinary damage then. At onset expiry a further save gates the first effect. Count subsequent scheduled saves toward cure. Cure or exhaustion of finite duration ends all stacked doses. Previously suffered HP and ability damage remain. Natural healing of that affliction's damage is restricted while active. Track attributable amounts and warn before native rest. Native rest cannot reliably separate mixed sources, so require GM adjudication until an attribution-aware healing adapter exists.

**Worked checks matching the FAQ**

| Event | Save | Resulting state |
| --- | --- | --- |
| First Greenblood Oil exposure fails | Fort 13 | One dose, ongoing DC 13, four rounds, 1 Con damage now |
| Another arrow before the victim's turn is resisted | Fort 15 | Still DC 13, four rounds. The victim still owes the periodic save |
| Alternative branch, second arrow also fails | Fort 15 | Two doses, DC 15, six rounds, another 1 Con now |
| Victim fails first periodic check on that branch | Fort 15 | Five remaining, another 1 Con |
| Different archer applies identical oil and the victim fails | Fort 17 | Three doses, DC 17, seven remaining out of eight |
| Special oil with printed DC 20 | Fort 20 | Independent check and separate instance on failure |
| Ordinary oil's next periodic save succeeds | Fort 17 | All three ordinary doses end. Special oil remains. Next ordinary exposure starts at DC 13 |

**Policies requiring explicit defaults or GM review.** Use the standard round-down convention for fractional extra intervals, recording the original unit and calculation. Permit definition overrides. Treat an additional failed exposure as breaking a consecutive streak by default. Keep the existing due time for extra doses with onset, and request adjudication for mixed onset phases or ambiguous initial/secondary effects. Those edge choices are implementation policies, not explicit examples in the cited FAQ. Diseases and curses do not inherit poison stacking. Default to one identical contracted instance with no DC or duration increase. Use a separate policy for disease reinfection, independent instances, refresh or specific curse rules. Never silently apply the PF1 policy to 3.5E.

### Definitions and live records

Proposed plain data, showing one registry entry and one independent runtime instance. The example represents a failed first exposure with its immediate consequence already resolved.

```lua
local oil = {
    key="pf1:greenblood-oil", revision=1, name="Greenblood Oil",
    kind="poison", method="injury", save="fortitude", baseDC=13,
    exposure="save", onset=nil, frequency={every=1,unit="round"},
    duration={checks=4}, cure={successes=1,consecutive=true},
    stacking="pf1-identical-poison",
    effects={failure={{kind="abilityDamage",ability="constitution",amount=1}},
             success={}},
    onCure={}, onExpire={}, onRemove={}
}

local instance = {
    id="aff-42", revision=2, target=targetRef, source=sourceRef,
    definition=oil.key, profile=frozenProfile, variant=variantKey,
    kind="poison", method="injury", save="fortitude",
    baseDC=13, currentDC=13, doses=1, baseChecks=4, remainingChecks=4,
    successes=0, streak=0, failedEffects=1, stage="periodic",
    nextDue={clock="combat",round=31,actor=targetRef},
    deliveries={{id=deliveryId,source=sourceRef}}, ownedEffects={}
}
```

- A profile is a validated, frozen copy of the definition after permitted overrides. Store source attribution per delivery, with optional weapon, ability or spell instance ID. A second source never replaces the identity of the affected actor. If later source-specific modifiers are ambiguous, ask the GM. Do not silently switch casters.
- Allow fixed or rolled onset, intervals in rounds/minutes/hours/days, finite checks or until cured, single-occurrence afflictions and magic-only removal. Store rolled onset and absolute next due time once. Keep total successes and current streak separately. Increment both on periodic success, clear only the streak on failure. A missing cure threshold means no automatic cure. Cure takes precedence at the final check.
- A phase can override default success and failure component arrays. Distinguish exposure, first effective failure, later failures, ordinary recurrence and terminal reasons. Select **one** matching array per outcome, with explicit empty arrays suppressing fallback. A successful periodic save before the first failure must not consume the initial failure effect. Mark whether an effect lasts until cure, expires on its own or represents permanent damage.
- Support ordered components `abilityDamage`, `abilityDrain`, `hpDamage` and `condition` with amount/dice, ability, damage type, targeting and duration as applicable. Validate names, units, dice limits, positivity and allowed fields. No definition-supplied scripts. Use a provider receipt for each component and persist the sampled amount when known. Never replay component one because component two stalled.

**Starter catalog.** These are parameter sets for the same interpreter. Ship the first three after checking distribution terms. Use the last two as follow-up fixtures for secondary effects. No complete bestiary import.

| Definition | Exposure and schedule | Failure and cure |
| --- | --- | --- |
| [Greenblood Oil][oil] | Injury, Fort 13, every round for 4 rounds | 1 Con damage, one save |
| [Wyvern Poison][wyvern] | Injury, Fort 17, every round for 6 rounds | 1d4 Con damage, two consecutive saves |
| [Filth Fever][fever] | Injury, Fort 12, onset 1d3 days, daily until cured | Separate 1d3 Dex and 1d3 Con damage rolls, two consecutive saves |
| [Blue Whinnis][blue] | Injury, Fort 14, every round for 2 rounds | Initial 1 Con damage, secondary unconsciousness for 1d3 hours, one save |
| [Shadow Essence][shadow] | Injury, Fort 17, every round for 6 rounds | Initial 1 Str drain, secondary 1d2 Str damage, one save |

### Proposed registry and execution calls

```lua
local af = rm.afflictions
if not rm.hasCapability("afflictions") or not af or af.version ~= 1 then
    return "GM review"
end
local template = af.lookup("pf1:filth-fever", {baseDC=14})
if not template.ok then return template end
local result = af.expose({
    definition="pf1:filth-fever", overrides={baseDC=14},
    source=ratCT, target=victimCT, method="injury", doses=1,
    actionId=attackId, deliveryId=deliveryId,
    evidence=verifiedHostReceipt
}, function(receipt)
    -- One terminal exposure decision after the immediate work settles.
    -- The instance's future saves run independently of the attack.
    continueMinionStep(receipt)
end)
if not result.ok then return result.reason end
```

- `af.register(definition, expectedRevision)` and `af.lookup(key, overrides)` are host calls. Package keys are read-only. Give GM entries a campaign namespace and extensions their own prefix. Repeating an identical registration is a no-op. Require expected revision for replacement. Editing a template affects future deliveries. Applying a revision to active cases requires explicit GM migration and a stacking conflict check.
- `af.expose(request, done)` verifies host evidence or an explicit GM adjudication. Return rejection with no scheduled callback, or an accepted request ID. Install the caller's waiting state **before** calling. Completion may be inline. Repeated delivery returns the existing pending status or receipt without a new roll or continuation. `af.status(requestId)` is for recovery or inspection. Consumer callbacks are session-local.
- `af.list(target)`, `af.get(id)`, `af.adjust(id, patch, expectedRevision, reason)`, `af.resolveDue(id, occurrenceId)`, `af.cure(id, reason)` and `af.remove(id, reason)` cover GM and integration use. Separate cure, expiration and administrative removal so deleting an erroneous entry cannot trigger cure rewards. Cancel future occurrences and clean up only owned effects with matching creation evidence.
- `af.adjudicate(requestId, expectedRevision, outcome, reason)` completes a reviewed step once. Never accept player-provided roll results, arbitrary DB paths or raw effect requests as host evidence.

## Execution delegation

### Native capabilities and limits

| Inspected path | Finding and proposed use |
| --- | --- |
| 3.5E `scripts/manager_action_save.lua` | `SAVE` is a modifier queried by `ActionSave.modSave`. Preserve filter, origin, action tags, native conditions and natural 1/20 handling. No independent `SAVEA` implementation was found in the reviewed CoreRPG, 3.5E, PFRPG or repository scripts and XML. Treat it as unverified provider syntax. Never emit it as a portable command |
| 3.5E `manager_effect_35E.lua`, CoreRPG `manager_effect.lua` | `SAVEO` runs at actor turn start and `SAVEOE` at end. `EffectManager35E.applySave` derives the save, DC, effect identity and expiry policy. Native expiration supports success, failure, any or none. `FAIL` can transition a native effect. `DMGO` and `DMGOE` schedule native damage |
| CoreRPG `manager_action_save.lua` | `ActionSaveCore` can expire the effect or run `SAVEDMG` after a failed save or a half-on-save success. The effect record controls these consequences. There is no general dose ledger or consecutive cure counter in this path |
| 3.5E `manager_action_save.lua`, CoreRPG `manager_actions.lua` and `manager_utility.lua` | `ActionSave.getRoll(victim, "fortitude")` builds the normal save. Populate `nTarget`, `sSource` (origin CT path), suitable tags, a unique save description and scalar `sPF1RMRequest`. Follow the native explicit-target `ActionsManager.actionDirect` path. Encode/decode copies custom scalar fields. Confirm the entire dice and OOB round trip in Unity |
| CoreRPG `manager_action_damage_d20.lua` and `manager_action_health_d20.lua` | Use an ongoing damage roll with explicit victim, correct damage clauses and `bOngoing` to avoid ordinary attack bonuses. Dispatch through the native damage pipeline. The host OOB handler reaches `ActionHealthD20.apply`. The default post-apply path emits `onDamagePostResolve` after settlement. It does not certify the cause of penetration |
| CoreRPG `manager_effect.lua` | Host `EffectManager.addEffectByTable(actor, effect)` can return the created node. Associate that exact node with the component. A nil return can mean delayed or rejected. Observe a uniquely correlated `onEffectAdd` or require review. Do not retry based on nil or delete another source's matching text |
| 3.5E `manager_actor_35E.lua`, `campaign/template_char.xml` and CoreRPG `manager_actor_common.lua` | PC `abilities.<ability>.damage` is native and used in calculations and rest. `getAbilityDamage` returns zero for NPCs. No general native ability damage/drain dispatch or working universal drain field was verified. Rewind capturing a field named drain does not establish mechanical support |

**One scheduler per occurrence.** Leave existing native recurring effects entirely native. For managed afflictions, RM owns the clock and requests a single ordinary save without `sEffectRecord`, half-damage or auto-expire flags. Do not install SAVEO, SAVEOE, SAVEDMG, FAIL or recurring damage for the same consequences. An optional status marker is informational. Native durations can own independent conditions such as unconsciousness. Never use a marker's expiration as a second cure event.

**Save result.** Subscribe once on the host through `GameManager.addEventFunction("onSavePostResolve", fn)`. The arguments are **saving actor, origin, roll**. `ActionSave.onSave` sends the initial result over OOB. Trigger Manager may pause and override it before `ActionSave.applySave` emits this event. Ignore earlier result handlers, total comparisons, chat and generic roll completion. Validate request, actor, origin when present, DC and expected type. Ignore unrelated saves including stabilization. Map success/critsuccess and failure/critfailure explicitly. Unexpected half/none results on an ordinary managed save require review. Use a distinct non-weapon label because native apply also records a damage-state key. Do not record an absent caster as a new attacker.

**Ability changes.** First support isolated PC damage using a dedicated host adapter. Roll the component amount once through a correlated dice request, check immunity and applicability, update the native damage field once and verify readback. Test native recalculation including odd damage, Constitution and rest. If no safe adapter exists, queue the exact amount and ability for GM application and acknowledgement. Resolve NPC ability damage, drain, immunity ambiguities and exceptional ability loss this way until a vetted provider exists. Do not convert drain to damage, alter the library NPC, decrement a base score silently or use an ability check as the damage roll.

### Request and completion protocol

Use a private native adapter by default. A proposed optional `af.registerExecutor(kind, provider)` supplies one alternative for a supported component. Select one provider before dispatch. Require a capability check, `submit(request, finish)` and explicit cancellation semantics. No automatic fallback after acceptance.

Example provider contract for a pending periodic save. Only the host creates the request. The provider calls the supplied function with a detached result. An accepted submission means the request is in flight.

```lua
local request = {
    id=requestId, generation=generation, instanceId=instance.id,
    occurrenceId=tickId, revision=instance.revision, kind="save",
    source=instance.source, target=instance.target,
    save=instance.save, dc=instance.currentDC
}
-- Example callback from the provider after native resolution.
finish({id=request.id, generation=request.generation, target=request.target,
        status="resolved", outcome="failure", nativeResult="critfailure"})
```

Save outcomes use success or failure. Consequence receipts use applied, prevented or explicitly waived, with the actual amount or effect reference when available. Cancelled, indeterminate and error are never equivalent to a successful save or zero damage. Leave the occurrence open for a verified cancellation policy or GM resolution. The provider cannot advance the schedule.

| Step | Required behavior |
| --- | --- |
| Prepare | Serialize work for one victim and variant. Assign immutable delivery, occurrence, request and component IDs. Store target incarnation, source, effective profile revision, DC, due boundary, expected result, session/rewind generation and status **before** dispatch. Persist the decision to send |
| Submit | Accept a synchronous completion or deferred response. A definite pre-launch rejection permits correction. An exception after a possible launch, missing callback or timeout moves to review. No blind retry |
| Resolve | Accept exactly one matching terminal receipt. Validate generation, expected stage, actor, type and revision. Mark it settled before notifying any consumer. Ignore duplicate, stale, wrong-target and unrelated callbacks |
| Apply | Persist the outcome and ordered consequence plan. Run components sequentially, each with a distinct child ID. Wait for actual application or explicit adjudication, including legitimate zero damage. If a provider defers state writes, wait for its verified final receipt. Never sample another roll to reconstruct a missing one |
| Advance | After all components settle, consume one periodic occurrence if applicable. Check cure, then duration exhaustion, otherwise advance from the previous due boundary. Persist the next state and send one summary. Exposure completion releases the originating action. Future periodic events never keep the attack context open |

A managed occurrence moves through `queued → awaiting save → applying components → scheduled | cured | expired | removed`. A rejected exposure closes only its delivery. `review` suspends any uncertain step. No model can atomically combine an external roll, a native DB write and RM persistence across a crash. The guarantee is one accepted transition per request plus **no automatic reissue** after ambiguous delivery. Retain the outstanding step and completed child IDs on reload. Permit explicit GM acceptance of already-applied work. Replacing an uncertain request requires a new generation, a reason and a warning about the old native action.

## Lifecycle, time and rewind

**Combat.** Extend the existing host `CombatManager.setCustomTurnStart/End`, `setCustomRoundStart` and `setCustomCombatReset` registrations. Process due jobs even when there are no ordinary resources. Deduplicate by encounter generation, round, actor incarnation, phase and occurrence. Never infer elapsed turns from initiative reordering or token movement. CoreRPG `nextRound(n)` may synthesize fast turns with a true argument before publishing the final round number once. Defer those ticks to reconciliation of the final delta. Advance deadlines by the verified delta, enqueue missed saves in chronological order and stop on the first unresolved outcome. Avoid replaying both fast callbacks and the same elapsed rounds. Backward edits require a known rewind or GM correction.

**Combat boundaries.** Preserve v1's first observed turn/round and tracker-reset behavior. Label it as inferred in the GM view. Add explicit Begin/End encounter for tables reusing the tracker. Round one is not by itself a new encounter. A tracker reset does not cure active afflictions. Preserve remaining intervals when leaving combat. Native callbacks alone do not prove a delay declaration or pause all manual initiative changes. Provide Resolve now / Delay controls and show overdue checks. MCM must wait for a relevant pending save before leaving the turn.

**Calendar.** CoreRPG `CalendarManager.registerChangeCallback` observes completion of calendar data, not each time advance. `adjustMinutes/Hours/Days` can write several `calendar.current.*` fields in succession. Observe host DB changes as candidates only. Compare settled snapshots with a stored calendar identity and validated month lengths, day length, epoch and date. Initially require **GM Advance time** or confirmation of a proposed delta. No clock from real seconds, login gaps, rest names, token movement or polling. Reject negative deltas, calendar replacements and incomplete dates until reconciled.

Use one accounting source per span. Represent durations as amount + unit with an anchor and next due boundary. For standard PF1, ten confirmed combat rounds equal one minute. Retain fractional remainders across combat changes. Never add the same interval from calendar and combat. Ask the GM which span a calendar jump covers when overlap is unknown. For quiet time, persist a monotonic elapsed counter and a unique advancement ID. If three days pass, resolve day one before deciding whether checks on days two and three still exist. Batch large jumps into bounded groups with a reviewable continuation.

**Rest.** Keep the successful `onActorRest` chain to `ActorManager35E.rest`. Apply only configured rules. Evaluate disease progression separately from resource resets. Warn before a rest that may heal attributed damage. A rest does not establish elapsed hours, a new date or an automatic cure.

**Reload and corrections.** Rebuild indexes from the ledger, preserving definitions, GM overrides, charges, sampled deadlines, exposure history, cure counts and confirmed clock cursor. Invalidate uncommitted offers and stale client callbacks. Persist completed execution identities for retryable work and require current-generation IDs for new work. Do not revive an old action simply because its receipt was compacted. Suspend missing actors and unresolved native work. The GM can choose to rebind, mark applied, cancel an unlaunched request or record an adjudicated outcome.

**Rewind.** Use [Combat Rewind lifecycle v1](../PF1-Combat-Rewind/API.md) to pause new dispatch on `opened`, track overlapping offer IDs and permit a checked resume on `cancelled`. Automatic requests can begin at `committing`. A committing subscriber can raise on unsafe outstanding work before live writes. Invalidate deferred work and increment a non-rewound generation. On `completed` rebuild indexes after replay. On `failed` stop for inspection because replay can fail after state changed. The lifecycle has no capture event. A destination ID at commit cannot reconstruct prior resource state.

Propose **one optional snapshot participant interface in Combat Rewind**. Names below are proposed, not available today.

```lua
rw.registerParticipant("pf1rm", {
    capture=capturePlainState, validate=checkActorsAndSchema,
    restore=replaceSilently, busy=hasUnsettledExternalWork
})
```

Capture at the same boundary as each native checkpoint and its failure-recovery copy. Preflight participant availability and matching schema before charging. Restore the matching RM payload under suppression before initiative replay. Restore the recovery payload on failed application. Keep definitions, current balances, temporary pools, clock, active afflictions, delivery receipts and marker mappings coherent. Rewind owns native health, effects and CT fields. Never reapply damage or recreate restored effects. Keep current-session generation and host ID allocator outside the snapshot.

Refactor RM internally to hold suppression through replay. Calling current `beginRewind()` for the first time inside `isRestoring()` can fail its write guard and `restoreSnapshot()` currently exits RM rewind mode. Preserve those public signatures. During replay update baselines only, with no saves, resource changes, charge, recovery, chat or triggers. If the participant is absent or an older checkpoint lacks data, warn and require explicit manual reconciliation. Until paired support exists, use the existing snapshot API only with a caller that captured the matching state. Reject unsafe rewind across unresolved native work.

## Integration responsibilities

All integrations are optional for RM. Detect capabilities after tabletop initialization. Load order alone cannot establish compatibility. No other package needs a change for standalone GM operation.

| Package on main | Existing contract and smallest change |
| --- | --- |
| [Minion Combat Manager 0.9.3](../PF1-Minion-Combat-Manager/DEPENDENCIES.md) | Manual [manual.lua](../PF1-Minion-Combat-Manager/src/scripts/manual.lua) and automated [executor.lua](../PF1-Minion-Combat-Manager/src/scripts/executor.lua) already use `executeNPCStep`. Add one shared client for registration, binding, pure checks, declaration and verified delivery. MCM owns parsing, generation, plans and its own action budget. Await immediate exposure work and observe state invalidation. If missing, leave dependent automation unavailable and allow manual GM play |
| [Trigger & Reaction Manager 0.1.19](../PF1-Trigger-Reaction-Manager/API.md) | Register read-only availability conditions. Use `registerResource` count/spend/reset for simple one-use limits only. Its local reservation does not hold RM points. For competing offers or combined payments, add external reserve/commit/release delegation to the acceptance path and assign exactly one owner for native costs. Publish committed state via [State v1](../PF1-Trigger-Reaction-Manager/STATE.md) when interested. Never publish a second save or launch a second reaction tree for a native save. A cancellation receipt for a suppressed native apply would remove manual review |
| [Auto Damage 1.9.0](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) | `npcVerdictVersion()==1` and `executeNPCStep(..., callback)` supply context, problem and optional final hit/critical after confirmation and concealment. `damageApplied` acknowledges even zero damage. `DAMAGEAPPLIED` can include temporary absorption and nonlethal damage. Neither proves an injury. Propose an additive per-component receipt containing source/target CT, swing and application IDs, accepted/cancelled, injury channel after DR, immunity evidence and unknown status. Exclude unrelated riders. Preserve existing callback arguments. Use `PF1AutoDamageData.onContextClosed` only for context lifetime. Require GM review where evidence is missing |
| [Spell Targeting 1.32.0](../PF1-Spell-Targeting/API.md) | No debit on preview. Release holds on cancellation. Forward the same host execution ID on confirmation. For an ordinary generated Cast check that it has a save and call `PF1SpellSaves.requiresSave(path,source,target)` before building expected per-target slots. Filtered Casts produce no synthetic verdict. Never wait for suppressed slots. Independent poison saves do not inherit spell targeting filters |
| [Skill Checks 1.6.4](../PF1-Skill-Checks/src/API.md) | Optional `PF1SkillChecks.execute(request,callback)` for an explicitly defined skill intervention such as a Heal attempt. Reuse its terminal callback design. Native Fortitude, Reflex and Will saves remain native. No required change |
| [Power Words 2.3.0](../PF1-Power-Words/API.md) | Retain optional `PF1StatEffects.resolveStat` and guarded numeric and condition evaluation. Freeze values needed after a live reaction closes. Built-in formulas work without it. Do not run ONCAST and RM consequences for the same exposure. No required change |
| [Combat Rewind 1.6.3](../PF1-Combat-Rewind/API.md) | Subscribe to lifecycle v1 and honor synchronous suppression now. Add the checkpoint participant above for automatic state restoration. Reject restoration when native jobs cannot safely drain |

## GM interface and performance

- Keep the existing PC window. Add a host-only **Manage** view from a CT actor or one campaign command, with Resources, Afflictions and Pending sections. Use native relative anchors and the existing header chain. No automatic NPC sheet panel.
- Show current/max, available after holds, cost, spend phase, next ready and sampled interval. Separate Use, adjust balance, restore, reset and clear recharge. Show provider key and GM override differences on rescan. Confirm edits that invalidate a hold.
- Let the GM search, clone and validate catalog entries, apply a dose to a selected actor, confirm method and evidence, edit variant or live DC, adjust remaining checks and cure progress, resolve now, pause, cure, expire or remove. Show source history, next due time, current save, pending child, prior receipts and the effect ownership boundary. Require a reason for manual corrections.
- Use one concise result summary per exposure or tick, retaining native dice output. Hide secret NPCs and DCs from unauthorized peers. A pending row must explain what is uncertain and what accepting or retrying would do.
- Use in-memory indexes by registration key, target/variant, request ID and due actor or time. Rebuild once on load or restore. Keep unrelated roll hooks to a scalar tag lookup. Process only the current actor and due entries. No per-frame scans or timer-driven game clock. Batch one save per logical transition. Measure JSON size and serialization time before splitting the ledger. Bound completed history with closed-generation rejection and compacted per-action receipts. Never evict live jobs or their deduplication evidence.

## Delivery order and regression gates

| Priority | Increment | Exit criteria |
| --- | --- | --- |
| P0 | Pin contracts and build fixtures before runtime work | Load a 1.0.1 ledger, old snapshot and linked PC. Trace save tags, reaction override, native damage receipts, CT identity reuse and calendar behavior in both rulesets. Establish a safe review path for missing events |
| P1 | Registered resources and GM controls | Duplicate scans, changed specs, reload and token swaps preserve remaining uses. Two NPCs from one record stay independent. Manual and automated requests contend for the last use. Failed mixed costs spend nothing. Martial Focus 0/1, daily and encounter resets, shared pool membership and GM corrections pass |
| P2 | Commit phases, fixed/random recharge and MCM handoff | Declaration survives a miss. Preview cancellation is free. Duplicate launch and three targets cost once. A roll of 1 or 4 matures at the expected turn. No reroll on refresh, reload or delayed initiative. Shared cooldown and GM clear pass. MCM can adopt the API without automatic poison delivery |
| P3 | Generic afflictions, three catalog entries, native save correlation, manual and PC damage settlement | Reproduce all FAQ branches above, blocked injury, simultaneous ingestion, immunity, duplicate callbacks and cross-source matching. Test onset, one versus two saves, cumulative versus consecutive cure, no-cure curse, partial component failure, disconnected client, source deletion and three-day advance. Verify no duplicate native scheduled save. **Smallest useful combined release ends here** |
| P4 | Partner contracts for automatic delivery and rewind | Auto Damage distinguishes zero, blocked, accepted and unknown injury. TRM can change or cancel saves without orphaned work. Spell Targeting exemptions cause no wait. Rewind restores cooldown sample, cure progress and receipts, recovers on failure and rejects stale replies without replaying a charge or consequence |
| P5 | Expand only with verified adapters | Validate timed conditions, secondary effects, NPC damage/drain providers, calendar automation and healing attribution. Add definitions as data after checking provenance and redistribution terms |

**Regression strategy.** Use deterministic scripted dice, a fake clock and a provider able to complete inline, late, twice, out of order, with cancellation or never. Assert exact counts of launches, debits, applied children, notices and scheduled occurrences. Reload at each boundary between recording, dispatch and confirmation. Exercise combat reset, round jumps, delayed turns, backward calendar edits and time reported by two sources. Profile 100+ actors with zero due jobs, many unrelated rolls and a large catch-up queue. Verify zero ledger writes on repeated registration or read-only planning. Keep the existing RM tests in CI and add native reference mode where privately available.

For Unity use disposable host and owner-client campaigns. Test RM alone in both rulesets, each optional provider independently, then the full compatible PFRPG stack. Check GM secrecy, client ownership transfer, native modifiers, manual dice, real OOB round trips, actual condition cleanup, tracker and sheet layout at multiple scales, pending prompts and save/reload. Exercise rewind success, rejected preflight, failed application, rollback and replay error. Record Unity and ruleset builds and the enabled versions. MCM is PFRPG-only.

**Baseline checks performed for this report.** Lua 5.1 `tests/run.lua` in this package passed in PFRPG and 3.5E modes with and without `PF1_NATIVE` pointing to the private references. Root `tests/minion.lua`, `tests/auto_damage.lua` and `tests/reactions.lua` passed. The unchanged [Rewind fixture](../PF1-Combat-Rewind/tests/rewind.lua) stopped during Wall Draw initialization because its User stub lacks `addEventHandler` required by [wall_requests.lua](../PF1-Wall-Draw/src/scripts/wall_requests.lua). A diagnostic rerun with only that missing method supplied as an in-memory no-op passed with `FG_NATIVE`. This does not validate real login handling. No fixture or runtime file was changed. The future scenarios above are acceptance criteria, not completed tests.

**Review boundary.** This report proposes changes only. No implementation, version bump, package, release or partner edits are part of this review.

[faq]: https://paizo.com/blog/i-drank-what-an-faq-on-poison
[archive]: https://github.com/manuel-hegner/paizo-blog-images/blob/main/data/blog_posts/2011/2011-03-22-i-drank-what-an-faq-on-poison.yaml
[aff]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/rules/glossary/special_abilities/afflictions.json
[poison]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/rules/glossary/special_abilities/poison.json
[dr]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/rules/glossary/special_abilities/damage_reduction.json
[monster]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/bestiary/rules/universal_monster_rules/poison.json
[breath]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/bestiary/rules/universal_monster_rules/breath_weapon.json
[oil]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/affliction/poison/greenblood_oil.json
[wyvern]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/affliction/poison/wyvern_poison.json
[fever]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/affliction/disease/filth_fever.json
[blue]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/affliction/poison/blue_whinnis.json
[shadow]: https://github.com/devonjones/PSRD-Data/blob/76ea4784604145ba3dea40eb56f83bb904759467/core_rulebook/affliction/poison/shadow_essence.json
