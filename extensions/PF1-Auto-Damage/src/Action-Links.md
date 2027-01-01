# Ordered Action Links

Auto Damage 1.13.0 supports PFRPG and 3.5E. Ordinary links work standalone. Install Resource Manager v2 to select afflictions and use registered resources.

## Set up an action

1. Open **Action Links** on a weapon, Cast, Damage or Effect action. The GM can also open it on an editable NPC combat sheet or its tracker entry. The tracker configuration takes precedence for that stage. Use **For all attacks** to restrict a row to one parsed attack label. Leave the ordinary damage row unfiltered if other attacks should retain their damage.
2. Select **On Hit**, **After Cast**, **After Effect** or **After Damage**, as available. Select an existing row or click **+ Add link**. Use **Choose Action**, **Roll & Link** or **Affliction**. Choose another attack to roll a new attack. Choose damage to keep the original target without another hit.
3. Click a row to edit it. Use **Up**, **Down**, **On/Off** and **Delete**. **Save** commits both stages. Closing discards the draft. A saved single link appears as one row on first use. Saving an empty list deliberately turns off that stage, including implicit weapon damage.
4. Use **Always** for automatic execution. In **Ask**, accept the linked chain for that hit or cast. A newly linked attack or cast can prompt again. The executing host handles prompts for player requests rebuilt on the host.

Each target has its own results. A child’s nested actions, immediate saves, effects and participating reactions finish before the next row. **Also on successful save** applies per Cast row. Ordinary After Damage rows require positive applied damage. Existing percentage conditions stay with the migrated row. After Effect follows the native result and delayed update boundary. It does not test whether an equivalent effect was already present.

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
