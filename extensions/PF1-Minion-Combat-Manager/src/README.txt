PF1 Minion Combat Manager 0.10.4
For generated abilities add Auto Damage 1.12.0, Resource Manager 2.1.1
and Spell Targeting 1.34.0. Press A on a host CT row or /mcm abilities
for the active NPC. Review reported omissions. Use the generated Cast,
not the separate damage button, for Breath Weapon. See Ability-Automation.md
in the repository for opt-in abilities and live checks.
Host test build for PFRPG. Enable Map & Geometry Manager 0.12.1, Auto Damage
1.9.0 and Trigger & Reaction Manager 0.1.18. Add Skill Checks 1.6.3 for
Acrobatics and Feint. Use Auto Damage Always for unattended turns. Open a square-grid
map and refresh Geometry manually after door or toggleable wall changes.
Power Words 2.3.0 is optional. Select a template directly in Minion Control.
Use +N to expand grouped alternatives, including Power Attack and Deadly Aim.
Geo handles enabled range, firearm Touch AC, cover and flank modifiers.
M changes hostile NPC control. Semi-automatic and automatic use the same
tactics. Hover for estimates and route previews. An asterisk marks incomplete
data. Use Tactics beside the initial dropdown. More choices continues the search.
Check special weapons, terrain, armor,
conditions and precision effects manually. No live FGU verification yet.
Pause waits for a safe boundary. Abort or /mcm stop returns manual control.
Native actions may still finish. A missing timer disables automatic timeouts.
Use /mcm acro on or /mcm acro off for focused Acrobatics diagnostics.
Use /mcm debug on or /mcm debug off. See README, DEPENDENCIES and TESTING.

INT selects High, Moderate, Low, Animal or Mindless initially. GM choices
override this. Defeat means -1 HP. Review migrated settings before use.
Utility templates consider Acrobatics without a skill threshold. Only
threatened departures cost extra movement. Inspect risk before confirming.
Trip, Dirty Trick (Blinded), Feint and Grapple use native rolls. Melee slot
replacement, Finesse CMB and Feint replacement share one Homebrew switch.
It starts on. Saved choices persist. Ignoring reverse Trip starts off.
Check special AoO registrations, grapple effects and maneuver modifiers with
the GM. Movement triggers alone do not authorize standing or maneuver AoOs.
See SCORING.md and DEPENDENCIES.md in the source package for limits.

Use Maneuvers in the picker to inspect all eligible sequences from the search.
Combat Maneuvers Never Provoke AoO is off by default under Homebrew.
Ranged opportunities require configured TRM reactions. See DEPENDENCIES.md.

Reset reads the encounter again. Back returns to Minion Control.
Incapacitated actors skip automatically. Provocations affect ranking.
Randomized Tactical Selection defaults off. When enabled, choose uniformly
among up to 3 groups within 15% of best. Optional maneuver preference uses
25% independently and excludes Feint. Semi-automatic waits for your click.
See README.md, SCORING.md and DEPENDENCIES.md in the source repository.

Optional Combat Rewind 1.6.1 pauses on host offers. Decline to retain
the choice or Resume. After a successful rewind only use /mcm fresh for
a verified unspent turn after all actions settle. Otherwise play manually.

Configure separate TRM opportunities for movement, ranged attacks and
standing up. A safe route excludes eligible registered movement AoOs.
General Leave notifications can still fire during a legal five-foot step.
After restoration the active NPC's M control offers Re-evaluate Turn
for a confirmed unspent turn. The picker shows Acrobatics speed per guard.

Automated rolls ignore prepared GM keys and the manual modifier stack.
Use Manual mode for hand-adjusted turns. Feint and Acrobatics need the
optional Skill Checks 1.6.3 roll scope. The Haste marker indicates one
additional copy of the first printed attack on eligible full routines.
Check unlabeled pre-buffed stat blocks before automating them.

On an active hostile NPC, double-click a CT or sheet attack with one target,
or drop it on a CT entry or token. Multi-target attacks remain native.
Ctrl + double-click reviews remembered choices. Vital Strike requires an Attack
action. Use Auto Damage 1.9.0 for Manyshot and resolved hit
history. Enable Geo automatic range for Point-Blank Shot. Do not duplicate
Rend, Grab or plus Trip with custom triggers. Charge and Pounce require Geo.
Review partially restored rounds manually after Rewind.

Charge (Pounce) on a manual melee Full Attack applies to this roll sequence
only. The GM handles movement. Remember never saves the charge checkbox.

Manyshot is automatic on the first qualifying bow attack of a Full Attack.
Both arrows share a hit. Only the first can crit or deal precision damage.
Hover over Charge, Pounce and Double Move to inspect their routes.
An explicit Staggered special quality supplies the native CT condition.

Grappled NPCs may attack, escape by CMB or Escape Artist (Skill Checks),
or reverse an unpinned hold. Constrict follows successful grapple checks.
An observed opening grapple can grant the printed Rake pair once.
Avoid duplicate triggers. See the repository README for supported syntax.

Reuse an equivalent Resource Manager 2.2 standard profile when registering a new NPC rider. Forward the source DC through the existing Auto Damage delivery override. Keep existing campaign profiles and older providers working.

Rapid Shot is optional on verified ranged Full Attacks. Ambiguous printed
attacks stay as written. Use an exact hostile CT source and one opponent
for manual options, even out of turn. Energy Drain uses Auto Damage
1.14.0 and Resource Manager 2.3.0. Mark the attack and supply levels
and DC in Special Attacks. Manual printed Rapid Shot keeps Deadly Aim
available. Only manufactured melee slots accept maneuver replacements.
Provider-triggered attacks may bypass Minion ability damage classification.
