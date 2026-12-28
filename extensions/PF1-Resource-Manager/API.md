# PF1ResourceManager API v1

Load the package optionally. After scripts have initialized, use dot calls from a host script.

```lua
local rm = PF1ResourceManager
if not rm or rm.API_VERSION ~= 1 or not rm.hasCapability("transactions") then return end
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

Use the same unique actionId and phase for retries. A new phase under the same actionId allows an intentional additional charge or reward. Reserve the `native:` phase prefix for beginAction. IDs, receipts and holds are session-local. Timeout is 180 seconds by default when Timer.start works. Always cancel declined offers explicitly. The native fields and external ability dispatch cannot participate in a database transaction. See [failure boundaries](HOOKS.md).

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

Snapshots include definitions, balances, recovery stamps, persistent and temporary pools. Only restore trusted snapshots from this API. Action links belong to sheet records. Native Swift/Immediate, AoO and combat state belong to the tracker. Combat Rewind already captures immediate and aoo, but the caller should also retain aoomax when needed. Begin cancels pending reservations and action batches, suppresses recovery and blocks writes. Restore replaces the ledger and refreshes sheet mirrors silently. Use endRewind on abort. No automatic attachment to an existing rewind stack is installed.
