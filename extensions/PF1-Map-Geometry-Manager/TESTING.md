# Fantasy Grounds Unity acceptance plan

Run the entire checklist separately in disposable **PFRPG** and **3.5E** campaigns. Capture application build, ruleset announcements, extension versions and load order, map source, scale, HRDD, host OS, client OS, console errors and screenshots. Record actual and expected results for both host and owner. These checks are **outstanding**. Lua simulation does not verify the tabletop.

## Shifted boundaries

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/native_bounds.lua` for the five supplied reports. It reconstructs the observed numeric metadata using synthetic XML, mocked assets and a private module copy. The expected complete grid intervals use exclusive right and bottom limits.

| Report | X | Y | Expected source |
|---|---|---|---|
| Campaign 1 | [14,37) | [-8,16) | layer asset |
| Campaign 2 | [21,44) | [-19,5) | layer asset |
| Campaign 3 | [-7,11) | [-13,4) | combined images |
| Campaign 4 | [12,30) | [-30,-14) | combined images |
| Module 1 | [0,24) | [0,24) | layer asset |

Disable the 0.12.4 probe. On the original maps run `/mgrefresh` and `/mgstatus` without renaming layers. Confirm the corresponding intervals above at the same placements and verify reach around an unobstructed token. Confirm that the outer empty canvas no longer produces reach. Repeat across a tile seam and along each outer edge.

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/map_bounds.lua` from the root. The synthetic exports cover translated and negative origins, partial cells, scaled and parented images, arbitrary rotation, ambiguous layers, private reach replies, route execution, mounted movement, Clear shot, tactical freshness, teleport alternatives and wall queries.

Live checks are still required. Compare a Quick Map, an existing campaign map and a module map. Check `/mgstatus` against all four edges with nonzero grid offsets. Hover the same PC as GM and owner. Verify eight open neighbours at the centre and clipped footprints at the edges. Move the ground layer without resizing it, refresh and confirm old routes expire. Repeat with a rotated image in a scaled folder, disabled LoS, an oversized decoration and a named Geo Base. Check an actual door, Clear shot, mounted movement, Minion turns and teleport alternatives near a negative edge. Verify the fallback warning for an ambiguous map and recovery after naming the base.

## Selection on FGU 5.1.20

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/selection.lua` and `lua5.1 tests/map_geometry_native.lua` from the repository root. The private reference 9edd83b uses image-control selection in CoreRPG. The simulated node callback and Token query still need live confirmation.

In each supported ruleset open two square maps as GM. Enable reach for two allied tokens and run `/mgoverlay selected`. Select, extend, deselect, clear, select via CT, double click and delete. Check both maps with the pointer stationary. Reopen and reload. Check selection while hovering a weapon and a route. Compare the results with image-control selection, including event scope and timing after deselection. Confirm no GM widgets appear on players. Verify zoom and pan separately for token and image widgets. Check movement with reactions paused and resumed.

A Lua 5.1 simulation using the native map fixture and one open map advanced 60 seconds of virtual idle time. Geo 0.12.1 scheduled 400 overlay ticks and read selection 400 times. Geo 0.12.3 did neither. With 100 alternating clear/select changes immediately after ticks, 0 versus 100 updated before the next tick. Neither exported geometry. These are operation counts, not measured tabletop latency.

## 0.12.5 CoreRPG and 5E

Run `portable.lua`, `portable_perf.lua`, `volume.lua` and `volume_perf.lua` with Lua 5.1 from the repository root using paths under extensions/PF1-Map-Geometry-Manager/tests. Repeat volume_perf.lua with argument `3.5E`. Pass the private reference root to `five.lua` and `load_boundaries.lua`. See the [migration report](Geo-CoreRPG-5E-Migration-Report.md) for the live matrix. The remaining d20 sections cover PFRPG and 3.5E only.

## 0.12.5 tabletop checks still required

- On both peers, place a Huge actor at +10 feet next to a Medium actor at +25. Verify 5-foot melee, the flank with an opposite partner and a leave reaction. Raise either partner beyond reach and check the overlay, State history and safe route. Repeat with a mounted rider, a minimum 10-foot weapon, stacked tokens and a suppressed or five-foot departure.
- Raise a shooter and target above a Medium screen. Raise the screen through the shot, then above it. Repeat across a wall. Check ally exclusions, partial shading, saved route expiry and map refresh.
- With PFRPG Point-Blank Shot, target actors at 25, 30 and 35 feet using a PC and NPC. Compare the arrow and chat on level and elevated shots. Repeat with a full attack, critical confirmation, separate damage rolls, a named effect, a reaction pause and a player client. Check native critical multiplication and per-target dice. Repeat without the feat, with range automation off and under 3.5E.
- Confirm unlinked Auto Damage tickets stay unmodified. With Auto Damage 1.9.0 compare combined and separate arrows, then recheck a delayed hit after the target moves, reverse the order of two hits and check multiple damage components. Check Clear shot and Max. (ft) at both UI scales.

## Startup isolation

From the repository root run the following with Lua 5.1. The baseline can optionally take the path to a clean checkout of 251b42f for direct comparison. No native files are needed for these two tests.

```sh
pkg=extensions/PF1-Map-Geometry-Manager
lua5.1 "$pkg/tests/baseline.lua"
lua5.1 "$pkg/tests/load_boundaries.lua"
```

The startup test simulates both peers with normal and late session identity, missing transports, existing attack handlers and later overrides. CoreRPG and 5E have distinct positive startup checks. An unknown session remains a negative control. The XML assertions check declarations only. Pass a private ruleset reference directory to `load_boundaries.lua` to also check native target classes and anchors.

Live checks for both d20 rulesets, using a disposable campaign and an existing campaign copy

1. Start the GM then join as a player. Verify one chat announcement and all four automatic options with saved values intact. On a fresh campaign they default to All.
2. Check PC Reach, profile and Mount, NPC Mount, weapon Clear shot and its distance fields. Verify the GM alone sees Refresh Map Geometry. Check the log for missing classes, templates and anchors.
3. Try a GM and player attack with options disabled, then enable cover. Verify one native modifier for a covered target, a clear second target, and a critical confirmation. Repeat with Trigger Manager and Auto Damage.
4. Reload with an open map, reconnect and test hover, `/mgrefresh`, a guided move, and one State reaction. Verify single delivery and normal native reach for unmanaged tokens.

## Actor data

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/actor_data.lua` from the repository root. In each live ruleset load a campaign copy with two PC profiles and two instances of the same NPC. Confirm CT space, reach effects, faction, token height, owner edits, separate NPC settings, mount speeds and a zero-speed PC's weapon hover. Repeat after relinking and reloading. Verify targeting and footprint alignment on images with a different unit scale. No conversion of saved records is expected.

## Setup and first ten minutes

1. Enable only **PF1 Map & Geometry Manager**. Check that `PF1 Map & Geometry Manager v0.12.5 loaded.` appears once and there is no MGGrid initialization error. Repeat with all eight PF1 extensions selected. Open a 30 by 30 square grid, five feet per square. Make a second map with a different offset. Put two friendly PCs and one hostile NPC on the first from the CT. Check /mgstatus and /mghelp.
2. Give a player ownership of one PC. Connect a second observer without ownership. Compare the Combat tab with an unmodified sheet, looking for clipping, overlap or broken attack fields. Try narrow and expanded windows, alternate themes and UI scaling. Check the Reach editor opens and closes, Enable Reach starts checked, and profile 1 defaults to CT reach.
3. Hover a Medium PC on open ground before selecting an overlay. Expect eight mint squares at 5 feet and no second native reach ring. Drag one square and check immediate geometry. With 20 feet of reach or a Large PC, a timer host should show gold until one second after the last move. Repeat moves less than a second apart. Expect immediate geometry on timerless hosts. Without live walls expect cyan for saved walls or gold if neither source works. Check independent updates with /mgoverlay all.
4. Set profile 2 to Base + value, value 5, minimum 10. Toggle on the sheet and check a 10-foot band without adjacent cells. Try Static 15, then minimum 20 for a valid empty result. Change native CT reach and space. Check default and modified profiles follow CT reach while static stays fixed. Disable reach and verify /mgdistance still works. Save, restart and reconnect to verify persistence and synchronization.

### Test build 0.3.0

- Open two maps. With no selection use Refresh Map Geometry as GM. Only the current map should export. Old tactical results for it must fail isCurrent. Run /mgrefresh for both. Confirm the toolbar action is absent on clients.
- Set a friendly PC to speed 30. Check that Clear shot is off and Max. (ft) displays 30 on a new weapon. Check 1234, zero and double-click to clear. Reopen an old weapon and verify saved limits and hidden increment overrides. Enable it on one ranged row and restart. Target one creature, check the current square first, then arrange two tied positions behind a screen. Compare with /mgcover ranged and /mgroute. Try a shorter optional limit, an empty field, 110 feet, terrain and a movement threat. Add a second target, change weapon values, leave the row and close the sheet. Verify highlights disappear and native rolls still work.
- Run `lua5.1 tests/map_geometry_ranged.lua`. Live, connect an owner and observer. Check reach on owned and foreign PCs with partial and regular cover, then move away, move the PC, change owner and close the map. Check zoom, native hover underlays and large footprints. Repeat token hover on CoreRPG and 5E with configured reach.
- In PFRPG and 3.5E compare GM Clear shot destinations with the owner's private view. Check the current square, tied destinations, obstacles, route colors, speed, range, mounted budget, a hidden intervening token, invisible target and late reply after retargeting. Only the owner should see the player's preview. Check that GM selection, movement and staged paths are unchanged.
- Use /mgcoverdebug on for adjacent one-square creatures. Check the 16 labels and colors, amber source markers, individual rays, zoom, movement cleanup and /mgcoverdebug off. Compare the result with ordinary melee cover. Test with Skill Checks, Auto Damage, Wall Draw and Spell Targeting enabled.
- Toggle a door. Expect no automatic refresh. Refresh manually and check the new cover, threats, hover and route validation.
- Run lua5.1 tests/map_geometry_tactical.lua and lua5.1 tests/map_geometry_perf.lua from the repository root for the objective matrix, suppression and shared search checks.

- Recheck BattleMap_Cave02 from FG Battle Maps on FGU 5.1.18. Select the token near the door, run /mgrefresh and /mgbarriers. Expect live, valid geometry and the same wall placement as in the native editor. The earlier map had 714 segments. Counts may change with edits. Gold indicates a raw or pending preview.
- Compare with a visual effect enabled and disabled on a parent layer. A change to an effect's scale should leave wall coordinates unchanged. Check the coordinates of both sides of the door. If a transform still fails, record the layer ID and numeric field reported by /mgbarriers.
- The automated checks use the reported matrix with synthetic segments. The full module export and rendering have not been tested here.

- Select a Large token next to the closed door on the module map. Run /mgrefresh and /mgbarriers. Save the flags and coordinates. Compare reach, /mgcover and /mgloe with a target fully behind the door. Open, repeat both commands and compare. Close and repeat. Check that /mgbarriers itself never exports.
- Repeat with a wall, toggleable wall, window, illusion and pit. A closed window must allow sight and block attacks. An illusion permits attacks. Test a pit before and after trapping a token, recording whether the export identifies the trigger.
- At a slightly inset wall run /mgcombat 50 5 5 40 5. Try moving away, through the wall and into another occupied square. Only moving away should succeed. Repeat with the wall through the center and check the start reason.
- Use /mgmove speed 100, preview a route of at least six transitions using /mgroute X Y, then /mgmove. Inspect /mgmovestatus and /mgmovementdebug on. Repeat with /mgmove speed 500 and /mgmove speed 0. A timerless host must complete without /mgresume. Verify the same final anchor, diagonal costs and one event per step. With a working timer, check pacing, cancel between steps and verify no stale callback repeats a step.
- Suspend before the second step via beforeMovement. Wait longer than the delay, try /mgresume, then answer the hook. Verify one commit per approved step and no movement on rejection. Close a door and /mgrefresh during the wait, then approve and check validation.

### Elevation and door events

- On the cave map use /mgwatch off, then /mgwatch probe. Open one closed door without moving a token. Run /mgwatch check. Record both messages, including state availability, event counts, open toggles and geometry. Repeat with closing the door, clicking outside and back, zooming, moving a token, editing a wall and toggling from a player client. Use a fresh probe each time. Expect one map capture at each endpoint and no probe exports between them. Verify native toolbar actions still work. Repeat on a campaign image. Check cancellation with /mgwatch off and map close.
- Set a friendly guard to Static 10, minimum 0 and /mgactive on. Put a hostile in a mint cell 10 feet away. Use /mgmovementdebug on. Leave from that same cell at elevations 0, +10, +15, −10 and −15 with the guard at zero. The guard should appear under Movement AoO only for 0 and ±10. Potential reactions should still include the guard. Repeat with both tokens elevated, with a Large mover, a covered cell and a 5-foot step. Change elevation in place and check /mgreach and that old routes expire. Expect no departure until changing grid cells.
- Preview a safe route with the hostile above reach. Through the API, suspend before departure and bring the guard into vertical range. Verify resuming the safe route stops before committing. The general movement subscription remains post-step. Automatic interception requires the separate reaction adapter.

### Regression from the FG Battle Maps screenshots

- Check the Reach window under a dark theme. Look for white text on the navy panel, dark text on pale inputs and a clear distinction between checked and unchecked. With base 5, set profile 2 to Default and minimum 10. Expect Unused, Max 5 and an empty-band warning. Select Static and enter 20. Confirm the warning clears and raw reach returns.
- On the module image and a campaign image, run /mgdebug on and /mgrefresh. Record the export methods, wall counts and any errors. Verify blocked paths with a closed door. On FG Battle Maps look for module copy ok and nonzero segments. Toggle a door, refresh and confirm /mgloe and /mgreach change appropriately. Check the CT, tokens and original image remain intact and no pf1mg_private_export record remains in a campaign save. If export fails, verify that saved walls give cyan reach and amber movement. With no saved walls expect raw gold. Neither fallback should claim a safe result.
- Select a hostile mover and run /mgcombat 50 5 5 40 5. Check that a wall blocks a direct shot while an opening around the corner allows a longer route. With saved walls expect six odd-numbered options, no reaction claims and /mgshow 1 3 for an available ranged estimate. After a saved wall change and /mgrefresh, verify that /mgshow rejects the old route. Check for recovery after switching to a readable map.
- Select the receiving end of a single target arrow and try /mgdistance and /mgpath shortest. Reverse the arrow. Select both tokens and compare distance. Try two incoming arrows and verify ambiguous targets are rejected. Turn on movement logging and move a square. On a timerless host confirm no indefinitely pending reach.

### Cover and export regression

- Use /mgwatch off and reset /mgstats with FG Battle Maps open. Click in and out, hover, change targets, move both tokens, wait over ten seconds and run /mgcombat 50 5 5 40 5. Expect no additional exports. /mgrefresh should export once per open map. Test /mgwatch on during an edit and turn it off afterwards.
- Compare /mgoverlay raw with /mgoverlay geometric at the cave corner. Select the PC as attacker and use /mgcover against a single linked opponent. Move the opponent from four exposed corners to three, two, one and zero. Check that any cover removes the threat. An ordinary covered shot should remain possible until total cover. Check a slit between wall segments and a diagonal behind a solid corner.
- Test an adjacent low barrier, a Large source and a Large target. Add a friendly intervening creature, toggle Ignore soft cover from allies, then substitute a hostile creature. Confirm soft cover has no Reflex bonus. Walk the screen away and check /mgmovementdebug and safe routes. Restore the original checkbox state.

### Hover and zoom

- On the cave map try both 1×1 and 2×2 tokens. Keep the pointer over a PC while zooming in and out. Pan, resize, switch profiles, rotate the token and compare the grid at 80% and 100% auto-scale. Check all edges of the footprint, mouse input and hidden tokens with a second client. Repeat over an NPC and in /mgoverlay selected. Record any offset. The optimized view targets 2D.
- Confirm mint, sky blue, blue-violet and blank against /mgcover for clear, partial, regular and total respectively. Check that /mgoverlay active never includes covered cells. /mgoverlay off should restore native reach. Return to /mgoverlay hover and verify that the original ring disappears. Recheck after reload.

## Geometry and visibility

5. Add a solid wall with a door, a window, a sight-only barrier and a corner. Turn LoS on. Select a source and give it one target. Compare /mglos, /mgloe, /mgspread and /mgdistance against open ground. Expect a closed window to pass sight but block effect. Expect a longer spread around an open-ended wall where direct effect fails. Check /mgstatus for live segments. Test transparent, open and closed doors, native layer toggles and LoS off. Compare native legal token movement, not just visible art.
6. Switch between /mgoverlay raw, geometric and active. Close a door within the minimum-reach gap and run /mgrefresh. Verify cells behind it drop from geometric reach. Use /mgstats reset and compare reachBuilds after opening, relocating and deleting a long wall with both endpoints outside reach. A distant ally must remain unchanged. Try /mgwatch on while editing, then /mgwatch off and /mgrefresh. Record any discrepancy between live export, forced refresh and the native map.
7. Test Medium, Large, Huge, Gargantuan and Colossal CT spaces of 5, 10, 15, 20 and 30. Expect 1, 4, 9, 16 and 36 occupied cells. Use adjacent tokens, map boundaries, nonzero offsets and a large token partially exposed around a corner. Compare native distance and closest occupied squares. Check that visual token rescaling does not resize the CT footprint. Record height behavior separately.
8. Open both maps. Transfer a token, hide it, remove its CT entry, reopen maps, resize the grid and switch HRDD. Check old highlights and links disappear. Try a module map, a map with translated and rotated layers, a gridless map and a hex grid. Verify unsupported maps report a problem. On a disposable copy with an unrelated nonempty snapshot filename, confirm export is refused and that the unrelated content is unchanged.
9. Mask the door and hide an enemy from the owner. Pan and zoom, change selection, resize and switch between image window and panel. Ensure host widgets track cells without intercepting clicks. Neither connected player should receive host widgets, hidden names, wall details, GM-staged paths, debug chat or GM commands. Try editing another player's profile. Native ownership must prevent unauthorized writes. Confirm edits by the owner update the host.

## Movement, integration and scale

10. Run /mgactive on for one ally. Move the enemy one square at a time using /mgmovementdebug on. Entering or stopping on threat alone should show no departure. Exiting should identify the guard. Repeat with a 2 by 2 enemy, comparing each strip of departed cells. Test a drag, locked movement with waypoints, approval and cancellation. Make one jump across the entire threat area. Record observed samples and confirm unsampled crossings are marked endpoints only. Check /mgactive off and a new combat round leave reachBuilds unchanged.
11. Build a one-cell door and then a two-cell opening. Compare /mgpath shortest X Y 30 and /mgpath safe X Y 30 for Medium and Large movers. Test closed doors, opposing occupancy, friendly pass-through, diagonal corners and alternating costs. Two diagonal steps on open ground cost 15 at default scale. Compare /mgreachable 30 and /mgreachable 30 safe. Observe legal stop anchors and verify the token never moves.
12. Select the enemy and run /mgcombat 30 0 5 80 10. Review all twelve rows for each ally. Preview selected results with /mgshow 1 2 and /mgshow 1 4. Check zero-cost shots, separate firing exposure, range penalties and single versus double movement. Repeat with melee maximum zero, increment zero, a minimum reach of 10, a sealed target and a detour that initially moves away. Confirm bounded failures are labeled without claiming impossible routes.
13. Add Spell Targeting and Wall Draw with their required assets. Preview a spell, draw a native blocker and a purely visual wall, then breach or remove a panel. Verify targeting, capture controls and ordinary map interaction still work. Ensure marker and panel CT records do not count as creatures. Repeat with Skill Checks, Power Words, Combat Rewind and Auto Damage enabled. Test a normal Cast, an Attack Check and a rewind. Recheck CT links and refresh after restoration.
14. Load a large encounter of about five allied PCs and 100 enemies. Reset stats and move a hostile repeatedly, advance rounds and toggle a reaction. Expect zero extra allied builds. Move one PC and wait for one rebuild. Compare /mgstats before and after repeated batch queries and one combat evaluation. Record exports, cache counts, states, search and combat time, perceived input delay and host/client memory. Close all maps, reopen and repeat to check cleanup.

## Movement execution and automation API

15. In a copy of the campaign select one NPC and target one PC. Run /mgstats reset, /mgprofiles, /mgstep, /mgpositions and /mgcharge. Check melee bands, ranged increments, occupancy, a closed door, a straight charge lane and a lane requiring a turn. Check /mgflank with a second NPC opposite the target. Repeat from proposed X Y, with different sizes and a wall. Compare /mgstats and verify no token moves or extra exports.
16. Choose /mgstep 1, /mgpositions 1 or an available /mgcharge NUMBER. Confirm /mgvalidate, clear the overlay and ensure /mgmove refuses. Preview again and use /mgmovementdebug on, /mgmove pause and /mgmovestatus. Observer and host should see the mover at its origin. Cancel with /mgcancelmove. Repeat with /mgresume. Check exactly one committed event per anchor, including large diagonal moves, and compare final position and costs on host and client.
17. Preview /mgroute X Y, pause and put someone on the next square. Repeat with a door closed followed by /mgrefresh, a removed actor and a map close. Resume and confirm interruption without a reroute or an extra step. Check successful /mgmove with no other extensions, token locking on and off, and with the other PF1 extensions. Verify final token synchronization, position after reload and console logs. Check terrain assumptions and strict mode with a test provider. Disable movement logging.
18. With Trigger & Reaction Manager 0.1.3, arrange a reaction at the second departure. Resolve from the old square. Check resume, cancellation, conditions preventing movement, and that a committed leave never repeats a reaction. Confirm step, forced, withdraw and teleport policies independently.

Block production rollout on leaked visibility, incorrect wall or grid transforms, stale registrations, recurring console errors or measurable interference with normal play. Save minimal reproduction steps, extension combinations, the relevant status and stats output, and anonymized screenshots.

## 0.5.0 teleportation

From the repository root run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/teleport.lua`. It loads the actual manifest and GM window script with simulated controls, token events, PC ownership, DB notifications and a private message transport. JSON serialization, real networking and FGU rendering require the following manual checks in each primary ruleset.

1. Select a Medium token and run `/mgteleport list`, then `/mgteleport calc 1 xy 12 8`, `/mgteleport check 1 xy 12 8` and `/mgteleport go 1 xy 12 8` on a free square. Only go writes. Verify immediate completion without a dialog and a single callback using the [API example](TELEPORT.md).
2. Select a group with different facing and height, including Large and Huge tokens. Repeat with `dir 30 180` and `dir 10 45`. On a five-foot grid expect six cells south and then one right and one up. Confirm 1, 4 and 9 footprint cells, offsets and unchanged facing. Try a grid offset and an anchor outside the moving list through the API.
   - Select three tokens at (5,3), (10,3), (15,3) in list order. Run `/mgteleport check 1 each 10 3 15 3 5 3`, then repeat with `go`. Verify a simultaneous three-way cycle, unchanged facing and height, and one result per token. Repeat with identical destinations, first cancelling and then accepting nearest placement.
   - Repeat the individual API example on the owner client with two owned PCs. Verify that a request including another player's PC fails privately. Confirm all eight compass directions at 45-degree intervals and that 360 matches north.
3. Cross a solid wall. Land on a participant's vacated square, an occupied stationary creature, a wall crossing an internal Large seam, an outer wall edge and partly off-map. Only stationaries, interior intersections and out-of-bounds requests conflict. Check an enclosed room still works.
4. Block two requested footprints, leave a third clear and check all assignments including reservations. Reverse input order. Compare grid distances with nearby free cells, including candidates across walls. With radius zero, confirm that nearest is disabled. Check pagination for five or more participants.
5. Try each decision independently. Verify no writes while waiting, alternative offsets, explicit force through occupancy and walls, disabled force out of bounds and unchanged positions on cancel and X. Check callback count and actual positions. Repeat with a changed door followed by Refresh Map Geometry and with a moved blocker. The first approval must refresh the proposal. Approve again.
6. Delete a participant, transfer a token, close the map or disconnect the requester during review. Confirm no stale action executes. Use the simulated failure injection for refusal on the second write and failed rollback. After either case a normal move must still work.
7. Use the example on a player machine with an owned PC. Check locally rendered projection and a single private result after GM approval. Test another player's PC, a hidden blocker, an observer, and an owned group. Verify that only the GM sees the review and the owner receives no conflict data. Verify the request field clears, including on first use after creating the character.
8. Enable movement debug and a departure reaction with the reaction manager. Teleport out of a threatened square and across other threats. Expect no pauses, movement events or AoO. Verify reach and registered threats at the new position, no residual old threats and stale routes rejected. Repeat with normal pathfinding and walking. Expect the ordinary departure reaction and one event per step.

## 0.6.0 automatic modifiers

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/attack.lua /tmp/fg-native-rulesets/current` from the repository root with private reference files outside the repository. It exercises the 3.5E attack script inherited by PFRPG, CoreRPG modifier manager and roll helper. The engine, options, effects, defence value, network, targeting, dice and UI are simulated. The tests compare identical native keys, both ruleset branches, critical confirmation construction, option filters, independent targets, hypothetical positions, policy order and removal, bad handlers, stale and duplicate replies.

### 0.8.1 elevation checks in FGU

1. On a 5-foot grid enable range and firearm automation for all. Stack two CT tokens at the same X/Y, one at −5 feet and one at +15. Compare the targeting arrow with the native value in `/mgdistance`. A 20-foot pistol at 20 feet should use Touch AC without penalty. Raise the target five feet. At 25 feet expect normal AC and −2. Reverse the shot.
2. Repeat at 100 and 105 feet. Check the pistol maximum-range warning and the revolver Touch AC boundary. Try a Large attacker and target on a diagonal under each campaign distance setting. Compare host and owner attacks against the arrow.
3. Compare rangedAttack with the same positions and explicit elevations to the live result. Record any differences in the estimate, especially on three-axis diagonals. Verify changing height leaves movement costs and planar cover unchanged.

### 0.8.0 range and firearm checks

The package attack test above also loads native CoreRPG label decoding, 3.5E defence, attack modifier, hit and confirmation code. Sheet records, CT access, effects, network and dice are simulated.

Live tests still required on PFRPG with GM, owner and observer.

1. Leave both new options at None. Fire a 20-foot pistol and a revolver at targets with AC 21 and Touch AC 12. Repeat with each setting independently at All, Enemy Only and Ally Only. Change the attacker's faction while keeping its sheet type.
2. Fire a full attack at 20 and 25 feet together. Expect pistol touch at 20 only and −2 at 25. Try a manual Touch key and a weapon with Touch in its properties beyond the first band. Verify unrelated modifiers and the permanent weapon bonus.
3. Repeat at 100 and 105 feet. The pistol warns at 105. The revolver changes from Touch AC to normal AC. With Feat05 Far Shot Gratis on the CT or sheet expect −4 and −5 for the revolver. Remove the feat and expect −8 and −10.
4. Check a thrown dagger at 50 and 55 feet, a custom sheet increment, an enhanced NPC bow and an unknown label. A warning must leave the attack in progress. Compare against a Large target at the same nearest-cell distance.
5. Combine with cover, critical confirmation, Trigger & Reaction pauses and Auto Damage. Verify one penalty per attack, one resolved AC and no duplicate damage. Test a lost owner response. In 3.5E verify explicit increments only and no PF1 firearm or feat rule.

### 0.7.0 ranged area

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/area.lua` from the root. Pass `bench` for a cold start per repetition with 1,000 queries against one target. The comparison loaded cover.lua and plans.lua from ea0ad68 for the baseline with the same test driver. Medians of five Lua runs in milliseconds follow.

| Workload | 0.6.2 | 0.7.0 | Combined hits |
| --- | ---: | ---: | ---: |
| One repeated position | 166.91 | 3.06 | 999 |
| 100 hypothetical positions | 94.24 | 21.04 | 900 |
| 1,000 distinct positions | 159.55 | 110.27 | 0 |
| 80 objectives in tests/map_geometry_perf.lua | 147.64 | 64.85 | — |

The tactical workload retained two searches, 410 states and 1,624 cover calls. The distinct-position workload used 7,616 wall index queries versus 4,984 previously. Extra samples cost wall checks even when overall time improves. These timings vary with host load and exclude rendering and networking. The comparison mode below checks all melee fields on 360 cases and the hard total verdict on 360 ranged cases. Other ranged grades intentionally differ.

For live verification place a Medium shooter at (1,1), a Medium target at (7,3) and a friendly screen at (5,2). Move the screen to (6,2). Expect regular then partial ranged cover with two clear corner rays in both cases. Compare `/mgcover ranged`, host and owner attacks and the native buttons. Toggle ignore allies. Repeat with a Large target behind a barrier covering its top row and verify the unobstructed bottom row alone cannot give no cover. Refresh geometry after each wall edit.

### 0.6.2 unified cover

Run from the repository root with Lua 5.1.

```sh
pkg=extensions/PF1-Map-Geometry-Manager
lua5.1 "$pkg/tests/cover.lua"
git show "a88aaa3:$pkg/src/scripts/cover.lua" | lua5.1 "$pkg/tests/cover.lua" compare
lua5.1 "$pkg/tests/cover.lua" bench
lua5.1 tests/map_geometry_perf.lua
```

Two paired runs in Lua 5.1 loaded the 0.6.1 and 0.6.2 cover modules in alternating order. Each number below is a five-run median in milliseconds. The first workload used 24,000 wall index queries in both versions. The full tactical workload used five targets, four profiles, two searches, 410 states, 1,624 cover calls and eight flank checks in both versions.

| Workload | 0.6.1 | 0.6.2 |
| --- | --- | --- |
| 2,000 cover and 1,000 line-of-effect queries | 195.95 / 186.02 | 198.83 / 154.59 |
| 80 tactical objectives | 150.54 / 142.65 | 163.57 / 157.65 |

The tactical workload took about 10% longer on average in this sample. Timings vary with the host and exclude rendering and networking. All 720 wall-only comparisons matched.

Repeat the screen checks below on a live host and owner. For the same-ray case put a short wall at grid x=4 from y=2.30 to 2.40. For the separate-ray case move it to y=1.98 through 2.02. Refresh after each edit. Reach expects +2 then +4 AC, both with +1 Reflex. Ranged area evaluation in 0.7.0 expects +2 AC in both cases. Check the GM preview and compare owner attacks to the native partial and regular buttons. Exact endpoints may require an exported test map.

### 0.6.1 creature screens

On a clear five-foot grid place a Medium attacker at (1,1), a friendly screen at (3,2) and a Medium target at (5,2). Set reach to 25 feet. Expect sky blue at the target, 3/4 clear with `/mgcover ranged`, +2 AC and +0 Reflex. With Automatic Cover set to All compare the native partial button alone and together with automation. Ignore allies and expect mint. Change the screen to hostile and expect sky blue again. Fill columns 2 through 4 in rows 1 and 2 with hostile creatures. Expect blue-violet, +4 AC, +0 Reflex and a valid line of effect.

### Outstanding tabletop checks

Repeat on PFRPG and 3.5E with a GM, an owning player and an observer. Record versions, load order, roll descriptions, totals, target AC, result and linked damage count. Use manual dice with a fixed noncritical result first.

1. Start without other extensions. Verify both settings default to All and cannot be set by players. Compare a PC and a manually operated NPC with Geo disabled. Try melee and ranged from host and owner. Check that other preset buttons and manual stack entries behave identically.
2. Set each option separately to None, All, Enemy Only and Ally Only, then enable both. Switch CT factions without changing actor type. Only the attacking faction should matter. Check neutral under All and under the faction filters.
3. With a fixed target and attack, confirm cover via `/mgcover melee` or `/mgcover ranged`. Test clear, partial, wall cover, an intervening creature and a solid barrier. Refresh after edits. Compare manual-only, automatic-only and both with identical buttons. Expect 0, −2, −4, −2 or −4 depending on the screen, and GM-only warning respectively. Repeat with PCOVER, COVER and SCOVER effects, superior manual cover and unrelated modifiers. Confirm the same native totals and no second penalty.
4. Use opposite allies, a displaced partner, a wall-blocked partner and a dying partner. Repeat with a Large defender and a reach weapon with minimum reach. Compare +2 on qualified melee attacks to a manual numeric +2 baseline, then check ranged receives none. Test existing ATK effects separately. A separate numeric +2 can stack.
5. Target two enemies with different cover and flanking. Roll a full attack, a targeted drop and an extension-initiated native action. Check one correct modifier per independent roll and target. Force a threat and confirm the adjusted modifier carries over exactly once.
6. Add Trigger & Reaction Manager and Auto Damage. Pause before defence and on a preliminary hit. Resume unchanged, then repeat with hit changed to miss. Verify the preliminary total already includes Geo, the resumed total is unchanged and damage runs once only on the accepted outcome. Repeat with confirmation. Compare player attacks with each controller's normal client capabilities.
7. Close the GM map, use an unlinked token and try an unclassified attack. Expect native behaviour. During owner preflight move a target and check stale advice is ignored. Confirm the observer gets no private response or geometry details. Test `/mgattackresume` on a timerless client with a withheld reply.
8. With both options off, run the API examples on the GM using live CT IDs. Compare actual and hypothetical queries with the map, CT, effect durations and modifier stack unchanged. Register two handlers at different priorities, suppress each modifier, throw an error in one handler and unregister both. Repeat with automation enabled and verify the effective decision affects only the intended attack.

### 0.10.0 mounted checks

From repository root run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/mounted.lua`. Supply an optional path to a local Initiative Nanny checkout as the first argument to execute its combat manager against the simulated CT. The fixture emulates token callbacks, database records, permission checks and effects. With local ruleset references run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/native_space.lua /path/to/rulesets` to exercise CoreRPG size and token helpers with simulated effect queries and database callbacks. These checks do not launch Fantasy Grounds.

Repeat in disposable PFRPG and 3.5E campaigns with a host and two players. Record the engine, ruleset and Nanny versions. Check both load orders when optional extensions are installed.

1. Try all PC/NPC rider and mount combinations, including identical NPC names and different factions. Open Mount from each CT sheet. Try self-selection, a second rider, a cycle, a different map and a distant mount. Rejected activations must leave both tokens in place. A valid activation centres the rider on the mount. Confirm a player can use their own PC and a GM-selected NPC, and another owner cannot change that link.
2. Use a Medium rider on each corner of a Large mount. Toggle off and on, then select another mount. Verify CT space matches the mount and size and reach remain independent. Compare visual scale, native arrow distances in both directions and spell corners against the mount at equal elevation. Repeat with SPACE, ADDSPACE, SIZE and REACH effects added and removed during the ride. Verify restoration on dismount. Compare sight, effect, hard cover and soft cover against a wall, another shooter and an intervening pair. Check flanking from the far side of the mount. Verify both independent reach settings and separate AoE hits from any outer cell under the mount.
3. Drag either member with tokens locked and unlocked. Check movement approval, aligned centres, elevation and the single shared expenditure. Change modes. Verify one event per physical step with two member entries. Suspend a route with a reaction and confirm a second route on the other actor is rejected. Resume once. Compare the same unmounted route and a five-foot step.
4. Reroll initiative and step through complete rounds. Check independent HP, effects expiring at start and end, attacks, targeting and reactions. With Nanny verify one active rider and both callback streams. Check skipped turns and fast-forward separately. Preserve an existing external link when dismounting. Without Nanny expect equal initiative and separate turns.
5. Reload the campaign and reopen the map in either order. Delete a token, then a CT entry. Transfer a linked creature to another map. Check native space, occupancy and the initiative effect. Test joint and individual teleports, compatible and split destinations, GM cancellation, blocked placement, failure and rollback.

### 0.10.0 spatial State

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/state.lua` from the repository root. The test uses the real TR queue and Power Words evaluator with simulated native actors. Also run the repository smoke, reactions, minion and geometry performance suites.

Live verification remains necessary in PFRPG and 3.5E. Repeat the [six editor examples](API.md#six-editor-examples) on host and player sheets. Save and reload. Verify both prompt paths, GM decline and Before cancellation. Try a paced and instant route, stop mid-route, move an obstacle during a prompt and dismount while suspended. Confirm nested child movement finishes before the parent proceeds. Compare Withdraw, five-foot steps and successful Acrobatics against an ordinary departure. Check both directed reach rows, Large footprints, elevated drags and each teleport mode. Repeat after Combat Rewind and with TR disabled. Confirm no startup or restoration prompts, duplicate AoOs or stale costs.

### Exposure regression

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/exposure.lua` and `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/mounted.lua`. The former uses the Trigger Manager movement preset and space adapter with simulated dispatch, token callbacks and skill outcomes. Delivery counts are candidates before TR applies its once limit. The latter checks both leaders of a pair with only the mount suppressed.

Live, place an indexed opposing guard at (5,4) with five-foot reach. Move from (4,5) through (5,5) and (6,5) to (7,5). Reset the opportunity pool between runs. Compare normal, Withdraw with initial suppression, a single legal step and successful or failed Acrobatics. Log the execution key, type, transition index, actor, registration and AoO cost at validation and before departure. Check the next ordinary move after cleanup. Separately test a zero-cost leave trigger and a reach State trigger.

## 0.12.5 automation fixtures

Run from the repository root with Lua 5.1. The attack fixture uses a private native reference directory. No native sources are bundled.

```sh
pkg=extensions/PF1-Map-Geometry-Manager
lua5.1 "$pkg/tests/volume.lua"
lua5.1 "$pkg/tests/volume_perf.lua"
lua5.1 "$pkg/tests/attack.lua" "$FG_NATIVE"
lua5.1 "$pkg/tests/area.lua" bench
lua5.1 tests/map_geometry_perf.lua
```

The attack fixture exercises host and simulated owner decisions, the Auto Damage roll builder and the CoreRPG critical function. The fixture calls MGAttack.linkDamage directly. The repository tests/auto_damage.lua fixture also exercises the calling integration.
