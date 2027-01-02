# Auto Damage changelog

## 1.15.2

- Anchor Action Link controls from the right edge so the label leaves room for Always/Conditional beside On/Off. Reset now acts on the selected row above the list.
- Open inherited weapon On Hit conditions from compact Full Attack rows. Multiple links open the weapon editor for selection. Existing link identities and execution are unchanged.

## 1.15.1

- Fix invisible saved and newly added Action Link rows in weapon and spell editors. The shared row now declares anchor targets first and places Always/Conditional immediately left of On/Off.

## 1.15.0

- Add Always and Conditional to individual On Hit, After Damage and After Cast links with optional Trigger & Reaction Manager 0.3.0. Existing rows stay Always until a trigger is saved.
- Persist source-scoped row identities, keep missing or disabled bindings blocked and require confirmation to reset. New copies need their own binding.
- Join the host attack comparison queue, hold native damage before dice, before HP application and after settlement, and wait for each recipient's cast gates. Reuse normal child execution, resource receipts and rewind guards.

## 1.14.0

- Deliver host-supplied Energy Drain on confirmed hits, including attacks without HP damage. Wait for the matching Resource Manager 2.3 receipt and discard stale continuations after rewind.
- Keep PA, DA and Point-Blank Shot labels while excluding already reported native PA/DA contributions from EFFECTS. Preserve unrelated dice, modifiers and critical totals.
- Show the selected Action Links category pressed and the other category raised.

## 1.13.1

- Use compact executable choices and single-profile lookups with Resource Manager 2.2. Older providers retain their existing catalog path.

## 1.13.0

- Share the Weapons and Damage rows with Resource Manager. Use native framed buttons and theme state indicators for PA, DA and Sneak Attack.
- Add PFRPG Auto, On, Next Hit and Off choices to the existing precision evaluator. Preserve the confirmed opening through ordered damage and restore tracked PC modes with Combat Rewind.
- Add optional mode facts to mechanics v1. Prediction remains read-only.

## 1.12.0

- Host NPC steps may append trusted immediate or affliction riders to the normal hit list, including attacks without weapon HP damage.
- Add tracked native Cast dispatch with per-target completion checks and context closure.

## 1.11.0

- Edit ordered On Hit, After Cast, After Effect and After Damage lists on native actions and NPCs. Single links load as one row and remain intact until saved.
- Wait for nested actions, Roll & Link outcomes, native saves, damage, delayed effects and blocking reactions. Reject cycles and stale callbacks.
- Add optional Resource Manager v2 catalog selection, DC override and independent dose and delivery conditions. Verify physical wounds on the host for PC and NPC injury exposure.
- Accept ordered `step.links` in `executeNPCStep`. Keep the existing NPC verdict and wait for immediate exposure consequences. Guard outstanding chains during Combat Rewind.

## 1.10.0

NPC verdicts can carry a host-verified injury receipt after native mitigation. Existing verdict fields and callbacks are unchanged.

## 1.9.0

- Add multiple native Extra Damage links with independent combined/separate application and critical multiplication. Existing links remain separate with multiplication off.
- Preserve the paired native NPC damage reference through profile storage and pass target-specific openings to Geo for additional weapon hits. Use Geo 0.12.1 for combined weapon bonuses.
- Add detached damage application plans and optional NPC component links. Resolve the attack once and wait for every damage receipt and reaction before reporting the final verdict.

## 1.8.11

- Expose final NPC hit and critical verdicts to the existing component completion callback.

## 1.8.10

- Pass each target's opening attack to optional Map & Geometry Manager 0.11.0 for Point-Blank Shot on primary weapon damage, including delayed hits, critical hits and Full Attacks. Exclude additional damage rows and riders.

## 1.8.9

- Build maneuver components from the current weapon action with the native grapple builder. Use the native result for explicit On Hit links and resume the existing queue after resolution.
- Double-click or drag a read-only routine bonus to execute one saved attack with current modifiers and linked actions. The sword still runs the complete routine.

## 1.8.8

- Open additional PA and DA effects in the native power action editor and frame individual Full Attack bonuses with the native weapon theme resource.
- Lock standard formulas independently for each feat. Preserve saved custom expressions while locked and automatically enable legacy overrides.

## 1.8.7

- Show aggregate PA and DA amounts on NPC attacks and linked damage when the caller supplies the evaluated component. Share the PC formatter with native maneuver rolls. No new numerical modifiers are applied.

## 1.8.6

- Keep Weapons controls inside the header and wrap the right group when needed. Align saved routines with native list buttons and wrap individual bonuses. Show read-only component numbers in the Full Attack Builder.

## 1.8.5

- Place the framed Action Links button after the attack modifier or attack count, following Attack Check when present.

## 1.8.4

- Expose the local context of a targeted roll during modifier handling and notify observers once on final release or cancellation. Existing callback signatures and ticket ownership are unchanged.

## 1.8.3

- Preserve one-shot concealment and total concealment modifiers during repeated mechanics predictions, including while the native modifier stack is locked. Skip key reads when the non-consuming getter is unavailable.

## 1.8.2

- Stack the Weapons controls below the heading and routines between the native lists. Place Action Links and the weapon multiplier in the editor column.

## 1.8.1

- Use native weapon controls for routine editing, deletion and execution. Support dragging a full routine to a CT entry or map token.
- Display current signed attack bonuses in a wrapping list. Rename Attack to Hit Bonus without changing stored offsets.
- Add Next to custom multiplier editing and remember previously applied custom values.
- Allow Combat Maneuver weapons in mixed routines. Keep native grapple resolution, explicit links and queue completion without implicit damage.

## 1.8.0

- Add PC Weapons heading controls, character-wide precision damage and editable PA and DA formulas. Use semantic CT markers with in-place renewal, native conditional queries, application counters and effect editor fields.
- Add compact weapon and component multipliers, numeric roll annotations and a single-screen routine editor. Keep advanced records and sheet-relative references.
- Run saved routines directly from Actions. Apply common adjustments to Haste and keep individual offsets and extra damage on original attacks.
- Cover routine editing, native critical handling, additional effects, first attacks, CMB, AoOs, marker renewal and ordered State reactions in Lua tests.

## 1.7.0

- Expose read-only PFRPG combat mechanics v1 for actual and hypothetical attacks, scoped effect contributions, precision eligibility and one Haste grant per Full Attack.
- Add PC Combat Settings with one-round Power Attack and Deadly Aim markers, character Sneak Attack defaults and independent weapon and routine overrides.
- Add named PC routines, ordered components, native slots, adjustments, repetitions, base previews and validated owner requests in PFRPG and 3.5E.
- Support Inherit, Replace and Disabled hit links. Resolve each replacement damage roll immediately and wait for linked work and reactions. Keep one verified attack and distinct damage keys.
- Recheck Haste before the bonus swing, remove iterative offsets and omit original-only rows. Keep existing NPC paths and unconfigured weapons unchanged.
- Add Lua tests for shared calculations, native effect queries, critical expansion, UI controllers, owner dispatch, ordered damage, cancellation and Haste removal.

## 1.6.4

- Carry host-built PC weapon and parsed NPC component identity into direct damage State events. Expose melee and ranged values without claiming a hit.
- Accept a context-bound `weaponKey` in `repeatAttack` for a fresh attack. Preserve verified attack keys and reject a changed PC attack mode.
- Test overlapping applications, same-name weapons, multiple targets, NPC components, stale context and missing evidence.

## 1.6.3

- Build linked weapon attacks with the current sheet bonus and iterative slot. A verified repeat rolls a fresh first attack, including current native and Geometry modifiers.
- Preserve the first bonus and paired damage of parsed NPC components across ordinary attacks and sequences. Reject failed or redirected repeat launches and protect normal targets on a repeated miss.
- Retain delayed iterator lookup. Add restricted startup, native sheet comparison and State integration regressions.

## 1.6.2

- **HOTFIX:** Defer lookup of the ordered iterator fallback until use, avoiding nil PF1AutoDamageRecords during Fantasy Grounds script initialization. No intended action behavior changes. Live Unity verification pending.

## 1.6.1

- Retain a verified weapon or NPC component in its live action context for optional host repeatAttack dispatch. Keep the parent swing suspended during child work.
- Accept scoped After Damage route approval from Trigger & Reaction Manager 0.1.9. Remove the numeric editor and preserve old thresholds for standalone and unsupported routes.

## 1.6.0

- Publish unmitigated health proposals and receive exact setter observations from Trigger & Reaction Manager 0.1.8. Wait for State v1 decisions and preserve the original roll.
- Carry verified attack, weapon, sequence and roll evidence through linked damage. Project actual health, component totals and applied values for Power Words 2.2.0.
- Drain each swing's leases before continuing, recheck target status and handle cancellation, duplicate delivery and nested links. Keep existing After Damage percentages pending migration.
- Add restricted Lua integration tests with optional CoreRPG setter calls. Live Fantasy Grounds testing remains outstanding.

## 1.5.1

Added native NPC routine enumeration and explicit-target component dispatch with context completion and prompt visibility.

## 1.5.0

Added a host API to list and execute a single action link with isolated stored rolls, an optional designated result and notification at context cleanup.

## 1.4.1

Imported the existing package into the source repository with its original version and contents.
