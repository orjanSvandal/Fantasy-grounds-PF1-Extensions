# Configuring State reactions in Fantasy Grounds

Use PF1 Trigger & Reaction Manager 0.1.19 on PFRPG or 3.5E. For all examples load Power Words 2.2.1, Auto Damage 1.6.4 in Ask or Always mode and Map & Geometry Manager 0.11.0. Open the map on the host for reach checks. Only the examples using those services need them. Back up a saved campaign before upgrading.

Put the owner on the Combat Tracker (CT). Open **Combat → Reactions** on the owner's character sheet. For an NPC the GM can activate its CT record and run `/trmanage`. Choose **Add Trigger → Blank reaction** unless using a preset. Name the row and leave **Automatic** clear for Ask. Choose **Trigger...** and search for **State**. Set **Responsible** (SOURCE) and **Affected** (TARGET) relative to the owner (SELF or OWNER). All accepts unknown attribution. Self requires an actual match. The separate **Action target** controls whom the response affects.

Use **Add condition → Power Words State** once per comparison. All rows must pass on the host. **Power Words Condition** is the existing live-only choice. Enable after configuring. Zero use limits mean unlimited. Leave result handling unchanged unless specifically cancelling a proposal. Verify saved fields by reopening Edit.

## 1. Cleaving Finish

1. On the attacker choose **Add Trigger → Cleaving Finish**. Without all three services the menu marks the template setup only. You can prepare the disabled definition and enable it when the integrations are ready. Alternatively configure the following fields on a blank row.
2. Choose **State / After / HP**, Responsible **Self**, Affected **Enemy**. Use three **Power Words State** rows.
   * `[BEFORE.T.HP] >= 0`
   * `[AFTER.T.HP] < 0`
   * `[ACTION.VALUE:MELEE] = 1`
3. Choose **Action link... → Repeat source weapon attack** and **Action target → Other enemy in reach**. Leave the ordinary Range limit Unlimited. That filter would limit the triggering event, while this destination checks the new target. Set **Round** to 1, leave AoO unchecked and enable Ask.
4. Set the attacker's active Geometry reach profile for the weapon, including any minimum reach. Keep the host map open and refresh its geometry after wall or door edits. The prompt list leaves CT targets alone. Alternatively, choose **Use CT / map selection** and target exactly one other eligible enemy for the reaction owner before confirming. The original victim may remain targeted and is ignored. An empty, invalid or ambiguous CT choice declines that row. Changes you make to native targets remain in place. With no other eligible enemy there is no offer. With one, the window selects it. With several, click the desired enemy under the reaction. The current target remains visible next to the list. Clicking a target ticks this reaction. A preselected enemy leaves your saved checkbox unchanged. Check the row and choose **Confirm**, or untick it to decline. Save Choices remembers only the checkbox.
5. The host rechecks visibility, hostility, reach and cover before launch. A missing or invalid choice cannot redirect to a different enemy. Normal cover may modify the attack, total cover blocks selection. The repeat uses a new die and the same weapon's first attack bonus. After the linked action finishes, any original Full Attack continues with its ordinary downed-target decision.

The preset tests one editable HP crossing. Change it for your table. Later healing cannot erase it. The host needs a verified linked attack or a directly rolled weapon damage action attributed by Auto Damage 1.6.4. Use the native weapon damage button or a paired parsed NPC component. This does not establish a hit. Add a separate verdict requirement if your rules need one. Client-only evidence, generic damage and manual HP edits cannot authorize replay. Use /trdebug on for host rejection reasons. If the host map is recalculating, one retry follows the normal Geometry delay. This repeats the attack with a fresh roll using its source action. It does not classify a weapon by label or adjudicate additional feat restrictions. For a specific record add **Weapon record** with the exact source-relative path, or **Attack label** for an exact reported label. Labels can be shared by different attacks.

## 2. Greater Trip and general Prone reactions

There is no reliable Trip-to-Prone attribution or pre-Prone gate in the current producers. No automatic Greater Trip preset is offered. For a GM-verified opportunity use this broader Ask configuration on **each** eligible reactor.

1. Choose **State / After / Named condition**, enter `Prone` in **Condition**, Responsible **All**, Affected **Enemy**.
2. Add **Power Words State** rows `[BEFORE.T.CONDITION:Prone] = 0` and `[AFTER.T.CONDITION:Prone] = 1`. Set **Range to → Target** and **Active reach**.
3. Select the owner's melee **weapon attack** in **Action link...**, choose **Event target**, tick **Consume an attack of opportunity**, leave other limits zero, keep Ask and enable.
4. Check the actual manoeuvre result, acting tripper and eligibility before confirming. Decline unrelated Prone changes. Use Responsible **Self** only when a producer identifies this reactor as the responsible actor. That will exclude manual edits and other trippers.

PFRPG's separate CMB preliminary hit applies to manoeuvres generally. An adjacent CMB and Prone observation cannot establish causality. A producer would need to identify the successful manoeuvre, source, victim, action ID and the resulting condition write in one verified envelope. For a pre-commit choice it must also provide the proposed transition and await the continuation before applying Prone.

## 3. Generic HP threshold

1. Choose **State / After / HP**, Responsible **All**, Affected **Self**.
2. Add `[BEFORE.SELF.HP] > -5` and `[AFTER.SELF.HP] <= -5` as separate **Power Words State** rows. Replace both numbers with your threshold. Optionally add a status comparison or a live Native Condition.
3. Use **Manual resolution**, **Reaction owner**, Ask, **Round** 1 and enable. A manual CT edit can prompt, with no action sequence to hold. For an early warning on supported Auto Damage operations instead choose **State / Before / HP** and change the second tag to `[PROPOSED.SELF.HP]`. This waits before mitigation and does not promise that the final HP will cross the threshold.

## 4. Effect activation

1. Choose **State / After / Effect Activation**, Responsible **All**, Affected **Self**.
2. Add **Power Words State** rows `[BEFORE.T.ACTIVE] = 0`, `[AFTER.T.ACTIVE] = 1` and `[AFTER.T.LABEL:Prone] = 1`. Use the entire CT effect label. This checks an existing row changing from disabled to active.
3. Choose **Manual resolution**, **Reaction owner**, Ask, no usage limits and enable. To detect insertion instead choose **State / After / Effect Added or removed** with `[AFTER.T.PRESENT] = 1` and the label comparison. For removal test PRESENT equal to 0 and use BEFORE for the label. For effective condition membership use the Named condition recipe above.

## 5. Applied damage as a percentage

1. Choose **State / After / Any health**, Responsible **All**, Affected **Self**. This includes pure temporary HP loss and nonlethal damage.
2. Add **Power Words State** rows `[BEFORE.T.HPMAX] > 0` and `ACTION.DAMAGEAPPLIED * 100 > BEFORE.T.HPMAX * 25`. This tests strictly more than 25% of maximum HP.
3. Choose **Manual resolution**, **Reaction owner**, Ask, **Round** 1 and enable. For automatic execution select a suitable owner action and tick Automatic.
4. For over half ordinary pre-hit HP use `BEFORE.T.HP > 0` and `ACTION.DAMAGEAPPLIED * 100 > BEFORE.T.HP * 50`. A fixed amount uses `ACTION.DAMAGEAPPLIED > 10`. A live comparison can use `ACTION.DAMAGEAPPLIED > [OWNER.HD]`. Applied damage requires the committed Auto Damage report. Missing data blocks the row.

### Existing After Damage links

On host load or first supported application, eligible saved numeric thresholds become automatic **After Damage / ...** rows on the source. Edit their Power Words conditions there. Keep the underlying link configured in Auto Damage. It still supplies the exact action, Roll & Link table, target, chain protection and delivery. Do not create a second matching link. The row approves the existing follow-up after the State queue finishes. A disabled or deleted approval does not authorize the mapped route. To retire a link across all setups, select None in Auto Damage.

The old minimum was inclusive and included temporary HP. At 50% the rows are `ACTION.DAMAGEAPPLIED > 0`, `ACTION.HPBEFORE > 0`, `ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50`. Zero needs only positive applied damage. The original setting remains as a compatibility fallback without the integrations or on unsupported private routes. Changes to expressions cannot be translated back to that fallback. Legacy save shortcuts still need explicit conversion to an executable link.

## Reading historical expressions

* BEFORE means captured input. PROPOSED is the incoming estimate before native mitigation. AFTER is the actual committed readback. Only participating producers pause. Manual CT edits are After observations.
* T and S abbreviate TARGET and SOURCE. SELF and OWNER identify the reaction owner. A different owner's health can be sampled at the native setter, but manual edits and proposals can lack projections for other actors. `[OWNER.HP]` is live. Missing history never reads live values. Ordinary live restrictions are rechecked before execution.
* Health fields include HP, HPMAX, TEMPHP, HPEFFECTIVE, NONLETHAL, WOUNDS and e.g. `[AFTER.T.STATUS:Dying] = 1`. Use the native status text. CONSCIOUS requires an explicit boolean from a producer. No generic HP rule supplies it. Conditions, effects and health are distinct snapshots.
* ACTION.TOTAL and ACTION.MODIFIER describe the reported action. After can also expose `[ACTION.VALUE:RANGED]`, `[ACTION.VALUE:attackTotal]`, `[ACTION.VALUE:critical]`, `[ACTION.VALUE:HPREDUCTION]` and other exact numeric or boolean keys. Use the editor's exact text conditions for attack label, weapon properties, weapon, spell or damage record paths and mechanism. A spell record requires actual spell provenance.
* Historical values expire when the continuation returns. The GM can use `/trpending`, `/trdeny PROMPT ROW`, `/trdenyplayer PLAYER`, `/trdenyall` and `/traway on|off PLAYER`. Denial does not spend a use.
