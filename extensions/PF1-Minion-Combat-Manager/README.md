# PF1 Minion Combat Manager

Current version: 0.1.1

PFRPG host extension for hostile NPCs. This is a test build. Back up the campaign and run the [tabletop checks](TESTING.md) before using it in play.

## Installation and dependencies

Copy these four compressed packages from `dist/` into the Fantasy Grounds data folder under `extensions/`. Remove older copies and enable all four when opening the campaign.

| Package | Version used | Integration |
| --- | --- | --- |
| [Map & Geometry Manager](../PF1-Map-Geometry-Manager/API.md) | 0.2.8 | Host v1 footprint queries, normal and safe combat routes, profile checks, movement validation and execution |
| [Auto Damage](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) | 1.5.1 | Native NPC components, explicit target, damage receipts and context completion |
| [Trigger & Reaction Manager](../PF1-Trigger-Reaction-Manager/API.md) | 0.1.3 | Host v1 pending events, reactions and prompts |
| PF1 Minion Combat Manager | 0.1.1 | Loads last at 1250 |

Use **Always** for Auto Damage on Hit for unattended turns. **Ask** waits for decisions. **Off** disables automation. Open the square-grid map on the host, use feet, and check geometry with `/mgstatus`. Refresh with `/mgrefresh` after door or toggleable wall edits. Set up reaction registrations in Trigger & Reaction Manager.

## Running a turn

On a hostile NPC's first active turn choose Manual, Semi-automatic or Fully automatic. Remember saves the mode on the CT entry. Unchecked choices apply once per selected creature. Grouping applies only mode and persistence to matching hostile entries currently in the CT, using sourcelink first and a stripped name when an identity is missing. A spell warning is acknowledged separately per entry. The GM's **M** button changes or resets future control. Changing the current NPC stops remaining automation and leaves the current turn to the GM.

Semi-automatic shows six choices per page. Hover for full text and a private route preview. Blue squares show the footprints along the route and gold marks the destination. A one-square move shows only gold. Moving away, changing pages, selecting or closing clears the preview. If map overlays are disabled, use `/mgoverlay hover`.

When a melee target is just out of reach, the picker can offer **5 ft step and full attack** alongside an ordinary move and single attack. This requires a native Full Attack row, land speed above 5 ft and a legal five-foot step validated by Geometry Manager. A step avoids ordinary departure AoOs. The ordinary move retains its own risks. Check that the NPC has not already moved manually this turn. Mindless retains its original movement policy.

Manual control or closing the picker leaves initiative in place. End turn advances without attacking. Mindless compares nearest living friendly CT opponents on the same map by footprint distance, breaking ties by CT path. It uses native order within each action type. It prefers a stationary melee full routine, a stationary single if necessary, then a move and single strike or an approach of up to two moves. Ranged-only NPCs use legal single shots. No supported choice returns control to the GM.

Pause stops at a movement hook or between resolved attack components. Respond to any outstanding prompts. Resume rechecks remaining work. Abort, closing the running window or `/mcm stop` leaves committed work intact. Review chat before taking manual action. Dispatched rolls, damage and reactions may still finish. Use `/mcm debug on` for host console diagnostics and `/mcm debug off` to disable them.

## Execution and data

The host observes CoreRPG turn callbacks and activation changes. CT fields `mcm.mode` and `mcm.ack` hold remembered choices and warning acknowledgments. Temporary group choices and execution IDs are session-local. No client commands or native ruleset replacements are installed by this extension.

`actor.lua` reads CT rows and uses the shared 3.5E parser through Auto Damage. `plan.lua` generates per-target actions with borrowed geometry snapshots. `mindless.lua` selects from them. `turn.lua` owns configuration and turn events. `ui.lua` handles GM windows. `executor.lua` sequences movement and ordered native components, waits for context cleanup and the reaction queue, and alone requests CT advancement. It invalidates callbacks on cancellation. Attack components are rebuilt from the current row, then dispatched through ActionAttack.getRoll and ActionsManager.actionDirect with a single explicit target. No independent dice or HP application.

## Known limitations

* Host-only PFRPG. No live FGU verification yet. UI layout, third-party hook order, network replies, timers and native dice delivery need tabletop testing.
* Technical watchdogs require a working asynchronous `Timer.start(seconds, callback)`. Movement allows 60 ticks without progress and native work or reactions allow 120. Recognized decisions and manual pauses suspend accounting. Without timers, the queue drains iteratively, movement may complete instantly and missing callbacks require `/mcm stop`. Time passing never completes an action. No timer can interrupt a blocking Lua call.
* Geometry covers registered threats on the open map. Missing or stale snapshots stop execution. Incomplete indexed threat information disables safe selection. Safe means avoiding registered departure exposure only. Range penalties, cover and exposure are advisory. Native rules and installed modifiers determine actual rolls. No perception, elevation tactics, charge, spellcasting, advanced conditions or replanning. Death and invalid targets return control for review.
* Uses stock CT Attack then Full Attack row order, a leading land speed in feet and the creature's effective melee reach. Avoid custom reordered rows and weapon-specific reach exceptions. A mixed routine, missing range or unsupported data can exclude an attack. For example, a compatible explicit range is `Javelin +6 ranged (1d6+3) range increment 30 ft.`. Place range information after damage. A numeric range before damage can confuse the native parser. Without an explicit thrown or projectile category, only the first increment is used. No weapon statistics are inferred from names.
* Bounded searches may miss distant detours. Independent pending reactions can conservatively delay progression. Manual actions outside provider contexts cannot be correlated. Avoid changing targets, map state or initiative while native work is resolving.
