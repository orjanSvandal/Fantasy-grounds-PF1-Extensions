# Combat Settings and Full Attack

Auto Damage 1.8.8 • PFRPG and 3.5E

On the PC’s **Actions** tab, find **Weapons**. Set **Auto Damage on Hit** to Always or Ask. Off disables automation. Add the PC to the Combat Tracker. Select one target and click the sword beside a saved routine, or drag the sword onto a tracker entry or map token. A drop uses that target for the whole sequence without changing the selected targets. Client drops require a visible tracker entry. The owning player requests execution through that character’s sheet. The host resolves the references and handles rolls, prompts and the modifier stack. Only one scheduled routine can run at once.

## Character settings in PFRPG

Open **Settings** below the heading. Enter Sneak Attack Damage such as `4d6+4`, `3d8` or `10`. Blank disables automatic Sneak Attack. Save and Close applies the character setting to all weapons. Both is the default category. The 30-foot limit applies to ranged attacks. Zero removes the distance test. Ranged attacks still need a denied-Dexterity opening. Current host Geo evidence is required for flanking and finite distance. A local player roll without that evidence cannot establish either. Use host execution for those checks.

The confirmed hit retains its opening through intervening reactions. Each subsequent attack checks again. Concealment, immunity, existing precision or ambiguous dice can suppress the addition. Native fortification and mitigation still resolve. Automatic dice and flat damage share one precision clause with a critical multiplier of one. Rolling damage directly does not establish a Sneak Attack opening.

**PA** and **DA** appear for recognized feats or when enabled in Settings. The checkboxes expose controls. The buttons toggle active tracker effects. A button creates `POWERATTACK` or `DEADLYAIM`, with no numerical components. Auto Damage renews its own one-round effect in place at the native expiry boundary. Removing it ends persistence. Manually created markers follow their own duration. Manage compound effects in the tracker. Existing recognized numeric contributions are deducted from the automatic adjustment. Unlabeled manual modifiers cannot be reliably identified.

Use the multiplier below native weapon damage. The default is 1. Zero excludes the feat penalty and bonus. Cycle through 0, 0.5, 1 and 1.5 to reach Custom (0–10, up to two decimals). Apply saves the value. Next skips the editor and cycles back to 0 for a weapon or Inherit for a component. The previous custom value stays available when you return. Mark an actual two-handed configuration with a comma-separated `two-handed` weapon property. Neither name nor multiplier proves grip. The host can use Geo firearm classification for ranged touch attacks. Legacy explicit firearm and duplicate protections remain available internally.

## Formulas and effects

The default signed attack expression is `-(1+BAB//4)` and damage is `2*(1+BAB//4)` for both feats. Use integer arithmetic, parentheses and native integer division `//`. Formulas must give an integer and cannot roll dice or change BAB. Each feat has its own **Modify standard formula** switch. Check it to edit Hit Bonus and Damage. Uncheck it to lock both fields and immediately use the standard values. Rechecking restores your custom expressions. **Restore defaults** replaces the unlocked expressions permanently. Additional effects remain editable in either mode.

Older characters with a nonstandard expression automatically use custom formulas for that feat, even before opening Settings. Differences in spacing or letter case alone keep the standard lock. Editing the expression does not change BAB. Base damage always scales. At BAB 11, PA gives −3 to hit and +6, +3 or +9 with multipliers 1, 0.5 or 1.5.

Choose **+ Effect**, give the entry a name and enter an expression. The gear opens the native effect action editor on the same record. **Scale** includes its DMG in the scaled subtotal before rounding down. Other DMG adds afterward. ATK never scales. Examples follow.

- **Reckless Rage** uses `IF: CUSTOM(Rage); ATK: -1; DMG: 2` with Scale checked. When Rage matches, the extra damage is +1, +2 or +3 at 0.5, 1 or 1.5. Native PC grapple rolls include ATK and explicit CMB terms. Do not double-count the same penalty. Other extensions’ private maneuver paths have no guaranteed hook.
- **Furious Focus** uses `IF: AD(own) AND AD(first) AND !AD(aoo) AND AD(twohanded); ATK: {1+BAB//4}`. Leave Scale off and select once per turn. This offsets the standard penalty. The first tracked PC attack or maneuver during the actor’s turn spends the opening even on a miss or with a different weapon. A confirmation is part of the same attack. Braces evaluate a numeric BAB formula.

The adapter queries native conditions and filters on a detached effect. It supports numeric ATK, CMB and DMG contributions. It does not execute arbitrary spell effects, additional damage dice or a separate targeting action. The native editor preserves metadata on the row. Limited-use entries use nonnumeric `PF1ADUSE` tracker counters. Native once-per-turn and per-round counters reset through CoreRPG. Action, roll and single modes spend the configured entry as one unit for this attack, with a one-round default reset. A configured duration and expiration can change counter lifetime. Caster-level fields have no linked spell class. Previews, hypothetical evaluation and damage queries do not spend uses. Rewind restores CT records, including marker ownership and counters. Live timing with distributed clients requires verification.

Attack and damage chat use aggregate annotations such as `[PA: +0]`, `[DA: +6]`, `[Haste: +1]`, `[Common ATK: -2]`, `[Attack Adjustment: -5]` and `[Sneak Attack: 4d6+4]`. They describe Auto Damage’s incremental contributions before native critical expansion or mitigation.

## Build a routine

1. Click **+ Full Attack**. Enter a name and a Common Attack Bonus (default 0). **+ Attack** creates a row. **Attack #** follows the component order as you add, move or remove rows. Haste and repetitions do not add component numbers. Select an existing weapon and set its signed **Hit Bonus** adjustment relative to the first native attack bonus. Use 0, −5, −10 for three iteratives. No other iterative penalty is added.
2. Inherit the weapon’s ability and offensive multipliers or override either on a row. A native ability is needed to change its contribution. The original sheet remains unchanged. For Double Slice, use ability 1 and PA 0.5 on the off hand. For a Greatsword and secondary Bite use PA 1.5 and 0.5 and supply the Bite’s attack adjustment.
3. Use Up, Down and X to order or remove attacks. Preview checks references and base values before effects. Save and Close validates the routine. Edits to database-bound rows take effect immediately. Use the gear for editing and the standard weapon delete control for removal.
4. For a Rapid Shot style routine, use a common −2 and two rows at 0 before any iterative rows. For two arrows on the first hit, set its Extra Damage to the bow. The ordinary On Hit link runs first. Extra Damage rolls separately with ordinary damage bonuses, no extra attack, no automatic precision and no critical multiplication. External precision effects or built-in dice cannot be selectively removed. Use clean damage actions for these rows.
5. In PFRPG the first row starts selected for Haste. Select another row to move the check or click the checked row to clear it. Active `Haste` or `PF1ADHASTE` grants at most one attack after the selected component. It retains common adjustments and multipliers and drops the row adjustment and extra damage. Haste must be active at start and at dispatch. Ordinary single attacks receive no grant.

Each application waits for participating After Damage links and reactions before proceeding. Continue, Choose New Target and Cancel remain available on a defeat pause. The host can use `/autofullattack stop` to cancel remaining work. Already applied damage stays committed.

### Reading routine bonuses

The read-only numbers show the planned attacks in order, including repetitions. Each compact entry uses the first native weapon bonus plus Hit Bonus plus Common Attack Bonus. Native sheet adjustments are included, including the sheet’s temporary attack field. Target modifiers, effect bonuses and dynamically granted Haste attacks are excluded. Advanced routines keep their configured native slots. A question mark indicates an unresolved component. Bonus calculation never writes a weapon or runs an action.

### Combat Maneuver components

Link a native Combat Maneuver weapon just like any other component. PFRPG rolls CMB against CMD. The maneuver uses the native grapple action and defaults to melee when unspecified. Applicable Power Attack penalties and configured CMB terms participate. Deadly Aim, automatic precision, critical multiplication and the implicit own-weapon damage link do not apply. Use an explicit On Hit link or Extra Damage only if appropriate. Each linked result waits for the normal application and reaction sequence. A 3.5E grapple uses the native opposed-roll workflow, which does not automatically establish success for a linked follow-up.

## Existing campaigns

Routines live in `pf1ad_routines`, separate from native weapons. New records use `compact=1`. Earlier records open in the advanced editor and retain native slots, offsets, repetitions, manual settings, Haste selection and Inherit, Replace or Disabled links. Their original adjustments keep their original meaning. Weapon links are sheet-relative and native structures are rebuilt at execution. Character settings use `pf1ad_combat`. Saving the new form switches to character-wide precision. Legacy weapon fields remain stored under `pf1ad_offense`. The old character dice text is retained in `legacydice`. Pathfinder mechanics stay disabled in 3.5E. No Minion, Power Words or Trigger Manager installation is required.

## Live test checklist

Compare both effect gears with a native spell effect on the default and an alternate theme. Check borders, title, controls and scrolling when resizing. Edit a condition and application mode, reopen and verify both. Compare native attack fields with 1, 4 and 12 signed routine bonuses at 75–200% scale. Each bonus uses the theme’s native slotted frame individually, so adjacent borders may differ from the continuous weapon strip. Check all four locked tooltips, independent switches, saved custom values after reopening and the result of one melee and one ranged roll. Automated layout tests do not render themes.

Use disposable campaigns. Record Unity and ruleset builds, extension versions, host and player chat, rolled clauses, resulting HP and remaining queue state. The Lua fixtures simulate UI and network callbacks. They cannot establish that Unity displays or delivers them correctly.

- [ ] Start PFRPG with only Auto Damage. Check version, the heading buttons, Action Links and multiplier, keyboard input, scrolling, resizing or scaling, and saving after closing and reopening the sheet. Compare an unconfigured weapon, Cast, direct damage and an NPC Full Attack with the prior release.
- [ ] Create two named routines. Open a 1.7 routine and duplicate a component with damage rows, move it, delete the copy and reload the campaign. Check identical weapon names, removed links, invalid multipliers, empty Replace, preview output and unchanged native fields.
- [ ] Run the Greatsword, Bite and off-hand examples. Test a capped ability and a negative bonus. Toggle each feat from the sheet and from the tracker. Check owned renewal and external one-round expiry, an opportunity attack, a triggered attack, a named numeric effect and preconfigured sheet modifiers. Check ranged touch with and without Geo firearm evidence.
- [ ] With Geo, flank on hit, then move an ally before damage and verify that only the next attack loses flanking. Test Flat-Footed, Uncanny Dodge, concealment, immunity, fortification, existing precision, 30 versus 35 feet, an increased range, Force and Skip. Disable Geo and repeat. Unknown distance must not grant finite-range precision.
- [ ] Confirm and fail critical threats, roll miss chance, then confirm a ×3 critical on the two-arrow example. Check one attack key, distinct damage keys, precision once, second row unmultiplied, immediate DR and resistance per roll, and After Damage on each application.
- [ ] Test Haste alone, with labeled +1, with the equivalent marker and with both. Check one full-bonus grant, template selection, retained penalties, skipped original-only rows, no grant on single attacks, removal before dispatch and late activation.
- [ ] Connect an owning and a non-owning player. Verify the owner can edit and request execution, the other player cannot, and the host rejects missing or multiple targets. Check Ask, Skip, Always, Off, tower privacy, duplicate delivery, disconnect and a second launch while busy.
- [ ] Enable TRM, Power Words and Combat Rewind. Block before attack and before and after damage. Nest another attack and an AoO. Decline individually and with GM Decline All. Check one continuation after the last hold, no duplicate state publication, no premature second arrow, and correct stored rolls. Heal or delete the target, then exercise Continue, Choose New Target and Cancel.
- [ ] Stop during a prompt and between rows. Confirm previously committed HP changes remain. Rewind after completion, verify no gameplay reaction fires during restoration and restart with current effects. Do not assume Rewind restores an in-flight queue or dice already in flight.
- [ ] Enable the unmodified Minion extension. Compare an NPC’s mixed attack, native offensive effects and precision clauses to the previous release. Repeat a PC routine without Minion. Run 3.5E separately and verify generic explicit links and adjustments, ordinary character and NPC rolls and the absence of automatic Pathfinder feats and grants.

- [ ] Check 4d6+4, flat 10, blank, categories and unlimited distance. Confirm flat precision is not tripled on a ×3 critical.
- [ ] Open the gear, edit a condition, duration and use mode, reload and verify metadata. Test Rage on and off, first swing miss, nonqualifying first weapon, nested attack, AoO, turn reset and Rewind. Check chat totals and privacy.
- [ ] Toggle PA and DA from the owning client. Advance two rounds, remove externally, reactivate and rewind. Verify single markers, no phantom reactivation, and correct button state after CT removal and re-addition.

- [ ] Check the sword, gear and two-step delete at different UI scales. Build 12 attacks, resize the sheet, reorder rows, modify BAB and a linked weapon and check wrapping and signs. Verify Custom → Next and Apply on both weapon types and both row controls.
- [ ] With a different target selected, drag onto a CT entry and then a map token as GM and as owner. Verify the entire routine follows the drop and the selected targets stay intact. Check removed and hidden targets.
- [ ] Mix a maneuver and weapon attacks against distinct AC and CMD. Check success, miss, natural 20, Power Attack, explicit follow-up, a blocking CMB reaction and resumption. Repeat in 3.5E with native grapple output.
