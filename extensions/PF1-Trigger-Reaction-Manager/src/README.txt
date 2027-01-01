PF1 Trigger & Reaction Manager 0.3.0

Preview for PFRPG and 3.5E. Place this .ext in the Fantasy Grounds extensions
folder, enable it and add the reaction owner to the Combat Tracker. Open Combat
on the character sheet and click Reactions. The GM can use /trmanage on the
active combatant. Start with manual / test, Ask mode and /trtest hit 24.

The GM can inspect /trpending, respond with /trprompt ID or recover with
/trresume ID. Resolve waiting children first. Confirming a manual Ask starts it
and spends configured uses. Finish in the GM manual reaction window. Automatic
manual entries and missing provider fallbacks require Start reaction first.

Attack / before pauses a host roll after dice land and before chat and Auto
Damage. Choose preliminary to react to a hit or miss. Attacks already resolved
on a client are notification-only on the host.
Optional providers include Auto Damage 1.5.0, Skill Checks and PF1MapGeometry v1.

Add Native Condition for read-only IF and IFT predicates. The subject selects
the IF actor. Source and Target face each other. Owner faces Source, falling
back to Target when Source is absent or the owner. Power Words API v1 adds
Power Words Condition, for example [SOURCE.HD] > [OWNER.HD] - 5. The host
checks every required row. Saved expressions require a compatible provider.

Geometry with mountedStatus enables rider and mount selectors and the
Add Trigger > Mounted Combat preset. On the rider link a Skill Checks Ride action against
Stored Roll TARGET.TOTAL with target modifier +1 and no damage link. Enable
the preset after selecting the action. Only the active mount qualifies.

For a blind attack decision choose Always. Raise AC to check uses the
designated linked Skill Checks total before the native comparison.
GM /trpending lists /trdeny PROMPT ROW. Use /trdenyplayer PLAYER or
/trdenyall for pending choices and /traway on|off PLAYER for future ones.

State v1 is a host API. Test the active CT actor with /trstate health hp,
inspect /trpending, then /trstate off. Native observation is After only.
Use Combat Rewind 1.4.2 or newer for automatic restoration suppression.
See STATE.md in the source package for integration requirements.

Full guide, API, limitations and test plan
https://github.com/orjanSvandal/Fantasy-grounds-PF1-Extensions/tree/main/extensions/PF1-Trigger-Reaction-Manager

With Auto Damage 1.6.4, the host hands matching setter and effect
observations to the action for a single blocking State publication.
Other observations keep their existing timing. Search for State in Trigger...
Power Words State (2.2.1) compares BEFORE with PROPOSED or AFTER.
See STATE-SETUP.md in the repository for five recipes, current limits
and migration of old After Damage minimums.

Repeat source weapon attack accepts verified attacks and attributed direct
weapon damage. For Cleaving Finish use melee mode, Auto Damage 1.6.4,
Power Words 2.2.1 and Geometry 0.11.0+ with an open host map. Set active reach
for the weapon. Other enemy in reach lists eligible enemies in the
reaction window. Tick the reaction, choose an enemy if several appear
or Use CT / map selection, then confirm. Choosing an enemy ticks its row.
One enemy is preselected without ticking the row. No choice means no prompt.

With Geometry, Add Trigger offers Movement and Ranged Attack AoOs.
Minion Commander adds Stand Up from Prone for its declared actions.
Choose an owner melee attack and enable. Each uses the native AoO tracker.

External Action Links require an adapter in the owning extension. New
linked drafts have Save and Cancel. Existing rows use live edits. Disable
or delete to block dispatch, never to authorize unconditional execution.
