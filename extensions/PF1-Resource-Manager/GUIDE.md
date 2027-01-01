# Using Resource Manager

## Character resources

Open **Actions → Resources** above the weapon list. Create as many entries as needed. Names may repeat. Hover a name to see the description and permanent ID. Rename an entry without breaking its links. Deleting it leaves those links unavailable until edited. Deletion requires a second click.

- **+** and **−** add or spend a point. A checked box is available. Boxes show points above the minimum. Ranges outside 1–8 use numbers to keep rows compact.
- **Reset** evaluates Initial. A blank Initial uses Maximum. **Recover** appears when manual recovery rules exist.
- **Edit → Set current and close** changes the stored balance only. Save edits to the definition separately. Current values are clamped to the allowed range. Insufficient spending fails instead of reducing a cost.
- The GM and the owning player can manage the same sheet. The GM sees the authoritative balance. A player must be connected to the host. Changes and reasons are grouped by transaction for the GM and character owner.

## Formulas

Use whole numbers or arithmetic with decimals, parentheses, unary signs, `+`, `-`, `*`, `/`, `floor(x)`, `ceil(x)`, `round(x)`, `min(x,y)` and `max(x,y)`. Division keeps fractions. Final results round down. Round uses the nearest integer with ties toward positive infinity. Minimum is a fixed integer and defaults to zero.

| Input | Meaning |
| --- | --- |
| `3 + intmod` | Three plus the Intelligence modifier |
| `wismod + floor([class:Monk] / 2)` | Half the named class level plus Wisdom modifier |
| `max(1, level / 4)` | One use per four character levels, at least one |
| `2 * cl` | Twice caster level from this spell action or API context |
| `[cl:Wizard]` | Caster level from a named spell class on the PC |
| `min(10, bab + [ranks:Stealth])` | Base attack plus skill ranks, limited to ten |
| `[res:r1_2] + 1` | Another resource's effective current value plus one. Substitute its actual ID |
| `1d4 + 1` | Random cost or recovery. Dice are rolled on the host |
| `[pw:BAB]` | Optional Power Words v1 statistic |

Ability codes are str, dex, con, int, wis and cha. Append mod for a modifier. Other names are level, hd (PC total level), bab, cl and slvl (spell level). Use the sheet label including a skill specialty, for example `[ranks:Knowledge (arcana)]`. Missing and ambiguous matches fail. Sheet definitions need values available outside an action, such as `[cl:Wizard]`. Use bare cl and slvl in action formulas. API callers can supply `[var:distance]` and other named numbers.

Initial and Maximum must be deterministic. A formula may use up to 300 characters, 48 operands including unary/parenthesized expressions, and 16 nested resource references. Dice are limited to 100 dice of up to 1,000 sides per term. Unknown functions, cycles, invalid arithmetic and missing references give errors. The extension never executes formula text.

**Changes to a maximum.** Raising it grants no new points. A temporary reduction caps the usable balance. The stored balance above that cap becomes usable again if the maximum rebounds before a write. The next balance write or definition save permanently clamps the stored amount. Reset deliberately reevaluates the initial formula. An invalid maximum blocks use until corrected. A read or a change in a sheet statistic alone sends no spending events.

## Recovery

Add one row per event under Edit. Leave Amount empty for a reset or supply a recovery formula. Rules for a matching event run together. With no rules there is no automatic recovery. A manual row is separate from the unconditional Reset button.

Choose Manual, Long rest, Short rest, Turn start, Turn end, Round start, Combat start or Combat end. Rest requires a successful native actor rest of the matching kind. The extension adds no rest command. Combat start means the first turn or round observed after tracker reset. Combat end means tracker reset. Global combat and round rules apply to all configured owners. Owner turns run once per round and event even if initiative is rearranged. Repeating the same turn for a special ability in that round does not grant extra recovery. Use a linked Restore operation or the API for exceptions.

## Linking an action

Open the native Cast, Damage, Heal, Effect or weapon editor and click **Resources**. Choose **Add operation**. Select a resource or native action in the drop-down. Click cycle fields to change them. Set these controls for each operation.

| Operation | Behavior |
| --- | --- |
| Require | Compare available balance using =, >, >=, < or <=. Always checked before dispatch, no debit |
| Consume | Spend a nonnegative amount. All costs must be affordable up front |
| Restore | Add a nonnegative amount up to the maximum |
| Set | Assign a value within the resource limits |
| Reset | Use the initial formula. The amount field is ignored |

The comparison applies only to Require. Native actions support Require and Consume. Swift needs an active owner turn. Immediate can use the shared flag off-turn. AoO needs a tracker entry with remaining attacks. The GM can adjust those native fields in the tracker.

**Timing.** Before is the default and commits as the roll is dispatched. Dispatched means the native dispatch function returned successfully, independent of hit or saving throw. Hit and Miss use the native attack result. After roll runs after a result resolves. Completed waits for dispatch and all initial roll/target results. Follow-up saves, confirmation and concealment rolls are outside this batch. If dispatch is synchronous, resolution may precede Dispatched. Conditional costs reserve their worst-case total, including mutually exclusive rows. Unused holds are released when the batch closes.

**Scope.** Once per action is the default. Per full attack also groups the native iterative attack batch. Use the weapon filter Full attack for full attacks only. Per attack counts individual attack rolls. Per target counts distinct targets and skips untargeted rolls. Per result counts roll/target pairs, including a single untargeted slot. Hit or Miss with once-per-action scope fires at the first matching result only. Weapon rows can apply to all attacks, single attacks, full attacks or weapon damage. A one-roll full attack is indistinguishable from a single attack in the native dispatch.

**Examples**

- A spell with several targets can Consume 2 Spell Points once Before. A linked damage action should have no duplicate charge.
- Put Require Combat Focus >= 1 on an attack to gate it. Use Consume instead if it should spend the focus.
- Add four Consume rows for Combat Focus, Immediate, AoO and 2 Spell Points. Missing any one blocks the entire dispatch.
- Restore 1 point on Hit once per attack to reward each successful iterative attack once across targets.

Copying a native record with its child fields retains links. On another PC, reselect the destination resources. A copied ID never selects a similarly named resource automatically. Rebuild old hotkeys after changing links. Read [native limitations](HOOKS.md) before using third-party dispatchers.

## GM panel

Type `/pf1rm` in chat. Select a combatant first. The actor selection survives tab changes. The Catalog shows the selected target in the exposure prompt. Tracker entries distinguish identical NPC names. PC resources live on the linked sheet. NPC resources stay on the host and have no automatic character sheet.

* **Combatants** loads a starting resource definition. Edit its key, name, capacity and rules and press **Register**. Keys should be stable across scans. Registering the same definition twice leaves the current amount and recharge unchanged. A different definition with that key requires an explicit edit.
* **Resources** lists balances and timers. Select a row. **Use** acknowledges a real use now, including a conditional use you have adjudicated. **Set value** and **Set rounds** read the Value field. Reset restores the initial amount. Clear timer only ends the cooldown. For a managed definition, edit its JSON and choose **Save edits**. Use the sheet editor for ordinary PC definitions.
* **Catalog** searches [standard PF1 entries](CATALOG.md), examples and custom profiles. Combine words like `standard poison injury wyvern`, `variant bloodroot`, `manual disease` or `custom`. Use Prev and Next for pages of 30. Clear Find to see everything. The PF1 collection is only available in PFRPG.
* **Auto** entries can use **Expose** after you verify actual delivery. Read the source and confirm the target and DC. Value controls just this exposure. An exact creature search such as `dire rat` can prefill a different DC. Select **Edit JSON**, change the key to a new campaign key and choose **Save profile** to make a copy. **Reference** reloads the source summary and discards unsaved JSON edits. Select your new entry to use it. Existing cases keep their original rules.
* **Manual** entries show the rules and the reason for review. Resolve them using the source, native saves and effects. They cannot schedule partial automatic consequences. For a house ruling, create a separate custom profile through Combatants or copy a suitable automated entry.
* **Afflictions** shows dose count, DC, remaining checks, successful saves, streak and rounds until the next check. Select a case to resolve now, pause, resume, change its DC or remaining checks, cure or remove. A paused case can be rebound to the selected combatant. Pausing preserves its due round. Expect catch-up checks on resume.
* **Pending** shows unresolved requests, queued exposures and reservations. Wait for a real roll before moving on. If a client disconnected or a reaction discarded the roll, check chat and the native effects first. Select the pending row and record Passed or Failed, or acknowledge an Applied or waived consequence. Drop source confirms the original source is gone and its modifiers no longer apply. Remove abandons the pending case. Release cancels an unpaid hold. **Resume** continues outstanding work without advancing time. Avoid manually adjudicating dice still in flight.

Example resource JSON for a breath weapon

```json
{"key":"gm:breath","name":"Breath Weapon","maximum":1,"cost":1,"spendAt":"declare","recharge":{"amount":"1d4","unit":"round","restore":"reset"}}
```

Use on round 10 with a sample of 3 becomes available at the owner's turn in round 13. A sample of 1 means next round. A timer without `restore` blocks use until ready and leaves the balance alone. Daily uses can instead use `"rules":[{"event":"long"}]`. Re-registering or changing maximum never refills the ability. For manual slash operations use `/pf1rm list`, `/pf1rm set OWNER ID NUMBER`, `/pf1rm reset OWNER ID` and `/pf1rm add OWNER KEY JSON`.

## Progression and effects

Only the native tracker round advances elapsed time. A minute is 10 rounds, an hour 600 and a day 14,400. A calendar edit alone has no effect. An external clock must advance the tracker. Fast turns can close a poison window. The final positive round delta advances elapsed time once. A backward edit establishes a new baseline without undoing events. Use Combat Rewind for a real rollback. A turn-based check normally runs at the affected creature's turn. A jump of several rounds catches up through the final boundary. Each roll and all its consequences finish before the next one. A cure ends all future checks for that instance. Ordinary round recovery fires once per native round callback, even when that callback represents a jump.

The Pathfinder policy uses the original base DC plus 2 per prior accepted identical dose for a new exposure. Resistance negates only the new dose. Failure adds half the original finite checks, rounded down, for each extra dose. The next due round stays fixed. A failed exposure breaks a consecutive streak. The exposure itself spends no scheduled check. A grouped inhaled or ingested delivery uses one save and one immediate consequence. An onset postpones the first effect until a further failed save. Diseases, curses and 3.5E use a single identical case by default without the Pathfinder dose increase. Use custom independent or refresh profiles for exceptions.

Effects remain native. For example the manager may send `STACK; Glassfang Venom; Ability Damage; STR: -3`. It samples the configured dice once and sends a number. Each affected ability gets a separate effect. Persistent damage and drain survive cure. Temporary penalties and conditions use native durations. Adjust or remove these effects manually for healing or restoration. This approximation does not change base scores, distinguish damage from drain mechanically, apply ability loss thresholds or track natural healing by source. Check conditions and effect expiry after large clock adjustments. Never add a second recurring native save or damage schedule for a managed case.

## Pathfinder poison turns

For a poison with no onset and frequency once per round, resolve exposure and any immediate effect first. If a spider hits before the victim acts in round 3, the first recurring save is available on that victim's round 3 turn. If the bite occurs during or after that turn, use its round 4 turn. An additional failed dose changes DC and duration without moving a scheduled check. Even a failed dose after an early roll does not reopen that turn. Onset, longer frequencies, other affliction types and 3.5E retain their existing schedules.

* **PF1 poison saves** in GM game options defaults to **Turn End**, including NPCs. **Turn Start** dispatches at the opening of the eligible turn.
* The owner or GM opens **Actions → Resources**. **Poison saves** shows the names and DCs in its tooltip and queues all due saves for that PC. The host checks the current turn. The button disappears when no choice remains.
* The GM can select **Due now** under **/pf1rm → Afflictions** and use **Resolve now** for one case. **Checked this round** includes completed cases until the round changes. **Pending** shows the current roll or component. Wait for reactions, the roll and all effects before proceeding.
* Resolve before declaring Delay or changing initiative manually. End the current turn through the tracker. RM closes a due window on the native end event or replacement turn start. Returning from Delay, taking an extra action or interrupting with Ready does not open another window that round. A readied action by itself gives no new scheduled save. Native callbacks cannot identify every drag, Ready or Delay declaration or wait for an asynchronous roll. Before changing initiative or allowing automated attacks, use the early button and check Pending. If editing initiative bypasses callbacks, stop automation and adjudicate any missed timing before advancing. Check for outstanding catch-up rolls before rolling manually.

## Pathfinder Energy Drain

A compatible host extension must submit the final hit. A Shadow Giant normally inflicts one negative level at DC 21, two on a confirmed critical. No immediate save or injury threshold applies. Each level has a unique native effect and a separate Fortitude save after 14,400 tracker rounds. Success removes that effect. Failure leaves the same effect permanent without future checks. Keep the target on the tracker. Removing the attacker after delivery does not cancel existing levels.

Select a level under **Afflictions** for source, ability, DC, status, ID, effect and due tick. **Remove** removes that level. **Permanent** and **Temporary** correct status using the original deadline. Deleting a managed CT effect cancels its schedule. Avoid renaming or copying it. Restore its exact label and **Recheck** an ambiguous record, or **Forget** a suspended record after inspecting the CT. Forget leaves native effects untouched. For a lost save, use **Pending** to record Passed or Failed. Only **Retry** when certain the original roll was lost. An interrupted native add requires CT inspection and manual correction. Never send another delivery ID merely to retry.

The GM adjudicates Restoration (all temporary levels or one permanent level, observing the weekly permanent-level limit) and Greater Restoration (all levels), selecting the corresponding rows. Spell names alone cannot reliably identify the levels removed. Death Ward blocks new drain and suppresses existing penalties while active. Manually disable and re-enable existing effects during suppression. Leave their schedules intact.

Count all negative levels, including unrelated effects. At or above total HD the victim dies. Adjust current and maximum HP by 5 per level, account for reduced effective level where native automation does not, and restore adjustments when levels leave. Prepared spells and slots remain. Unless the attack says otherwise, award the attacker 5 temporary HP per level for at most one hour. Adjudicate stacking, expiration, death and resurrection manually. Permanent levels survive death. Check the special restoration requirement for resurrection at the HD threshold.
