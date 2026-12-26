# State change v1 • Trigger & Reaction Manager 0.1.7

## Integration boundary

Use the public API after tabletop initialization on the host. Clients submit prompt choices through the existing owned mailbox. Never accept a packet as an authoritative snapshot, parent ID or claim of credit. No observer or dependency is required to perform ordinary gameplay.

```lua
local tr = PF1TR and PF1TR.version == 1 and PF1TR.api
local st = tr and tr.state
if not st or st.version ~= 1 then return end
tr.register({
    id="example.health", owner=ownerPath, enabled=true, auto=false,
    event="state", phase="after", category="health", property="hp",
    source="all", target="enemy", destination="target",
    priority=10, costs={round=1}, captureOwnerHealth=true
})
```

Use a stable reaction ID and sheet or NPC CT owner path. Missing property means any changed property in the required category. Omit source restrictions or choose all to allow unknown actors. A once-per-source cost needs a source. Named condition observation requires a property such as Prone. The existing link, conditions, usage, priority, mounted roles and prompt APIs still apply. This example uses manual resolution. The comprehensive editor is deferred.

## Calls and lifetime

All calls use dot syntax. Treat the live event as read-only. The protected history lives separately from that table.

| Host call | Contract |
| --- | --- |
| `st.interested(category, phase [, property])` | Boolean readiness hint before collecting values. Includes wildcard rows. Changes to enablement or remaining uses update the index. A true result does not guarantee eligibility. |
| `st.publish(change [, done])` | Returns a host ID on acceptance, including no-op, suppressed or uninterested cases. Returns nil and a diagnostic for rejected envelopes, unknown live parents or duplicates. Rejection never calls done. An accepted callback runs once, possibly inline, as done(status, eventId). It receives continue or cancel. Do not also advance on return. |
| `st.history(eventId [, reactionId])` | Detached historical table or nil and reason. Includes the envelope, id, changed set, roles and available parent references. Pass r.id from the condition or reaction to bind OWNER and SELF. Without it only source and target roles are bound. |
| `st.read(eventId, reactionId, role, endpoint, property)` | Captured property or nil and reason. Endpoints are before, proposed and after. Roles are SUBJECT, TARGET, SOURCE, OWNER and SELF. A false or zero value is valid. Missing data never falls back to a live read. |
| `st.write(targetCT, category, fn)` | Run one synchronous explicit mutation. Suppress the matching CT/native observation and refresh its baseline. Return the first result, restore the scope on error and rethrow. Publish the explicit After outside this scope. Nest scoped writes for different categories or actors. |
| `st.suppress(fn)` | Synchronous, nestable restoration scope. Maintain observer baselines while suppressing gameplay reactions. Return the first result or rethrow after cleanup. Never hold across dice, timers or player input. |
| `st.suppressed([targetCT, category])` | Boolean for global suppression, Combat Rewind restoration or an exact current write scope. |

For an eligible publication the private snapshot exists during condition checks, prompts, nested jobs, the finished lifecycle notification and the continuation. It expires as the continuation returns. A no-op, suppressed or cold publication has no historical record. Copies already returned belong to the caller. There is no database event archive. The live queue uses the same GM recovery, depth limit, ancestor suppression, explicit reservations and stable sort as other reactions. Custom historical conditions must read the frozen record again on revalidation. Only explicitly chosen live predicates, resource checks, actor availability and similar execution checks can change their answer.

## Envelope

One envelope describes one affected subject and one category at one application. Group simultaneous fields in the same maps. One matching definition is offered at most once per event even if several fields changed. For multiple targets publish per target, with common action or batch metadata. Do not combine unrelated writes by wall-clock time.

* Required nonempty strings are producer, key, category, phase and either target (CT path) or subject (e.g. a shared pool ID). Use a stable producer namespace and a fresh application key. The identity tuple includes producer, phase, category, key and target or subject. Use the same key for proposal and commit. Reuse it for retransmissions only. Pending identities and a ring of the last 2,048 accepted publications prevent duplicates. A producer remains responsible for long-term idempotence.
* Supply before and exactly one of proposed or after. Maps use case-sensitive property names and scalar numbers, strings or booleans. Known unequal endpoints produce changed keys. To attest a real change with missing data include `unknown={hp="previous unavailable"}` and omit the unavailable endpoint property. A missing value alone is insufficient. Represent absence explicitly, e.g. present=false. Only use finite numbers and simple acyclic data, at most 12 levels deep. Do not pass actor objects, DB nodes or callback functions.
* Optional source is the reliably responsible actor. Leave it absent for manual writes or uncertain provenance. The target is the affected actor, even for self-inflicted changes. Historical identities are paths. Supply action, parentAction, parentReaction, originEvent, mechanism, attack, total, modifier, dice, map, location, instance and context only when supported. Action and map IDs are strings. context may carry a structured outcome, damage, weapon, attribution evidence, sequence, swing or roll ID. Secret defaults to true. Keep privileged details on the host.
* parent is exclusively a **live TRM event ID** that must wait for this child. The queue also detects synchronous publications inside the executor. For deferred work carry parent explicitly while valid. Use parentAction or originEvent for historical links after completion. No actor is inferred from a parent. A TRM event ID does not prove an attack caused damage.
* For other actors supply `actors = { [ctPath] = { before={hp=12}, after={hp=9} } }` or proposed instead of after. SUBJECT uses the primary maps. An actor matching target uses those maps as well. The host binds each candidate owner's identity at publication. Additional historical spatial roles can be recorded as endpoint properties or context by their authoritative provider.

## Continuation example for a producer

Before requires done. Offer it only at a genuine uncommitted boundary. A cancel verdict or GM cancellation stops the mutation. After cannot be cancelled. Passing done to After makes it a barrier for the producer's remaining steps. Without done it is an observation. Suppressed or empty events continue inline. A callback exception is reported and never retried. The producer must protect its mutation, stop on a partial failure, and have a safe failure exit.

The following host example expects op.read() to return a fresh scalar map, op.commit() to perform one synchronous write and op.stop(reason) to terminate the sequence safely. The operation owns its continuation. Duplicate callers must not independently invoke this function with a new key.

```lua
local function perform(st, op)
    local function publish(c, nextStep)
        if not st or st.version ~= 1 then return nextStep("continue") end
        local id, why = st.publish(c, nextStep)
        if not id then op.stop(why) end
    end
    local function envelope(phase, old)
        return {producer="sample", key=op.id, category="health", phase=phase,
            target=op.target, source=op.source, action=op.action, parent=op.parent,
            before=old, context=op.context}
    end
    local proposal=envelope("before",op.read())
    proposal.proposed=op.preview()
    publish(proposal,function(status)
        if status=="cancel" then return op.stop("cancelled") end
        -- Revalidate against current game state after any intervening reactions.
        if not op.valid() then return op.stop("stale operation") end
        local actual=envelope("after",op.read())
        local ok,why=pcall(function()
            if st and st.version==1 then st.write(op.target,"health",op.commit)
            else op.commit() end
            actual.after=op.read()
        end)
        if not ok then return op.stop(why) end
        publish(actual,function() op.advance() end)
    end)
end
```

## Current native boundaries

**Health.** The host observes CT hp, wounds, hptemp and nonlethal. The health map has hp (maximum minus wounds), max, wounds, temp, nonlethal and status from ActorHealthManager. No threshold, defeat or consciousness rule is imposed. CoreRPG's ActionHealthD20.applySetHealth writes several fields. The adapter captures around that setter, skips subtargets, and queues readbacks until the outer apply returns. This preserves separate values for a recursive absorbed heal. Optional captureOwnerHealth samples the distinct requested owners at the native setter. A different owner's history is unavailable for a manual edit unless provided separately. Same-actor native source is recorded as context.reportedSource only because a fallback cannot establish responsibility. Damage delivery is not proof of a melee attack.

**Effects.** For a populated CT row the effect map has present, label and raw numeric active (isactive). instance is the CT effect path. Adding and removing change present. Changing active or label on an existing row is a distinct edit. The condition category uses named native EffectManager.hasCondition queries with bIgnoreExpire on watched CT effect edits. Duplicate rows may change effect membership without changing effective condition membership. Global effects, aura refreshes, every conditional predicate dependency, transient incomplete rows and off-CT actors are not comprehensively observed.

**Timing.** These are After observations. The existing damage/apply gate can pause entry to health processing, before mitigation has determined final values. There is no safe asynchronous numerical Before inside the setter. A CT edit has no producer continuation. Host readbacks depend on synchronous tracker linkage. Delayed cross-link updates can appear as independent unattributed edits. Actor creation primes at standard post-add or a one-shot timer. Nonstandard importers should use suppress and re-establish CT records through normal creation hooks. Combat Rewind 1.4.2 exposes synchronous restore, rollback and turn replay. It cannot identify asynchronous events delivered later or discard earlier outstanding prompts. Resolve pending gameplay before rewinding.

## Handover to future integrations

**Power Words.** Register a host condition with tr.registerCondition and events={state=true}. In test(c,r,e) request st.history(e.id,r.id) or st.read(e.id,r.id,"SELF","before","hp"). Use the same identifier for both sides of the comparison. Keep proposed distinct from after. A missing role, unknown sample or expired ID should return nil plus diagnostic, including under negation. Bind live actors separately through the existing PF1StatEffects v1 live interface. A future historical evaluator in Power Words must own syntax, dependency discovery, arithmetic and user thresholds. Request captureOwnerHealth for native owner HP. For other values agree the required projections with the writer. No BEFORE token or historical expression parser is installed here.

**Auto Damage.** Gate each application with the example lifecycle, carry a unique target/swing key and use a verified link to the originating finalized attack. Preserve direct source, roll, weapon and delivery evidence in context. Capture actual before immediately before mutation, then actual after. Do not substitute stored HPBEFORE/HPAFTER for ordinary hp because those fields include temporary HP. getActiveContext identifies a context, not a causal edge. Hold the sequence or link lease until done and advance the next swing exactly once. If native apply is itself deferred, scope write around the actual setter on resumption, never around scheduling. Use explicit reporting only where automatic and explicit observation can be correlated. A post-hoc onResolved listener cannot stop an already dispatched attack. This release does not pause arbitrary Full Attack chains.

**Geometry Manager.** Use movementID, transitionID and member identity for stable keys. Carry actor, map, token, footprint, elevation and exactness from Geometry. Use beforeMovement only on guided executor moves. Return "suspend" and translate done into that hook's resume(true) or resume(false, reason), including inline completion. Use one committed channel, e.g. subscribeMovement at committed, and keep manual drags After only. A notification cannot delay the next step without a producer-owned barrier. For mount changes publish the prior and new authoritative mountedStatus identities with explicit presence booleans, never infer pairs from tokens or retained selected. Keep standard movement AoOs on the existing movement exposure path. Neither spatial calculations nor new Geometry publishers are added here.
