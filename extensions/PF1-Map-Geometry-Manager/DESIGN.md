# Implementation and verification report

PF1 Map & Geometry Manager 0.2.6 is a standalone host service with an owner-editable PC configuration. It leaves native callback chains, movement approval, targeting and CT action resolution intact. No native source or reference archives ship with the extension. The single-color widget texture was generated for this package. Dialog frames, controls and Open Sans fonts are local copies from Spell Targeting with the included font license.

## Integration evidence

Source inspection used the supplied 2026-10-06 announcements for CoreRPG (release 8), 3.5E (19), PFRPG (1.1) and 5E (11). No FGU executable or networked host/player session was used. These are reference revisions, not tested application versions.

- CoreRPG base.xml, manager_image, manager_combat, manager_token, manager_token_move, manager_actor, manager_actor_common and manager_image_distance establish image lifecycle, token links, movement signatures, CT space and reach fields, ownership and HRDD diagonal settings. Quick Map's grid offset and size conversions inform the coordinate convention.
- 3.5E manager_combat2, manager_gamesystem, gameelements and record_char_combat supply the native space/reach callbacks, five-unit grid, alternating diagonals and Combat tab anchor. PFRPG imports 3.5E. The PC's default follows CT reach, including native changes. Artwork scale never changes the footprint independently of CT space.
- 5E uses different diagonal defaults and NPC size handling. Its source was a compatibility reference only. It is excluded from the manifest.
- Spell Targeting 1.28.0 provided the live image export pattern, coordinate conversion and local 2D widget approach. The parser is adapted in walls.lua to retain open doors, sight and effect separately. Wall Draw's wall_sight and wall_render distinguish sight-only and transparent blockers from painted art. Neither package is loaded by this code. The host excludes their marker and wall CT records.

## Data flow

**native.lua** owns engine access. It registers additive Token and GameManager events, CT field changes, sheet handlers and open-image DB updates. It scans CT links on open or refresh. The map plus token ID index bypasses native linear CT scans during ordinary moves. Closing the last view removes the map. Grid changes rebuild map state. A same-cell drag updates image coordinates only. Movement through grid anchors emits observed deltas. Planned movement has a distance and a change event in the inspected ruleset. Neither establishes the ordered path actually committed. Repeated samples preserve crossings. A single long jump is explicitly inexact. A consumer with genuine waypoints can use traceMovement.

**walls.lua** exports only the image's parent record to a guarded, host campaign temporary XML file. FGU refused direct exports of FG Battle Maps with “Only non-module database nodes can be exported”. For module images the host follows the CoreRPG manager_item temporary record pattern. It checks that pf1mg_private_export is unused, creates a private root, copies the exact qualified record with DB.copyNode and exports that local root. It attempts deletion on both success and failure and checks the temporary path. No module record is edited. An existing root is left untouched. The module copy is experimental and must be checked for missing layers, token side effects, and faithful door states. Campaign images use record path and node variants with and without a wrapper tag. Each attempt clears the temporary data and verifies an empty file or a harmless marker. The host status identifies failures by export form. A conflicting unrelated file prevents export. The parser applies layer hierarchies and affine XY matrices in Y-up space before flipping Y for token coordinates. Layer identity, parent links and wall switches come from direct layer fields. A layer matrix may also appear in a transform element. Child objects can have independent scales, IDs and matrices. Disabled ancestors suppress the branch. Unsupported transforms on active geometry invalidate the snapshot and report the layer and field to the host. A closed polygon flag joins the ends. Open or disabled segments stay out of the collision index. Transparent barriers block movement and effect. Allow-move barriers can block sight. Toggleable doors and walls block reach and movement when closed. A closed window still permits sight. Illusions permit movement and effect. Terrain and shadow casters remain permeable. Pits block movement and effect only when the export explicitly signals triggered, trapped or sprung. This is a GM convention. An unreported trap cannot be inferred from a token's position. These are interpretations of exported metadata. Lighting, one-way visibility, terrain volumes and special barrier rules can differ in the engine.

Generic image notifications include movement and focus. They trigger a grid signature check after 0.4 seconds with a timer or on the next host query or movement. Map open, grid rebuild, targeted door checks, manual refresh and the optional /mgwatch on editing mode can trigger an export. No periodic export runs. There is no reliable per-door event in the inspected scripts. Use /mgrefresh after edits even if status says valid. Forced refresh also rereads CT links. When a live export fails or a recognized layer cannot be interpreted, the public API reports unavailable geometry. Explicit LoS off and campaign images with no occluder list are interpreted as clear and labeled in status. A module copy with no segments is treated as unavailable unless LoS is explicitly off. Module assets may hide geometry outside the export. Compare against a known closed door first. When live geometry is unavailable, a separate GM preview map can estimate geometric reach, visibility, effect, spread, normal movement and the six normal combat options. The saved segment index is refreshed with the image snapshot. Changed saved walls invalidate its ray cache and prior reports. Safe options and reaction checks remain unavailable. The host reads the exact saved field in db.xml or the matching module override, using the path lookup adapted from Spell Targeting. Missing saved segments yield a grid-and-occupancy estimate for ordinary movement alone. Neither estimate changes the live registry, ray cache or reaction index.

**grid.lua** stores occupied cells, complete square bounds, scale, obstacle signatures and eight-cell buckets per map. A change compares old and new segment sets, rebuilds the wall index and evicts that map's ray cache. Each enabled ally's full reach rectangle is tested against every changed segment bounding box, including removed walls and the hole inside minimum reach. Only intersecting allies rebuild. This is conservative for long diagonal walls. A map read failure or recovery invalidates all affected-map reach. Sight uses occupied cell centers. Effect uses the directional cover rays. Endpoints are inset slightly to distinguish parallel and intervening borders. Movement clips the obstacle against the open convex sweep of the whole footprint, allowing flush parallel movement while preventing diagonal clipping. Point-like LOS, cover, precise corner peeking and three-dimensional attacks require separate adjudication.

Only the actual starting footprint may graze a barrier. The clipped intersection must stay within the outer half of an edge cell, on a side the token is leaving. A segment across the interior, newly swept area, blocked destination or hostile occupant still fails. This exception never legalizes a new destination. A failed start reports the reason when known.

**cover.lua** rejects attack origins separated from their occupied cell center by an effect barrier. These per-cell results share the map revision cache. It checks direct lines from corners without crossing the source footprint. Adjacent melee checks all eligible rays for wall cover. Other attacks choose one origin for four target corners. Three clear corners suggest partial cover. Adjacent partial uses the fraction of eligible rays. If no corner is exposed, grid.lua projects wall intervals onto the target's facing edges to check narrow gaps. Classification is planar and approximate near coincident edges. Low walls require a blocking segment in the export. The extension cannot infer obstacle height or cover from artwork.

**registry.lua** caches all wall-clear origins per candidate cell and indexes those candidates in reverse. Integer traversal tests the interiors of intervening creature cells. Rays along an exact edge do not enter a creature. The source and target bodies are excluded. A change in nearby occupancy refilters soft cover without rebuilding wall rays. Movement queries exclude the moving creature even when its current square would screen a hypothetical path. The ally exception applies to matching friend or foe factions only. The character setting and the two separate soft-cover flags allow the GM to distinguish other blockers.

**registry.lua** maintains occupant sets and reverse geometric reach. Templates cache up to 64 relative patterns by size, grid rule and limits. The d20 10-foot second-diagonal exception applies to melee on five-unit alternating grids. Minimum range compares closest squares. Raw reach moves immediately, and the old reverse entries disappear. For larger footprints or reach over one square, a one-second callback checks actor record identity before restoring reach. A one-cell body with up to one square of reach and all executor transitions rebuild immediately. A newer move makes older callbacks harmless. Without a working timer, committed movement immediately refreshes reach. Without live walls, selected and all modes show saved reach if possible and raw cells otherwise. Raw and geometric can be empty. Active is a filtered view joining live registration dictionaries. Reaction changes and round advancement do no geometry work. A 4096-entry per-map ray cache is cleared at capacity. No all-pairs matrix is maintained.

**path.lua** runs bounded binary-heap Dijkstra. Position plus diagonal parity identifies a state. Cardinal steps preserve parity. HRDD can also use equal or Euclidean diagonals. Same-faction non-neutral creatures permit traversal but prevent stopping. Other bodies block entry. This is an ordinary ground-movement model without squeezing, flight, acrobatics, forced movement or exceptional creature rules. Diagonal movement checks the entire wall sweep and new footprint occupancy. The pure engine supports per-cell terrain multipliers using the largest under the arriving body. No reliable native difficult-terrain cost field was found, so native terrain costs default to one. Spread starts from every source cell, ignores occupants and checks effect blockers. The normal and safe searches share placement, edge and exposure calculations. Only departed squares can provoke. Exposure represents potential reactions.

**combat.lua** evaluates all targets through two searches. The shared frontier can continue beyond twice speed by max(8 grid steps, speed), configurable via lookahead. This distinguishes proven over-budget attacks from exhaustion or an unknown longer route. It also supplies a legal prefix of a shortest path to direct adjacent contact for approach. Very distant or sealed targets can lack an approach result. The search stops early once all objectives are resolved beyond double speed. Each mode has a default 12000-state cap. Ties prefer lower cost, then Y, X and parity. Range checks precede ray tests. Only candidates that can improve an objective need expensive validation. Cache entries are local to the target and request. Range penalty is minus two per increment past the first. Firing exposure is independent of departure exposure.

**overlay.lua** defaults to hover. The host wraps CoreRPG TokenManager.getReachUnderlayGridUnits only for managed, enabled tokens while the overlay is on. It preserves native space and faction display and delegates other calls to the previous function. Switching off asks CoreRPG to refresh its underlays. Shutdown restores the function if this extension still owns it. Test co-loaded overrides and third-party underlays, since the native size helper removes and rebuilds underlays.

Reach uses pooled, disabled token-local 2D bitmap widgets, following the active token pattern in CoreRPG manager_token. Coordinates use the observed 100 units per grid square and offset from the actual token center. Zoom and pan are handled by the parent transform without a Lua timer or mouse re-entry. Verify scaling and rotation on the tabletop. Path and area previews and fallback hosts without token widgets use image-space projection. Non-hover modes and previews poll every 150 ms when timers exist. Without a timer an image-space preview can require another draw after a camera change. No paint layers or geometry broadcasts are created. **debug.lua** and **trial.lua** use host chat. **api.lua** is the only integration surface.

## Planning and movement

**plans.lua** normalizes caller-supplied attack components. Normal and safe searches share placements and edges. Each attack destination keeps a predecessor reference. Filtering, sorting and range checks precede the expensive ray tests. A request caches location threats, target details and partner ranges. Stationary, neighboring step and direct charge checks need no path search. Large actors use occupied square pairs. The flanking test requires the line between attacker and partner centers to cross opposite defender boundaries, a clear effect line for the attacker and uncovered threat for the partner. Prospective placement removes the mover from its old cells. This also allows hostile partners to be tested on demand without persistent threat indexing.

A charge samples a direct line toward the target center, rounds to grid anchors and tries the first attack position for each melee profile. It validates the straight sweep, each transition, diagonal side cells, cost and obstructions. There is no fallback around a blocker. Rounding and alternative approaches to large targets can require GM judgment. Terrain comes from explicit multipliers or a host provider. Registration changes, placement, reach completion, terrain and wall changes advance the map epoch. Reports also carry the map object and obstacle revision so closing and reopening a map cannot revive an old plan. Door changes still require refresh.

**travel.lua** checks a complete ordered path before starting and rechecks the proposed step after continuations, before each write. It preserves diagonal parity. Native manager_token_move exposes planned movement changes and distance, with no verified resumable animation contract. The host uses the same token.setPosition primitive seen in the existing map extensions, once per anchor, and checks readback. A synchronous onMove and a synthesized readback for the same position collapse to one registry change. Teleport uses only its endpoints. Execution uses discrete steps without interpolation or player approval. The first commit can occur inline. An animated step uses a single pending one-shot callback. A timerless job continues in the same loop. The executor revalidates at wake and after reactions, with no pending clock during a reaction. Cancellation invalidates outstanding callbacks.

### Movement timing on FGU

The reported FGU 5.1.18 host had no working asynchronous timer. Inspection followed the 2026-10-06 PFRPG import chain through 3.5E to CoreRPG and checked 5E. No ruleset defines or uses `Timer.start` or provides a verified general-purpose millisecond scheduler. The reference files describe ruleset Lua, so they cannot establish which functions other engine builds or extensions expose.

- CoreRPG manager_game and manager_utility dispatch registered callbacks when an event occurs. The delayed effect updates in manager_effect flush when the effect batch ends. The action queue advances on action completion.
- manager_token_move tracks planned paths and approvals. It offers no verified delayed continuation per grid transition.
- manager_oob handles incoming messages. Delivery has no requested time interval or guaranteed deferral. Reading os.clock only measures time. The experimental message loop in 0.2.3 could stop after one step when it could not defer a callback. It has been removed.

**move_clock.lua** uses the optional host function `Timer.start(seconds, callback)` via MGNative.later. A provider must schedule the callback for later. Missing, failed, rejected or inline scheduling selects immediate execution for all remaining steps. A queued callback is one-shot and cancellation invalidates it. A provider accepting work but silently losing the callback cannot be detected by a second native timer. The host may consume a pending interval early with advanceMovement. Only a hook may suspend. Test delayed readback, snapping, locks and client replication. The service stops on an unconfirmed write and never selects a replacement destination. Committed positions are retained on cancellation.

Trigger & Reaction Manager 0.1.3 uses the [pre-transition contract](API.md#reaction-consumer) for departure reactions. Tests exercise its space.lua adapter with simulated FG actor lookups and prompts. NPC tactics remain the responsibility of a separate controller.

## Ranged previews and automatic door checks in 0.2.6

The supplied 3.5E record_char_weapon.xml and char_weapon.lua define the weapon rows inherited by PFRPG. A row hover chains the previous script and leaves the attack controls intact. Type 1 and a positive rangeincrement enable the preview. The optional weaponlist entry field mg_range_steps overrides the maximum number of increments. The host caps the resulting Actions range at 110 feet and skips distant targets before any player-requested door check. Large targets are clipped per cell. The host caches one viewport by shooter, limits, geometry revision and map epoch. Horizontal runs share widgets. This is synchronous and large zoomed-out views may be slow.

The OOB request names the CT source, weapon row and locally visible CT tokens with their positions. The host resolves the weapon and recipient from the registered PC and DB owner. It rejects mismatched positions and checks CT and token visibility settings. Only the submitted visible creatures participate in soft cover. Replies contain request identifiers and indexed grades by target footprint. The client rechecks ownership, positions and visibility before drawing. No wall list or extra actors are transmitted. The host cannot independently reconstruct per-client fog or authenticate a visibility claim using these callbacks. The display relies on the native client visibility check and deliberately omits empty cells. Check visibility changes and large tokens with two clients in FGU.

The reported Cave02 toggle changed the export while all three legacy counters stayed at zero. Optional image click and hover wrappers use proximity to known switches in image or view coordinates. The reported follow-up probe saw the pointer over the door and zero click callbacks. Check once as the host pointer leaves a known switch, including a quick pass. Verify coordinates at different zoom levels. The probe suppresses automatic checks on its map. Normal operation compares fresh snapshots without guessing which way the door moved. Relevant fallback hovers and commands use a two-second clock interval. Pointer departure, a host click release near a switch or a GM test move can bypass that interval. No background polling is required.

## Elevation and door diagnostics in 0.2.1

CoreRPG manager_token adjusts token height by the image grid size per wheel increment and refreshes the height label from onMove. The host retrieves the raw height with the position and converts it using map units divided by grid size. The movement check only visits registered reactors already identified by the planar departure lookup. An elevation change invalidates the movement snapshot without rebuilding any sight lines or reach templates. No automatic terrain extraction, animation or weapon detection is involved.

CoreRPG campaign/scripts/image.lua forwards onStateChanged to toolbar display logic. The reference gives no guarantee that a native door toggle invokes that callback. The opt-in probe counts database onUpdate calls before coalescing, token onMove calls and the image control's onStateChanged when it can safely wrap the function. It forwards arguments and return values and only restores its own wrapper. Close, control replacement, grid reset, cancellation and unload release the observer. Use a door click and an unrelated action in separate trials. A change in the exported segment revision with zero observed signals is possible. A generic event shared with focus or movement cannot reliably select door changes by itself.

## Measured performance

### Version 0.2.0

Run `lua5.1 tests/map_geometry_perf.lua`. These are CPU milliseconds on one cloud host. The 80×80 arena has 100 segments, five friendly characters with reactions and 100 hostiles. The benchmark excludes FGU, XML export, networking and rendering. A consecutive run of the same legacy workload on 0.1.4 and 0.2.0 gave the following results. Small differences vary between runs.

| Legacy workload | 0.1.4 | 0.2.0 |
| --- | ---: | ---: |
| Register 105 actors | 5.23 | 5.66 |
| 1,000 moves | 19.54 | 23.62 |
| 1,000 distance, sight and effect triples | 12.03 | 14.69 |
| Twelve objectives per target, median of nine | 64.16 | 63.79 |

New planner workload for one NPC against five targets with two melee and two ranged components, a combination, stationary, steps and charges at speed 30. Both modes share work across all four components. Legacy objectives have a longer lookahead. Compare the two new runs to isolate the effect of inspecting additional destinations.

| Metric | Limit 8 per mode | All |
| --- | ---: | ---: |
| Attack stops returned | 16 | 220 |
| Total median of five, ms | 18.51 | 83.23 |
| Final run total, ms | 18.36 | 82.90 |
| Searches / states | 2 / 410 | 2 / 410 |
| Search / alternative inspection, ms | 4.97 / 0.18 | 4.30 / 69.65 |
| Distances / sight and effect queries | 75 / 150 | 590 / 1180 |
| Profile cover checks | 149 | 1100 |
| Flank checks / ms | 8 / 0.23 | 37 / 0.33 |
| Target / location / ray cache hits | 80 / 16 / 166 | 585 / 117 / 1196 |

Final-run counters include cache reuse between modes. Inspection timing covers the alternatives loop only. Other phases include stationary, step and charge checks. Flank timings overlap those phases. A mock native adapter ran 200 validated transitions with registry updates in 17.18 ms, about 0.086 ms each.

A second map used 714 synthetic segments and 51 samples per case. This reproduces the segment count of the cave screenshot, with a different layout. The table measures immediate reach updates on movement. The one-second delay reduces repeated work on larger manual moves where a timer exists.

| Footprint | Reach | Median ms | 95th percentile ms |
| --- | ---: | ---: | ---: |
| 1×1 | 5 | 0.45 | 0.75 |
| 1×1 | 20 | 3.60 | 5.00 |
| 2×2 | 20 | 7.29 | 9.96 |
| 2×2 | 40 | 27.33 | 32.69 |

### Historical measurements

In a 0.1.4 rerun with corner cover, setup took 4.46 ms, 1000 distant hostile moves took 17.80 ms, 1000 query triples took 11.25 ms and median combat evaluation took 50.62 ms. No additional wall-based reach builds ran during the moves. Nearby screens can require extra soft-cover checks. These results exclude the FGU renderer and export.

The measurements below are from the original 0.1.0 development run. The repeatable Lua 5.1 workload in tests/map_geometry_perf.lua uses an 80 by 80 map, 100 wall segments, five enabled allies with active reactions and 100 enemies. Times are CPU milliseconds from os.clock on one cloud machine. There is no graphics, DB export, network or FGU overhead in this test.

| Operation | Observed CPU time |
| --- | ---: |
| Register all 105 actors, including five geometric builds | 1.42 ms |
| Five reach builds within registration | 0.64 ms |
| 1000 hostile grid changes, no extra allied builds | 13.57 ms |
| 1000 target rows, each with distance, sight and effect | 7.67 ms |
| One NPC against five allies, 60 options, nine runs | 51.93 ms median, 71.96 ms maximum |

An initial run took 67.26 ms median for combat. Skipping exposure allocation at unthreatened origins and specializing single-bucket queries reduced that median in the measured rerun. Across nine evaluations the final sample explored 23148 states in 18 searches with 963 candidate validations. About 435 ms of 501 ms total was inside search including its goal callback. CPU time varies by host. Avoid evaluating every NPC on token motion. Large budgets, dense walls, many shadows, XML export and per-cell widgets still need real-session profiling. Timings overlap and should not be summed. CI checks search and rebuild counts instead of machine-specific latency limits.

## Remaining validation

The automated suite covers the pure geometry, synthetic XML, host and client mocks, timers, widget calls, command dispatch, workload and archive contents. FGU rendering, supported timer signatures, callback order, ownership changes, drag sampling, exact map origin, rotated image layers, module maps, masked areas and co-loaded extensions still require the [tabletop plan](TESTING.md). This build assumes regular square grids with a positive image size, complete grid cells, CT footprints of at most 32 cells per side, automatic reach up to 64 grid steps and exported wall spans up to 4096 cells. Extreme or unsupported data should be checked with the GM.
