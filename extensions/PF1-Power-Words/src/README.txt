PF1 and 3.5E Power Words 2.3.0 — Stat-Based Effects
==================================================

Replace the older .ext in the Fantasy Grounds extensions folder. Enable
Feature: PF1 and 3.5E Power Words in a PFRPG or 3.5E campaign. Add the rules
you want to normal Effect actions or Combat Tracker effect templates.

Statistics and tests
--------------------

Use [S.STAT] for the source or [T.STAT] for the recipient. A tracker
effect without a source uses the recipient for both roles.

HD           Total Hit Dice. PCs use the sheet's total level. NPCs use
             the number of dice in the HD expression, including combined
             pools such as 5d8+4d10+59, which is 9 HD.
BAB          Base attack bonus.
RANKS:name   Recorded skill ranks, e.g. [S.RANKS:Knowledge (Arcana)].
CL:name      Recorded spell class caster level, e.g. [S.CL:Wizard].
LVL          Total character level for a PC. The native [LVL] tag also
             reads this value for the source PC inside a stat formula.
HP           Remaining HP before temporary HP, including negative HP.
HPMAX        Maximum HP.
TEMPHP       Current temporary HP.
HPEFFECTIVE  Remaining HP plus temporary HP.
LIVING       1 for living creature types, 0 for constructs and undead.
STR, DEX,    Ability scores on the creature's record. For example, a
CON, INT,    creature with Intelligence 16 has [T.INT] = 16. [INT]
WIS, CHA     without a prefix is the source's native ability modifier.

APPLYIF evaluates a comparison as the effect is applied. Put each
required comparison in its own APPLYIF component. Use <, <=, >, >=,
=, ==, != or ~=. A recorded ability score of 0 or a dash counts as 0.
An unavailable statistic skips the effect and reports the missing value
to the host.

Mindless; APPLYIF: [T.INT] = 0; AC: -2
Animal Intelligence; APPLYIF: [T.INT] >= 1; APPLYIF: 2 >= [T.INT]; ATK: -2
Greater HD; APPLYIF: [T.HD] > [S.HD]; STATDUR: 1; Shaken

Add each separate label to an Effect action. Apply it to a target to
run its tests. The Animal Intelligence test matches scores of 1 and 2.

Math expressions
----------------

Use Fantasy Grounds' {_ ... _} notation for arithmetic. Use +, -, *, /,
// and parentheses with stat values. / keeps fractions and // rounds the
division down. The comparison [T.HD] >= {_ [S.HD] / 2 _} requires 5 HD
against a source with 9 HD. With // the threshold is 4 instead.

Guard; APPLYIF: {_ [T.HPMAX] / 2 _} > [T.HP]; AC: {_ [S.HD] // 2 _}

Fantasy Grounds evaluates ordinary expressions such as {_ [LVL] + 2 _}
in effect modifiers. Power Words resolves expressions containing its
scoped statistics or named rolls once the source and recipient are known.
The resulting effect uses its native duration, visibility, and application
settings. STATDUR overrides the duration in rounds.

Durations and Cast
------------------

STATDUR sets the duration in rounds. 0 is permanent. A positive duration
is rounded down to at least one round. With STATDUR omitted, use the
duration you set in the native Effect action editor. A STATDUR expression
can include dice, such as STATDUR: {_ (1d4 + 1) * 10 _}. One minute is
10 rounds.

ROLLVAR: FIRST = {_ 2d4 _} gives a roll a name. Use [FIRST] in another
expression, such as STATDUR: {_ [FIRST] + 1 _}. Repeat the same
definition on each affected row to share the roll for this target and Cast.

Add ONCAST to an Effect action under the same spell or ability as the
Cast action. Drag the main Cast button onto a target in the Combat
Tracker or map, or select targets and click Cast. Native attack, spell
resistance and saves determine which effect rows run for each target.

ONCAST: RESOLVE   Run after a valid cast with no save or a failed save.
ONCAST: FAILSAVE  Run only when the target failed its saving throw.
ONCAST: PASSSAVE  Run only when the target succeeded at its saving throw.

With Spell Targeting 1.31.0, choose Normal, Enemies only, Allies only
or None on the Cast action. An exempt target still needs a successful
attack and spell resistance check when applicable. Only ONCAST: RESOLVE
can run for it. Other targets use their own save results. Spell Targeting
is optional.

The effect uses its normal Targeting setting. Choose Self for a bonus
that should apply to the caster after a successful Cast. On a triggered
effect, [T.STAT] still refers to the creature that the spell resolved against.

You can also use normal Effect buttons or drag an effect to a target.
In that case you select when it applies, and APPLYIF checks its stats.
Use the native action or an effect template to apply the effect. Editing
the label of an existing Combat Tracker row does not trigger application.
The /pf1statstatus command shows which application paths are available
and the latest Cast and effect decisions in the host's chat.

Use CoreRPG's IF and IFT for modifiers that should depend on conditions
at roll time. IFT checks the target of that roll. APPLYIF checks the
recipient once when applying an effect. The standard effects parser uses
the resulting label for rolls.

DEATHEFFECT uses the ruleset death threshold. It checks death immunity,
Death Ward and Pathfinder regeneration. If Pathfinder Death Ward grants
a save where the spell otherwise grants none, the host adjudicates that
save. Add conditions and choose when to apply DEATHEFFECT just like an
ordinary effect.

Open EFFECT-EXAMPLES.txt for complete Power Words and Color Spray labels.
Version 2 reads the Effect rows you configure for each of these spells.

State Change integration for extension authors
---------------------------------------------
The host can use Power Words State conditions with Trigger & Reaction
Manager State v1. For example, require BEFORE.TARGET.HP >= 0 and
AFTER.TARGET.HP < 0 in two powerwords_state rows on a health After event.
Use PROPOSED in a Before event. Ordinary Effect actions have no event ID.
See the Power Words API.md in the source repository for the Lua interface,
capture requirements and damage percentage examples. Existing Auto Damage
links still use their saved settings.
