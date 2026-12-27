# Combat Rewind host API

Version 1.5.0 retains the 1.4.2 query. After script initialization, optional observers can check this at the point of a synchronous mutation.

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
