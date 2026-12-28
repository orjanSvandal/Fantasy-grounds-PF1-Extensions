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
