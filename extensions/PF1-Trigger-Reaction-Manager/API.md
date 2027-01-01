# PF1TR API v1

At tabletop initialization after load order 1220, check `PF1TR and PF1TR.version == 1 and PF1TR.api`. The API object exists on the host only. Call functions with a dot. Clients have read access to `PF1TR.catalog`, `PF1TR.conditions` and local `TRManager.capabilities()`. Conditional providers should register client-side picker metadata as well if clients edit custom triggers. Do not relay internal event tables to players.

## State events

See [State v1 producer and historical query contracts](STATE.md). Use `PF1TR.api.state.publish` for this reserved family. Ordinary `api.publish` cannot create historical records. Definitions still use `api.register` and the existing queue.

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
| capabilities() | host, links, checks, geometry, mounted and powerWords booleans for the current session. |

A definition needs id, owner (sheet or NPC CT path), event, phase and enabled=true. Optional keys include name, description, priority, order, auto, source and target (self, ally, enemy, all or a mounted relationship), outcome, original boolean, conditions array of {kind,who,value}, costs keyed by day, round, turn, once or aoo, and pool. For geometry use range (unlimited, static, bab, level, ranks, ability, caster, reach), endpoint, base, minimum, rate, stat, sight and effect. For `range="ability"`, pass a lowercase ruleset ability key such as `stat="dexterity"`. The ruleset supplies the current signed modifier. Missing selections and scores fail the range check. Editor records use stat_ranks, stat_ability and stat_caster internally and still read legacy skill or class values from stat. For execution use link and producer (relative Auto Damage values), executor path, destination (source, target, owner, original, none, manual), mode (none, replace, conditional, defense), pass and fail. Omit link for manual resolution. Supply a stable ID in your own namespace.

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

## Rider and mount

The host API remains v1. Check `tr.capabilities().mounted` for Geometry API v1 with `mountedStatus` (tested on 0.9.1). This signals API presence only. Geometry owns every active link, including changes across CT relinking and reload. The host resolves current CT identities for each lookup. Only the snapshot's `mount` and `rider` paths are used. Neither the retained selection nor token overlap establishes an active link.

| Base actor | Mount selector | Rider selector | Power Words roles |
| --- | --- | --- | --- |
| Reaction owner | `owner_mount` | `owner_rider` | `OWNER_MOUNT`, `OWNER_RIDER` |
| Event source | `source_mount` | `source_rider` | `SOURCE_MOUNT`, `SOURCE_RIDER` |
| Current target | `target_mount` | `target_rider` | `TARGET_MOUNT`, `TARGET_RIDER` |

- Use all six selectors in actor condition `who`, action `destination` or spatial `endpoint`. Native IF tests the partner and IFT the base. Power Words receives available roles alongside OWNER, SOURCE and TARGET. Expression evaluation stays with its public API. The spatial origin remains the owner.
- For `source` use an owner or target selector. For `target` use an owner or source selector. Prefix a relationship filter with `not_` to exclude that specific partner. An absent active link satisfies exclusion only for a known Geometry base and existing comparison actor. A missing actor, unreadable status or missing dependency fails closed. Ordinary self, ally, enemy and all retain their meanings.
- `tr.resolveRole(key,r,e)` returns a path for owner, source or target, or the active CT path for a partner. A missing partner returns nil, reason and true when the base is known and unpaired. An unavailable lookup returns nil and a reason. Treat paths as valid for the current query only.
- `tr.mountedCombat(id,owner,link)` returns a fresh disabled definition. Supply the rider's relative Auto Damage link configured as in the [preset guide](README.md#mounted-combat-preset). Registration is explicit.

```lua
local tr = PF1TR and PF1TR.api
if tr and tr.mountedCombat and tr.capabilities().mounted then
    local ride = tr.mountedCombat("example.ride", riderPath, rideLink)
    ride.enabled = true
    tr.register(ride)
    tr.register({
        id="example.support", owner=riderPath, enabled=true,
        event="attack", phase="preliminary", source="enemy", target="owner_mount",
        outcome="hit", conditions={{kind="native",who="owner_mount",value="IF: wounded"}},
        endpoint="source_rider", range="static", base=30,
        destination="source_rider", link=supportLink
    })
end
```

The support example requires a mounted attacker. For mounted movement, event source is the individual member. The original Geometry transition retains the initiator in metadata. Consume `e.transition.members[e.source]` for that member's departure exposure. A single executor continuation waits for all member events. A later committed notification suppresses the corresponding offers by transition, actor and registration. Manual drags supply committed notifications only.

With Geo 0.11.0, positive AoO costs require the member or step's `movementExposure` on departure. General `exposure` cannot authorize these attacks. Active reach uses `squares(map,actor)` for ranged and stand provokers. Movement checks use the mover's body height on entered or departed cells, with the appropriate transition height for the initiating actor. Revalidation uses `threats(map,cells,true,{mover=id})`. Missing movement permission or an unavailable melee band fails closed. No Trigger Manager API or saved record changes are required.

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

Geometry executor departures can supply a continuation for `movement / leave`. Check `e.continue` at runtime. No result override is supported. The event carries the provider transition in `e.transition`, with the source footprint in `e.location`. A matching committed transition suppresses only previously processed departure candidates. Other movement notifications retain their committed semantics. Shutdown and provider cancellation invalidate queued decisions.

## Host additions in 0.1.6

The existing v1 API accepts an attack with phase `before` and empty outcome for Always. Registration also normalizes `outcome="always"` on attack/before or attack/preliminary to that gate. Empty preliminary outcomes retain their original timing. The UI writes the canonical form.

```lua
PF1TR.api.register({
    id="demo.defend",owner=sheetPath,enabled=true,event="attack",phase="before",
    source="enemy",target="owner_mount",destination="source",auto=false,
    link=selectedCheck,mode="defense"
})
```

Auto Damage seeds the private link context with the attack dice and pre-comparison total. Skill Checks supplies the numeric result via onPF1AttackCheckResolved for the designated record in that context. Only a completed unambiguous link can set the event's minimumAC. The per-roll floor is consumed by native host defence calculation. No geometry, stat or link API change is required. Use a direct non-reversed check. Missing numeric results cannot change AC.

Host-only `PF1TR.api` methods are local to the running session.

- `declinePlayers()` snapshots outstanding player prompts. Pass a player name to restrict the snapshot or use `declinePlayers(nil, promptKey, rowNumber)` for one 1-based row. Returns the number declined, zero for stale identifiers. Replacement prompts have new keys. If ownership changes or the recipient disconnects, remaining rows go to the GM.
- `setAway(name, boolean)` returns true for a nonempty name. `isAway(name)` reports the current setting. This affects future Ask decisions only. An absent owner flagged away is declined before fallback to GM. No player RPC exposes these methods.

## State configuration in 0.1.9

See [State v1](STATE.md) for the producer contract and [UI recipes](STATE-SETUP.md) for expressions and migration. On either peer, after TRM loads, call `TRState.registerProperty(category, property, label, phase)` to add a picker row. Pass nonempty strings, nil property for a category wildcard, and lowercase before or after. The call returns no value, asserts on invalid inputs and replaces the same category / property / phase entry. Register once per supported timing on **both** peers. Registration does not install callbacks. Saved keys remain readable without the provider.

Use `PF1TR.api.register(r)` on the host with event state, phase, category and optional property. The editor saves the same fields. Existing role filters apply to responsible source and affected target. Use `conditions={{kind="powerwords_state",value="BEFORE.T.HP > AFTER.T.HP"}}` for a historical comparison. Set captureOwnerHealth on session definitions requiring separate owner samples at a native setter. The ordinary editor requests them on health history rows. Power Words v2.2 evaluates with the host event and reaction IDs. Unknown values fail closed.

The state-only predicates weaponPath, spellPath, damagePath, properties, attackLabel and mechanism compare c.value to exact producer text. Paths can be relative to the source record. The link value `@attack` accepts the owner's verified repeatable attackRoll or, with Auto Damage 1.6.4, a weaponKey equal to damageRoll on a pf1ad health damage After event. The direct route supplies no attack verdict. Both use PF1AutoDamage.repeatAttack(actor,target,context.autoDamage,key,options,callback) during the live event. Existing @attack definitions automatically accept either origin. No LAST or name lookup is used. See the [Auto Damage API](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md#verified-attack-replay-in-161) for the producer contracts including `PF1TR.api.afterDamageRule(fullPath, normalizedPercent)`. The saved afterrecord and continuation approval are reserved for that migration.

## Alternate targets in 0.1.13

For `destination="otherReach"` the executor must be the owner. A source weapon repeat also requires melee evidence. The host queries Geometry 0.11.0+ v1 `getActor`, `reach(owner,"raw")` for profile limits, `nearby(map,owner,effective+units)` for candidates including the second diagonal and `attackEligibility(owner,id,{type="melee",min=minimum,max=effective,properties={range="M"}})`. Configure the active reach band for the weapon. Geometry owns footprint, minimum reach, grid and cover rules. The host excludes the original affected actor, self, non-enemies, hidden tokens, dying or dead creatures and total cover. An event can wait once for 1.1 seconds on a pending map before repeating eligibility, using the same queue. Unavailable or still pending geometry fails closed. The host requires `geometry.inReach` for the occupied volumes, checks `effective.cover` and uses measure(map,owner,id,"effect") when available. Geometry exposes the active profile, not an automatic weapon-key-to-reach mapping. Ordinary CT targets are independent.

The prompt carries an ordered array of display names in `rows[i].targets`. Only the host retains the corresponding CT paths per prompt and reaction. The additive final argument of `answer(id,key,user,choices,save,gm,targets)` maps reaction IDs to one-based numeric indices or "ct". The latter reads TargetingManager.getFullTargets on the host, discards the affected actor and requires precisely one remaining target in the offered set. A failed selection declines only that row. Neither mode writes native targets. One choice defaults to index 1. Multiple choices require an explicit selection even on an Automatic row. Ask still needs confirmation. Saves persist only booleans. Client replies use the existing owner-only mailbox. GM inspection uses the same frozen indices. A bad index or owner is rejected. Once accepted, the host rechecks the exact actor against fresh eligibility before reservation. Changes skip the row without spending. A verified repeat binds ancestry before dispatch and consumes usage when Auto Damage accepts it. Completion and child events both block the producer.

## Opportunity templates in 0.1.15

Host call `PF1TR.api.opportunity(kind,id,ownerPath[,link])` returns a disabled definition or nil and a reason for unknown kind. Register with the existing register method after enabling. It does not write DB data. All three use source enemy, target all, reach to source, Ask, destination source and costs.aoo=1.

* movement uses movement/leave, costs.once=1 and shared pool Movement AoO. Geometry supplies member-specific movementExposure and guided continuation.
* ranged uses attack/before with the attack condition ranged. It requires a host-resolved roll carrying sRange R. The gate follows dice and precedes comparison. Minion’s registrations query excludes owners with this native gate from its separate ranged offer.
* stand uses mcm_provoke/stand. Minion Commander registers the host event after TRM initialization. Its executor publishes before MCMResolve.stand with source CT path, absent target, map ID and metadata.execution. Other producers can use the same registered phase via api.publish({event="mcm_provoke",phase="stand",source=ctPath,map=mapID,metadata={execution=operationID}},done). Check api.events.mcm_provoke.stand exists first and register no competing catalogue. Await done(event) once, recheck actor and action validity, cancellation and abort before committing. A rejected publication returns nil and reason without callback. Do not republish a Minion action or infer a stand from an effect edit.

## Optional Resource Manager v2 payments in 0.2.0

Trusted host registrations may add resourceUse={uses={{owner=poolOwner,id=resourceId}},operations=conditions} to a reaction definition. The registry resolves TRRecords.ct(owner), validates, reserves one RM ticket, commits a declare or dispatch cost at begin and releases it on refusal or cancellation. Use require operations without uses for conditions. Specify a price only once and leave the reaction's native action unbound. Provider-specific counters remain independent. Native save overrides still flow through ActionSave.applySave. A discarded RM request calls PF1ResourceManager.cancelNativeRequest for manual settlement.

## External Action Links v1

Feature-test the optional global `TRExternal and TRExternal.version==1`. The provider owns execution and persists a conditional marker. Trigger Manager owns the definition under the actor's normal `pf1tr` collection. It never reads provider-private link JSON. The host rechecks the provider and exact registered record before spending usage. A plain native notification or ordinary `PF1TR.api.publish` cannot activate these rows.

### Reference and editor

```lua
local ref = {
    provider="pf1ad", owner="charsheet.id-00001", origin="weaponlist.id-00003",
    stage="hit", linkId="l-842", label="Bite → Hooves"
}
```

Use the PC sheet path or an NPC's live `combattracker.list.<id>` as owner. The host maps the PC to the attacking CT actor. Use a stable exact provider origin (weapon, NPC component, spell action or other action key), independent of the optional display label. Provider names and link IDs are 1–64 ASCII alphanumeric or hyphen characters. Allocate a fresh, permanent link ID per row across **all** of that actor's records and stages. Preserve it on rename and reorder. Never reuse a deleted ID. Keys are scoped by actor and provider. Changing the origin or stage requires a new binding.

| Call | Result and behaviour |
|---|---|
| `TRExternal.register(name, callbacks)` | Boolean. Install or replace this provider on each peer. Required functions are bind, check and dispatch. Register once when both scripts are loaded. |
| `TRExternal.unregister(name)` | Remove callbacks. Existing records remain and fail closed. |
| `TRExternal.open(ref,true)` | GM or owner. Return the editor window or nil, reason. A new draft under pf1trdraft stays out of the registry. Save invokes bind before committing. Cancel/window close discards. A stale draft is replaced on next open. |
| `TRExternal.create(ref)` | Same permissions and defaults, immediate bind without a window. Return trigger ID or nil, reason. |
| `TRExternal.open(ref,false)` | Return existing editor or nil, reason. Never create a replacement on lookup failure. Existing records auto-save, including edits via Reactions. |
| `TRExternal.status(ref)` | Return {id,enabled,active,event,phase,problem} or nil, reason. enabled is the checkbox, active additionally requires compatible definition and successful provider check. This is local configuration status, independent of event eligibility or remaining uses. |
| `TRExternal.enable(ref,on)`, `TRExternal.delete(ref)` | Owner/GM, boolean success. These change only the trigger. |
| `TRExternal.publish(batch,resume)` | Host only. Return opaque event ID or nil, reason. An accepted event invokes resume() once, possibly inline, even when skipped or declined. A rejected call does not invoke resume. Ignore duplicate deliveries without advancing the original caller twice. |

### Provider callbacks

Callbacks are plain functions, without an implicit self. Treat references and native arguments as read-only.

- `bind(ref,id) -> true` or `false,reason` runs synchronously on the saving peer. Persist an exclusive conditional latch plus trigger ID **before** returning true. Verify ownership, source and stored link. If the subsequent trigger write fails, keep the link blocked. Never dispatch from bind.
- `check(ref,id) -> true` or `false,reason` is a pure, repeatable validation. Check the exact actor, origin, row ID, stage, bound ID, conditional mode and route availability. Clients can request status. Only the host authorizes dispatch.
- Optional host `changed(ref,id,kind)` receives saved, modified, enabled, disabled or deleted. DB writes can produce multiple notifications. Re-read authoritative state and handle idempotently. No callback is required on initial scan or during suppression/restoration. Never infer Always from an absent row. After direct deletion show a blocked link until explicit confirmation. Owner deletes the trigger while it still knows the old reference on source/link removal. Copied records with a foreign owner or mismatched path are inert. On reload or rewind reconcile both sides by ID and reject stale tickets.
- Optional host `attack(sourceActor,targetActor,roll) -> nil` or `{origin,action,links,targets?,context?,before?}` identifies an exact host attack at native resolution. Do not execute. Only one provider may claim a roll. The adapter fills owner, provider, stage, phase and native comparison data. Matching links join the existing attack/preliminary queue, sharing ordering, changed-result checks and the native continuation. No extra publish. This gate requires a supported host-side comparison. A result already printed by another peer cannot be paused retroactively.
- Host `dispatch(ref,payload,begin,done)` receives a detached copy of the batch with opaque eventId, current result, parent and ancestors including this trigger. Validate and prepare one child only. Call `begin(childContextId)` synchronously just before irreversible execution. The optional fresh Auto Damage child context ID connects native ancestry. A false return forbids execution. A refusal before begin can return a reason string. After successful begin, call `done()` or `done(nil,errorString)` exactly once when the whole child chain settles, including delayed saves. Duplicate completion returns false. Do not retry partial work. No result override is authorized. GM recovery uses the ordinary pending queue.

### Batch and timing

```lua
local id, why = TRExternal.publish({
    provider="pf1ad", owner="charsheet.id-00001", origin="weaponlist.id-00003",
    stage="damage", phase="final", links={"l-843","l-844"}, action="application-95",
    source="combattracker.list.id-00002", target="combattracker.list.id-00006",
    targets={"combattracker.list.id-00006"}, secret=true,
    before={hp=12,max=20}, after={hp=6,max=20},
    context={DAMAGEAPPLIED=6,HPBEFORE=12,HPAFTER=6}
}, continueSequence)
```

| stage | Event | phase values | Owner's interception point |
|---|---|---|---|
| hit | attack | preliminary | Hit or miss before chat, pinned to hit. For a separate producer's own equivalent gate supply result="hit" or "miss". |
| damage | damage | before, apply, final (default) | Before rolling, before HP application, after actual resolution. The producer must hold its operation. Native notifications alone do not provide these barriers. |
| cast | spell | final | After Cast, once per verified recipient after all required gates, before closing the cast lease. |

Each batch requires provider, owner, origin, stage, phase, links (array of link IDs), action (unique string per swing, application or cast), source and target (actual CT IDs). Send one complete batch per target and phase. Optional targets is the original ordered CT ID array including target. It defaults to that single recipient. No artificial recipient for an untargeted area. Pass area metadata in context or map and location. Preserve secret (defaults true), parent (pending TR event ID), ancestors (set of trigger IDs), result, attack, critical, types (lowercase damage type set), level, dice, modifier, total and defense when known. Use detached data only, no callbacks, cycles or actor objects. Reuse the same action ID across damage timings. IDs for successive applications must differ even inside one full attack. Keep the provider's own durable replay/rewind guards. TR uses the engine's bounded recent-key ring and pending batch protection, not a permanent transaction ledger.

The standard Power Words State condition uses the existing state.history/read interface during the batch. before and after are recipient property maps. Optional actors is keyed by CT path with before/after maps at final. context uses the existing case-sensitive ACTION keys. Early phases withhold after, actors and applied outcomes. ACTION.TOTAL and ACTION.MODIFIER require a known roll. ACTION.VALUE and committed application keys require final. Missing facts fail closed. For example `[ACTION.DAMAGEAPPLIED] * 100 >= [BEFORE.T.HPMAX] * 30` compares actual damage to 30% of maximum HP. Use ordinary Power Words Condition for live values. No synthetic State Change is emitted.
