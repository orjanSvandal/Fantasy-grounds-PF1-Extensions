# Combat Rewind host API

Version 1.7.0 retains the 1.4.2 query. After script initialization, optional observers can check this at the point of a synchronous mutation.

```lua
if PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring() then
    -- Update local baselines as usual and skip gameplay publication.
    return
end
```

`PF1CombatRewind.isRestoring()` takes no arguments. It returns a boolean, true on the host during synchronous checkpoint application, failure recovery and the separate initiative and turn-start replay. Each protected call releases the flag on error. It is false between these operations and on clients. It exposes no checkpoint or action identity. It cannot identify deferred callbacks, native dice or network delivery. Providers must complete or safely cancel prior work before rewind. Never carry this flag across an asynchronous boundary.

Trigger Manager State v1 checks this flag in both the State producer path and the ordinary event queue. Use [its public contract](../PF1-Trigger-Reaction-Manager/STATE.md) for new State producers. Combat Rewind calls `state.write` for the specific case of deleting a sparse health field. Global suppression already covers the transaction.

## Host sequence

1. Check offer revision, active owner, outstanding work, live roster, token and mount constraints and resource availability. Take the existing recovery snapshot. No cancellation callbacks are invoked.
2. Charge the selected checkpoint, enter restoration, detach incompatible supported pairs, stage round and active actor, restore fields, then matching tokens and reach profiles. Reconcile active pairs and allowances. Apply effects and health after movement, then persisted usage and owner eligibility. A failed apply reverses the cost and attempts recovery under the same flag. Check the tracker if recovery is incomplete.
3. Commit history truncation, carry costs into retained checkpoints and invalidate all prior offers. Replay only the recorded transition and turn start under the flag. A replay error is reported without retry because fresh actions may already be in flight. Direct activation has no invented initiative transition.

The host wraps `CombatManager.onInitChangeEvent` and `onTurnStartEvent` and watches active and round fields. The existing Cast wrapper uses `pf1rw_cast` and related setup fields. Player requests still require ownership and an active identity. OOB menus and chat notices do not authorize writes. The internal state, safety and UI scripts are not cross-extension APIs.

## Host lifecycle v1

Available from Combat Rewind 1.6.0. At tabletop initialization check `Session.IsHost and PF1CombatRewind and PF1CombatRewind.lifecycleVersion == 1`. Call with a dot.

- `PF1CombatRewind.subscribeLifecycle(fn) -> boolean` registers a host function once by identity. Returns false on clients or for a non-function.
- `PF1CombatRewind.unsubscribeLifecycle(fn)` removes that same function on the host. No return value. Unsubscribe on tabletop close.
- `fn(stage, info)` is synchronous. It receives a separate plain table per listener. Return values are ignored. Do not yield, advance initiative, edit combat records or invoke Rewind recursively. Registration order applies. Changes to subscriptions take effect on the next notification.

CoreRPG's UtilityManager registers and removes callbacks. Combat Rewind dispatches a copy under individual protected calls because the native bulk dispatcher stops on an exception. Errors are logged when Debug is available. A throwing committing handler prevents application and produces failed after the other listeners run. Errors at other stages do not change the result. No Trigger Manager dependency or gameplay publication.

Every stage includes `info.id`, an opaque offer ID unique in this host session. Key overlapping GM menus and player approvals separately. A retry has a new ID even when the checkpoint is identical.

| Stage | Timing and additional fields |
| --- | --- |
| `opened` | GM menu created, before selection, or first GM review for a direct preset or player request. Once per offer across menu to approval handoff. Pause at a safe boundary and retain the execution context. |
| `cancelled` | GM closes or declines, or an opened offer is superseded or invalidated before approval. No restore for this ID. Preserve the option to Resume after checking the current turn and any other open attempts. |
| `committing` | Ownership, preflight, recovery capture and cost checks succeeded. The checkpoint cost is staged in memory. No live writes yet. Invalidate deferred work and plans now. `checkpoint` is the selected checkpoint ID, `round` the destination number, `active` the destination CT path and `turnStart` a boolean indicating recorded turn-start replay. |
| `completed` | Same four fields after synchronous application, history update and replay. The host verified the live round and active path and released suppression. Read `CombatManager.getActiveCT()` and `DB.getValue("combattracker.round", 0)` again before deferred work. Fresh dice and network events can still be outstanding. |
| `failed` | `reason` is a diagnostic string. Approval rejected at validation, subscriber failure at commit, apply or recovery failure, incomplete token placement, replay error or unexpected final turn. Stop and review even after successful rollback. No automatic Resume. |

GM paths are `opened → cancelled`, `opened → failed` or `opened → committing → completed | failed`. Automatic requests without a GM interface omit opened. Only one terminal event per attempt. Reopening approval for the same pending request does not publish another opened. A player's local menu alone produces no host event. A rejection can occur before committing. Failures after committing can leave changed state.

### Minion consumer example

The following functions on `controller` are illustrative consumer operations. Minion owns them. The current Minion executor queues a pause until a safe boundary. Its control and picker windows block preflight while visible. Once safely paused the consumer must detach those views without cancelling the retained execution and restore the paused UI on cancellation. Keep the guard in place until safe. Drain native work first. Ignore normal turn-start automation while `isRestoring()` is true to avoid starting twice.

```lua
local function onRewind(stage, info)
    if stage == "opened" then controller.pauseAtBoundary(info.id)
    elseif stage == "cancelled" then controller.allowManualResumeIfCurrent(info.id)
    elseif stage == "committing" then controller.invalidateExecution(info.id)
    elseif stage == "completed" then
        controller.planAfterResourceCheck(info.id, info.active, info.round, info.checkpoint, info.turnStart)
    elseif stage == "failed" then controller.stopForReview(info.id, info.reason) end
end

function onTabletopInit()
    local rw = PF1CombatRewind
    if Session.IsHost and rw and rw.lifecycleVersion == 1 then rw.subscribeLifecycle(onRewind) end
end

function onTabletopClose()
    if PF1CombatRewind and PF1CombatRewind.lifecycleVersion == 1 then
        PF1CombatRewind.unsubscribeLifecycle(onRewind)
    end
end
```

**Turn budget limitation.** Checkpoints describe initiative transitions or direct activation. They include effects, health, AoOs, immediate and reaction fields, tracked usage, ammo, selected spell and item counters and supported mounted allowance. They omit Minion’s spent standard, move, swift and full-round actions, step versus walk, ordinary distance spent, remaining attack components and asynchronous work. Even a recorded turn-start callback does not prove a fresh action budget. Require independent evidence or GM adjudication before planning with unknown resources. Never resume a saved route or attack queue after commit.

**Verification.** Run `lua5.1 extensions/PF1-Combat-Rewind/tests/rewind.lua` from the repository root. Set FG_NATIVE to a private ruleset root for the real CoreRPG callback registry. In Unity verify tracker opening, Escape and X, queued player approvals, cast presets, pause during movement, manual Resume after cancellation, and one fresh evaluation after replay. Check PFRPG with Minion and both supported rulesets standalone. Verify failure leaves automation stopped. Resource Manager v2 is a participant. Live tests are outstanding.

## Host snapshot participant v1 in 1.7.0

Feature-detect PF1CombatRewind.participantVersion() == 1. At tabletop initialization call registerParticipant(key,provider) with a stable unique string. It returns false on duplicate key, client, restore in progress or missing methods. unregisterParticipant(key) removes it. Checkpoints with mismatched provider sets cannot be used.

* capture(round,activePath) returns detached plain data at both the normal and recovery boundaries. Do not mutate the live game.
* Optional busy() returns true to veto unsettled work.
* validate(destination,backup) returns true or false and a diagnostic. Preflight runs before charging or live writes.
* restore(payload) returns true on success under isRestoring(). Native health and effects have already been restored. Replace state silently. Do not roll, apply effects or emit ordinary change events. Exceptions and false returns trigger recovery from the backup through the same interface. Providers run in sorted key order. Recovery failure still requires manual inspection.

Resource Manager 2.0.0 registers pf1rm automatically. It rejects unresolved native work and suppresses normal resource and affliction progression during replay. This interface does not rewind an arbitrary extension's network messages or queued dice.
