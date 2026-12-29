# Skill Checks changelog

## 1.6.4

- Place the framed Attack Check button beside the Cast modifier and weapon attack count. It precedes Action Links when both are installed.

## 1.6.3

- Allow callers to correlate a public check with its native rolls even when the engine schedules dispatch after execute returns. The optional scope has no effect on modifiers or verdicts.

## 1.6.2

- Give Attack Check a separate row above the Cast attack section so it leaves the selector and other extensions clear.

## 1.6.1

- Show linked skill comparisons in native result chat, including Reverse Roll, rolled modifiers, totals and the final verdict. Respect result visibility settings.

## 1.6.0

- Extended execution API v1 with standalone skill and ability rolls, optional targets, numeric DCs and previously resolved totals. Direct values work without Auto Damage.
- Added native skill and ability defenses, static rolls, strict comparisons and reverse actors for direct requests. Standalone callbacks return the total after applicable native reactions.

## 1.5.0

- Added the host-side `PF1SkillChecks.execute` API for skills, abilities and saved checks, including Acrobatics versus CMD. Callers receive a single final result after reactions, cancellation or an execution error.
- Added the packaged API guide and a regression test for concurrent requests, native roll dispatch and delayed reactions.

## 1.4.12

- Added Dice to + Term on Roll and Against. Each alternative resolves its own dice before the highest total wins, including in Static DC mode.
- A skill paired with a d20 uses the native skill roll and applicable effects.

## 1.4.11

- Added **Attack Check** to the native Cast Action Attack selector in PFRPG and 3.5E. Saving a check selects it automatically.
- Switching to **None** or a native attack keeps the configuration available. Previously active checks carry over to the new option when the Cast Action editor opens.

## 1.4.10

Imported the existing package into the source repository with its original version and contents.
