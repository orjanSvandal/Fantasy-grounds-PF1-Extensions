# PF1TR API v1

At tabletop initialization after load order 1220, check `PF1TR and PF1TR.version == 1 and PF1TR.api`. The API object exists on the host only. Call functions with a dot. Clients have read access to `PF1TR.catalog`, `PF1TR.conditions` and local `TRManager.capabilities()`. Conditional providers should register client-side picker metadata as well if clients edit custom triggers. Do not relay internal event tables to players.

## Publish an optional event

```lua
local tr = PF1TR and PF1TR.version == 1 and PF1TR.api
if tr then
    tr.registerEvent("sample", { observed=true, deciding={success=true, failure=true} })
    tr.registerCondition("sampleTag", {
        events={sample=true},
        test=function(c,r,e)
            if not e.metadata or not e.metadata.tag then return nil,"No tag" end
            return c.value == e.metadata.tag
        end
    })
end

function onObserved(source)
    if tr and tr.has("sample","observed") then
        tr.publish({event="sample",phase="observed",source=source})
    end
end

function decide(source,target,verdict,complete)
    if not tr or not tr.has("sample","deciding") then return complete(verdict) end
    local e = {event="sample",phase="deciding",source=source,target=target,
        result=verdict,metadata={tag="blue"},
        validate=function(context,op) return op=="success" or op=="failure" end}
    tr.publish(e,function(final) complete(final.finalResult) end)
end
```

Publish only on the host. Use canonical CT path strings for roles, with character paths where an actor has no CT. An event has required event and phase, optional source, target, targets (array), map (image path), location (geometry position), dice (native dice array), modifier, total, defense, result, secret and metadata. Set a unique string id for delivery deduplication, action for a shared action identity and parent to the **live event ID** of the enclosing context. The engine generates missing IDs. One mutable event table belongs to one publication. Do not reuse or mutate it after publishing.

`publish(e[, continuation])` returns the event ID. Duplicate pending or recent IDs return nil and a reason without calling the duplicate continuation. The recent ring holds 2,048 IDs. Without a continuation, publication is notification-only. A continuation can run inline or later, exactly once. Perform irreversible work there. The caller, not the registry, owns the native action. Use boolean true for notification phases and an operation set (possibly empty) for pausable phases. A result requires a declared operation and a positive `validate(e,op)`. Only advertise operations the caller actually implements. Check `e.cancelled` before applying work. The engine keeps originalResult, originalTotal, originalDefense, current result/total/defense, parentAction and finalResult. The result dispatcher and adapter validator are the extension points for future operations. Only verdict changes and explicit cancellation are implemented.

## Registry and usage

| Function | Contract |
| --- | --- |
| registerEvent(name, phases), registerCondition(name, def) | Register at startup. Each condition uses test(c,r,e) returning true, false or nil for unavailable, with optional reason. Optional events is a name→true set. |
| register(r), remove(id), enable(id,boolean) | Register or replace a session entry, remove it or toggle it. Register returns the indexed entry. Use a new configuration for changes. DB-backed enable writes through. Session entries are not saved automatically. |
| has(event,phase), query(e) | Constant-time candidate test, or a priority-ordered array after eligibility filters. Treat returned entries as read-only. |
| usage(r[,e]), reserve(r,e), consume(token), release(token) | Check boolean and availability description. Pass the indexed entry. Reserve returns a token or nil. Consume commits once. Release unspent tokens on failed launch. |
| reset(kind[,owner,id,source]) | Reset matching counter pools. An omitted filter means all. Native AoO has no independent reset. |
| registerResource(kind,provider) | Register a positive limit key before use. count(r,e) returns used and optional maximum, or nil and reason. spend(r,e) commits one. Optional reset(r,source) clears it. Use refreshOwner(path) after external changes. |
| capabilities() | host, links, checks, geometry and powerWords booleans for the current session. |

A definition needs id, owner (sheet or NPC CT path), event, phase and enabled=true. Optional keys include name, description, priority, order, auto, source and target (self, ally, enemy, all), outcome, original boolean, conditions array of {kind,who,value}, costs keyed by day, round, turn, once or aoo, and pool. For geometry use range (unlimited, static, bab, level, ranks, ability, caster, reach), endpoint, base, minimum, rate, stat, sight and effect. For `range="ability"`, pass a lowercase ruleset ability key such as `stat="dexterity"`. The ruleset supplies the current signed modifier. Missing selections and scores fail the range check. Editor records use stat_ranks, stat_ability and stat_caster internally and still read legacy skill or class values from stat. For execution use link and producer (relative Auto Damage values), executor path, destination (source, target, owner, original, none, manual), mode (none, replace, conditional), pass and fail. Omit link for manual resolution. Supply a stable ID in your own namespace.

### Condition adapters

Both built-ins are registered for every event. Use the same condition array for DB-backed and session entries. For example, on a damage/apply definition with `target="self"`, set

```lua
conditions = {
    {kind="native", who="owner", value="IF: prone; IFT: TYPE(undead)"},
    {kind="powerwords", value="[SOURCE.HD] > [OWNER.HD] - 5"}
}
```

The [subject mapping and syntax](README.md#native-condition) also apply to API registrations. The host resolves actor paths through ActorManager. The native adapter parses IF/IFT components and checks every predicate against the live CoreRPG conditional registry, including negated and alternative terms. It invokes EffectQueryManager.checkConditionalProcess with temporary query data and expiration suppressed. The owner node is only an exclusion marker. No effect record is created. Supply native action tags via `e.metadata.tActionTags` if available. Custom registered predicates must themselves be read-only. This integration depends on the shared CoreRPG query and D20 parameter helpers used by PFRPG and 3.5E.

The Power Words adapter ignores `who` and passes the original string and `{OWNER=ownerActor, SOURCE=sourceActor, TARGET=targetActor}` directly to `PF1StatEffects.evaluateCondition`. Absent roles are nil. Compatibility requires API_VERSION 1 and a callable evaluator. No actor statistics or expression results are cached by Trigger Manager. Client decisions carry selections only. A provided roll verdict cannot satisfy a condition.

Both tests return true for a match, false for a comparison that did not match, or nil and a diagnostic on failure. Only true passes. The optional condition definition field `available()` controls new picker entries only. A saved condition must check availability inside its test. Set `reportErrors=true` with a label to send a nil result's diagnostic to the GM once per repeated error per row. A normal false result stays quiet unless debugging is enabled.

## Queue operations

* `context(id)`, `parent(id)` and `pending()` expose live read-only views by event ID. Finished contexts are removed. `subscribe(key,fn)` replaces a listener, nil unsubscribes. Synchronous fn(stage,e,r,detail) receives published, offered, declined, executing, completed, modified, skipped and finished where applicable. r and detail can be absent. Listeners are isolated with pcall.
* `modify(id,operation)` requests an explicit validated change and returns boolean and optional reason. `submit(id,jobKey,verdict,problem)` supplies the single return of a started job. A problem suppresses overrides. A late or repeated result is rejected. Only the provider responsible for the job should submit. Never expose these operations as client messages.
* `resume(id[,action])` resumes with remaining work skipped. Use decline to reject pending offers, abort to abandon a running job or cancel for an explicitly supported cancellation. Child contexts must finish first. `stats` and `statsReset()` expose session counts.

## Architecture and storage

Registry buckets use event and phase, owner, pool and reset period. Dynamic tests run after static and role filters. Native hooks check buckets before constructing events. Movement consumes the service's reverse index. Only active keys are checked during the three-second registration repair pass when Timer is available. Trigger changes replace one record. CT link changes update the sheet cache and relevant owner. Definition data lives below pf1tr on PCs and NPC CT entries. pf1trstatus is a display cache. Host-only pf1trdata stores counters, grants and preferences. Private pf1trmail entries carry validated player replies and are removed on completion or startup.

The pump serializes each event's jobs, sorting by descending priority, ascending order then stable ID. Ask groups wait for every controller. It queries again after each change, excluding prior offers, declines, executions and active ancestors. Nested actions inherit parent IDs through isolated Auto Damage contexts. A parent waits on child events as well as provider completion. Depth eight bypasses further interception. The providers' own loop checks remain active. Opaque native roll metadata carries ancestry for late callbacks in a bounded cache. Manual rolls outside the provider cannot be reliably correlated.

The 3.5E attack adapter installs an inner result branch before tabletop wrappers. For an eligible host comparison it calls the native calculator while capturing only the current roll's delivery, post stage and post event. It restores those functions before any UI or link runs. A roll-keyed replay branch then executes native delivery and post callbacks once through the original outer resolveAction chain. This moves the comparison ahead of generic pre-resolve observers. Extensions that replace native handlers or depend on that ordering require joint testing. A non-native handler already installed at initial binding disables splitting. The save and health adapters instead delay the actual host apply function. None rewinds committed work. See the [Auto Damage contract](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md#external-links-in-150) for stored-value isolation and completion boundaries.

### Native timing changes in 0.1.2

For host attacks and CMB, `beforeRoll` is a notification in `ActionsManager.roll`. The existing `before` phase now receives a continuation inside `resolveAction`, after native total calculation. No result change is available at this point. A subsequent `preliminary` event shares the action ID and Auto Damage lease with the first pause. The two events have independent event IDs. Recovery via `/trresume` at the first pause skips the second gate.

Geometry 0.2.0 executor departures can supply a continuation for `movement / leave`. Check `e.continue` at runtime. No result override is supported. The event carries the provider transition in `e.transition`, with the source footprint in `e.location`. A matching committed transition suppresses only previously processed departure candidates. Other movement notifications retain their committed semantics. Shutdown and provider cancellation invalidate queued decisions.
