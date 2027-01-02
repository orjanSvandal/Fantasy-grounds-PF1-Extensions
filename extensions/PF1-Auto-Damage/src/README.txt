PF1 and 3.5E Auto Damage 1.15.0
===============================

Replace the earlier Auto Damage .ext in the Fantasy Grounds Unity
extensions folder. Enable
"Feature: PF1 and 3.5E Auto Damage" when loading a PFRPG or 3.5E campaign.

Optional Conditional Action Links require Trigger & Reaction Manager 0.3.0.
Save the action list, reopen and click Always beside a saved row. Save
the trigger to bind it. Conditional rows remain blocked without the
provider. See Action-Links.md for timing and host limitations.

On Actions, use Settings below the Weapons heading to set character-wide
Sneak Attack damage, distance and category, plus PA and DA formulas.
Click Sneak Attack to cycle Auto, On, Next Hit and Off in PFRPG.
On and Next Hit supply the opening. Immunity, concealment, configured
damage and range checks still apply. Misses leave Next Hit armed.
Modify standard formula unlocks one feat at a time. Turn it off to keep
custom expressions for later. Additional effects remain editable.
Use the PA and DA toggles for persistent one-round activation. Edit the
weapon multiplier below native damage. Click + Full Attack to configure
a routine. Attack # follows the configured row order, including after moves.
Click the sword for one selected target or drag it to a token or CT
entry. Double-click a bonus or drag it to a target for that attack only.
A single attack keeps its links and never grants a Haste attack.
The gear edits the routine. Hit Bonus adjusts the first weapon
bonus. Custom multipliers offer Apply or Next. PFRPG Combat Maneuver
weapons use CMB against CMD and require explicit links for damage.
Use the Extra Damage gear for multiple weapon links, combined or separate
applications and optional critical multiplication. For Manyshot, repeat the
bow separately with multiplication off. Use Geo 0.12.1 for combined PBS.
The host handles rolls and prompts. Old routines retain advanced editing.

See Combat-Settings.md for examples, supported overrides and a live test
checklist. PF1-Auto-Damage-Action-Data-API.md includes mechanics v1.
No Minion or Geometry installation is required. Without current geometry
Auto Damage cannot infer flanking or measure ranged distance.

Direct damage from a host-built PC weapon or parsed NPC component can
supply melee or ranged State metadata without a hit. Trigger Manager
0.1.16 accepts that weapon reference for a fresh attack.
See the packaged Action Data API for the new weaponKey field.

In Options, set Auto Damage on Hit to Ask, Always, or Off. Ask is the
default and offers the linked action after each qualifying hit or cast.
Always starts the action immediately. Skip or closing the prompt ends
that follow-up. After Damage links run automatically when damage applies
in either Ask or Always. Off disables the automation.

To check the installation, choose Always and drag an attack onto a target
in the Combat Tracker. A hit rolls the selected damage. The optional
/pf1adstatus diagnostic reports startup, the native damage builder, the
current mode and the latest decisions for attacks and damage.

Action Links
------------

Open Action Links on a weapon, Cast, Damage or Effect action, or as GM
on an NPC or tracker entry. Select a stage. Click a row to edit it or
+ Add link to append. Use On/Off, Up, Down or Delete and then Save.
Old links open as single rows. Each row waits for its nested work.

For a poisoned weapon keep its own damage first under On Hit. Append an
Affliction from Resource Manager v2. Choose injury for delivery, select
a resource, set cost to 1 and choose hit for spending. Leave No resource
for innate poison. See Action-Links.md for conditions, ownership,
limitations, NPC setup and a live test checklist.

Use
Choose Action to select a specific action on the same combatant's sheet.
Available Cast and Damage actions from the spell you are editing appear
first. Search by name or filter for weapons, spells and abilities, or a spell
level. Each stage uses the combatant and target from the initiating roll.

* Weapon, On Hit. Choose this weapon's damage, another weapon attack or
  damage, a spell Cast or Damage action, or None.
* Spell, On Spell Hit / After Cast. Choose a weapon attack or damage,
  a spell Cast or Damage action, or None. The spell's Attack button
  uses the result of that single attack. Use the full Cast action to
  include spell resistance and save checks as applicable. Tick Also link
  on a successful save to run the same link on either save result. The
  link still requires any applicable attack and spell resistance checks
  to succeed. Leave the box clear for a spell that should link only on
  a failed save or when it has no save.
* Weapon or spell Damage, After Damage. Choose a weapon attack or damage,
  a spell Cast or Damage action, or None. Use Power Words State in Reactions
  for thresholds. Saved numeric minimums migrate with Trigger Manager
  0.1.16 and Power Words 2.3.0. The old value stays as a fallback. When
  On Hit or On Spell Hit points to a different damage action, configure
  After Damage on the damage action that actually rolls.

Save + Edit Damage opens the linked damage action's settings directly.
A Weapon Attack link makes a new attack roll. A Weapon Damage link rolls
that weapon's damage for the existing hit. Saving a link that creates a
cycle is blocked. A path may nest up to 20 actions. Siblings may repeat.
Each context has a safety limit of 512 child dispatches. Fantasy Grounds still shows the native rolls in chat.

For automatic half damage, configure Half on Save on the native Cast
action, link to the Damage action under that same spell, and tick Also
link on a successful save. Use the whole Cast. The ruleset applies its
normal save outcome to that spell's damage, including Evasion.

Roll & Link
-----------

Open Roll & Link beside Choose Action in the desired section of Action
Links. Enter a dice expression such as 1d8, 2d6+1, or 1d100. Add inclusive
From and To ranges and use Choose to select each range's follow-up. For
a single result, enter the same value for From and To. An unlisted result
does nothing. Use Done, then Save in Action Links to apply the table.
The table rolls separately for each target of the trigger. The roll
leaves the modifier stack alone.

Choose Roll again and enter how many new results to draw when that range
matches the first roll. A further Roll again result retries the current
draw. The new results are independent and can choose the same action.
Use one extra roll if a result should simply be rerolled. Overlapping
ranges are rejected and retries stop at a bounded number of rolls.

For a Prismatic Spray setup, create a main Cast with no attack or save and
the spell's normal resistance setting. Give it a 1d8 table. Add one row
per result from 1 to 7 and select the corresponding Cast or Damage action
on the caster's sheet. Use Roll again with 2 extra rolls on result 8.
Configure each ray's save on its own Cast. The original Cast can handle
spell resistance once per target. In that case set those ray Casts to
SR Not Allowed so they use their own saves without another SR check.
Select the creatures in the cone and use the main Cast button. Dragging
the main Cast onto a creature runs the table for that one target.

Each selected Cast runs with that target using the native spell actions.
Use its own Action Links for follow-up damage. For a ray with a save for
half damage, enable Also link on a successful save on the ray's Cast and
link to that ray's Damage action. With Power Words, add ONCAST rows to the
ray for effects on the configured save result.
Choose Always in Auto Damage on Hit for automatic execution. In Ask,
accepting the table rolls it and starts its chosen actions. Subsequent
hit or Cast links follow the usual Ask setting.

Follow-up saves and Skill Checks
--------------------------------

Create a spell or ability with the desired saving throw and DC. Open
Action Links on the Damage action and choose that spell's Cast as the
After Damage link. Configure a percentage condition under Reactions.
Replace retired save or Head Shot shortcuts with native Cast actions.

With PF1 Skill Checks 1.4.5 enabled, a successful Attack Check such as
Feint runs the same On Hit link as a weapon or spell attack. For a full
Cast, any required spell resistance and saving throw also resolve first.

NPC attacks
-----------

Drag an attack from the NPC's Attacks section of the Combat Tracker onto
the target's token or Combat Tracker entry. The dragged NPC supplies the
attack and damage even when another combatant is taking its turn. For a
native Full Attack drop, each attack uses the creature you dropped it on.
You can also drag the attack from the original NPC sheet.
You can also select one target for the NPC and double-click its attack in
the tracker. Use the attack portion of the entry to check for a hit first.

Enter NPC attack text in the native attack format to pair attack and damage.
Roll damage manually for ambiguous stat-block attacks or defenses resolved
by another extension that redirect the hit to a different target.

Full Attack
-----------

When Ask or Always is enabled, a single-target PC or NPC Full Attack
with linked damage resolves each attack in order, including its defenses
and damage. The executing peer gets a choice if a hit causes the
target to become Dying or kills it outright and another attack remains.

* Continue Attacking spends the remaining attacks on the same creature,
  including if a subsequent hit kills it while it is already Dying.
* Drag to New Target resumes as soon as you drop the button on a different
  token or Combat Tracker entry.
* Cancel or closing the window stops the remaining attacks.

If the creature leaves the Combat Tracker as damage is applied, choose
another target or cancel. Each choice keeps the attacks already resolved.
For a stalled routine, /autofullattack next advances or reopens a pending
choice and /autofullattack stop ends the routine. The GM can also use
/autofullattack to start the active NPC's routine.

Temporary Action Data
---------------------

Other extensions can use PF1AutoDamageData to read an actor's latest
resolved action while the action context is active. Each context follows
native rolls, links, and confirmations. After Damage uses the same applied
damage and pre-hit HP values. This feature also observes native rolls when
Auto Damage on Hit is Off.

See PF1-Auto-Damage-Action-Data-API.md for the API, examples, data fields,
multiplayer visibility, and the /pf1adcontextdebug command.

1.4.1: Empty native Cast announcements no longer overwrite the latest
resolved roll in the temporary action data register.

With Trigger & Reaction Manager 0.1.16, health proposals and committed
health, effect and condition events can pause linked actions and Full
Attack. Power Words 2.3.0 can evaluate the captured values on the host.
Existing After Damage percentages still work. See the packaged action
data API for timing, configuration and saved trigger migration.

A repeated weapon attack uses a fresh first attack with the same weapon
or NPC component. It needs a live verified key or direct weapon key.
For Cleaving Finish use Trigger & Reaction Manager 0.1.16 and choose
the other enemy inside the reaction window. Normal CT targeting stays intact.

Use compact executable choices and single-profile lookups with Resource Manager 2.2. Older providers retain their existing catalog path.

Energy Drain in PFRPG requires Resource Manager 2.3 or later with energyDrain support and an NPC executor that supplies the recognized attack profile. A hit can drain levels even without wound damage. Check the tracker for individual levels and their later saves. Resolve unsupported attacks manually. See the Energy Drain section of PF1-Auto-Damage-Action-Data-API.md for the caller requirements.
