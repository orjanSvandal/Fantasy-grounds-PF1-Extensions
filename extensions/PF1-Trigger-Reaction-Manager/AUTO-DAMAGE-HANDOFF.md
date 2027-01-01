# Auto Damage task — Conditional Action Links for weapons and spells

Work from the latest main in Fantasy-grounds-PF1-Extensions. Implement the Auto Damage side of TRExternal v1, shipped in PF1 Trigger & Reaction Manager 0.3.0. Read AGENTS.md, the External Action Links v1 section of the Trigger Manager API.md, src/scripts/external.lua and tests/external.lua and pause.lua. Recheck the current Auto Damage code. Follow existing conventions. Do not modify Trigger Manager, Power Words or other production extensions. Deliver tested code, version and changelog, API and setup docs, package, and a normal commit and push to main after synchronization. Never force push. Distinguish simulated checks from actual Fantasy Grounds Unity tests.

## UI and ownership

Add the same Always/Conditional button for every individual On Hit, After Damage and After Cast row in the existing Action Links editor. Fit native UI scaling, show the current mode when collapsed and on reopen. Auto Damage owns the link and its execution. Trigger Manager owns the trigger, conditions, ordering, prompts and usage. No new condition editor, percentage parser, independent action queue or hard dependency.

Start with src/campaign/edit_action_links.lua and src/scripts/links.lua. PF1AutoDamageLinks.get reads source-local JSON and legacy rows. The Auto Damage editor uses detached drafts. Persist an immutable row ID in both hit and after lists. Preserve IDs across save, reorder, rename and reopening. Use a fresh ID on copies across links, weapons, NPCs, actors and spell/actions. Never use the row index, display label, destination value or a transient roll ID for link identity. Detect duplicated or stale IDs and block ambiguous rows. Preserve unconfigured legacy Always behaviour and existing loop checks.

Use one reference shape for all stages.

```lua
local X = TRExternal
local ref = {
    provider="pf1ad", owner="charsheet.id-00001",
    origin="weaponlist.id-00003", stage="hit",
    linkId="l-842", label="Bite → Hooves"
}
```

owner is the source PC sheet DB path or live NPC combattracker.list.<id>. origin is an exact stable provider key for the originating weapon, NPC attack component or spell action. Include component identity if one NPC record owns several attacks. Use identical keys in the editor, host resolver, lifecycle and receipts. linkId must be unique across the entire actor and all stages, 1–64 alphanumeric or hyphen characters. The optional label is for display only. Translate AD's hit list on a cast action to stage="cast", ordinary On Hit to "hit", and the after list to "damage". Do not treat After Effect as After Cast.

Feature-test X and X.version==1. Register once on both host and clients after both scripts load. Keep Always independent when unavailable. The following signatures are literal. Call as plain functions.

- X.open(ref,true) returns editor window or nil,reason. Clicking Always opens this new draft. It binds only on Save. Do not latch a cancelled draft. Since AD's editor uses detached rows, require Save before configuring an unsaved/dirty link or explicitly coordinate a validated save. Never commit unrelated draft edits implicitly. Refresh the detached row after binding so a later save cannot erase the latch.
- X.open(ref,false) reopens an existing Conditional row, returning window or nil,reason. Existing edits are live. X.create(ref) immediately binds defaults and returns triggerId or nil,reason. Do not use create before opening a new draft.
- X.status(ref) returns {id,enabled,active,event,phase,problem} or nil,reason. Active includes the provider check, not remaining usage. X.enable(ref,boolean) and X.delete(ref) return booleans. Preserve intentional trigger disable across AD toggles. Enforce AD's disabled flag independently in check. Remove the trigger by the old reference on permanent link/action deletion. Reconcile on campaign load, ownership changes and rewind without executing actions. Disable copied bindings until explicitly rebound.
- Persist conditional mode and exact trigger ID separately from trigger existence. Do not derive mode from status. If a trigger is disabled, missing, invalid, deleted directly in Reactions or its provider is absent, block that link. Show a repair action or disabled state. A separate explicit user confirmation is required to clear the conditional latch and return to Always. Never use a missing reference as permission. Deactivate stale receipts on restoration. A failure after bind must remain safe.

## Provider contract

```lua
local ok = TRExternal.register("pf1ad", {
    bind=bind, check=check, changed=changed, attack=attack, dispatch=dispatch
})
-- TRExternal.unregister("pf1ad") on provider shutdown
```

Implement the callbacks below. Use read-only input references. Do not trust client metadata or dispatch requests. Retain host-private execution tickets keyed by action and target, not inside a trigger or snapshot.

1. bind(ref,triggerId) runs synchronously on the saving peer before trigger creation. Validate authority, saved row and exact origin, then persist the exclusive conditional marker and triggerId. Return true only after success, otherwise false,reason. Trigger Manager writes its record next. Recheck bindings on the host.
2. check(ref,triggerId) returns true only for the exact live, enabled, conditional row bound to that ID on that source and stage. Otherwise return false,reason. Pure and repeatable. Used for display and host revalidation. Never call X.status inside check.
3. changed(ref,triggerId,kind) runs on the host. Handle saved, modified, enabled, disabled and deleted idempotently. Refresh clients using ordinary ownership-aware DB synchronization. No dispatch or auto-enable from notifications. Handle repeated field edits, absent notifications during restore and deletion with stale references.
4. attack(sourceActor,targetActor,roll) runs on the host before native comparison when linked hit rows are ready. Return nil unless AD can verify this exact normal attack and its source record. Otherwise return {origin=key,action=swingId,links=hitIds,targets=ctIds,context=facts,before=targetSnapshot}. Only origin, action and links are mandatory. No execution, no second publish. TR supplies owner, source, target, stage="hit", phase="preliminary", attack type, critical status and result. The existing Attack / Hit or miss before chat queue requires hit and rechecks changes from higher-priority reactions. A crit threat is not confirmation. Do not process confirmations or concealment as additional swings. Do not claim client-side results can be held after publication. If host comparison cannot be reached, provide an authoritative pre-chat handoff or report unsupported execution and block that conditional route.
5. dispatch(ref,payload,begin,done) is host only. Revalidate the exact saved row, trigger, execution ticket, actor, recipient, action, epoch, dependencies, visibility, route and chain guards. Use the existing single-row executor, including native targeting and original chain metadata. Never redispatch the whole parent list. Prepare a fresh child context. Call begin(childContextId) synchronously once just before committing execution. Use the child context ID for native ancestry. If it returns false, do nothing. For pre-start rejection return a diagnostic string without calling begin. On success, retain leases until nested actions, damage, saves and child links settle. Then call done() or done(nil,errorString) exactly once. No retry after partial execution. The payload is a detached batch plus eventId, current result, parent and ancestors including this trigger. For nested publications use parent=payload.eventId while live and propagate ancestors. Preserve existing AD chain guards and avoid double charging. A conditional row must never also run through the unconditional route. If AD's global Ask mode applies to other rows, avoid a second consent prompt for this row.

## Producer barriers

For damage and casts call X.publish(batch,resume) on the host. Send one complete batch for each target at each applicable phase. Return value is eventId or nil,reason. The callback resume() may fire inline. Hold the originating continuation and lease before calling publish. Resume exactly once from the callback after all blocking reactions. A rejected call has no callback. Skip invalid conditional work safely and release the responsible lease. An already-delivered duplicate must not advance the owning sequence again. Use AD's existing per-target, per-application and rewind replay protection beyond TR's bounded recent-ID cache.

```lua
local batch = {
    provider="pf1ad", owner=ownerPath, origin=originKey,
    stage="damage", phase="final", links=conditionalIds,
    action=applicationId, source=sourceCT, target=recipientCT,
    targets=allOriginalTargetCTs, secret=hiddenOrTower,
    parent=liveParentEventId, ancestors=ancestorSet,
    context={DAMAGEAPPLIED=actual,HPBEFORE=hpBefore,HPAFTER=hpAfter},
    before=beforeSnapshot, after=afterSnapshot
}
local eventId, reason = X.publish(batch, resume)
```

Required fields are provider, owner, origin, stage, phase, links (array of string link IDs), action (stable string for this occurrence), source and target (CT paths). Always supply original targets for multi-target and area actions, including the current recipient. Preserve a single cast ID for all targets. Use distinct IDs per full attack swing and damage application. Keep the same damage ID across timings. Optional fields include secret (defaults true), parent, ancestors (set of TR trigger IDs), dice, total, modifier, defense, attack, critical, types (lowercase damage type set), result, level, map, location, before, after, actors and context. Supply plain detached data only. Preserve data not representable as scalar facts on the AD ticket. No actors, DB nodes or functions inside payloads.

- Damage stages use stage="damage". phase="before" is Before rolling, with verified recipients before dice. phase="apply" is Before applying to HP. phase="final" is After resolution, the default. Respect selected timing even for links independent of HP changes. Use AD's own barriers, not a late native notification. Review manager_auto_damage.lua and manager_auto_damage_after.lua perform, finish, committed and publishApplication. Before phases must actually wait. Preserve managed health transactions and existing State events. Do not confuse rolled or adjusted amounts with committed results. Only final can include actual damage, effective HPBEFORE/HPAFTER and after maps. Supply ordinary hp, max, temp, wounds and nonlethal snapshots where verified. Never fall back to LAST. Example Power Words State condition is [ACTION.DAMAGEAPPLIED] * 100 >= [BEFORE.T.HPMAX] * 30.
- After Cast uses stage="cast", phase="final" (Spell / After resolution). In manager_auto_damage_cast.lua receive, preserve caster, exact gate.path, gate.id, attack, SR, successful-save opt-ins, critical flag and spell targets. Intercept qualifying rows at the existing per-recipient gate before PF1AutoDamage.linkedHit and finishGate release. Keep the chain guard and cast lease through completion. Do not fire at casting start or treat every successful save as qualified. Mixed save policies need per-row filtering. Preserve area location and full recipient list, plus one current target and spell level. Never synthesize a target for an untargeted area. Document unsupported cases.
- Retain existing ordering for Always links, charge rules, stored rolls, target-specific damage effects and full attack progression. Snapshot the routing decision for each occurrence. A change of mode mid-queue must never grant two execution paths. Do not publish the same links through the old percentage migration or unconditional linkedHit/after path.

## Acceptance

Run the existing AD, TR and Power Words suites plus new combined tests using the real adapter. Test all three buttons, Save/Cancel, duplicate names, copying and reordering, stale or disabled rows, missing TR, direct trigger deletion, explicit return to Always, PC/NPC, per-target full attacks and crits, nested actions, recursion, GM decline, actual damage thresholds, all damage phases, area spells with mixed save/SR results, resource costs, campaign reload and rewind. Check no unconditional fall-through, duplicate charge or double resume. Include host/client and UI scaling steps for live testing and report unverified limitations.
