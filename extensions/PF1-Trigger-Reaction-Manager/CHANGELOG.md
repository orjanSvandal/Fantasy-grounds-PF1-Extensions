# Trigger & Reaction Manager changelog

## 0.3.0

- Add optional TRExternal v1 for individual weapon, damage and spell Action Links. Create or cancel a draft, edit it in Reactions, and notify the owner of changes without defaulting a broken link to Always.
- Merge verified On Hit rows into the host's preliminary attack queue. Accept per-target damage and completed cast batches from cooperating providers with exact origin IDs, replay protection, existing prompts, costs, ancestry and scoped Power Words data.
- This release supplies the Trigger Manager side. Auto Damage still needs to register the adapter, publish its receipts and implement the buttons.

## 0.2.0

Host reactions can reserve and commit Resource Manager v2 costs. Discarded managed saves and damage requests enter GM review.

## 0.1.19

- Keep the mover's identity when checking Active Reach at departure. Moving inside minimum reach no longer makes the mover block its own opportunity attack. Other creatures still provide cover.

## 0.1.18

- Use Geometry 0.11.0 occupied heights and melee bands for Other enemy in reach, including vertically separated enemies inside the planar minimum. Retain effective cover and line of effect.
- Check movement opportunities against each mover's movementExposure and height-bearing departure cells. Keep ranged and stand opportunities on actor-specific active reach.

## 0.1.17

- Anchor Reactions above the Fortitude label so it follows the native saving throw layout.

## 0.1.16

- Allow disabled Cleaving Finish setup without providers. Show the selected target outside the scrolling enemy list and keep CT / map selection visible. Explicit choice ticks the row, preselection preserves the saved preference and Confirm remains required.

## 0.1.15

- Add editable Movement, Ranged Attack and Stand Up from Prone AoO templates. Stand uses Minion Commander’s declared action only. Use the existing owner action selection, active reach, native cost and continuation.

## 0.1.14

- Extend the saved @attack link to host-attributed direct weapon damage with Auto Damage 1.6.4. Keep verified replay and use the label Repeat source weapon attack.
- Retry a pending Geometry reach calculation once before giving up. Check vertical separation and line of effect alongside the existing active weapon profile and melee cover.
- Accept the owner's native CT or map selection as an optional prompt choice. Recheck the exact alternative before spending. Retain Manual CT selection and existing saved thresholds.

## 0.1.13

- Replace Combat Tracker retargeting for Other enemy in reach with host-filtered choices in the reaction window. Recheck the chosen enemy before reserving a use and charge verified repeats on accepted dispatch.
- Retain undefined normalization and field diagnostics. Reject cycles at the back edge and non-finite keys during State copying.
- Test GM and owner dialogs against Geometry, including stale selections, hidden tokens and multiple occupied squares.

## 0.1.12

- **HOTFIX:** Normalize Fantasy Grounds undefined values during State copying to nil. Live diagnostics identified publish.ancestors on both manual HP changes and attack damage. Preserve all other validation and diagnostic paths. Pending Codex review and live verification.

## 0.1.11

- **HOTFIX:** Label root State copy call sites to identify Fantasy Grounds undefined values. Preserve existing validation and behavior for diagnosis before Codex review.

## 0.1.10

- **HOTFIX:** Report rejected State snapshot field paths, types and depths without changing validation or reaction behavior. Live Unity diagnosis pending.

## 0.1.9

- Expose State timings and properties, named conditions, historical Power Words and exact producer evidence in the existing editor. Register external picker metadata on either peer.
- Add validated alternate CT targeting and an optional Cleaving Finish configuration using Auto Damage 1.6.1 attack replay. Greater Trip still requires adjudicating why Prone was applied.
- Convert supported saved After Damage thresholds to linked approvals using Power Words 2.2.0. Retain the normal prompt, costs, action barrier and restoration guards.

## 0.1.8

- Hand matching native setter and CT observations to Auto Damage 1.6.0 once, including when a Before prompt outlives the native apply stack. Keep automatic observation for unclaimed changes.
- Pass host parent and AoO context to linked actions, release discarded native rolls, bind cancellable leases and defer final notifications for pending health applications. No saved record or State v1 schema changes.

## 0.1.7

- Add host state v1 with separate proposed and committed endpoints, category/property indexes, private transient history and producer continuations on the existing reaction queue.
- Observe CT health, effects, activation and selected native conditions. Consolidate CoreRPG health writes at the setter, preserving distinct nested applications. No defeat threshold is assumed.
- Add scoped suppression, duplicate receipts, optional Combat Rewind 1.4.2 restore detection and a temporary GM test command. The configuration editor, historical Power Words evaluator and coordinated sequence producers remain future work.
- Exercise host and restricted Lua workflows in the new state regression suite. Live Unity verification remains pending.

## 0.1.6

- Share deterministic iteration across host scripts and window controls in restricted Lua environments. Reduce repeated CT lookups and skip mounted queries for ordinary Power Words conditions.
- Add Always for attacks before defence and an optional linked check minimum AC. Retain the original dice and the native comparison. Existing unrestricted preliminary reactions keep their timing.
- Move Mounted Combat under Add Trigger.
- Add GM commands for individual, per-player and session-wide pending declines and temporary away status. Invalidate replaced mailboxes.
- Test restricted globals, attack timing, defensive totals and nested prompt recovery. Live Fantasy Grounds verification remains pending.

## 0.1.5

- Resolve rider and mount roles from Geometry mountedStatus for filters, condition subjects, Power Words, action destinations and spatial endpoints.
- Add a disabled Mounted Combat template using the existing action picker, attack gate, conditional override and round limit.
- Process Geometry member exposures once each under one movement continuation. Request Active Reach indexing for registered non-friendly actors.
- Add Lua coverage with Geometry 0.9.1, Skill Checks, Auto Damage and Power Words. Live tabletop verification is pending.

## 0.1.4

- Add Native Condition for read-only IF and IFT tests on Owner, Source or Target. Use the ruleset registry and prevent unknown negated predicates from granting a reaction.
- Add Power Words Condition through optional API v1. Keep saved expressions visible when the provider is unavailable and hide the new-row option until it returns.
- Evaluate both conditions on the host alongside existing filters. Report evaluation errors separately from false comparisons. Suppress expiration during legacy effect presence checks too.

## 0.1.3

- Describe trigger timings in play order and show how the original action proceeds in a separate column. Preserve existing phase keys and search terms.
- Move the skill, class and new ability modifier selectors beside the range mode. Remember the three choices independently. Read current modifiers from the ruleset.
- Align each result heading with its field. Show conditional choices only in Conditional mode and hide unused range inputs.

## 0.1.2

- Show PF1 Trigger & Reaction Manager in the extension selector and startup message.
- Pause host attack and combat manoeuvre resolution after dice land for existing before entries. Retain the earlier notification as beforeRoll. Delay chat, completion and Auto Damage through any subsequent preliminary decision.
- Start confirmed manual Ask reactions and charge the native AoO tracker once. Add a GM window to start fallbacks and finish manual actions without slash commands.
- Use Geometry 0.2.0 executor callbacks for pre-departure decisions. Check departing footprints, avoid duplicate offers and retain post-move handling for native drags.

## 0.1.1

- Match the Auto Damage and Spell Targeting palette in the reaction list, editor, picker and prompt. Bundle the same Open Sans fonts, frames and checkboxes so theme changes keep text and input backgrounds paired.
- Align list headings with their columns and allow long prompt text to wrap.

## 0.1.0

Initial preview for PFRPG and 3.5E.
