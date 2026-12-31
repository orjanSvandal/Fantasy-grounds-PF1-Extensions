# Map & Geometry Manager changelog

## 0.12.5

- Resolve translated campaign and module images with unmatched negative parent references. Follow actual parent layers and exclude unplaced lighting records and empty images.
- Combine transformed image tiles when the measured rectangle agrees with native dimensions. Keep the grid origin fixed and detect changes to interior tiles on refresh.
- Replay the five reported placements with synthetic layer data and test negative coordinates, nested transformations, private preview geometry, movement, tactical freshness and teleport legality.

## 0.12.4

- Resolve complete playable squares from the transformed base image, including negative coordinates, grid offsets, scale, rotation and parent transforms. Ignore decorative layers when a unique base is identified.
- Share the cached boundary across host and private reach, threats, routes, Clear shot, tactical planning and teleport placement. Refresh invalidates stale results even when only the image moved.
- Report the bounds source in `/mgstatus` and warn the GM when only a bounded zero-origin estimate is available.

## 0.12.3

- Show private reach and cover shades when players hover their own PCs.
- PFRPG and 3.5E Clear shot now shows owners all tied nearest legal firing footprints and intermediate route cells using the GM search. Hidden occupants affect these results.
- Keep movement, GM previews, weapon limits and public APIs unchanged.

## 0.12.2

- Replace the 150 ms overlay loop with host selection events and per-map selected token IDs for FGU 5.1.20. Repaint changed sets immediately and discard selection state on removal or map close.
- Preserve movement timing, targeting, previews and public interfaces. Image-space previews may need another draw after camera changes. Native selection arguments and timing still need tabletop verification.

## 0.12.1

- Accept optional weapon base clause indexes in MGAttack.linkDamage. Apply Point-Blank Shot once per eligible weapon in a combined native application before critical expansion. Existing four-argument calls still use the first clause.

## 0.12.0

- Enable experimental CoreRPG and 5E square-grid maps with host movement, obstruction samples, explicit reach, terrain, previews, diagnostics and teleportation.
- Add `MGStartup.capabilities()`, spatial and occupied distance queries, plus entered and exited reach sets. Keep the 62 facade signatures, d20 settings, sheets and movement contracts.
- Add 5E range and weapon queries and optional native cover and flanking advantage. Native 5E retains control of long range, close enemies, effects and feat handling. Both new settings default to None.
- Correct the projected mount body in hypothetical rider moves. Document the Auto Damage 1.8.10 and Trigger Manager 0.1.18 integrations.
- Extend Lua 5.1, private native and performance tests. See [migration report](Geo-CoreRPG-5E-Migration-Report.md) for limitations and outstanding live checks.

## 0.11.0

- Measure melee range and both sides of a flank between occupied layers. Use the same reach bands in projections, overlays, State reach and movement exposure.
- Check soft screens along the existing planar samples against their actual height. Keep map barriers infinitely tall.
- Recognize PF1 Point-Blank Shot through Automatic Range Penalties. Include attack and damage predictions, per-target native weapon rolls and a delayed damage handoff. Auto Damage still needs the caller documented in API.md.
- Keep all 62 facade signatures, existing saved options, Clear shot controls, path costs and original square-grid baseline.

## 0.10.5

- Combine Clear shot and Max. (ft) on one line. Default new settings to off and 30 feet. Hide Increments and retain saved preview overrides.

## 0.10.4

- Chain Reach, Profile and Mount after the base attack bonus. Give NPC Mount a separate footer row clear of the type selector.

## 0.10.3

- Default automatic cover, flanking, range penalties and firearm touch attacks to All. Keep saved campaign values.

## 0.10.2

- Keep both members of a mounted pair in `traceMovement` so a personal exemption cannot hide the partner's exposure.
- Centralize PFRPG and 3.5E actor inputs for tracker updates, reach profiles, token sizing, movement modes, weapon hover and health checks. Keep existing units, native effects, sheet fields and API v1.
- Test scoped movement exposure against the Trigger Manager movement preset, including steps, Withdraw, simulated Acrobatics, pauses and cleanup. Add actor input fixtures for both supported rulesets.

## 0.10.1

- Limit attack options, native attack hooks, character transports, CT observers, State registration and GM commands to the existing PFRPG and 3.5E bindings. Retry option registration at tabletop initialization when the ruleset name arrives late.
- Separate the GM map refresh toolbar from ruleset-specific sheet and weapon merges. Launcher support, saved fields and public APIs are unchanged.
- Add ordered Lua 5.1 regression results against 251b42f and simulated startup, teardown and XML checks.

## 0.10.0

- Publish optional State v1 position, elevation, mounted and directed reach changes. Keep spatial calculations and movement in Geo.
- Wait on guided proposals and committed steps. Revalidate the remaining route after nested reactions and preserve movement exposure and shared costs.
- Add six editor recipes, native callback simulations and integration tests with Trigger Manager and Power Words.

## 0.9.1

- Rebuild mounted combat on the 0.8.1 baseline. Centre both tokens and synchronize native Combat Tracker space, including size changes and dismount restoration.
- Retain CT controls, ownership checks, shared movement, individual reactions, optional SHARETURN and explicit teleport participants. Remove the separate rider footprint, secondary spatial index and distance substitution from the 0.9.0 prototype.
- Keep the mounted API. Both footprint fields now describe current native space. Test native arrows, spell previews and visual scaling in Fantasy Grounds.

## 0.9.0 (reference branch)

- Add manual mounted combat on the PC Combat tab and individual CT NPC sheets. Keep the selected mount across dismounts and revalidate saved CT relationships.
- Share physical occupancy, movement modes and a distance budget. Preserve separate native footprints, attacks, reach, reaction exposures and AoE targets.
- Add host APIs for control, movement, initiative and indexed overlap queries. Support independent and joint teleportation.
- Synchronize initiative and use Initiative Nanny SHARETURN when compatible. No new required dependencies.

## 0.8.1

- Use native token distance for live ranged penalties, maximum range and firearm Touch AC. Reject stale owner advice after a height change.
- Use elevation-aware footprint estimates for projected shots and ranged planning. Expose the distance source and optional endpoint heights. Keep planar movement, reach, threats and cover unchanged.

## 0.8.0

- Add independent GM settings for automatic range penalties and firearm Touch AC. Both default to None and use the attacker's CT faction.
- Resolve native weapon increments, common PF1 attack names, thrown and projectile limits, Far Shot and early or advanced firearms per target. Warn on shots beyond maximum range.
- Add read-only rangedWeapon and rangedAttack host queries for actual and hypothetical positions. Share weapon classification with clear-shot previews.
- Exercise native attack, defence and confirmation scripts with simulated sheets, rolls and networking. Live FGU testing remains outstanding.

## 0.7.0

- Estimate ranged cover over the complete target footprint from a single firing corner. Rank origins with corner rays, then sample cell centres and refine uncertain results.
- Keep independent wall and creature counts, native modifier keys, melee rules and hard-only line of effect. Show exposed area samples with `/mgcover ranged`.
- Cache wall samples across movement and combined results within a single occupancy view. Add tests and benchmarks for repeated shots and hypothetical positions.

## 0.6.2

- Derive wall, creature and combined cover from independent obstruction flags on the same rays. Preserve the attack origin, wall-only Reflex bonus and gap rules.
- Add host-only ray diagnostics and an option to ignore all creature screens. Normal calls return compact counts and grades.
- Test overlap in both directions, multiple creature categories, large footprints, hypothetical attacks and wall-only parity.

## 0.6.1

- Count wall and creature obstruction once per ray. Three clear rays out of four now grant partial soft cover. Creature screens alone never grant Reflex bonuses or deny line of effect.
- Show partial cover in sky blue and regular cover in blue-violet. Report combined clear rays alongside wall visibility and apply the matching native attack key.
- Add regression checks for overlapping and independent blockers, ignored allies, reach attacks and ranged attacks.

## 0.6.0

- Add independent host campaign settings for automatic cover and melee flanking. Both default to None and filter by attacker CT faction.
- Use the native attack modifier handler and cover keys. Apply a labelled +2 Flanke roll bonus because neither primary ruleset has a flanking button. Warn the GM for total cover.
- Add host attack eligibility queries and ordered exception handlers for actual and hypothetical positions. Player attacks request private host decisions before rolling.
- Reference-script and simulated Lua tests only. Live networking and third-party attack chains require tabletop verification.

## 0.5.0

- Accept one explicit destination per participant in all four teleport calls and the GM command's `each` mode. Resolve CT aliases and reject missing, duplicate, extra and mixed destination inputs before movement.
- **Breaking change for teleport direction**. Bearings now run clockwise from north (0°), through east (90°), south (180°) and west (270°). Migrate 0.4.0 inputs with `(oldDirection + 90) % 360`. Other angle conventions are unchanged.
- Extend Lua coverage for swaps, cycles, mixed footprints, GM decisions, rollback, ownership and compass bearings. Live FGU checks remain outstanding.

## 0.4.0

- Add formation projection, landing checks, bounded joint alternative placement and direct group teleportation to API v1.
- Add GM conflict review, private owned-PC requests, completion callbacks and `/mgteleport`. Recheck placements on confirmation.
- Share direct token positioning with ordinary movement. Teleports bypass physical movement events and AoO, including the existing two-anchor executor option. Reconcile observed positions and rebuild reach after the batch.
- Lua 5.1 simulations and package checks only. Live host, owner and UI testing remains outstanding.

## 0.3.0

- Replace the full ranged grid with optional nearest clear firing positions, weapon-specific target distance and a private current-position check for owners.
- Add ordered, resumable tactical objectives, shared incremental pathfinding, tied optima and independent threat suppression handles to host API v1. Preserve the original twelve choices.
- Add GM adjacent melee ray tracing without changing cover decisions. Add a map-scoped manual refresh toolbar action. Automatic LOS and door change detection remains deferred.
- Lua simulations and archive validation only. Live host and owner verification remains outstanding.

## 0.2.8

- Add the host-only previewPath API for temporary footprint highlights. Restore the previous display on release and preserve staged movement.
- Support normal-only combat searches for controllers that ignore exposure.

## 0.2.7

- Pause automatic door detection. Remove pointer hooks and implicit door exports from token and weapon hover, queries and movement. Use /mgrefresh after door changes.
- Keep the 110-foot Actions preview, private player grades and existing host API v1 for controller integration.

## 0.2.6

- Cap friendly Actions previews at 110 feet for both GM and player hovers, including manual overrides. Preserve actual weapon ranges and combat queries.
- Keep wall and cover calculations on the GM computer. Skip door reads and ray tests for player requests with no visible targets in range. Clip large targets per square.
- Check the affected map when the GM pointer leaves a known door even within the same second. Cave02 reported pointer context with zero click callbacks. Passing over a switch can also cause an export.
- Test build only. Live client and host checks are still required.

## 0.2.5

- Test automatic door checks on a host click near an exported switch, pointer departure after a pause, relevant hover and GM geometry queries. Include mouse observations in /mgwatch probe. Recheck before a GM test move.
- Preview friendly ranged weapons from Actions using three cover shades and the weapon's maximum range. Keep melee threats, native attacks and movement independent.
- Show players private grades on visible CT token squares from owned sheets. Exclude hidden creatures from soft cover and discard stale replies.
- Test build only. FGU input routing, player visibility and rendering need live verification.

## 0.2.4

- Continue exact movement immediately when the host has no asynchronous timer. Remove host message polling and timer-induced suspensions. Preserve costs, validation, reactions and one committed event per transition.
- Keep /mgmove speed 100 as the requested default and support /mgmove speed 0 for immediate execution. Report the active timing mode or fallback in /mgmovestatus.
- Exercise timerless movement with the Trigger & Reaction Manager 0.1.2 departure adapter. Verify cancellation, duplicate callbacks and unavailable, synchronous, declined and failing timers.
- Test build only. No supported millisecond scheduler was found in the inspected FGU rulesets. Live rendering remains unverified.

## 0.2.3

- Read layer IDs, parent links, wall switches and transforms from their own fields. Ignore unrelated object and effect transforms. Honor disabled ancestors before rejecting a child transform.
- Include the layer ID and failing numeric field in GM diagnostics, including /mgbarriers without live or saved geometry.
- Test a translated module door, layered effects, invalid transforms, recovery and a synthetic 714-segment image. The original Cave02 export still needs an FGU check.

## 0.2.2

- Pace the shared movement executor at 100 ms between steps by default. Set delayMs per API call or use /mgmove speed for GM test routes. Zero keeps instant execution.
- Suspend before reactions, recheck each step and discard cancelled or duplicate callbacks. Add manual clock recovery on hosts without asynchronous timers.
- Interpret exported barrier types and toggle states. Show nearby cached flags with /mgbarriers. Reject attack corners beyond walls and closed doors.
- Allow a token grazing a wall to start a route away from the obstruction. Keep destination, occupancy and sweep checks.
- Test build only. Verify module state flags, host timing and client rendering in Fantasy Grounds.

## 0.2.1

- Apply an inclusive elevation limit to movement AoO candidates using the reactor's effective reach. Preserve other departure triggers, attack exposure, planar reach and overlays. Invalidate old routes on height changes.
- Show the departure height and movement AoO candidates in /mgmovementdebug. Expose movementExposure on manual observations, trace results, route results and committed steps.
- Add /mgwatch probe and /mgwatch check to compare native signals with a change in exported door or wall geometry. The normal export policy stays unchanged.
- Test build only. Live event delivery and the separate Trigger & Reaction Manager pre-step integration remain outstanding.

## 0.2.0

- Show geometric reach on hover by default. Attach reach cells to the token for 2D zoom and pan. Distinguish ordinary attacks through cover from uncovered threats and hide total cover.
- Shorten the delay for long manual moves to one second. Refresh single-cell short reach, executed steps and timerless hosts immediately.
- Add host API v1 calls for multiple attack components, reusable attack positions, steps, direct charges, hypothetical placement, flanking and terrain providers. Preserve the twelve original objectives. Reject stale searches and withhold safe results while threats are pending.
- Validate exact paths and execute individual transitions with optional pre-move continuations, cancellation and committed events. Add host testing commands. No reaction manager or NPC controller is required.
- Add regression cases, a combat integration example and performance measurements. Live FGU acceptance remains open.

## 0.1.4

- Cache wall exports across focus, token moves, generic image updates and elapsed time. Use /mgrefresh after edits. Optional /mgwatch on follows generic image updates during editing.
- Evaluate PF1 melee and ranged cover from eligible corners. Show only uncovered threats, preserve ordinary attacks with cover, and report cover in /mgcombat, /mgcover and the host API.
- Separate hard cover from allied and other soft cover. Add an opt-in character setting for feats that ignore allies and update nearby screens when creatures move.

## 0.1.3

- Export a private temporary copy of module image records on the host. Guard the temporary name and check cleanup after success or failure.
- Show cyan geometric reach and estimate sight, effect, spread and normal combat options from matching saved walls if current geometry cannot be read.
- Keep estimates separate from live queries, safe routes and reaction checks. Invalidate previews when the saved walls change.

## 0.1.2

- Give the Reach editor its own high-contrast palette, make unused values explicit and warn when minimum exceeds maximum.
- Try CoreRPG path and node export forms with per-stage diagnostics. Keep unverified movement previews separate from live queries, reactions and safe routes.
- Recalculate on movement when timers are missing. Show raw reach when live walls are unavailable.
- Resolve native target links in either direction, accept two-token measurements and preview adjacent routes with /mgpath shortest.

## 0.1.1

- Show **PF1 Map & Geometry Manager** in the Fantasy Grounds extension picker.
- Defer math lookups until the grid functions run so MGGrid can initialize before Lua libraries are available.

## 0.1.0

- Initial standalone PFRPG and 3.5E candidate for tabletop validation.
- Add host registry, square-grid geometry, sheet profiles, debounced reach, movement subscriptions and reaction lookup.
- Add movement and combat searches, private host previews, diagnostics and test commands.
