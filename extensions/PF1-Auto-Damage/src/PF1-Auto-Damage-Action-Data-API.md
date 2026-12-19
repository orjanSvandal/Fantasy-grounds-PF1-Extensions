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
* `PF1AutoDamage.executeNPCStep(source, target, step, full, callback)` takes native CT actors, one returned step and a boolean for the FULL tag. The caller validates legality and orders components. Returns nil and reason on rejection, otherwise a context ID. Callback(id, problem) runs once at context cleanup, possibly inline. A problem requires manual review. Native actions already dispatched cannot be recalled. Missing receipts can leave a context pending. Observe independent reaction queues separately.
