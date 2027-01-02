# Auto Damage action data API

Available in Auto Damage 1.4.0 for Pathfinder 1E and 3.5E after tabletop initialization. The global script package is `PF1AutoDamageData`.

## Read an action

| Function | Return value or effect |
| --- | --- |
| `getActiveContext()` | The context ID during a native resolution, authoritative health callback, or resolved listener. Returns `nil` outside a callback with an active context. |
| `actorId(actor)` | Stable database path for a native actor or ID string. Uses the Combat Tracker entry when available and the creature record otherwise. |
| `getLast(id, actor)` | A copy of this actor's latest resolved record in the context. |
| `getValue(id, actor, field, target)` | A stored or derived value. Use the optional target for a target-specific outcome. It can be omitted when there is a single target. |
| `getDataset(id)` | A copy keyed by actor ID, with `LAST` for each actor that has resolved a visible roll. A participant who has only been targeted can have an empty entry. |
| `onResolved(callback)` | Registers a local listener called as `callback(id, sourceId, targetId)` after a record is written. |
| `offResolved(callback)` | Unregisters the same listener. |

The actor and target arguments accept native actor tables or the IDs from `actorId`. Lookups on expired contexts and unavailable fields return `nil`. A result of `0` is a valid number.

| Field | Meaning |
| --- | --- |
| `TYPE`, `DESCRIPTION` | Native roll type and description with Auto Damage metadata removed. |
| `SOURCE`, `TARGET` | Source actor ID and array of target actor IDs, when present. |
| `DICE` | Resolved dice in native order. Each entry has `type` and `result`, with `value` for an adjusted die value and `dropped` when the engine supplies those details. |
| `TOTAL` | Final native roll total when available. |
| `RESULT` | A known native or resolved outcome, such as `hit`, `miss`, `critical hit`, `success`, or `half_success`. For a roll with multiple targets, the top-level field is present when the outcome is common to all targets. |
| `OUTCOMES[targetId]` | The target's `RESULT` and any applicable damage fields. |
| `DAMAGEAPPLIED` | Damage that the host applied to a target through the ruleset. It may include damage absorbed by temporary HP or added to nonlethal damage. |
| `HPBEFORE`, `HPAFTER` | Effective HP immediately around application, including temporary HP. Nonlethal damage is tracked separately by the ruleset and may leave effective HP unchanged. |
| `NATURAL` | Derived sum of the kept natural die faces, with negative dice subtracted. |
| `MODIFIER` | Derived difference between `TOTAL` and `NATURAL`. This is the effective adjustment. Both inputs must be known. |

Since 1.4.1, a native `cast` announcement with no resolved dice, no meaningful numerical total, and no resolved outcome does not replace `LAST` or notify resolved-record listeners. The actual attack/check/save and native cast processing are unchanged. A genuine zero-valued check is still valid.

The source actor owns its `LAST` record. Targeting an actor adds that actor to the context and records any outcome on the source's roll. It does not replace the target's own roll. A source-less damage application can be read on the recipient's entry with `SOURCE` absent. Native confirmation rolls can publish their own result, followed by the opening attack with its final verdict. A damage roll can publish its dice before the host supplies the application outcome. Consumers should select the phase and fields they need.

## Keep a context for a reaction

| Function | Return value or effect |
| --- | --- |
| `retain(id)` | Returns an opaque lease or `nil` if the context has expired. |
| `associate(lease, source, rolls, targets)` | Associates a new native roll table or a list of rolls with that lease's context. Can also register participants by passing `nil` for rolls. The caller starts the roll using the normal native action API. |
| `release(lease)` | Releases that lease only. Returns `false` if the lease has already ended. |
| `cancel(id)` | Clears the local data and leases for an abandoned context. Native dice and windows are controlled by their respective action managers. |

A reaction extension can call `retain` from its resolved listener and keep the lease while it shows a prompt. When the player accepts, associate the reaction with the lease before dispatching it. The new roll takes its own hold when Fantasy Grounds queues it. On decline or window close, release the retained lease.

```lua
local data = PF1AutoDamageData

-- Capture this in your resolved listener before showing the reaction prompt.
local contextId = data.getActiveContext()
local lease = data.retain(contextId)
local attack = data.getLast(contextId, attacker)

-- Call this when the reactor accepts and the native reaction roll is ready.
local function startReaction(reactor, roll)
    if not lease then return end
    if data.associate(lease, reactor, roll, { attacker }) then
        local ok, issue = pcall(ActionsManager.actionDirect, reactor, roll.sType, { roll }, { { attacker } })
        data.release(lease)
        lease = nil
        if not ok then error(issue, 0) end
    else
        lease = nil
    end
end

-- When the prompt is declined, call data.release(lease) and clear lease.
```

Keep a returned copy if you need a specific result after the same actor rolls again. The context has one `LAST` per actor. Extensions should register their listeners and call the API without replacing Auto Damage's roll hooks.

## Lifetime and multiplayer

The context is kept in memory until the native work, recursively linked actions, pending decisions, and external leases have ended. Each attack handled by the Auto Damage Full Attack queue has its own context. Different sequences can overlap, including multiple sequences by the same actor. Closing Fantasy Grounds clears the temporary data.

The host and rolling client use a common ID where native messages carry the action between them. Each runtime exposes the rolls and resolution details it receives. The host records authoritative HP and damage adjustments. Completion acknowledgments carry identifiers only. A player API does not expose hidden or tower roll values. A native save or damage packet may supply an outcome and total without the individual dice. Event-only health callbacks may lack the pre-hit snapshot. Actorless rolls have no actor entry unless the engine later associates them with an actor, such as damage applied to a recipient.

The API relies on the native resolution and application callbacks. If another extension bypasses those callbacks, it can associate its actions explicitly. If the dice engine drops a pending roll without a cancellation callback, a caller can clear the abandoned data with `cancel(id)` or `/pf1adcontextcancel <id>`. Auto Damage's own confirmation and Full Attack cancellation paths handle cleanup directly.

Use `/pf1adcontextdebug on` and `/pf1adcontextdebug off` to control local console logging. It shows context creation, stored values for visible rolls, holds, releases, and cleanup. Private values are omitted from the log. The Lua fixtures exercise host and player callback paths for both rulesets. Live tabletop behavior needs verification in Fantasy Grounds Unity.

## External links in 1.5.0

After tabletop initialization, feature-test both functions below. Existing roll selectors and callbacks keep their previous meaning.

* `PF1AutoDamageRecords.listActions(actor)` returns an array of the editor's weapon attack, weapon damage, spell damage and Cast choices. Each has a display `label` and actor-relative `value`. Enumeration is local and requires access to the actor's sheet. The picker omits the editor's None entry. An empty list means no readable actions.
* `PF1AutoDamage.executeLink(source, target, value, options, callback)` runs on the host with Auto Damage enabled. Use native actors and one of the returned values. A nil target requests an untargeted Cast or attack. Damage requires a CT target. The caller authorises actor access. The provider re-resolves the relative action, checks for loops, and uses its existing dispatcher, chains and confirmation settings.

All options are optional. `secret` marks the linked roll private. `seed={actor=actorOrCTPath,kind="attack",total=24,dice=roll.aDice}` seeds that participant's LAST in a new, isolated context. Use the actor's Auto Damage identity, normally the CT path. This snapshot produces no synthetic resolution event. `begin(id)` must return true to allow dispatch. It runs after building the initiating roll or preparing the Cast, before submitting it. Returning false vetoes launch.

The function returns a context ID after dispatch or nil and a reason on preflight failure. In the latter case no callback is due. The optional `callback(verdict,id,problem)` may run synchronously, including before the function returns. It runs when the last tracked lease closes, after outstanding throws, link decisions and acknowledged applications. Explicit context cancellation reports a problem. Completion only covers work that participates in the Auto Damage context. Missing native receipts may require GM recovery.

Set `options.producer` to the full DB path of one weapon attack or Skill Checks Attack Check record. Only a uniquely observed verdict at that path can return hit or miss. Missing, indeterminate or ambiguous results give no verdict. Ordinary Cast announcements, damage, arbitrary later rolls and other records cannot supply it. A verdict says nothing about the success of other links. A launch failure after begin must be reviewed before retry. Consumers should ignore late completions after abandoning work.

## Native NPC components in 1.5.1

After tabletop initialization, use these on the host. Keep returned tables local to the current action.

* `PF1AutoDamageRecords.npcChoices(actor, line)` expands one native CT string into ordered alternatives with label and steps. Each step contains the parser's attack, paired damage and label with counts and iteratives expanded. Reparse after edits.
* `PF1AutoDamage.npcReady()` checks host dispatch, damage tracking, mode and Full Attack queue availability. `awaitingChoice()` reports host confirmation or retarget decisions across contexts.
* Optional since 1.8.7, set `step.offense = {powerAttack = result.mechanics.powerAttack}` or `{deadlyAim = result.mechanics.deadlyAim}` from the **current** host-side `PF1AutoDamageMechanics.evaluate` result. Supply one applicable item with `active` (boolean), `attack` and `damage` (signed numbers). Use the aggregate before critical expansion, including any represented effect. The caller still applies just the numerical deltas from `result.attack.modifier` and `result.damage.modifier`. Leave the supplied step unchanged until completion. Evaluate each iterative or Haste step separately. Missing or inactive metadata produces no annotation. Replays without a new evaluation omit the original chat metadata.
* `PF1AutoDamage.annotateNPC(roll, offense)` is optional for integrations constructing their own local native roll, including Minion’s host-side `grapple` rolls. Pass the same item map before dispatch. Updates `roll.sDesc` once per feat and carries a private display hint for represented native effects. Attack and damage support PA or DA, maneuvers support PA only. Returns no value, retains no state and sends no message. The native roll controls visibility. `executeNPCStep` and `runRoutine` already handle this for supplied NPC steps.
* `PF1AutoDamage.executeNPCStep(source, target, step, full, callback)` takes native CT actors, one returned step and a boolean for the FULL tag. The caller validates legality and orders components. Returns nil and reason on rejection, otherwise a context ID. Callback(id, problem) runs once at context cleanup, possibly inline. A problem requires manual review. Native actions already dispatched cannot be recalled. Missing receipts can leave a context pending. Observe independent reaction queues separately.

## State Change in 1.6.0

Use Auto Damage 1.9.0 and Trigger & Reaction Manager (TRM) 0.1.16 together on the host. Power Words 2.3.0 is optional. TRM 0.1.7 has State v1 but lacks the observer handoff, deferred final notification and discarded-roll callback. Upgrade both packages for the blocking After path. TRM now includes a State picker and saves conditions on the actor.

### Producer timing and lifetime

* The host checks `PF1TR.version == 1`, `PF1TR.api.state.version == 1`, `state.interested(category, phase [, property])` and `state.suppressed(targetCT, "health")`. No polling, additional tracker scan or historical store is involved. Power Words need not be installed. Auto Damage Off disables automated links. Native health observation can still run.
* The existing TRM damage or healing **apply** gate runs first. At entry to the wrapped `ActionHealthD20.apply(source, target, roll)`, a health **before** proposal describes the incoming total against current health. This is before targeted effects, damage reduction, resistance, multipliers, nonlethal overflow and other native adjustments. It includes basic temporary HP absorption, identifiable nonlethal amounts, ordinary healing or a temporary HP grant as applicable. It cannot predict status. Unsupported types, missing readings, subtargets and legacy text callbacks have no numeric proposal. A property that only changes during mitigation may have After alone.
* `state.publish(change, done)` returns a host event ID or nil and a reason. Only `done(status, eventId)` advances an accepted event, inline or later. A Before cancel skips that application. Continuing revalidates actors, reads current health and invokes the original native resolver once with the original roll. No proposed field is written. A native error stops the affected sequence without retrying the write.
* At `ActionHealthD20.applySetHealth(target, roll, data)` TRM already groups simultaneous CT writes, updates its baseline and captures distinct requested owners. `PF1AutoDamageAfter.applying(roll)` identifies a resumed call. `PF1AutoDamageAfter.captureState(change, roll, data)` accepts the existing observation for the active roll and CT target. True transfers sole publication to Auto Damage. This uses TRM's setter correlation, including its checks for `state.write(targetCT, category, fn)`, `state.suppress(fn)` and Combat Rewind 1.4.2 restoration. Do not also publish from the DB callback or wrap a prompt in a suppression scope.
* TRM calls `captureState(change)` for synchronous CT effect and named condition edits. Matching target edits during the native application use the same action barrier. These are After only. Auto Damage does not directly own effect application by another extension. Unclaimed edits, unrelated actors and later asynchronous changes stay with TRM. Legacy private handlers, off-tracker actors, delayed PC cross-links and subtargets cannot guarantee a correlated blocking observation.
* The **after** barrier runs on actual setter values after native processing. A recursive conversion heal has its own endpoints. Only a real difference matching a ready definition opens history. Zero damage with no change does not generate a fabricated transition. TRM's own duplicate receipt is keyed by producer, phase, category, application key and subject. Auto Damage also bounds recent linked delivery IDs, independently per target. Restoration does not rewind existing prompts. Resolve pending actions before rewind.
* The existing Full Attack queue waits for the swing context to close, including participating links, native receipts and reaction leases. It rechecks live availability and existing dying/dead statuses before the next attack. Continue, retarget and cancel still belong to Auto Damage. The player queue receives only the ordinary completion and sequence receipts, never private history. Independent notification-only phases, external manual rolls and already dispatched multi-target callbacks are not pausable. Geometry legality remains with the originating executor.
* TRM calls `PF1AutoDamage.executeLink(source, target, value, options, callback)` with optional host-only `options.parent` (live TRM ID) and `options.opportunity` (native AoO cost). Each execution uses its own seeded context. `PF1AutoDamageData.bindReaction(lease, eventId)` binds a blocking event for cancellation, clears it on nil and returns false for an expired lease. `PF1AutoDamage.discardRoll(source, target, roll, targetId)` releases work skipped by the host gate after actor removal. A deferred native apply may return a table with `pf1adOnApplied(fn)` so TRM can delay its final notification. Consumers should use their existing completion callback. Combat Minion 0.4.1 still calls `executeNPCStep` and observes the TRM queue independently.

### Event and action values

Use `local tr = PF1TR.api` on the host. The live event has `event="state"`, `id`, `phase`, `category`, `source` when known, `target`, `targets`, `action`, optional `attack`, `total`, `dice` and live `parent`. Read the full detached envelope with `tr.state.history(e.id, r.id)` during eligibility, prompt revalidation, execution or continuation. It expires as the continuation returns. A subsequent heal cannot change it. `tr.state.read(e.id, r.id, role, endpoint, property)` returns the captured value or nil and a reason. Zero and false are valid.

| Envelope field | Meaning |
| --- | --- |
| `producer`, `key`, `mechanism` | `pf1ad`, unique per application with the same health key for both phases, native operation such as damage or heal. Each effect or condition edit has a separate key. |
| `before`, `proposed` or `after`, `changed` | Health maps use `hp` (ordinary max minus wounds), `max`, `wounds`, `temp`, `nonlethal` and observed native `status`. Use the status label or an observed named condition for consciousness. No derived conscious, killed or defeated boolean is asserted. |
| `instance`, effect and condition maps | CT effect path when available, `present`, `active`, `label` for effects, named booleans such as `Prone` for watched conditions. |
| `source`, `target`, `roles`, `actors` | Source actor when supported, affected CT actor, candidate roles and additional projections. SUBJECT reads the primary map. TARGET/T, SOURCE/S, OWNER and SELF read it when identical to the subject. Other actors need a projection. `captureOwnerHealth=true` requests distinct owner health at the native setter for After. Before generally has only target health. |
| `action`, `parentAction`, `parent`, `parentReaction` | Verified attack action or native application identity, Full Attack sequence or enclosing action when known, live TRM event and reaction definition when nested. A parent alone establishes no attack credit. |
| `attack`, `total`, `modifier`, `dice` | Linked attack or identified direct weapon mode from native M/R, incoming health roll total and modifier, available resolved dice. The attack total and dice are separate. |

The frozen `context` can contain the following fields. Missing evidence stays absent.

* `autoDamage` is the transient context ID. `damageRoll` is the exact native roll key. `damagePath` is the linked or host-built damage record. `reportedSource` preserves ambiguous native reports such as a self fallback.
* A finalized hit linked to this target and damage key can provide `attackRoll`, `attackType`, `attackLabel`, `attackTotal`, `attackDice`, `defense`, `attackResult`, `critical`, `opportunity`, `MELEE`, `RANGED`, `weaponPath`, `properties`, `spellPath`, `sequence` and `swing`. NPC natural attacks use the native label and unique roll ID. A label does not prove a manufactured or natural weapon classification. Independent manual damage and client-only attacks without a host-verified ticket supply no originating attack claim. No LAST or same-actor search supplies missing evidence.
* `ROLLED` is the incoming damage total. `RESOLVED` sums available native post-mitigation `tResults` components before temporary HP. `components[type]` gives `total`, `base`, `resisted` and `vulnerable` where reported. Native `adjusted`, `nonlethal`, `absorbed`, `weapon` and `spell` retain TRM semantics. Native absorption can convert damage into healing.
* `DAMAGEAPPLIED` sums positive wound gain, temporary HP loss and nonlethal gain at this damage setter. `HPREDUCTION`, `TEMPABSORBED` and `NONLETHALAPPLIED` separate them. `HEALING` is wound reduction on a healing operation. `HPBEFORE` and `HPAFTER` are effective HP including temporary HP. The committed outcome is also available through `PF1AutoDamageData.getValue(id, actor, field, target)` while it is LAST. `ROLLID` identifies a published roll. Keep a copy or use the event for later checks. A client, a cold observation or an event-only application can lack these additional fields.

### Trigger Manager handover

Use `PF1StatEffects.STATE_API_VERSION == 1` and `evaluateCondition(text, liveActors, e.id, r.id)` or `evaluateNumber(text, liveActors, e.id, r.id)` on that package. Pass live native actors or paths for OWNER, SELF, SOURCE and TARGET, or nil for history-only expressions. Power Words registers `powerwords_state`. Use one comparison per required row and treat nil as unavailable even under negation. BEFORE, PROPOSED and AFTER take the roles above with HP, HPMAX, TEMPHP, HPEFFECTIVE, WOUNDS, NONLETHAL, PRESENT or ACTIVE. Use `[AFTER.T.STATUS:Dying]`, `[AFTER.T.CONDITION:Prone]` or `[AFTER.T.LABEL:Prone]` for comparisons to labels or conditions. `ACTION.TOTAL` and `ACTION.MODIFIER` work in either phase. Only After exposes `ACTION.DAMAGEAPPLIED`, `ACTION.HPBEFORE`, `ACTION.HPAFTER` and `[ACTION.VALUE:key]` for exact numeric or boolean context keys. Strings and nested component maps require a TRM predicate.

A generic Cleaving Finish example uses a verified melee hit that takes ordinary HP from nonnegative to negative. Replace the threshold, ownership filter, link, targeting and costs with the campaign's choices. Resolve the selected relative value using `PF1AutoDamageRecords.listActions(actor)`. Manual destination uses the executor's current targets at launch. Select the new legal target before confirming.

```lua
local tr = PF1TR.api
tr.register({
    id="example.crossing", owner=ownerPath, enabled=true, auto=false,
    event="state", phase="after", category="health", property="hp",
    source="self", target="enemy", destination="manual", link=attackValue,
    conditions={
        {kind="powerwords_state", value="[ACTION.VALUE:MELEE] = 1"},
        {kind="powerwords_state", value="BEFORE.T.HP >= 0"},
        {kind="powerwords_state", value="AFTER.T.HP < 0"}
    }
})
```

### Verified attack replay in 1.6.1

On either peer check `PF1AutoDamage.supportsState()` for the installed d20 health hooks. On the host call `PF1AutoDamage.repeatAttack(source, target, context, key, options, callback)` using native actors and a verified open event's `h.context.autoDamage` and `h.context.attackRoll` when `h.context.repeatable` is true. The reference is private to that action context and owner. Missing, expired or mismatched references return nil and a reason. An accepted call returns the new link ID. Use the executeLink options and callback(result, id, problem) contract including begin, parent, seed and secret. The weapon branch resolves the current relative record through executeLink. A parsed NPC component uses a new single-target ticket and returns no verdict. No lookup by name, new Full Attack or automatic transfer to a new target occurs. The caller validates target and reach. Client-only evidence is insufficient.

#### Native dispatch in 1.6.3

Cleaving Finish starts a single attack at the first bonus for the verified weapon or component, including after a later iterative swing. The host rebuilds the PC action from the current record. The shared ruleset exposes the weapon metadata separately from its sheet control's bonus calculation. The adapter applies BAB, the selected ability, size, miscellaneous and temporary bonuses, weapon bonus, per-slot adjustment and iterative penalty. Ordinary linked weapon attacks use the same builder. For NPCs the host keeps the parsed first bonus, attack metadata and matching damage together. Edits to an NPC line after the triggering roll take effect on the next ordinary attack.

Native `ActionAttack.getRoll` and explicit-target `ActionsManager.actionDirect` generate new dice, apply current modifiers and run the normal comparison, confirmation, concealment and damage links. Geometry options govern automatic modifiers. The repeat protects the CT list from native remove-on-miss. It has a separate roll key, seed and completion barrier. A refused or missing native throw returns nil and a reason without completion, even if `begin` already authorized dispatch. Keep reservations until dispatch returns. A miss or declined damage link after launch still counts as an attack. No automatic retry occurs.

### Direct weapon damage in 1.6.4

On the host, read `local h = PF1TR.api.state.history(e.id, r.id)` for the authorized State event and reaction. Check for missing history. For a new repeat-originating-weapon option, keep the existing After, owner, executor, target, reach and resource checks. Require a PF1AD health damage event (`h.producer == "pf1ad"`, `h.category == "health"`, `h.mechanism == "damage"`) and resolve the responsible actor from `h.source`. The affected actor is `h.target`. Both are CT path strings. Pass the selected new target separately.

* `h.action` identifies the action, `h.key` the health application. In `x = h.context`, `x.autoDamage` identifies the live context and `x.damageRoll` the originating roll. These IDs are strings. Multiple targets can share a roll and have distinct applications.
* `x.attackType` and `h.attack` are strings (`melee` or `ranged`). `x.MELEE` and `x.RANGED` are booleans. Power Words 2.2.1 reads ACTION.VALUE only in After events, with true as 1 and false as 0. Before consumers can inspect the State context directly. Use `[ACTION.VALUE:MELEE] = 1`. Missing means unknown. The native damage mode takes precedence over a sheet default.
* A direct PC roll carries the full weapon record in `x.weaponPath` and `x.damagePath` (path strings), plus `x.properties` (string). `x.attackLabel` is display text. A direct NPC roll uses the exact same-index attack and damage pair from the parsed line. The host retains that component privately. Never select by label, LAST or Stored Roll.
* For direct damage, `x.weaponKey` is an optional opaque string tied to the damage roll. It grants no hit evidence. Direct damage omits `attackRoll`, `attackTotal`, `attackDice`, `attackResult`, `critical` and `repeatable`. Keep verified-only actions gated on the linked attack fields. TRM 0.1.16 accepts this key on its originating-attack route.

```lua
local x = h.context
local key = x and ((x.repeatable and x.attackRoll) or x.weaponKey)
if not key then return nil, "No originating weapon" end
return PF1AutoDamage.repeatAttack(source, target, x.autoDamage, key, options, callback)
```

Use the dispatch contract above. Retain the event through completion. Each nested reaction has its own event and the new attack gets a child ticket. A key expires with its context. Missing or mismatched owners, ambiguous text, client-only origins, spells and generic damage provide no direct replay. If the PC builder cannot reproduce the recorded mode, dispatch fails. Skip unavailable actions without guessing another weapon or counting a hit.

Live verification pending in PFRPG and 3.5E Unity. Check double-click and drag from PC melee and ranged entries and individual NPC components, alternate modes, client-originated damage, nested reactions and Full Attack resume. After TRM adds the new choice, check a fresh attack against a new eligible target and cancellation.

### Migrating After Damage

Only saved links use the numeric compatibility setting. Read `pf1ad_after_damage`, `pf1ad_after_percent` (floor and clamp to 0–100) and any `pf1ad_roll_after` rows on each weapon or spell damage action. The legacy Headshot picker suggests 50. Legacy save-only values are not executable links and need review. Existing links require positive applied damage even at 0%. For a positive P require positive pre-hit effective HP and an inclusive threshold. At 50 use all three rows below. At zero use just the first.

```text
ACTION.DAMAGEAPPLIED > 0
ACTION.HPBEFORE > 0
ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50
```

Effective HP is maximum minus nonnegative wounds plus nonnegative temporary HP. Four applied against five ordinary and three temporary HP meets 50%. `ACTION.DAMAGEAPPLIED / BEFORE.T.HPMAX * 100`, `ACTION.DAMAGEAPPLIED / BEFORE.T.HP * 100` and `BEFORE.T.HP - AFTER.T.HP` measure different things. Guard zero or negative denominators. Never substitute rolled or resolved damage for applied damage.

When `PF1AutoDamageAfter.stateRoutes` is true, TRM scans executable legacy links once per owner at load. At application entry Auto Damage also calls `PF1TR.api.afterDamageRule(fullPath, normalizedPercent)` on the host for an eligible route. Nil retains legacy processing. A returned saved reaction ID binds this application to that rule. The original node keeps its rollback value and a `pf1ad_after_rule` child-name marker written after validation. The marker prevents a second conversion. The rule's `afterrecord` stores the source-relative path. Only an exact matching committed health event with `context.afterRule` and `context.afterPath` can offer it. No property filter is used, so temporary and nonlethal changes count.

The third argument of the State continuation carries the approved ID or nil. Only a matching ID on the original observation permits queueFollowUp after all blocking work. This also works for nested observations drained by an outer setter. A decline, deleted row, unavailable comparison or failed dispatch cannot trigger a second fallback. Auto Damage retains the original link or Roll & Link, visibility, target, guard and chain lease. Standalone, older and private unobservable routes retain the old calculation. The old editor no longer writes a default percentage over a saved one. Keep both original and converted data when backing up. Edits to expressions have no equivalent reverse translation.

## Shared combat mechanics v1

Auto Damage 1.9.0 exports `PF1AutoDamageMechanics.version == 1`. Test for the package and version before use. There is no dependency on Minion. The PC adapter and external callers use the same functions. The provider does not read NPC attack lines, select hands, construct NPC routines or predict tactical outcomes.

| Call | Result |
| --- | --- |
| `snapshot(source, target, opt)` | Detached effect facts for native actor tables. Target may be nil for self effects. Returns nil and `missing_effect_queries` without a source or the native query adapter. |
| `evaluate(input)` | One attack, one target and optionally one prospective damage row. Returns a result or nil and `unsupported_ruleset` / `missing_attack_mode`. |
| `evaluateRoutine(input)` | Active Haste information and a list of routine grants. Requires `ruleset="PFRPG"`. |
| `abilityAdjustment(bonus, original, mult, cap)` | Numeric difference from a native clause’s current ability contribution. A positive cap is applied before multiplication. Nonpositive ability bonuses remain unchanged. |

The snapshot is the only live query. Use the host for authoritative facts. Clients see only their local state. Pass `opt.mode` as `"melee"` or `"ranged"`, optional native `tags`, `opportunity` (boolean) and `precision=true` for target checks. Native effect queries use `bIgnoreExpire=true`. Precision snapshots read `DEF_CONC` and `DEF_TCONC` through `ModifierManager.getRawKey`, leaving one-shot keys available for the actual attack. Without that getter, only effect and condition evidence contributes to concealment. Refresh precision snapshots when modifier keys change. Reuse a returned table for the same source, target, filters and unchanged effects. Refresh it when those facts change. Auto Damage does not retain caller snapshots or validate their freshness. Keep private actor information on the host.

```lua
local api = PF1AutoDamageMechanics
local facts, why = api.snapshot(source, target, {
    mode="melee", precision=true, tags=tags
})
if not facts then return nil, why end
local input = {
    ruleset="PFRPG", facts=facts,
    actor={bab=11, available={powerAttack=true}, requested={powerAttack=true}},
    attack={mode="melee", role="mainhand", abilityMultiplier=1.5,
        powerAttackApplicable=true, powerAttackMultiplier=1.5},
    damage={base=1, clauses={{dice={"d6","d6"}, dmgtype="slashing", mult=2}},
        abilityBonus=6, nativeMultiplier=1, cap=0, precisionApplicable=true},
    sneakAttack={available=true, requested=true, dice={count=2,sides=6}, maxRange=30},
    geometry={flanking=true, freshness="valid"},
    routine={full=true}
}
local attack = api.evaluate(input)
local routine = api.evaluateRoutine(input)
```

For a detached prediction replace `facts` with a plain table. For example, with `{powerAttack=false, haste=false, noFlank=false, noPrecision=false, conceal=0, denied=false, represented={}}` the example gives `attack.attack.modifier=-3`, `attack.damage.modifier=12` (+9 Power Attack and +3 ability correction), and `attack.damage.precision={dice={"d6","d6"},modifier=0,mult=1,dmgtype="slashing,precision"}`. Set `actor.requested.powerAttack=false` to evaluate the alternative. With no active modifiers the attack delta becomes zero and the ability correction remains +3. The caller supplies actual or hypothetical geometry in the same units. Evaluation neither rolls nor activates the requested effects.

### Inputs, results and scope

- `actor.bab` is a positive integer. `actor.available` and `actor.requested` use boolean keys `powerAttack` and `deadlyAim`. Explicit false availability blocks a feat. Omitted requests follow snapshot flags. Availability defaults to caller authorization, as in the sheet controls. The caller must verify feat ownership.
- `attack.mode` is mandatory. `role` is caller metadata (`mainhand`, `offhand`, `primary`, `secondary`). Supply multipliers explicitly. The provider derives none from names or roles. `touch`, `firearm`, `powerAttackApplicable` and `deadlyAimApplicable` are booleans. The ranged firearm exception applies to Deadly Aim. With p = 1 + floor(BAB / 4), each applicable active feat gives −p to attack. Power Attack adds 2p times its multiplier, Deadly Aim adds 2p. The API accepts a Power Attack multiplier in [0,10] and an optional `deadlyAimMultiplier` (default 1). Zero disables that automatic feat. Fractional scaled bonuses are rounded down. Ability multipliers remain independent. Supply `damage.abilityBonus` before native scaling for an ability delta.
- `facts` contains activation flags, optional `represented={powerAttack={attack=-3,damage=3},haste={attack=1}}` and analogous `deadlyAim`. Use only verified amounts already included in the caller’s base. `ambiguous=true` on a represented entry prevents speculative correction. Snapshot recognition is limited to simple named numeric effects. Untagged numbers cannot be safely attributed. Native effects still run during execution.
- `attack.modifier` and `damage.modifier` on the result are **incremental** signed numbers. Apply each once to its corresponding native roll, including the latter in the selected weapon clause. The latter includes `damage.abilityAdjustment` when provided. Never add the nominal mechanic values again. A disabled hypothetical alternative can subtract identified native contributions. `mechanics.powerAttack` and `mechanics.deadlyAim` expose scope, requested, active, eligible, status, optional reason, nominal attack/damage and representedAttack/representedDamage when known.
- Since 1.13.0 a precision snapshot for a PC includes `facts.sneakMode` from the local sheet. Use host facts for authoritative decisions. Detached callers may supply `sneakAttack.mode` when that fact is absent. The returned `mechanics.sneakAttack.mode` is `auto` (default), `on`, `next` or `off`. On and Next supply only the opening. Off suppresses the additional clause. Snapshot and evaluation never spend Next. Refresh the snapshot after a change or hit. The PC execution adapter owns the one-use transition. NPC planners supplying hypothetical Next must model consumption themselves. Existing NPC inputs and mechanics version 1 remain valid.
- Precision needs `sneakAttack.available`, `requested`, and dice. Optional `manual=true` supplies an opening only. Defense facts include `noPrecision`, `conceal` (fraction), `denied`, `noFlank` and `precision` (already present). Geometry fields include `flanking` (effective), `denied`, `noFlank`, `distance` in feet and optional `freshness`. Ranged needs a valid distance at most `maxRange` (default 30) and an opening other than flanking. Supply `damage.clauses` and a 1-based `base`. Mark known statblock duplication via `damage.existingPrecision` or `ambiguousPrecision`. Set `precisionApplicable=false` to exclude a row. The returned `damage.precision` is an optional fresh native clause. Callers own the once-per-hit allocation across rows. The PC path freezes eligibility facts before publishing the conclusive hit and checks for intervening precision sources before constructing damage.
- `mechanics.sneakAttack` has hit scope. Inspect `eligible`, `status` and `reason` on each feat. Statuses include eligible, ineligible, unknown and ambiguous. Examples include `no_opening`, `missing_geometry`, `unknown_distance`, `missing_defenses`, `out_of_range`, `missing_bab`, `ambiguous_precision` and `conflicting_effect`. See `missing` and `warnings` for diagnostic arrays. Omitted optional data is not proof of eligibility.
- `mechanics.haste` and the routine result’s `haste` expose active, status, attack, representedAttack, additionalAttackModifier and scope. The attack delta already contains the incremental +1 when appropriate. With active Haste and `routine.full=true`, `grants` contains one `{key="haste",group="haste-equivalent",count=1,scope="routine",fullAttackOnly=true,highestAttackBonus=true,duplicateFirstOnlyRows=false}`. Deduplicate by group within one routine. Do not issue one grant per weapon. Revalidate before dispatch. The provider never inserts or executes an NPC attack.

### Optional 1.8.0 inputs

The version and signatures remain unchanged. For hypothetical custom contributions pass `actor.bonuses.powerAttack` or `actor.bonuses.deadlyAim` as a detached table of numbers. For example, `{attack=-3,damage=6,attackExtra=-1,scaled=2,flat=0}` gives −4 and +12 at multiplier 1.5 before compensation. The attack is the sum of attack and attackExtra. Damage is floor((damage + scaled) × multiplier) + flat. Omit the base values for standard BAB calculations. The caller determines which conditions match. The PC adapter supplies custom base values only when the corresponding character formula switch is active. Legacy nonstandard expressions remain active until explicitly disabled. The PC adapter queries native conditions and passes these numbers to the same evaluator. Evaluation cannot spend a use.

`sneakAttack.dice.modifier` adds flat precision to the nonmultiplying clause. For flat-only damage use `{count=0,sides=6,modifier=10}`. Pass `sneakAttack.unlimited=true` to omit only the ranged distance check. The character UI maps zero feet to this flag. Existing API consumers retain their original maxRange semantics.

### Builder and existing action contexts

The builder is a PC UI and host execution adapter. Its database and queue are private. See [Combat Settings](Combat-Settings.md) for the workflow. Existing public link, repeat, stored-roll and completion signatures are unchanged. A verified State event may additionally contain string `routineRecord` (sheet path), `componentId` (node name), numeric `repetition`, optional `grant="haste"` and numeric `damageIndex` (expanded replacement row in dispatch order). Existing `sequence`, `swing`, `attackRoll`, `damageRoll` and `autoDamage` identify the execution. Use the historical context, not a later actor LAST. The attack verdict can be critical even when an individual row suppresses multiplication. Sibling damage actions retain the verified attack key and have distinct damage keys. A repeat is a fresh native weapon attack, not a replay of the routine. Only participating leases and receipts delay the queue. No new persistent roll store or reaction lifecycle is required.

### Routine drops and maneuvers in 1.8.9

The public mechanics and action data signatures are unchanged. The private sheet adapter passes a dropped CT target to the existing host queue. A native maneuver retains roll type `grapple` and the PFRPG CMD verdict. An explicit follow-up does not confer ordinary repeat-weapon eligibility on a maneuver. Rendering bonuses is read-only. A double-click or drop identifies one saved component and repetition. The host rebuilds it as a one-step sequence with no FULL tag or Haste grant. The State context keeps the original componentId and repetition. The sword continues to dispatch all steps.

## Local action lifetime (1.8.4)

- `PF1AutoDamageData.getRollContext(roll)` returns the opaque local ID on a bound roll during native modifier processing after targeting, or nil when unavailable. Read-only, either peer. Do not infer ownership from an actor name or use a client ID as authorization.
- `PF1AutoDamageData.onContextClosed(id, fn)` returns an idempotent unsubscribe function or nil for an unknown context or invalid callback. Register while live, e.g. inside onResolved. On this peer fn(id, problem) fires once after last release or explicit cancellation. Capture data before closure. It holds no lease and cannot extend lifetime. A nil problem is not proof of a hit. Do not wait through shutdown. Use executeNPCStep completion for its dispatch errors.


### NPC additional damage v1 (1.9.0)

Feature-test `PF1AutoDamageMechanics.extraDamageVersion == 1`. On the host pass a fresh component to the existing executor. For [PF1 Manyshot](https://aonprd.com/FeatDisplay.aspx?ItemName=Manyshot), Minion validates the first bow attack of a Full Attack and adds the following field to that component only. Keep the existing Minion modifier isolation wrapper around the dispatch.

```lua
step.extraDamage = { { application="separate", critical=false } }
local applications, why = PF1AutoDamageMechanics.damageApplications(step)
if not applications then return nil, why end
return PF1AutoDamage.executeNPCStep(source, target, step, true, callback)
```

- `source` and `target` are actor objects. `step.attack`, `step.damage`, `step.offense`, the Full Attack flag, context ID return and callback retain their existing meanings. Supply the prepared native component with ordinary offensive deltas applied once and represented contributions left to native effects. Do not pre-add Geo bonuses. Use a fresh step for Haste or another shot.
- `extraDamage` is an ordered array of up to 39 links. Each accepts optional `application="separate"|"combined"` and boolean `critical`, defaulting to separate and false. An empty link repeats the adjusted weapon without precision-tagged clauses. If adding hit-only riders or counters to the primary, supply `link.weaponDamage` as a clean, already adjusted native weapon damage action captured before those additions. Use `link.damage` instead for an explicit independent rider with its own clauses and no automatic weapon bonus. Never supply both. Explicit rider clauses retain their own precision. Keep the first clause as the weapon base.
- `PF1AutoDamageMechanics.damageApplications(step)` returns detached applications or `nil, reason`. For hypothetical evaluation, supply `input.extraDamage` and **unadjusted** `input.damage.clauses` to `PF1AutoDamageMechanics.evaluate(input)`. Read `result.damage.applications`. This second path adds the evaluated damage delta and automatic precision to a copy. Do not apply those values again. Neither query rolls, consumes or dispatches anything.
- Each output contains `damage.clauses` (native dice, types, modifiers and multipliers), `critical` (boolean eligibility), `weaponBases` (1-based weapon clause indexes, empty for riders), and optional `offense`. Apply Geo’s predicted PBS damage to each eligible base once before multiplication. Include represented native effects once per application. Combined clauses are already in application one, with ineligible multipliers set to 1. Condition all applications on the same hit and confirmation, then resolve mitigation independently per application and convolve the resulting distributions. Advance hit-dependent counters once, including on a hit reduced to zero.
- The context stays live through separate ordered damage applications and reaction barriers. They share one attack identity with distinct damage keys and `damageIndex` values. The final callback runs once. A combined application has one native roll and the primary After Damage link. Separate native PC links retain their own After Damage processing. No new campaign data is needed by NPCs.

### Optional Point-Blank Shot handoff (1.9.0)

On the rolling peer Auto Damage calls `MGAttack.linkDamage(source, target, opening, roll, bases)` after damage construction and before native dispatch. Geo 0.12.1 accepts optional weapon base indexes. The original target-specific attack stays on the ticket across confirmation and delayed acceptance. Geo checks both CT IDs and owns the modifier. A false return never cancels damage or triggers a fallback lookup. Earlier Geo versions support the first clause only. Unlinked independent damage still uses current geometry.

### NPC verdict (1.8.11)

Host callers can test PF1AutoDamage.npcVerdictVersion() == 1. executeNPCStep retains its arguments and calls callback(contextID, problem, verdict) on context closure. The optional detached verdict contains boolean hit and critical after confirmation and miss chance. The optional boolean damageApplied records a received application acknowledgement, including zero HP loss. It is absent when no application was observed. Ignore on error or absent verdict. A hit does not imply damage penetrated defenses or was accepted in Ask mode. No listener registration or extra dispatch is needed.

### Optional injury receipts in 1.10.0

The host executeNPCStep callback still receives (context,problem,verdict). On a verified hit, verdict.injury may have status injury, blocked, unrelated, ambiguous or unknown. Only a single correlated physical channel with positive native adjusted damage and a matching wound increase qualifies. The host observes ActionHealthD20.onPostApplyResolve after health settlement. Mixed channels, separate riders, subtargets, unresolved or missing evidence cannot establish an injury. damageApplied alone does not establish injury.

Call PF1AutoDamage.verifyInjury(verdict.injury) synchronously inside the callback. It returns a detached record with id, source and target CT paths, status and amount for a live proof. Copies, expired handles and non-injuries yield nil. Resource Manager v2 exposes exposeInjury(handle,key,overrides,callback) to consume the evidence with delivery deduplication. Neither extension is required by the other.

## Ordered Action Links in 1.11.0

Discover with `PF1AutoDamageLinks and PF1AutoDamageLinks.version == 1`. The NPC call signature and `npcVerdictVersion() == 1` remain unchanged. The host can provide a dense, ordered `step.links` array for this attack. It replaces the saved On Hit selection. Include the base damage explicitly where required. Omitting the array uses the tracker list, then the linked NPC sheet, then normal damage. After Damage is resolved on the actual action. The combatant, target and prepared native actions must belong to this execution.

```lua
-- Host. Use a fresh component and an existing NPC tracker resource ID.
local function strike(source, target, attack, damage, doseId, done)
    if not PF1AutoDamageLinks or PF1AutoDamageLinks.version ~= 1 then
        return nil, "Ordered links unavailable"
    end
    local step = {
        label = attack.label, attack = attack, damage = damage,
        links = {
            { value = "" },
            { value = "affliction", key = "rm:rustthorn", dc = 17,
              delivery = "injury", resource = doseId, cost = 1, consume = "hit" }
        }
    }
    return PF1AutoDamage.executeNPCStep(source, target, step, false, done)
end
```

Use the normal context ID or `nil, reason` return and `done(contextId, problem, verdict)`. Do not mutate a submitted step until completion. The single callback covers participating reactions and immediate RM work. A future case occurrence runs independently. An unavailable link or exhausted dose does not turn a hit into a miss. Do not also call RM’s injury-step helper for the same delivery. NPC ability recognition, choice of component and tactics remain with the caller.

### Configuration

- `PF1AutoDamageLinks.get(node, stage)` returns detached rows for `"hit"` (also Cast and Effect) or `"after"`. A legacy action, Roll & Link table, save flag and percentage are projected on read. An implicit ordinary weapon has one own-damage row. Off has none. Retired direct-save shortcuts remain inactive.
- `PF1AutoDamageLinks.save(node, {hit=rows, after=rows})` validates before writing and returns true or `nil, reason`. Supply either or both stages. Use a writable native action, weapon, NPC or NPC tracker node. The existing scalar save functions still replace their specified stages. Actor-relative action references survive sheet import. Recheck resource IDs after copying.
- `PF1AutoDamageLinks.options(node, key, callback)` takes `"catalog"`, `"resource"` or `"attack"` and calls back with picker entries containing `label`, `value` and optional `injury`. The host looks up RM definitions and registered resources. PC choices are requested from the active owning sheet. A missing provider yields no choices. `PF1AutoDamageLinks.manager()` returns the optional affliction-capable v2 provider or nil.
- Saved stage fields are `pf1ad_links_hit` and `pf1ad_links_after` (JSON arrays). Use the API for changes. No actor objects, handles, dice results, holds or continuations are persisted there.

| Row field | Meaning |
| --- | --- |
| `value` (string) | Empty string selects this attack’s damage. Other values are an actor-relative damage path, `attack:weaponlist.id-00001`, `cast:` or `effect:` plus a relative action path, `roll`, `affliction` or `off`. |
| `disabled`, `onSaveSuccess` (booleans) | Skip this row, or also allow it after a successful save. Attack and resistance gates still apply. |
| `attack` (optional string) | Exact native NPC component label filter. Omit for all. Equal labels share the filter. It never establishes injury. |
| `roll` (string) | Encoded table from `PF1AutoDamageRecords.makeRollConfiguration(node,stage,dice,rows)`. |
| `key`, `dc` | RM catalog key and optional positive integer override for this exposure. |
| `delivery` | `hit`, `damage`, `injury` (default) or `action`. A catalog injury requirement takes precedence. |
| `resource`, `cost`, `consume` | Registered ID on the PC sheet or NPC CT owner. Omit the ID for no debit. Cost defaults to 1. Use `hit`, `injury` or `delivery` (default). |

The engine evaluates each reached row against its own attack and target. An after-stage receipt can prove only the corresponding application. The host checks the actual settled physical wound, original action and context before passing a short-lived handle to `PF1ResourceManager.exposeInjury(handle,key,overrides,callback)`. Independent direct damage can prove injury without claiming a hit. Non-injury definitions use `exposeAffliction(request,callback)`. A supplied DC maps to `overrides.baseDC`. Host payment uses `reserveTransaction`, `commitTransaction` and `cancelTransaction`. Delivery costs reserve before submission and commit on acceptance, including a resisted outcome. Each configured row is distinct. Duplicate completions and cancelled contexts cannot advance twice.

The current ticket owns a continuation until native children, save acknowledgements, reaction leases and the RM completion callback drain. The engine limits ancestry to 20 steps and child dispatches to 512 per context. Repeated siblings are legal. Combat Rewind’s participant rejects unfinished checkpoints and busy restores. RM owns durable balances, delivery receipts and cases. Native effects stay with the normal rewind snapshot. No continuation is serialized or restarted on restore. See [setup and live checks](Action-Links.md).

## Host NPC consequences and tracked casting in 1.12.0

Check `PF1AutoDamageLinks.consequenceVersion == 1`. Supply optional `step.riders` to the existing host NPC step executor. Rows append after the configured hit list or implicit weapon damage. An existing matching affliction key for this attack takes precedence. A host may set `step.noWeaponDamage=true` with riders to omit the weapon HP row. Keep the paired native damage record for attack identity. Pass only host-validated data.

* `{value="affliction",key=key,delivery="injury"}` uses existing resource, dose, DC and injury handling.
* `{value="instant",name="Ability loss",items={{kind="abilityDamage",ability="STR",amount="1d6"}}}` takes the Resource Manager 2.1.0 immediate schema, including optional save, dc and tags. Only programmatic rider rows can execute this kind. The chain waits for its callback, never for future affliction ticks.

`PF1AutoDamageCasts.executeTracked(castPath, targetCTPaths, dispatch, done)` runs a synchronous native linked Cast launch on the host. Call after tabletop initialization. Dispatch receives the context ID and must return true on launch. Return is the ID or nil and a reason. The callback `done(id, problem)` can run inline. It reports missing target gates on closure and waits for all child leases. Reject stale callbacks after cancellation. The caller owns targeting, payment and action legality. This API neither targets nor launches by itself.

## Energy Drain and chat reporting in 1.14.0

On the host check `PF1AutoDamageLinks.energyDrainVersion == 1` and `PF1ResourceManager.hasCapability("energyDrain")` after checking that both optional globals and the function exist. Supply one trusted profile on the specific component. This is a programmatic consequence, unavailable in saved player rows.

```lua
-- step is a fresh prepared NPC step with its native attack.
step.energyDrain = {levels=1, dc=21, criticalMultiplier=2}
step.noWeaponDamage = true  -- only for a touch without ordinary damage
return PF1AutoDamage.executeNPCStep(source, target, step, full, done)
```

Use CT actor objects and the existing boolean full flag. Keep ordinary damage on a damaging slam. A pure touch may omit step.damage. Use the printed positive integer levels and Fortitude DC, optional display name and criticalMultiplier (default 2, or 1 for a fixed count). Only pass protected=true for an adjudicated interception on this target. A fresh repeat clears that flag. Never pass a preview count already scaled for a critical.

By default the profile follows the ordinary hit list and supplied riders. To position it among riders, insert `{value="energyDrain"}` in step.riders or supply the profile fields directly on that row. The first explicit row takes precedence. One final hit after confirmation and miss chance authorizes one delivery regardless of wounds or number of damage children. Each iterative and repeat has a fresh attempt.

Auto Damage captures getDrainEpoch() at launch. After reaction barriers it calls applyNegativeLevels(request, callback) with epoch, contextId, attackId, deliveryId (attempt:targetCT:energyDrain), source and target CT paths, verdict.hit/critical/protected and profile.kind="energyDrain", name, final levels (1–100), dc, save="fortitude" and delay={amount=24,unit="hour"}. RM owns immunity, installation, each level and future saves. There is no initial save.

Wait for done(contextId, problem, verdict), possibly inline. Check problem first. On delivery verdict.energyDrain holds the matching terminal RM result with ok, status (applied, immune or cancelled), receiptId, deliveryId, contextId, attackId and levelIds where available. Acceptance alone does not release the chain. A completed duplicate reuses the result. An outstanding duplicate, invalid receipt, submission failure or partial installation stops dependent work for GM review. Inspect RM before correcting any levels. Cancellation or epoch rotation invalidates outstanding callbacks. Never retry a stale action. Without support a warning and {ok=false,status="unavailable"} leave unrelated actions operational. No substitute damage is generated.

### Remaining Minion Commander work

- Preserve catalog.energy's unscaled profile from the marked weapon through copies, manual, assisted, automatic, full and out-of-turn dispatch. Keep energyCount for previews. Update recognition-only messaging.
- Route annotated CT and sheet clicks, drops, AoOs and reactions through executeNPCStep exactly once. In manual.lua flag the reference as carrying riders (ref.riders=true) so native-only and responding paths cannot bypass dispatch. Allow drain-only attacks through the damage-clause checks in manual.lua and stats.lua, with noWeaponDamage=true and zero predicted HP damage. Auto Damage does not infer an unmarked attack from its label.
- Wait for the existing completion callback in manual.lua and executor.lua. Do not submit levels or request a save independently. Preserve the GM fallback for unsupported providers.

### Native effect summaries

Pass the active step.offense item unchanged, including signed representedAttack and representedDamage from the current evaluation for verified native effect contributions. The dedicated PA or DA tag includes that share. Only the generic EFFECTS display excludes it, using native critical expansion for flat damage. Geo's Point-Blank Shot already modifies the roll directly. Its label never justifies removing an equal unrelated effect. Untagged or unverified effects remain native.

### Live checks

On PFRPG with RM 2.3, use a profiled touch and a damaging attack against two targets. Check a miss, failed confirmation, confirmed critical, Death Ward, reaction delay, repeated attack and rewind. Verify source, count, DC and 24-hour due time in RM. Repeat without RM and check the warning. With Minion and Geo compare a DA longbow and PA melee full attack including critical damage and unrelated effect dice on host and client. Switch On Hit and After Damage repeatedly in light and dark themes, resize the editor and verify new rows enter the pressed category.

## Conditional Action Links in 1.15.0

Auto Damage registers provider `pf1ad` through optional `TRExternal.register("pf1ad", callbacks)` on each peer at tabletop initialization. The callbacks implement TRExternal v1 bind, check, changed, attack and dispatch. Auto Damage owns destinations and native execution. Trigger Manager owns eligibility, priorities, prompts, conditions and usage. Power Words evaluates expressions. No new client dispatch message is accepted.

Use `PF1AutoDamageLinks.get(node, stage)` and `PF1AutoDamageLinks.save(node, stages)` as before. Re-read after Save to obtain assigned IDs. New rows omit identity fields. Round-trip existing fields unchanged. Unconfigured legacy rows are Always and receive IDs when saved. Each saved row has a random permanent `linkId` and `linkScope` (source path and list). A conditional row has `conditional=true` and the exact `triggerId`. Never treat a missing ID as permission. Reordering and display changes preserve identity. Saving a foreign copy changes its ID and retires its old binding locally. Explicit reset also retires the ID. Changing the NPC component requires a new binding. The host checks the live owner, source, stage, row and trigger again before spending usage. Reload and ownership changes use live records. Cached collision checks are invalidated on link writes and restoration.

For an existing saved weapon row, use this editor flow on the GM or owning peer.

```lua
local row = PF1AutoDamageLinks.get(weapon, "hit")[1]
local ref = { provider="pf1ad", owner=DB.getPath(sheet),
    origin="weaponlist.id-00003", stage="hit", linkId=row.linkId }
local X = TRExternal
if X and X.version==1 and row.linkId then
    local window, reason = X.open(ref, not row.conditional)
end
```

Use the exact owner-relative weapon or spell action path as origin. A live NPC tracker attack uses `attack:<componentMode>:<attack>` from the saved filter and native range. Links with ambiguous components must be repaired. The hit list maps to hit for ordinary attacks and cast for Cast actions. The after list maps to damage. Effect actions do not publish cast events. Use X.status(ref) for local availability, X.enable(ref,false) to disable independently and X.open(ref,true) for a replacement draft after deletion. X.delete(ref) alone does not clear the Auto Damage latch.

### Execution boundaries

- TRExternal.attack receives a verified host roll from the existing native preliminary comparison. The provider returns the swing key, origin, exact IDs, targets and before map. TR supplies the result and rechecks it. There is no second hit publication or inferred confirmation.
- For damage, X.publish(batch,resume) uses the native throw key across before, apply and final with a separate target CT path. The pre-roll gate retains the prepared throw. The application gate precedes native health transactions. Final waits for State events, uses frozen committed values and holds the application receipt through conditional children. HP snapshots use hp, max, temp, wounds and nonlethal where available. HPBEFORE/HPAFTER include temporary HP. DAMAGEAPPLIED is the measured target-specific application. An unavailable measurement is unknown. Use final for applied facts.
- For a host cast the native gate ID is shared across recipients. The final batch includes original targets, the current recipient, verified phase results, level and map/location when supplied. Only qualifying IDs participate. The existing cast lease waits through an inline or asynchronous response.
- Execution data stays host-private, keyed by stage, action, phase and recipient. Each accepted link starts one fresh child context under the live event, inheriting trigger ancestry and AD chain guards. Its final release completes the TR job. Rejected submissions release the holder. Cancelled contexts and restored timelines cannot resume stale work. There is no serialized continuation.
- See [setup, unsupported paths and live checks](Action-Links.md#conditional-action-links). No other extension requires a production change. Exposing a preview-only ground point or supporting another peer's already-resolved comparison would require an earlier authoritative producer handoff.
