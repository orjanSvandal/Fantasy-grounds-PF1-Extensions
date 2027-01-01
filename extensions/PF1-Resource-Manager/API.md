# PF1ResourceManager API v2

Load the package optionally. After scripts have initialized, use dot calls from a host script.

```lua
local rm = PF1ResourceManager
if not rm or rm.API_VERSION ~= 2 or not rm.hasCapability("transactions") then return end
local owner = ActorManager.getCreatureNodeName(actor)
```

Owners are strings. Use the canonical PC path for sheet resources and native actions. Use a distinct stable key such as `"spell:" .. instanceId` for a shared pool. A resource ID is opaque and remains stable through renames. Send plain Lua data without cycles or live window handles. Use a stable actor path in formula context.

**Authority.** All mutations, validation, native queries, events and rewind operations run on the host. Clients can read a replicated PC view. It excludes API pools and host reservations and can be stale. Use the owning extension's authenticated host path to invoke integrations. The built-in UI sends limited commands through an owned sheet and never exposes arbitrary transaction submission over OOB.

**Results.** Calls return tables with `ok` and a human-readable `reason` on failure unless otherwise specified. Do not parse message text. Transactions return `actionId` and `transactionId` when assigned. A successful commit has `committed=true`, a `changes` array and `previous` and `value` for the first change, when present. No net changes yield an empty array. A repeated request can return the original receipt with `duplicate=true`. Only start an ability on a fresh successful commit. Never treat a cancelled or merely reserved receipt as payment.

## Functions

| Call | Contract |
| --- | --- |
| `hasCapability(name)` | Boolean for transactions, pools, actions, snapshots, native, aooTracking or powerWords |
| `newActionId()` | Fresh string. Generate on the host once per logical execution |
| `saveResource(owner, id, spec)` | Pass nil for id to create. Supply the full definition to edit. Returns id, resource and value |
| `deleteResource(owner, id)` | Remove a PC definition. A debit hold prevents removal |
| `getResource(owner, id [, context])` | Returns resource (definition with stored current), value (effective), maximum (evaluated) and available (spendable above minimum after other holds) |
| `getResourceValue`, `getResourceMaximum` | Same arguments and result as getResource. Read .value or .maximum |
| `hasResource(owner, id)` | Boolean existence, including invalid definitions |
| `listResources(owner [, context])` | .resources is an array of getResource results. Invalid rows retain .resource and .reason |
| `consumeResource`, `restoreResource`, `setResource` | `(owner, id, amount [, actionId])` commits one operation |
| `resetResource(owner, id [, actionId])` | Reevaluate Initial |
| `recover(owner, event [, id])` | Run matching recovery rules. Events are manual, short, long, turnstart, turnend, round, combatstart, combatend. Explicit calls are distinct |
| `createResourcePool(owner, spec)`, `removeResourcePool(owner, id)` | Explicit pool lifetime. Creation returns id and resource. Temporary by default |
| `getNativeActionAvailability(owner, name)` | .available is an unreserved count, .value the native usable count, .maximum the native limit. Check .available > 0. A valid query can report zero |
| `requestNativeAction(owner, name [, actionId])` | Synchronous validated consumption for swift, immediate or aoo. Returns a transaction receipt |
| `requestAoOTracking(owner [, actionId])` | Standalone native post-attack OOB request. .requested means queued. No attack choice or success acknowledgement. See [hooks](HOOKS.md) |
| `validateTransaction(q)` | Dry-run plan, no hold. Use reserveTransaction with the request itself afterwards |
| `reserveTransaction(q)` | Snapshot inputs, evaluate formulas, hold all debits. Returns reserved and transactionId |
| `commitTransaction(transactionId)` | Revalidate live balances, native fields, requirements and formulas, then apply. Failure releases the hold |
| `cancelTransaction(transactionId [, reason])` | Release an offer or unused reservation. No refund after commit |
| `transact(q)` | Reserve and immediately commit |
| `beginAction(owner, operations, context)` | Preflight timed operations, reserve conditional debits and commit Before. Call only at execution |
| `actionDispatched(owner, actionId)` | Apply success phase after dispatch returns |
| `resolveResult(owner, actionId, index, target [, outcome])` | Report one initial roll/target pair, 1-based. Use hit, miss or nil. Last result plus dispatch closes the batch |
| `cancelAction(owner, actionId)` | Drop outstanding phases. Already committed costs remain spent |
| `registerResourceChangeListener(key, fn)`, `unregisterResourceChangeListener(key)` | Host callbacks, keyed by unique string. Reusing a key replaces its listener |
| `snapshot()`, `beginRewind()`, `restoreSnapshot(state)`, `endRewind()` | Host state lifecycle below. `isRewinding()` returns a boolean |

A definition contains name, optional description, minimum (integer, default 0), maximum (default 1), initial (defaults to maximum), boxes (boolean) and rules (array of `{event="long"}` for reset or `{event="turnstart",amount="1d4"}` for restore). Pools can add persistent=true, association (opaque JSON-compatible metadata) and context. See [formula grammar](GUIDE.md).

## Transaction semantics

A request has `owner`, `operations` and optional `actionId`, `phase`, `context`, `source` (action path), `reason`, `quiet` (suppress manager chat) and `timeout` in seconds. Each operation contains op and either id or native. Override owner per operation for multi-owner allocations. Amount defaults to 1 for consume, restore and require. Set requires amount. Reset ignores it. Require supports compare values =, >, >=, <, <= (default >=). It compares the effective current count less other reservations. Spending also respects the minimum. Requirements do not reserve points.

All requirements see pre-transaction balances. Aggregate debits must fit before any credits. Restore, set and reset then run in array order within a transaction. Formulas see pre-transaction values. Only beginAction interprets timing and scope. Formula context accepts actor, casterLevel, spellLevel and a variables table with lower-case keys. Validation can sample dice. Reservations keep their own dice results across commit while rereading live statistics.

Use the same unique actionId and phase for retries. A new phase under the same actionId allows an intentional additional charge or reward. Reserve the `native:` phase prefix for beginAction. Ordinary receipts and holds are session-local. Managed payments and delivery receipts persist. Set durable=true to retain a committed transaction receipt across reloads. Timeout is 180 seconds by default when Timer.start works. Always cancel declined offers explicitly. The native fields and external ability dispatch cannot participate in a database transaction. See [failure boundaries](HOOKS.md).

## Trigger Manager

```lua
local action = rm.newActionId()
local request = {
    actionId=action, owner=owner, reason="Reaction", source=abilityPath,
    operations={
        {op="require", id=focus, compare=">=", amount=1},
        {op="consume", native="immediate"},
        {op="consume", native="aoo"},
        {op="consume", id=points, amount=2}
    }
}
if not rm.validateTransaction(request).ok then return end
local hold = rm.reserveTransaction(request)
if not hold.reserved or hold.duplicate then return end
-- Keep this closure with the offered trigger.
local function answer(accepted)
    if not accepted then return rm.cancelTransaction(hold.transactionId) end
    local paid = rm.commitTransaction(hold.transactionId)
    if not paid.committed or paid.duplicate then return paid end
    executeAbility() -- supplied by the caller
    return rm.transact({owner=owner, actionId=action, phase="reward",
        operations={{op="restore", id=focus, amount=1}}})
end
```

Use a Require-only request to gate an offer for free. For a combined focus cost, change its operation to consume. Events arrive after successful commits, once per changed balance. Each has id, owner, name, previous, value, delta, native, reason, source (if supplied), actionId and transactionId. Handler failures are isolated. Synchronous nested writes are blocked. Queue reactions for after notification and deduplicate by transaction ID and resource ID. Definition edits and passive recalculations are outside the transaction stream.

```lua
rm.registerResourceChangeListener("trm.focus", function(e)
    if e.owner == owner and e.id == focus and (e.previous == 0 or e.value == 0) then
        enqueueFocusEvent(e) -- caller's queue
    end
end)
-- At shutdown
rm.unregisterResourceChangeListener("trm.focus")
```

## Spell Targeting and Auto Damage

The built-in native adapter already handles configured rolls that reach actionRoll. Choose a **single owner of the cost**. Do not attach the same cost through this API and the native editor. Use this workflow for externally managed actions.

```lua
local action = rm.newActionId()
local request = {owner=owner, actionId=action, phase="cast", source=castPath,
    operations={{op="consume",id=points,amount=2}}}
local hold = rm.reserveTransaction(request) -- optional while choosing targets
if not hold.reserved or hold.duplicate then return end
-- On cancellation or abandoned targeting
-- rm.cancelTransaction(hold.transactionId)
-- On confirmed execution, after final target selection
local cost = rm.commitTransaction(hold.transactionId)
if not cost.committed or cost.duplicate then return end
local batch = rm.beginAction(owner, {
    {op="restore",id=focus,amount=1,timing="hit",scope="target"}
}, {actionId=action, source=castPath, casterLevel=8, spellLevel=3,
    rolls={"attack","damage"},targets={targetA,targetB}})
if not batch.ok then return end
-- Dispatch once and pass the same action ID to delayed links.
rm.actionDispatched(owner,action)
rm.resolveResult(owner,action,1,targetA,"hit")
rm.resolveResult(owner,action,1,targetB,"miss")
rm.resolveResult(owner,action,2,targetA)
rm.resolveResult(owner,action,2,targetB)
```

For a single preflight including conditional costs, skip the targeting hold, use validateTransaction during preview and include **all** operations in beginAction at confirmation. A separately committed targeting hold cannot be rolled back if a later batch fails. Opening targeting alone must never call beginAction or commitTransaction. Call cancelAction on interrupted batches. Report each expected pair once, including skipped links as neutral outcomes if appropriate. Use an empty string as the untargeted slot. Outcomes and target ordering are supplied by the consumer.

Timings are before (default), success, hit, miss, after and complete. Scopes are action (default), full, attack, target and result. Full groups the entire submitted batch. Use one batch for a full attack. Use explicit transaction phases for sparse results or a variable number of linked actions, e.g. `phase="reward:"..targetPath` to grant once per target across delayed callbacks.

## Shared and individual pools

```lua
local key = "spell:" .. instanceId
local shared = rm.createResourcePool(key,{name="HD",maximum="2 * cl",
    context={casterLevel=8}, association={effect=effectPath, token=tokenId}})
local individual = rm.createResourcePool(key,{name="Uses",maximum=2,
    persistent=true, association={target=targetA}})
if not shared.ok or not individual.ok then return end
local allocation = rm.reserveTransaction({owner=key,actionId=action,phase="allocation:"..targetA,
    operations={{op="consume",id=shared.id,amount=targetHD},
                {op="consume",id=individual.id,amount=1}}})
if allocation.reserved and not allocation.duplicate then
    local receipt = rm.commitTransaction(allocation.transactionId)
    -- Apply this allocation only on a fresh successful commit.
end
-- At expiry, after releasing outstanding holds
rm.removeResourcePool(key,shared.id)
rm.removeResourcePool(key,individual.id)
```

Use one shared ID across targets and separate IDs where individual limits apply. The caller owns selection, sorting, allocation policy and expiration. Metadata does not track deletion of an effect or token. Supply the full formula context when overriding a pool's stored context.

## Time Warp / Combat Rewind

```lua
local saved = rm.snapshot().state -- save alongside the native snapshot
-- Later, on the host
if not rm.beginRewind().ok then return end
local restored, err = pcall(restoreNativeState) -- caller restores native CT fields
if not restored then rm.endRewind(); error(err) end
local result = rm.restoreSnapshot(saved) -- leaves rewind mode even on invalid state
```

Snapshots include definitions, balances, recovery stamps, persistent and temporary pools. Only restore trusted snapshots from this API. Action links belong to sheet records. Native Swift/Immediate, AoO and combat state belong to the tracker. Combat Rewind already captures immediate and aoo, but the caller should also retain aoomax when needed. Begin cancels pending reservations and action batches, suppresses recovery and blocks writes. Restore replaces the ledger and refreshes sheet mirrors silently. Use endRewind on abort. Combat Rewind 1.7.0 and later can attach automatically through participant v1. See below.

## Host API v2 for managed abilities

Feature-detect `rm.API_VERSION == 2` and `rm.hasCapability("registeredResources")`, `"recharge"`, `"afflictions"` or `"stateEvents"`. All examples use dot calls. Call after initialization. All mutation, event and participant code runs on the host. A CT argument is the full path returned by `ActorManager.getCTNodeName(actor)`. A linked PC returns its sheet as `owner`. Keep the returned owner and id for ordinary reads. Actors missing a matching CT incarnation need GM review. Replacing a token alone does not replace the combatant.

### Minion Combat Manager registration and payment

```lua
local rm = PF1ResourceManager
if not rm or rm.API_VERSION ~= 2 then return end
local ct = ActorManager.getCTNodeName(actor)
local breath = rm.registerResource(ct, "mcm:breath", {
    name="Breath Weapon", maximum=1, cost=1, spendAt="declare",
    recharge={amount="1d4",unit="round",restore="reset"}
})
if not breath.ok then return breath end
local availability = rm.getAvailability(breath.owner, breath.id, {actor=ct})
if not availability.ok or not availability.ready then return availability end
local id = rm.newActionId() -- keep this id for all targets and retries
local request = {actor=ct, actionId=id, source=actionPath,
    uses={{owner=breath.owner,id=breath.id}}}
local check = rm.validateUse(request)
if not check.ok then return check end
local hold = rm.reserveUse(request)
if not hold.reserved or hold.duplicate then return hold end
if declined then return rm.cancelUse(hold.ticket) end
local paid = rm.commitUse(hold.ticket,"declare")
if not paid.committed or paid.duplicate then return paid end
-- Dispatch one unbound ability here. For a bound spell use dispatchPaid below.
```

The key belongs to the provider and stays stable across rescans. A duplicate returns the same id, revision and resource without writing. A conflicting spec returns `ok=false, conflict=true` with the stored row. Call `updateResource(owner,id,patch,expectedRevision)` for an intentional shallow merge. Replace entire rules or recharge tables. Use false to disable an optional recharge. Active deadlines keep the original sample and restore policy. `adjustRecharge(owner,id,{amount=2,unit="round"},revision)` replaces the remaining interval. Use `{clear=true,reset=true}` to clear and refill together. The revision counts definition edits. Read `resource.deadline.sample` in rounds. Availability adds cost, ready, blockedUntil and remaining to getResource. A zero remaining timer can still be waiting for the owner's turn.

A use request takes one or more registered references plus optional ordinary `operations`, `timeout` and formula `context`. Each configured price is a positive deterministic formula. The whole ticket has one phase, returned as `hold.phase`. Choose declare, dispatch, hit, miss, success or complete. Commit at that point only. Cancel unmet conditions. Different payment phases use separate tickets with distinct IDs or a single `beginAction` batch. Ordinary consume operations always specify exact units. A successful declaration stays spent after a miss. Only the committed RM phase is atomic. Native writes have best-effort compensation. A dispatch error after payment requires review.

```lua
local focus = rm.registerResource(ct,"mcm:focus",{name="Martial Focus",boxes=true,maximum=1})
local smite = rm.registerResource(ct,"mcm:smite",{name="Smite Evil",maximum=3,rules={{event="long"}}})
local ki = rm.registerResource("shared:order","mcm:ki",{
    name="Ki",maximum=8,cost=2,members={ct,otherCT},rules={{event="long"}}})
local q = {actor=ct,actionId=rm.newActionId(),uses={{owner=ki.owner,id=ki.id}},
    operations={{op="require",owner=focus.owner,id=focus.id,amount=1}}}
local offer = rm.reserveUse(q)
if offer.reserved and not offer.duplicate then rm.commitUse(offer.ticket,offer.phase) end
```

Use the same limited-use pattern for Stunning Fist. For Rage, submit one transaction per active owner turn using an ID tied to that turn. Shared members must be live CT paths and are checked on reserve and commit. External code selects and sorts targets. For spell instance allocations use the pool example above.

### Binding, targeting and reactions

`rm.bindAction(ct,actionPath,resource.owner,resource.id)` binds one registered price to a native spell action or weapon under that actor. Rebind after changing the definition or copying the managed action. Normal manual use goes through the gate. For a previously paid single-price binding, call `rm.dispatchPaid(hold.ticket,actionPath,function(id) SpellManager.onSpellAction(nil,DB.findNode(actionPath)) end)` once. This requires synchronous entry to the gate, a matching source path and no additional links. Never use it to launch a preview. Native rolls carry `sRMExecution`. A duplicate or missing entry needs review. No NPC recognition or spell generation is included.

Spell Targeting 1.33.0 opens ordinary previews before the gate, so opening and cancelling cost nothing. On a host native area preview, optionally call `rm.reserveTargeting(actionPath)` for one registered declaration or dispatch price. It uses `PF1SpellTargeting.attachExecution(path,id,onCancel,managed)` to release on cancellation and redeem the matching hold on submission. Walls, teleport, manual placement and separate client previews are outside this optional hook. Suppressed castsave slots come from the frozen native targeting groups. An external batch may pass `context.suppressed={[targetPath]=true}`.

Trigger & Reaction Manager 0.2.0 accepts `resourceUse={uses={{owner=ki.owner,id=ki.id}},operations={{op="require",owner=focus.owner,id=focus.id}}}` on a trusted host `PF1TR.api.register` definition. It validates before offering, reserves, commits at the reaction's begin step and releases on decline. Use declare or dispatch. Keep the triggered action unbound when paying in TRM. Separate TRM counters and other providers do not share an atomic store. Saves use native final results after overrides. Discard paths call `rm.cancelNativeRequest(requestId)` for review. `rm.listReservations().holds` lists outstanding host transactions for manual cancellation.

### Affliction profiles and delivery

```lua
local result = rm.defineAffliction({
    key="table:fever", name="Cold Fever", kind="disease", method="injury",
    baseDC=14, save="fortitude", tags={"cold"},
    onset={amount="1d3",unit="day"}, frequency={amount=1,unit="day"},
    cure={successes=2,consecutive=true},
    effects={failure={{kind="abilityDamage",ability="DEX",amount="1d3"},
                      {kind="abilityDamage",ability="CON",amount=1}}}
})
local function settled(receipt)
    -- Queue further actions only after checking receipt.ok and receipt.status.
    reportDelivery(receipt)
end
-- GM or host provider has independently verified delivery.
local queued = rm.exposeAffliction({actionId=deliveryId,target=victimCT,source=ct,
    key="table:fever",verified=true,overrides={baseDC=16}},settled)
```

Use `listDefinitions().definitions[key]` for an editable copy. Catalog keys beginning with rm: are original examples. Active profiles are frozen. Top-level overrides replace fields for this delivery. Kinds are poison, disease, curse and custom. Saves are fortitude, reflex and will. Intervals take a positive whole number or dice formula and a singular unit of round, minute, hour or day. Frequency defaults to one round. Optional `checks` limits periodic checks. Without cure there is no automatic save cure. Without checks a case persists until cured or removed. Use `family` for aliases, `stacking="independent"`, `"unique"` or `"refresh"` to override grouping. Pathfinder poison defaults to dose stacking. Optional extraChecks and keepStreak override the defaults. Pass count only for one simultaneous ingested or inhaled group.

Effects map initial, failure, secondary, success, cure, expire and remove to ordered arrays. Initial replaces the first failed consequence, secondary replaces subsequent failures, and failure is the fallback. Components are abilityDamage, abilityDrain or abilityPenalty with ability STR/DEX/CON/INT/WIS/CHA and positive amount, condition with native name, or damage with amount and optional damageType. Temporary penalties and conditions can include duration as an interval. Damage waits for native health completion. An applied health receipt confirms resolution and can represent zero final injury.

```lua
-- One automatic attack and exposure, with no extra targeting or attack dispatch.
local started = rm.executeInjuryStep(sourceActor,targetActor,npcStep,false,"rm:rustthorn",settled)
-- Alternatively, inside an existing PF1AutoDamage.executeNPCStep callback:
local function finished(context,problem,verdict)
    if problem or not verdict or not verdict.hit then return end
    local proof = verdict.injury
    if proof and proof.status=="injury" then
        return rm.exposeInjury(proof,"table:fever",nil,settled)
    end
end
```

These alternatives require Auto Damage 1.10.0. Proofs are host-only and valid during the callback. Blocked, unrelated, ambiguous and unknown results never authorize delivery. The automatic wrapper returns a contextId on accepted launch. Its callback reports a miss, blocked or unrelated delivery, a failure requiring review, or the exposure outcome. Never retry a native attack to recover a missing receipt.

`exposeAffliction` returns acceptance, not a save verdict. The completion callback can run inline and fires once for the original submission when exposure and immediate consequences finish. Outcomes include resisted, immune, contracted and cancelled. A duplicate returns duplicate=true and any stored result. The callback is session-local. `getAfflictions()` returns detached cases, pending and queue. Use `controlAffliction(id,op,value)` with now, pause, resume, rebind (CT path), dc, remaining, successes, streak, cure, expire or remove. `adjudicate(pending.id,decision)` accepts success, failure, applied, prevented, waived, cancel (unsettled exposure), source (drop missing source) or remove. Check the component index before deciding.

### Notifications and rewind

```lua
rm.subscribeState("mcm",function(e)
    if e.kind=="balance" or e.kind=="recharge" or e.kind=="released" then
        invalidateAvailability(e.owner,e.id) -- consumer cache only
    end
end)
-- rm.unsubscribeState("mcm")
```

Callbacks receive detached host records with kind and eventId. Balance fields match the original transaction event. Registered and updated include the row. Recharge carries deadline when set. Exposure, contracted, progress, review, suspended, cure, expire and remove identify the target and current case where available. An exposure event may precede assignment of the case ID. Release identifies the transaction. Always revalidate at execution. Do not mutate RM synchronously from a listener.

The RM adapter calls `PF1CombatRewind.registerParticipant("pf1rm",provider)` at tabletop initialization. Checkpoints include temporary pools, managed bindings, deadlines, samples, definitions, active cases, queue, cure progress, clock and durable receipts. Native health and effects belong to Combat Rewind. Unresolved external work blocks restore. Rollback uses the captured recovery copy. No action or effect is submitted during restore. Old v1 standalone snapshots replace only records and combat. Keep the campaign backup and avoid downgrading the ledger.

## Immediate consequences

In 2.1.0, check API v2 and `rm.hasCapability("immediateConsequences")`. Host scripts only. Use a unique, durable action ID for a verified event.

```lua
local request = {
    actionId=rm.newActionId(), source=attackerCT, target=victimCT, verified=true,
    name="Ability loss", items={{kind="abilityDamage",ability="STR",amount="1d6"}}
}
local accepted = rm.resolveImmediate(request, function(result)
    -- result.status is applied, resisted or immune following resolution
end)
```

Use the ordinary affliction item schema. Include both `save` and `dc` for a native negating save, or omit both to apply directly. Optional `tags` carry descriptors. No delivery roll, recurring schedule, family or case is created. The host serializes the request, samples each amount once and applies the same native consequences as afflictions. The caller checks eligibility and immunities before requesting an unsaved consequence. Never accept untrusted item lists from players.

The callback can be inline. Inspect `ok`, `reason` and `duplicate` immediately. An identical replay returns its stored result if available without invoking a new callback. A conflicting replay fails. Queue review and rewind rules are identical to afflictions. In-memory callbacks do not survive a reload.

## Host catalog API

Resource Manager 2.2 retains API_VERSION 2. Check `rm.hasCapability("catalogSearch")` where `rm=PF1ResourceManager`. Calls are synchronous host reads returning detached data. A failure returns `ok=false, reason=...`. Clients cannot query the host catalog. Installed PF1 rows are available only under PFRPG. The original examples and campaign entries work in both rulesets.

| Call | Result on success |
| --- | --- |
| `rm.searchDefinitions(query,offset,limit)` | `ok,total,offset,rows`. Zero-based offset, 30 rows by default, up to 100. Match all normalized words. Filters include standard, custom, example, poison, disease, variant, automated and manual. Each summary has key, name, label, kind, origin and optional method, variant, manual reason, baseDC and matched creature. |
| `rm.getReference(key)` | `origin,reference,definition`. Standard references include name, kind, method, save, source and effect, plus applicable onset, frequency, secondary, cure, aliases, creatures, special and manual fields. A creature has name and baseDC. Manual entries omit definition. Their partial fields are for inspection only. For campaign and example entries the reference is the profile. |
| `rm.getDefinition(key)` | One executable `definition`. Unknown and manual keys fail. Use this for frequent lookups. |
| `rm.listDefinitionChoices()` | `definitions[key]` contains only name (variant label), kind and method for executable choices. Auto Damage uses this to build its picker. |
| `rm.listDefinitions(campaignOnly)` | Existing executable profile map in `definitions`. Pass true to omit packaged profiles. |
| `rm.matchDefinition(profile)` | `key,overrides={baseDC=...}` for one equivalent executable standard profile. The supplied positive integer DC travels with delivery. Matching requires normalized name or alias, method, save, schedule, cure, ordered effects and other mechanical settings. No fuzzy stat-only matches. |

For a generated NPC rider, check existing campaign profiles first. Minion Combat Manager 0.10.2 calls the matcher and builds the following Auto Damage spec on a match.

```lua
local found = rm.matchDefinition(profile)
if found.ok then
    local spec = {value="affliction", key=found.key, dc=found.overrides.baseDC,
        delivery=profile.method=="injury" and "injury" or "hit"}
    -- Attach spec to the attack's normal Auto Damage rider list.
    return spec
end
```

Auto Damage passes that DC through the existing injury receipt or verified exposure path. A direct host caller may pass `found.overrides` to `rm.exposeInjury(receipt,found.key,found.overrides,callback)` after verified injury. A miss from the matcher does not validate a generator's proposed mechanics. Review incomplete recognitions separately. Neither search nor matching registers anything or spends resources.

Keys beginning with `pf1:` identify the standard library. Use your own prefix for new campaign definitions. Existing campaign keys take precedence on collision. Reference metadata stays outside the executable profile. Queued work, active cases and snapshots keep the profile captured at delivery.

## Pathfinder Energy Drain

Host only, API v2, optional in RM 2.3.0. Capture the epoch when starting a new execution. A restore or session change invalidates outstanding launch tokens. Keep the same delivery ID across retries. Read the capability before using the new calls.

```lua
local rm = PF1ResourceManager
if not (rm and rm.hasCapability and rm.hasCapability("energyDrain")) then return end
local epoch = rm.getDrainEpoch()

-- After final hit and reaction resolution, with one ID per attempt, target and rider
local answer = rm.applyNegativeLevels({
    epoch = epoch, deliveryId = stableAttemptTargetRiderId,
    contextId = parentId, attackId = componentAttemptId,
    source = sourceCTPath, target = victimCTPath,
    profile = {kind = "energyDrain", name = "Shadow Giant drain",
        levels = confirmedCritical and 2 or 1, save = "fortitude", dc = 21,
        delay = {amount = 24, unit = "hour"}},
    verdict = {hit = true, critical = confirmedCritical, protected = intercepted}
}, onApplied)
if not answer.ok then reportError(answer.reason) end
if answer.duplicate then inspectReceipt(answer.receiptId, answer.result) end
```

* **Minion Commander** should retain recognized ability, printed level count and DC on the specific attack. **Auto Damage** should submit the final positive integer count (1–100) once per resolved hit, even with zero HP damage. Double the printed count once for a confirmed critical unless overridden. RM ignores critical multipliers. A threat alone does not count. Distinct iteratives need distinct IDs. All three identifiers are nonempty strings up to 512 bytes. Supply CT paths, integer positive DC and optionally a fixed positive integer delay in round, minute, hour or day units. Only Fortitude is supported.
* **Trigger & Reaction Manager** should finish hit interventions before delivery. Use verdict.protected for an adjudicated protection. A false hit or true cancelled flag completes as cancelled. RM checks native Death Ward, explicit energy drain, negative energy and negative level IMMUNE components, and undead or construct CT types at installation. Adjudicate exceptions and unrecognized protections before submission. Standard save reactions use the existing final callback.
* The synchronous return is either `{ok=false,reason=...}` or `{ok=true,receiptId=...,result=...}`. Acceptance can precede installation. The optional callback receives the terminal result once for the original submission, possibly inline, without waiting 24 hours. Fields are ok, status (applied, immune, cancelled or error), receiptId, deliveryId, contextId, attackId, levelIds and optional reason. An error can include a confirmed partial list. Check the CT before correcting it. Repeating an identical request returns duplicate=true with the original receipt and any result so far, without another callback. Conflicting payloads fail. Receipts survive reload, Lua callbacks do not. A known receipt can be read with the original request even after epoch rotation. Never relaunch a rewound action from a stale callback.
* **Combat Rewind** uses the existing pf1rm participant alongside native effects. No separate registration is needed. `rm.getAfflictions()` includes managed cases with level (temporary or permanent), id, source, target, ability, applied, due, dc, profile.save, effect, label, contextId, attackId and deliveryId. Times are tracker ticks. Permanent levels retain the original due tick only for corrections. Use `rm.controlAffliction(id, "remove")` for an individual level. Other level controls are temporary, permanent, resume and forget. Pending save decisions use `rm.adjudicate(pending.id, decision)` with success, failure, remove or, for reviewed work, retry or forget.
* A future automated turn launcher should defer while `rm.getAfflictions().pending` or queued entries exist and recheck after state notifications outside the listener. Current launchers have no shared asynchronous barrier. Existing state subscribers can observe poisonTurn, energyDrain and levelReconciled plus existing occurrence events. Use `rm.controlAffliction(id, "now")` only during an open poison window. The player bridge accepts only the owner's due cases and takes no target or DC.
