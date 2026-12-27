# Runtime hotfix review and Cleaving Finish

Reviewed main through `0cff226`. The private CoreRPG, 3.5E and PFRPG references each announce 2026-10-06. PFRPG imports the 3.5E weapon and attack code. Only selected Lua functions ran in the test harness. No Unity build was run for this release.

## Decisions

| Main commit | Finding and disposition |
| --- | --- |
| `78bb444` Auto Damage 1.6.2 | Retain deferred lookup in the four iterator fallbacks. The shared records script can be invisible during initial evaluation even when listed first. |
| `91900d2` Power Words 2.2.1 | Retain both deferred fallbacks. The compatibility script is available by the time Cast and effect callbacks iterate. The runtime package stays at 2.2.1. |
| `e364b46`, `db53bc3`, `ae87b66` | Retain synchronized packaged guide titles and exact changelog headings. New releases update their own manifests, announcements and guides together. |
| `baecfc5`, `af4a340` Trigger 0.1.10–11 | Retain field paths, type, depth and root call labels. Detect a cycle at its first back edge and keep the independent depth limit. |
| `0cff226` Trigger 0.1.12 | Retain normalization of FG's undefined type in the copier. An omitted ancestors field reached the same copier after a manual CT edit and after damage. Literal text remains text. Reject unsupported objects, invalid keys and non-finite numbers. |

Earlier Lua fixtures removed ipairs but exposed sibling scripts while loading and returned the ordinary Lua type for missing values. The revised fixtures hide sibling scripts until the chunk returns and simulate FG's undefined type for missing values. This recreates the reported failure points without requiring a particular loading order.

The supplied live PFRPG results apply to the earlier versions. Startup, ordinary damage, Power Words tags, shared duration rolls, HP publication and the initial offer were reported working. These results do not verify the new versions.

## Attack and target selection

The 3.5E character manager creates a weapon description without a bonus. The weapon window computes it before dispatch. Passing the incomplete description directly to ActionAttack produced its default +0. The independent weapon path still identified the correct damage. Auto Damage 1.6.3 supplies the current sheet calculation before requesting a new native roll. Cleaving Finish uses the first slot for the same weapon or parsed NPC component. Later swings retain their own slots. CT parsing preserves the component's first bonus before the native control expands slash-separated iteratives. Ambiguous damage-only matches cannot authorize a replay.

Trigger 0.1.13 replaces the manual CT workflow. The old code counted every other CT target at execution and required an uncovered threat. Neither a changed CT selection nor a threat lookup binds the user's intended target to the prompt. The reported failed confirmation did not include enough diagnostics to identify which later guard rejected it. The new code uses Geometry 0.9.1's raw reach, occupants and effective melee cover. Covered squares can be attacked unless cover is total. No Geometry changes were needed.

Only the host resolves identities and runs the repeat. A player receives visible display names and replies with a prompt-local index through the owner mailbox. The host checks the selected identity again before reservation, while the owner's reach is still indexed. A replay has a separate action context, a fresh roll key and an explicit target. A rejected launch releases the reservation. An accepted throw spends the use even on a miss. Provider completion and child events both gate the original continuation.

## Boundaries

- Use a host-verified attack and damage application. Client-only hit evidence and manual HP edits cannot authorize a repeat. A connected player can answer for an owned PC.
- Configure the active Geometry profile to match the weapon, including a longspear's minimum. The API uses planar reach. It does not infer weapon-specific bands from names. Refresh exported map geometry after wall edits. Automatic cover and flanking depend on the campaign options.
- NPC replay uses the component captured at launch. A later stat-block edit applies to the next ordinary attack. The preset implements the configured HP crossing and melee check. The table adjudicates additional feat restrictions.
- Third-party roll replacements, missing native receipts and interrupted sessions may need GM recovery. Inspect the actual dice and damage before manually retrying.

## Live checklist for both PFRPG and 3.5E

Use disposable campaigns. Record Unity and ruleset versions, enabled packages, host or player, target list, rolls, prompt order and use counters.

1. Start each extension alone, then together. Check announcements. Exercise APPLYIF, math, STATDUR, ONCAST, saves, SR, DEATHEFFECT and shared multi-target ROLLVAR. Test manual HP edits and Auto Damage with an HP observer. Expect one committed event and no undefined error.
2. Set a longspear to +24. Compare a host sheet attack with a verified repeat under identical conditions. Expect fresh dice and the same base modifier. Change an ability or effect during the prompt, vary cover and flanking and compare with a new ordinary attack. Test a later iterative and an NPC slash list with distinct damage clauses.
3. Enable the [Cleaving Finish preset](../extensions/PF1-Trigger-Reaction-Manager/STATE-SETUP.md#1-cleaving-finish). Test positive to zero, zero to negative, already negative, healing and ranged damage. Only the configured melee crossing qualifies.
4. Test zero, one and several alternatives, including a large token, a hidden token, minimum reach and total cover. Repeat with GM and player prompts. Move, hide or remove the selected actor before confirmation. Check no substitute, no spent use and one continuation. Try decline, saved Yes, disconnect, GM inspection and a late reply.
5. Test a miss with Remove Target on Miss enabled, a critical threat with successful and failed confirmation, concealment and Ask or Always damage. Check normal CT targets, weapon damage, follow-up links and exactly one consumed use per launched reaction.
6. Interrupt a Full Attack with a repeat and then a nested reaction. Verify isolated Stored Roll values, no self-trigger loop, one downed-target decision and one next swing after child completion. Repeat with cancellation, unavailable providers and competing reactions sharing a cost.
