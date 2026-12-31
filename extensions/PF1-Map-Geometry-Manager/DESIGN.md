# Implementation and verification report

PF1 Map & Geometry Manager 0.12.5 is a standalone host service with an owner-editable PC configuration. It leaves native callback chains, movement approval, targeting and CT action resolution intact. No native source or reference archives ship with the extension. The single-color widget texture was generated for this package. Dialog frames, controls and Open Sans fonts are local copies from Spell Targeting with the included font license.

## Integration evidence

Source inspection used the supplied 2026-10-06 announcements for CoreRPG (release 8), 3.5E (19), PFRPG (1.1) and 5E (11). No FGU executable or networked host/player session was used. These are reference revisions, not tested application versions.

- CoreRPG base.xml, manager_image, manager_combat, manager_token, manager_token_move, manager_actor, manager_actor_common and manager_image_distance establish image lifecycle, token links, movement signatures, CT space and reach fields, ownership and HRDD diagonal settings. Quick Map's grid offset and size conversions inform the coordinate convention.
- 3.5E manager_combat2, manager_gamesystem, gameelements and record_char_combat supply the native space/reach callbacks, five-unit grid, alternating diagonals and Combat tab anchor. PFRPG imports 3.5E. The PC's default follows CT reach, including native changes. Artwork scale never changes the footprint independently of CT space.
- 5E uses different diagonal defaults and NPC size handling. See the [migration report](Geo-CoreRPG-5E-Migration-Report.md) for the experimental adapter and native modifier tests.
- Spell Targeting 1.28.0 provided the live image export pattern, coordinate conversion and local 2D widget approach. The parser is adapted in walls.lua to retain open doors, sight and effect separately. Wall Draw's wall_sight and wall_render distinguish sight-only and transparent blockers from painted art. Neither package is loaded by this code. The host excludes their marker and wall CT records.

## Startup boundaries

`MGStartup.usesD20Bindings()` reads the session name only at initialization. PFRPG imports the 3.5E sheet and attack contracts. An attack handler or a window with the same name in another ruleset is insufficient evidence of compatibility. Both peers check the binding before installing combat options, attack and character request handlers or State metadata. The GM installs the existing map callbacks and CT observers in their original order before hydrating open images and registering commands. Missing ruleset identity at tabletop initialization leaves these integrations inactive.

The CoreRPG toolbar merge lives in `campaign/refresh.xml`. The five sheet and weapon merges separately require PFRPG or 3.5E. CoreRPG and 5E now share the map callbacks with a separate CT field list and filtered commands. MGGrid.new binds portable and 5E policy flags once per map. Only PFRPG and 3.5E replace the reach underlay callback and install mounted control, player teleport and State v1.

## Data flow

**actor_data.lua** groups the read-only d20 actor inputs. CT space and base reach are already adjusted by the ruleset. Missing values default to one image grid unit. Token sizing uses native rounding at matching scales and the existing image-unit conversion otherwise. The sheet editor can still use native record reach off the tracker. PC speed prefers final over total. Mounted movement retains special modes and English NPC speed parsing. Post-reaction movement and flanking retain their distinct health checks. No new settings, migrations, persistent cache or per-cell actor reads are needed.

**native.lua** owns map and token callbacks. It registers additive Token and GameManager events, CT field changes, sheet handlers and open-image DB updates. It scans CT links on open or refresh. The map plus token ID index bypasses native linear CT scans during ordinary moves. Closing the last view removes the map. Grid changes rebuild map state. A same-cell drag updates image coordinates only. Movement through grid anchors emits observed deltas. Planned movement has a distance and a change event in the inspected ruleset. Neither establishes the ordered path actually committed. Repeated samples preserve crossings. A single long jump is explicitly inexact. A consumer with genuine waypoints can use traceMovement.

**walls.lua** exports only the image's parent record to a guarded, host campaign temporary XML file. FGU refused direct exports of FG Battle Maps with “Only non-module database nodes can be exported”. For module images the host follows the CoreRPG manager_item temporary record pattern. It checks that pf1mg_private_export is unused, creates a private root, copies the exact qualified record with DB.copyNode and exports that local root. It attempts deletion on both success and failure and checks the temporary path. No module record is edited. An existing root is left untouched. The module copy is experimental and must be checked for missing layers, token side effects, and faithful door states. Campaign images use record path and node variants with and without a wrapper tag. Each attempt clears the temporary data and verifies an empty file or a harmless marker. The host status identifies failures by export form. A conflicting unrelated file prevents export. The parser applies layer hierarchies and affine XY matrices in Y-up space before flipping Y for token coordinates. Layer identity, parent links and wall switches come from direct layer fields. A layer matrix may also appear in a transform element. Child objects can have independent scales, IDs and matrices. Disabled ancestors suppress the branch. Unsupported transforms on active geometry invalidate the snapshot and report the layer and field to the host. A closed polygon flag joins the ends. Open or disabled segments stay out of the collision index. Transparent barriers block movement and effect. Allow-move barriers can block sight. Toggleable doors and walls block reach and movement when closed. A closed window still permits sight. Illusions permit movement and effect. Terrain and shadow casters remain permeable. Pits block movement and effect only when the export explicitly signals triggered, trapped or sprung. This is a GM convention. An unreported trap cannot be inferred from a token's position. These are interpretations of exported metadata. Lighting, one-way visibility, terrain volumes and special barrier rules can differ in the engine.

Generic image notifications include movement and focus. They trigger a grid signature check after 0.4 seconds with a timer or on the next host query or movement. Map open, grid rebuild, manual refresh and the optional /mgwatch on editing mode can trigger an export. No periodic export runs. There is no reliable per-door event in the inspected scripts. Use /mgrefresh after edits even if status says valid. Forced refresh also rereads CT links. When a live export fails or a recognized layer cannot be interpreted, the public API reports unavailable geometry. Explicit LoS off and campaign images with no occluder list are interpreted as clear and labeled in status. A module copy with no segments is treated as unavailable unless LoS is explicitly off. Module assets may hide geometry outside the export. Compare against a known closed door first. When live geometry is unavailable, a separate GM preview map can estimate geometric reach, visibility, effect, spread, normal movement and the six normal combat options. The saved segment index is refreshed with the image snapshot. Changed saved walls invalidate its ray cache and prior reports. Safe options and reaction checks remain unavailable. The host reads the exact saved field in db.xml or the matching module override, using the path lookup adapted from Spell Targeting. Missing saved segments yield a grid-and-occupancy estimate for ordinary movement alone. Neither estimate changes the live registry, ray cache or reaction index.

**grid.lua** stores occupied cells, complete square bounds, scale, obstacle signatures and eight-cell buckets per map. A change compares old and new segment sets, rebuilds the wall index and evicts that map's ray cache. Each enabled ally's full reach rectangle is tested against every changed segment bounding box, including removed walls and the hole inside minimum reach. Only intersecting allies rebuild. This is conservative for long diagonal walls. A map read failure or recovery invalidates all affected-map reach. Sight uses occupied cell centers. Effect uses the directional cover rays. Endpoints are inset slightly to distinguish parallel and intervening borders. Movement clips the obstacle against the open convex sweep of the whole footprint, allowing flush parallel movement while preventing diagonal clipping. Point-like LOS, cover, precise corner peeking and three-dimensional attacks require separate adjudication.

Only the actual starting footprint may graze a barrier. The clipped intersection must stay within the outer half of an edge cell, on a side the token is leaving. A segment across the interior, newly swept area, blocked destination or hostile occupant still fails. This exception never legalizes a new destination. A failed start reports the reason when known.

**cover.lua** rejects attack origins separated from their occupied cell center by an effect barrier. These per-cell results share the map revision cache. It checks direct lines from corners without crossing the source footprint. Adjacent melee checks all eligible rays for wall cover. Nonadjacent melee chooses one origin for four target corners. Three clear corners suggest partial cover. Adjacent partial uses the fraction of eligible rays. If no corner is exposed, grid.lua projects wall intervals onto the target's facing edges to check narrow gaps. Classification is planar and approximate near coincident edges. Low walls require a blocking segment in the export. The extension cannot infer obstacle height or cover from artwork.

Ranged attacks use one eligible origin for the complete footprint. The first pass walks target corners with the original endpoint insets. A clear candidate also needs unobstructed centres in every cell. Other origins are ordered by clear corners, then by exposed cell centres. An origin can be skipped when its wall obstruction cannot improve a partial result. Medium targets retain competing origins after one blocked centre. Uncertain estimates use four subcell centres per square, then sixteen only for a tie in combined or wall exposure. Finer samples replace the previous count. Earlier obstruction evidence still prevents a false no-cover result. Total cover uses the existing wall-only corner and gap test.

Integer and fractional endpoints use the same grid walk. Crossing times use exact binary fractions for the subdivisions. Zero-width edge contacts and ties follow the original creature rule. A sample obstructed by several categories counts once. The current wall index owns the lifetime of cached hard samples. The occupancy memo uses a lazy per-column lookup into occupied cells. An epoch or occupancy-table change discards combined results and this memo. Cache limits are checked between calls at 32,768 hard samples, 8,192 crossed cells and 2,048 combined results per map. No timer, path search or new map scan is involved.

**registry.lua** caches all wall-clear origins per candidate cell and indexes those candidates in reverse. Integer traversal tests the interiors of intervening creature cells. Rays along an exact edge do not enter a creature. The source and target bodies are excluded. A change in nearby occupancy refilters soft cover without rebuilding wall rays. Movement queries exclude the moving creature even when its current square would screen a hypothetical path. The ally exception applies to matching friend or foe factions only. The character setting and the two separate soft-cover flags allow the GM to distinguish other blockers.

**registry.lua** maintains occupant sets and reverse geometric reach. Templates cache up to 64 relative patterns by size, grid rule and limits. The d20 10-foot second-diagonal exception applies to melee on five-unit alternating grids. Minimum range compares closest squares. Raw reach moves immediately, and the old reverse entries disappear. For larger footprints or reach over one square, a one-second callback checks actor record identity before restoring reach. A one-cell body with up to one square of reach and all executor transitions rebuild immediately. A newer move makes older callbacks harmless. Without a working timer, committed movement immediately refreshes reach. Without live walls, selected and all modes show saved reach if possible and raw cells otherwise. Raw and geometric can be empty. Active is a filtered view joining live registration dictionaries. Reaction changes and round advancement do no geometry work. A 4096-entry per-map ray cache is cleared at capacity. No all-pairs matrix is maintained.

**path.lua** runs bounded binary-heap Dijkstra. Position plus diagonal parity identifies a state. Cardinal steps preserve parity. HRDD can also use equal or Euclidean diagonals. Same-faction non-neutral creatures permit traversal but prevent stopping. Other bodies block entry. This is an ordinary ground-movement model without squeezing, flight, acrobatics, forced movement or exceptional creature rules. Diagonal movement checks the entire wall sweep and new footprint occupancy. The pure engine supports per-cell terrain multipliers using the largest under the arriving body. No reliable native difficult-terrain cost field was found, so native terrain costs default to one. Spread starts from every source cell, ignores occupants and checks effect blockers. The normal and safe searches share placement, edge and exposure calculations. Only departed squares can provoke. Exposure represents potential reactions.

**combat.lua** evaluates all targets through two searches. The shared frontier can continue beyond twice speed by max(8 grid steps, speed), configurable via lookahead. This distinguishes proven over-budget attacks from exhaustion or an unknown longer route. It also supplies a legal prefix of a shortest path to direct adjacent contact for approach. Very distant or sealed targets can lack an approach result. The search stops early once all objectives are resolved beyond double speed. Each mode has a default 12000-state cap. Ties prefer lower cost, then Y, X and parity. Range checks precede ray tests. Only candidates that can improve an objective need expensive validation. Cache entries are local to the target and request. Range penalty is minus two per increment past the first. Firing exposure is independent of departure exposure.

**overlay.lua** defaults to hover. The host wraps CoreRPG TokenManager.getReachUnderlayGridUnits only for managed, enabled tokens while the overlay is on. It preserves native space and faction display and delegates other calls to the previous function. Switching off asks CoreRPG to refresh its underlays. Shutdown restores the function if this extension still owns it. Test co-loaded overrides and third-party underlays, since the native size helper removes and rebuilds underlays.

Reach uses pooled, disabled token-local 2D bitmap widgets, following the active token pattern in CoreRPG manager_token. Coordinates use the observed 100 units per grid square and offset from the actual token center. Zoom and pan are handled by the parent transform without a Lua timer or mouse re-entry. Verify scaling and rotation on the tabletop. Path and area previews and fallback hosts without token widgets use image-space projection. Image-space previews can require a redraw after a camera change. The host listens for Token onSelectionChanged and reads Token.getSelectedTokens(image.getDatabaseNode()) on initial selected view and changes. Only sorted map-local IDs are cached for selection. Duplicate or reordered sets skip painting. An unscoped notification compares open views. Selection does not invalidate reach, paths, geometry, or the active weapon or route preview. The selection timer has been removed. Debug commands and mount selection still read the image control on explicit invocation. No paint layers or geometry broadcasts are created. **debug.lua** and **trial.lua** use host chat. **api.lua** retains the 62 public functions. **startup.lua** also provides capability discovery.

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

## Ranged previews in 0.3.0

The supplied 3.5E record_char_weapon.xml and char_weapon.lua define the Actions rows inherited by PFRPG. The extension chains the row callbacks. Clear shot starts off. The numeric editor displays 30 feet for a fresh weapon and writes the existing mg_target_distance string on edit or first activation. Saved blanks and enabled weapons without a distance keep the uncapped setting. The display uses -1 internally for blank and preserves zero. A positive rangeincrement and type 1 are required. The original increment override mg_range_steps and 110-foot preview ceiling still apply. Speed comes from speed.final with speed.total as the alternate field. Missing speed allows only stationary checks.

The host checks one outgoing CT target and evaluates stationary first. A successful square requires no path search. Otherwise a single normal tree settles all ties at the first successful cost. The client sends the source and one visible target. The host checks their live positions and the owned sheet, resolves the weapon, then uses the same search as GM hover with full occupancy. All tied destinations take precedence over shared route cells. PC token hover uses the same reach collector and shades as the GM. Requests do not change the GM overlay or stage a move.

The host routes replies to DB.getOwner on the linked sheet. OOB has no authenticated sender argument. Clients check local ownership, serial, position and visibility again before drawing token-local widgets. Results can indirectly reveal hidden obstructions. Only relative offsets grouped by color are sent, subject to a 65536-byte message limit. Oversized previews are omitted. Leave, movement, invalidation, map close and ownership loss clear the preview. Re-hover after a change. No polling or per-cell requests.

## Manual refresh

HOLD POINT: Automatic LOS geometry and door state change detection is deferred pending suitable native Fantasy Grounds API support.

The isolated refresh.lua toolbar adapter uses CoreRPG ToolbarManager, imagewindow_toolbar and the native outer-window getImage convention. Its action passes one image ID to MGNative.refresh. The slash command omits the argument for all maps. Refresh advances the map epoch even on an identical export. Geometry changes invalidate affected indexed threats and line caches. Snapshots and previews expire for that map. No new image observers or timers are used.

## Adjacent melee investigation

Reproduce with tests/map_geometry_tactical.lua. The source occupies (1,1), the target (2,1). Corner order is top left, top right, bottom right, bottom left. The trace comes from the real pair loop and checks the direct intersection even when a prior filter has excluded the ray. This extra diagnostic never contributes to the result.

| Fixture | Eligible rays clear | Direct blocks on eligible origins | Rejected despite no direct hit | Result |
|---|---|---|---|---|
| Open | 12/12 | 0 | 0 | None |
| Target cut at x=2.6, y=1 to 1.45 | 9/12 | 3 | 0 | Partial |
| Source cut at x=1.8 over the same span | 6/12 | 2 | 4 | Cover |
| Wall on shared edge | 0/12 | 12 | 0 | Total |
| Shared wall with slit at y=1.135 to 1.14 | 0/12 | 12 | 0 | Cover |

- Four of the 16 pairs point through the attacker's interior in this layout. outward excludes these from the denominator even on an empty map. Perimeter tangents qualify. Other layouts can have different counts.
- origins checks the segment from the source cell center to just inside its corner. A veto counts every otherwise eligible ray from that corner as blocked. The target receives no equivalent origin test. A target-only cut caused direct intersections in this fixture. A source-side cut rejected four rays that would have missed the wall.
- Each endpoint moves 0.00001 of the way toward its cell center. This separates shared corners across a wall and keeps a parallel wall just outside a cell from counting. A tiny intersection near a border can therefore differ from a line drawn exactly on the lattice.
- If no corners are visible, gap checks exposed near-edge intervals from allowed origins. In the slit case the existing result uses a synthetic 0/4 for cover. The debug summary separately shows the actual 0/12. Adjacent melee never applies creature soft cover. No grading rule changed.
- The visualization samples the inset endpoints with disabled 2D widgets. Rays can coincide or collapse to a single pixel. Select one numbered ray for inspection. Trace arrays, hit lists and extra intersection checks are only enabled during a requested adjacent diagnostic.

## Shared tactical benchmark

Lua 5.1, five runs on one cloud CPU, 105 actors, 100 segments, five targets, four profiles, two cover requirements and two policies. Run tests/map_geometry_perf.lua. All calls includes effect and partner tests. Timings exclude FGU rendering, exports and networking.

| Unique limit | Objectives visited | Results | Searches | States | Cover grades | All cover calls | Flank checks | Median ms |
|---|---|---|---|---|---|---|---|---|
| 1 | 3 | 1 | 1 | 215 | 1 | 2 | 1 | 9.59 |
| 5 | 11 | 5 | 1 | 215 | 219 | 337 | 3 | 28.09 |
| Unlimited | 80 | 26 | 2 | 410 | 1044 | 1624 | 8 | 129.98 |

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

## Teleportation in 0.5.0

CoreRPG's TokenManager handles native onMove and TokenMoveManager listens for planned paths. Neither is replaced. The existing travel executor routes its teleport type to the same batch as the standalone API. The participant guard spans synchronous writes and rollback. Late onMove reads the already reconciled cell. The registry migrates occupancy before any reach rebuild, reuses wall geometry and refreshes unmoved soft-cover screens near either endpoint. The map epoch invalidates path and tactical snapshots.

Teleport requests normalize CT references to paths before transport. Formation requests translate every token by a common offset. Individual requests project one snapped top-left cell per CT path and join the same pipeline at the requested footprint. Compass bearings apply only to teleport direction inputs.

Landing uses MGGrid.placement with a set of departing CT IDs. Competing endpoints are resolved in one bounded minimum-total-distance assignment. In addition to the cell work budget, the solver stops at 65,536 stored options. It never sweeps the path between endpoints. Automatic LOS updates remain on hold.

CoreRPG OOB callbacks provide a message table without a verified sender parameter. The player request therefore uses the anchor sheet's existing write ownership. Only the owner receives the final OOB result. The host keeps the unbound review window and geometry in memory. See [the contract](TELEPORT.md). The reference inspection covered CoreRPG, 3.5E and PFRPG imports and the 5E CoreRPG reference. The owner teleport channel stays disabled on 5E and CoreRPG.

### Mounted geometry and movement

The host records the two CT paths and selected mount separately. The 0.8.1 distance, reach and ray algorithms use the ordinary token and CT space. CoreRPG ActorCommonManager.onSizeChanged takes the highest SPACE value and then adds ADDSPACE. An extra SPACE effect cannot reliably match a smaller mount or neutralize ADDSPACE. Geo saves the current CT space in mg_saved_space, writes the mount’s CT space and aligns the centres. TokenManager.updateSpaceReach updates the native grid. Geo restores the saved space on dismount, or requests native recalculation after a size event so even an equal-value SPACE change survives. It never writes the size or reach fields. Native scale restoration is best effort because other handlers may rescale later.

Only the mount is indexed for physical obstruction. Actor queries expand its rider ID. A scan for pairs visits occupied cells per actor and actual neighboring entries. It never builds a Cartesian product of map actors.

The native adapter translates the follower under a two-ID callback guard, checks the observed positions and attempts rollback before publishing a single event. Both actor records are updated before rebuilding reach, refreshing nearby soft screens and invalidating previews. Map epoch changes expire paths and tactical results without rebuilding static walls. A failed native write can still require GM intervention if the engine refuses rollback. Native distance, targeting arrows and radius tools remain under engine control. No measurement function is intercepted.

Initiative Nanny is optional. The tested source revision is 89148b5. Its combat manager sorts SHARETURN entries relative to the source, starts a skipped mount through the native callback and forwards turn-end processing. Geo only creates the link and mirrors the CT initiative field. The ruleset controls effect duration processing.

## 0.11.0 elevation and measurement checks

The [API](API.md#combat-elevation-and-point-blank-shot) defines the model. Actor reads resolve exact physical height once. The planar template remains the raw projection. Additional reverse-index entries cover the body column and inner minimum-range hole. A layer-only change touches the map epoch and filters the affected lanes again without re-exporting the image. During mixed-height path expansion each reactor retains at most one recent mover layer, bounded by its candidate cells. It keys on epoch, identity, elevation and dimensions. Registration predicates, execution leases and per-step exceptions run outside that memo. Speculative occupancy views cannot fill it.

The existing crossed-cell walk supplies the horizontal entry and exit times for each actual screen. This adds no samples. Wall intersection caches still depend on XY and the wall revision. Combined area results depend on occupancy and epoch, with explicit height and dimensions for projections. Live range processing can reuse the eligibility query's distance and feat decision. Planning resolves Point-Blank Shot once per request. No feature requires a new path search.

### Lua 5.1 benchmark

Compare the unmodified 82cf5ef checkout and this package from separate repository roots using the same copy of `tests/volume_perf.lua` from the Geo package. The host is simulated. Each process discards one warm-up per scene and records five runs using os.clock in milliseconds. Four rounds of baseline, candidate, candidate, baseline give 40 measured samples per build and scene. Direct batches repeat 200 melee and 200 ranged eligibility queries, 200 longbow evaluations, 200 active threat checks and 200 two-step validations. Tactical batches repeat ten searches for two targets, two profiles and normal/safe alternatives at speed 20. Five actors on a 24 × 24 map are at either zero or 0, 5, 15, 20 and 0 feet.

| Median CPU ms per batch | 82cf5ef | 0.11.0 |
| --- | ---: | ---: |
| Level direct | 43.95 | 37.73 |
| Level tactical | 54.27 | 54.23 |
| Mixed direct | 38.12 | 43.78 |
| Mixed tactical | 56.01 | 54.42 |

All four scenes produced 20 searches, 1,040 states, 870 cover calls and 210 flank checks per measured run. Warm area results produced zero new samples. Mixed direct cost rose about 15% (approximately 28 microseconds per five-query group). Before adding the mover-layer memo, a separate paired run measured 50.00 vs 69.17 ms for mixed tactical batches. No comparable slowdown remained in the last paired run. Times varied substantially on the shared host. Do not infer a general speedup.

Additional isolation measurements during development, using three processes per build and each fixture's original workload, in CPU ms. These preceded the final layer memo and live roll reuse.

| Fixture | Baseline repetitions | Candidate repetitions |
| --- | --- | --- |
| area.lua bench, 1,000 repeated calls at one position | 3.01 / 3.03 / 4.37 | 3.41 / 5.66 / 3.86 |
| Same, 100 distinct positions | 20.70 / 18.41 / 19.51 | 18.89 / 20.81 / 19.38 |
| Same, 1,000 distinct positions | 104.58 / 109.28 / 108.02 | 109.40 / 121.82 / 122.45 |
| map_geometry_perf.lua, 200 committed transitions | 54.43 / 39.60 / 49.34 | 34.61 / 53.73 / 50.34 |
| Five targets × four profiles, unlimited | 77.30 / 113.84 / 89.20 | 97.47 / 86.42 / 82.89 |
| 105 actors and 100 barriers, combat median | 135.21 / 121.09 / 141.06 | 153.22 / 124.82 / 116.05 |

The distinct-position area fixture includes two screens and a partial wall. Cache hits were 999, 900 and 0 respectively, with 15, 2,404 and 7,616 wall checks. The cold run's median rose about 13%. The unlimited search still returned 26 actions across 80 objectives with two trees, 410 states, 1,044 cover checks and eight flank checks. Use the frozen baseline and counters as deterministic guards. Repeat timings on the intended FGU host before drawing frame-rate conclusions.

## Playable image bounds

CoreRPG at reference 9edd83b uses `Image.getSize(node)` for dimensions. Its Quick Map implementation positions full images by centre and also supports paint fills. Neither the inspected ruleset code nor the five supplied 0.12.4 diagnostics established an independent world rectangle getter. The observed image control exposes a getter named getImageSize, whose name alone does not establish origin semantics.

The live single image had ID 0 and parent -2. The module used -24 and -23. Eight image tiles and a token used -9 through -1. These numbers behaved as terminal references without corresponding layer records. Their precise internal ordering meaning remains unverified. Geo follows actual parent records first (including ID 0). An absent negative integer reference ends the transform chain. A missing nonnegative parent, duplicate ID, cycle or malformed transform remains an error. Wall enablement stays separate.

The host reuses the normal map-open and refresh export. Only placed image layers contribute. Tokens, paint, stamps, unplaced auxiliary images and zero-size assets do not supply bounds. The module's Lights entry had type image but no matrix and a 0 by 0 asset. In 0.12.4 ranking by type and name first made it compete with the ground image.

For each image, transform the four centred asset corners from `Interface.getAssetSize` through the layer and its ancestors, then negate Y once. A sole translation-only image can use native image dimensions if asset lookup is unavailable. A unique Geo Base remains an explicit override. A unique Base can supply the previous single-ground convention if the canvas is already accounted for or a combined result cannot be verified. Otherwise combine the minimum and maximum X and Y of all placed image corners. Require agreement with both native dimensions within one pixel for combined images. The supplied eight tiles measured 1850 by 1755.1918 pixels and Fantasy Grounds returned 1850 by 1755 in both placements. Native dimensions alone cannot supply the origin. In the module example the measurable floor was 1200 by 1200 even though the reported canvas was 1366 by 1200.

`MGGrid.imageBounds` still subtracts the native grid offset and divides by cell size, rounding inward to complete cells with a 1e-7 cell tolerance. A single oblique image retains its cached convex grid-line spans. Combined maps use an enclosing rectangle, so spaces between tiles or outside rotated tile corners can lie inside. Decorative image layers are indistinguishable from tiles by type alone. The rectangle does not describe transparency, masks or floor material. No bounds are derived from token positions, walls or the viewport.

A sorted signature of transformed tile corners preserves sensitivity to interior edits without depending on layer serialization order. A changed snapshot advances revision and epoch, rebuilds reach and invalidates previews and tactical results. No additional exports, layer transforms or asset queries run during movement or attacks. Use manual refresh after editing layers.

The explicit fallback is the bounded zero-origin estimate with a GM warning and status reason. It may clip shifted maps. Unsupported inputs include paint-only images, missing exports, inconsistent combined dimensions, unresolved asset sizes, invalid hierarchies, singular matrices, corners outside the supported grid domain and oblique spans over 65,536 rows. A positive finite image size and square grid are still required.
