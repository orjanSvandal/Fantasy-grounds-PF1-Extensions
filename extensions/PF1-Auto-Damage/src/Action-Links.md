# Ordered Action Links

Auto Damage 1.15.2 supports PFRPG and 3.5E. Ordinary links work standalone. Install Resource Manager v2 to select afflictions and use registered resources.

## Set up an action

1. Open **Action Links** on a weapon, Cast, Damage or Effect action. The GM can also open it on an editable NPC combat sheet or its tracker entry. The tracker configuration takes precedence for that stage. Use **For all attacks** to restrict a row to one parsed attack label. Leave the ordinary damage row unfiltered if other attacks should retain their damage.
2. Select **On Hit**, **After Cast**, **After Effect** or **After Damage**, as available. Select an existing row or click **+ Add link**. Use **Choose Action**, **Roll & Link** or **Affliction**. Choose another attack to roll a new attack. Choose damage to keep the original target without another hit.
3. Click a row to edit it. Use **Up**, **Down**, **On/Off** and **Delete**. **Save** commits both stages. Closing discards the draft. A saved single link appears as one row on first use. Saving an empty list deliberately turns off that stage, including implicit weapon damage.
4. Use **Always** for automatic execution. In **Ask**, accept the linked chain for that hit or cast. A newly linked attack or cast can prompt again. The executing host handles prompts for player requests rebuilt on the host.

Each target has its own results. A child’s nested actions, immediate saves, effects and participating reactions finish before the next row. **Also on successful save** applies per Cast row. Ordinary After Damage rows require positive applied damage. Existing percentage conditions stay with the migrated row. After Effect follows the native result and delayed update boundary. It does not test whether an equivalent effect was already present.

## Full Attack shortcut

In the compact Full Attack window, use **Always** or **Conditional** between Hit Bonus and Ability. A single enabled saved On Hit link opens its Reactions configuration. For implicit damage, save the weapon link in Action Links first. Multiple links open the weapon editor so you can choose the row. The button shows Conditional if any row has a condition. Attacks without an On Hit link have no shortcut.

The condition belongs to the weapon link. Changes apply to every routine and single attack using it. This does not gate the attack roll or create a separate condition per swing.

## Conditional Action Links

1. Enable Trigger & Reaction Manager 0.3.0 or a compatible TRExternal v1 provider. Set Auto Damage on Hit to Always or Ask. Add a weapon, damage or spell link in the usual editor. Save and reopen before configuring a condition. For NPC attacks use the live tracker entry and select a specific, uniquely identified attack. An unfiltered NPC row can remain Always.
2. Click **Always** on the desired row. Configure timing, conditions, priority, usage and prompts in the Reactions editor. **Save** there binds the row. Closing an unsaved trigger leaves the row unchanged. A link cannot commit unrelated edits in either editor.
3. Click **Conditional** to reopen the bound trigger. Existing trigger edits save live. Turning a link off and back on leaves the trigger's own Enabled preference alone. Reactions processes conditional decisions separately from the ordered Always list. Ask applies only to remaining ordinary links.
4. If a trigger is deleted in Reactions or unavailable, the linked action stays blocked. Reopen **Conditional** to repair a missing trigger. For copied actions save the new list first, then bind new conditions. To deliberately remove a condition, select the link label and click **Reset condition** above the list, then **Sure?**. This takes effect immediately. Deleting a row and saving removes its attached trigger when the provider is loaded.

| Source | Timing and example |
| --- | --- |
| On Hit | Host comparison before chat. A higher-priority defence can change the hit. This is preliminary. Confirmation and concealment follow, so keep weapons needing confirmed critical multiplication or final injury on the ordinary damage path. |
| After Damage | Choose Before rolling, Before applying to HP or After resolution. A pre-roll link waits after native modifiers and before dice. Early triggers have no committed HP result. Final links can run at zero damage. |
| After Cast | Final per recipient, after required attack, spell resistance and save results. A successful save admits only rows marked **Also on successful save**. Failed attacks and failed penetration stop delivery. |

For example, keep a sword's own damage Always. Add a second action under After Damage, save and reopen, click Always and choose After resolution. With Power Words installed add a State condition using `[ACTION.DAMAGEAPPLIED] * 100 >= [BEFORE.T.HPMAX] * 30`. The comparison uses settled damage for this application. Ordinary After Damage rows retain their positive-damage requirement and legacy settings. After Effect remains an ordinary stage.

**Host limits.** Use a host-launched native roll, including configured player weapon requests rebuilt by the GM. Client-only resolution, already printed results, unverified manual rolls, unsupported skill or maneuver comparisons, private damage paths bypassing the host apply hook and untargeted areas cannot offer the corresponding conditional gate. Use the GM to launch these actions where possible. A ground point is available only if supplied on the host roll. Spell Targeting's standard preview does not publish its cursor through TRExternal. A personal or NPC sheet copy cannot stand in for the live NPC tracker binding.

## Poisoned weapon

Keep **This weapon’s own damage** first under **On Hit**. Add **Affliction**, select **Rustthorn Oil** from the catalog and leave DC blank for its normal DC. Choose an existing registered dose resource on that PC or NPC tracker entry, set cost to 1 and use **Spend on hit**. Leave **No resource** for an innate ability. A separate native action price on the same weapon is a separate charge.

| Outcome | Dose and exposure |
| --- | --- |
| Miss or unresolved attack | No charge or exposure |
| Hit, injury stopped by defenses | Spend one dose, no save |
| Verified physical wound | Spend one dose and request the native save |
| Save succeeds | Keep the dose spent |
| Save fails | Resource Manager resolves the immediate consequences and tracks the case |
| Insufficient resource | Skip that row and continue the other links |

Alternatively put the affliction in **After Damage** on the action actually rolling damage. This allows the save to finish before the next On Hit row. Configure a given exposure in one place. Two affliction rows intentionally request two exposures. A manually rolled damage action has no verified hit, so choose injury or delivery for payment.

- **Deliver on** can require a successful hit, completed damage application (including zero), verified injury, or completion of the triggering action. An injury definition always requires injury. Order a damage prerequisite before the row that needs it.
- **Spend on** checks hit, injury or acceptance of the delivery by Resource Manager. A spend condition must be met before paid delivery. Hit and injury costs are charged when the row is reached, even if its delivery condition fails. Skipped or cancelled rows never run. Changing the DC affects this exposure only.
- Host injury verification needs one qualifying physical channel with a matching wound increase after mitigation. An aggregate, mixed damage, a rider, temporary HP absorption alone, or missing native settlement evidence cannot prove injury. Split unrelated riders into separate actions. Separate Extra Damage cannot establish a new injury for the same attack.
- If Resource Manager is unavailable, saved rows remain visible and are skipped. Use its normal tools to create resources, define afflictions and adjudicate outstanding saves. A pending immediate save blocks the next row. Future ticks do not. Finish or cancel pending work before rewind. Stopping Auto Damage cannot reverse an accepted exposure or an already committed charge.
- Active owners may request catalog choices and launch their own configured weapons or effects on visible tracker targets. The host rebuilds these requests from sheet data. Client-only modifier stacks and private targeting extensions need a live check. Use the GM tracker editor for NPC resources. If the parser cannot identify the component reliably, check the native attack entry before relying on filtered links.

## Live Fantasy Grounds Unity checklist

- On both rulesets use a GM and an owning player. Reopen old links, edit and reorder rows, disable one, cancel and reopen. Verify scrolling, themes, UI scaling, weapon and spell editors and NPC controls with other extensions loaded.
- Test click, tracker and map drops, selected targets, a second player’s save, tower privacy and Ask/Skip. Compare native modifiers and targeting with unconfigured weapons. Test NPC sheet and tracker, two identical labels and a mixed Full Attack.
- Test miss, confirmation, concealment, temporary HP, complete DR, mixed damage and a separate rider. Compare charges and saves with the table. Try innate disease, a curse and a custom definition, exhausted resources, two exposures and a delayed future tick.
- Test a cast with resistance and save, a delayed effect, Roll & Link redraws, a nested attack and Before/After reactions including GM decline. Check defeat, retarget, continue and stop while waiting. Confirm no repeated attacks, payments or prompts.
- Attempt rewind during a save and after it finishes. Verify the restored resource balance, receipts, active cases, effects and pending work. Reconnect and repeat without Resource Manager. Check Spell Targeting, Skill Checks, Geo, Power Words and existing Minion turns.

### Conditional links in live play

- Check the row controls and selected-link reset on both rulesets at 80%, 100% and 125% scaling with different themes. Check long names, scrolling, multiple identical destinations, owner and non-owner windows, Save, Cancel, reset confirmation and reopening after reconnect.
- Use a full attack with two eligible weapons and a tracker NPC. Compare click and drop, miss, threat, confirmation, concealment, a higher-priority defence, GM decline and a one-use cost. The next swing must wait for all child actions.
- Pause each damage timing with a prompt. Check dice and wounds before accepting. Include DR, temporary HP, a zero result, a nested damage spell and a later heal. Verify the history and the absence of duplicate legacy prompts.
- Cast at several recipients with mixed SR and saves, including a remote player save. Check each opt-in, spell level, original targets and privacy. Try a ground-only spell with no recipients.
- Disable the trigger separately, copy the character, delete the trigger in Reactions, reload with and without TR, then restore a settled Combat Rewind checkpoint. Confirm blocked links stay blocked and no past action replays.
