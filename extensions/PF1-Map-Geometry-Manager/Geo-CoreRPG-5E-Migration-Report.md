# Map & Geometry Manager 0.12.0 migration report

**Status** — Square-grid test build. The primary PFRPG and 3.5E fixtures pass. CoreRPG and 5E have experimental support. No live Fantasy Grounds Unity instance, networked player or launcher was used. Read [API.md](API.md#ruleset-support) for host calls and [TESTING.md](TESTING.md) for the d20 checklist.

## What changed

The existing extension keeps its package identity, load order 1090, saved keys, original 62-function PF1MapGeometry v1 facade and teleport schema 2. New callers can query `MGStartup.capabilities()` after tabletop initialization on either peer. This is a detached policy description. Check the selected map's freshness and actor availability separately. A name match on an attack manager is insufficient to opt a derived system into automation.

The earlier architecture investigation in `review.md` covered 251b42f (0.10.0). Its recommended square-grid path was partly implemented already. Commit 195f790 froze the ordered baseline, f8a50db isolated startup and sheet merges, 4f67d94 retained rider and mount exposure, and 50bcb33 isolated d20 actor reads. Later, 9d02ea2 made the four existing automation defaults All, ab6c2f9 and 5f2b9f5 updated native layouts, and d97d712 added occupied height and Point-Blank Shot. The incoming main at 4f3538b also included the Auto Damage handoff and Trigger Manager changes. The migration builds on those changes.

### Capability matrix

| Capability | CoreRPG | PFRPG | 3.5E | 5E |
| --- | --- | --- | --- | --- |
| Bounded square maps, CT tokens, elevation, occupancy | Host | Host | Host | Host |
| Distance, direct lines, sight, effect, walls, spread | Shared | Shared | Shared | Shared |
| Diagonal conventions | Native HRDD | Existing HRDD | Existing HRDD | Native HRDD |
| Footprint passage | Block occupied | Original | Original | Same-side pass only |
| Terrain provider, path, validation, movement, preview | Yes | Yes | Yes | Yes |
| Reach | CT or GM radius | d20 profiles | d20 profiles | CT or GM radius, query overrides |
| Threat registrations | Report exits | Original departure | Original departure | Report exits |
| Automatic opportunity attacks inside Geo | No | No | No | No |
| Geometric cover | Obstruction evidence | d20 | d20 | Half, three-quarters, total |
| Automatic attack cover | No | Existing native keys | Existing native keys | Opt-in native keys |
| Flanking | Unavailable | Original +2 | Original +2 | Optional geometric ADV |
| Ranged attack bands | Unavailable | PF weapon catalogue | Explicit increments | Native normal and long |
| PF firearm, Far Shot and Point-Blank Shot automation | No | Yes | No | No |
| Weapon Clear shot and maximum-distance editor | No | Preserved | Preserved | No |
| Hypothetical positions | Spatial | Full | Full | Spatial and direct combat queries |
| Prioritized tactical, step and charge searches | No | Yes | Yes | No |
| Guided hooks, observations and suppression | Yes | Yes | Yes | Yes |
| Mounts, SHARETURN, optional State v1 | No | Preserved | Preserved | No |
| Teleport validation, placement, GM review | Host | Host | Host | Host |
| Player teleport request | No | Existing owner path | Existing owner path | No |
| Player attacks with host geometry | No | Existing | Existing | Owned PC with visible targets |
| Hex, gridless execution, finite-height walls | No | No | No | No |

### Elevation and Point-Blank Shot review

The pre-migration tests ran against current main. One additional test reproduced a rider projection defect. `MGPlans.view` put the physical mount's live record into the projected cells. The record still described its old location and bottom. Commit 6e67dc7 moves a detached body in the sparse view, preserving the pair's elevation difference. The test verified that the live body remains unchanged across all four PC/NPC role combinations.

The registered bottom is native token height converted from image coordinates. Height follows occupied space, including the existing Spell Targeting size convention and d20 small-size fallback. A 15-foot body starting at 10 occupies 10–25. For melee the closest layer separation is the positive remainder of the base difference after subtracting the lower body's height beyond its first grid layer. Existing diagonal rules combine it with horizontal footprint separation. Minimum reach, vertical holes, stacked targets, partner reach, raised movement exposure and incoming State reach were exercised. Same-level d20 reach and its special second diagonal remain intact.

Existing soft cover traverses occupied XY cells first. On mixed elevations it clips a line between body mid-heights to each crossed cell's time interval and checks for overlap with that occupant's height. Unknown heights and the same-floor fast path preserve planar screening. Native walls remain vertically infinite. Movement, resizing and elevation changes expire occupancy results through the map epoch. Projected nonzero heights and dimensions participate in result keys. The static wall sample cache survives ordinary creature movement. No extra vertical wall queries or path searches were added.

The PFRPG suite exercises the inclusive 30-foot limit, PC and NPC feat names, a named duplicate effect, an elevated target, per-target attack and damage, a full attack, identity mismatches and native ×3 critical multiplication. Auto Damage 1.8.10 calls `MGAttack.linkDamage` for the matched primary weapon child. Direct unlinked manual damage still uses current range. Geo does not guess delayed links from names or timing. Untagged numerical modifiers and arbitrary conditional effects cannot be deduplicated reliably. Neither new system installs the PF damage hook.

## Architecture and policy details

- **Startup and UI.** `startup.lua` identifies four explicit modes. `native.lua` shares host image and token callbacks and installs the appropriate CT fields. The image toolbar uses the existing CoreRPG anchor and GM-only refresh. Sheet merges and the reach and mount dialogs remain restricted to the d20 pair. Generic users use native CT fields and GM commands, avoiding new sheet anchors. No new player map data channel was added.
- **Actor input.** `actor_data.lua` converts portable CT space from native system grid units into image units after determining occupancy with native token sizing. This matters when a two-unit creature on a one-unit system occupies two cells of a five-unit map. The host can explicitly configure a map-unit radius on a CT entry through `/mgreach N` and restore native input with `/mgreach reset`. Existing d20 inputs, profile storage and native size handling are unchanged.
- **Shared engine.** `grid.lua` binds policy flags once on map creation. The path heap, direction order, parity, budget accounting, sweep tests, placement, terrain callbacks, movement executor and teleport rollback remain shared. Native HRDD maps to 1, alternating 1.5 or raw Euclidean distance. Other grid topologies are rejected. New `measure` kinds `spatial` and `occupied` expose existing targeting and layer distances. Current ranged targeting delegates to Token.getDistanceBetween when available. Projections never move tokens.
- **Visibility.** `cover.lua` uses the existing inset corner samples, valid origins, spatial wall index, creature walk, independent hard and soft bits and gap fallback. The portable modes select one origin over all target cells and report its clear fraction. They skip d20 area refinement. CoreRPG returns clear, obstructed or total evidence with no combat bonus. The original d20 adjacent, reach, ranged area, soft exception and Reflex logic stay on their existing path. Geometric sight cannot establish rendered visibility, senses, lighting or fog.
- **Reach and movement.** `registry.lua` indexes configured reach on both sides. Portable reach requires an open effect line. For active registrations it compares complete pre- and post-step footprints, so losing one square of contact cannot trigger an exit. `path.lua` and `travel.lua` supply identical endpoints. Registered exit risk respects suppression, disengage and forced movement flags. Exact position events and traces also expose faction-independent `reachEntered` and `reachExited` sets keyed by reach owner, independent of active registrations. The mover is the subject. These are incoming XY transitions only. Long unsampled drags, pure elevation changes and teleportation do not manufacture intermediate crossing events. A controller owns reaction availability, perception and actual action selection. Generic controllers must pass movement type and exemptions explicitly. Manual movement does not identify Disengage or forced causes.
- **Compatibility.** Portable calls outside supported policies return an explicit error. Only d20 installs PF1TR State producer hooks, pair management, weapon UI and player teleport. The common route executor still supports before hooks, interruption and subscribers in all four modes. No live actor scans or ruleset name lookups were added to heap expansion or individual rays.

### Native 5E integration

Private reference inspection covered the 2026-10-06 source announcements, CoreRPG release 8, PFRPG 1.1, 3.5E 19 and 5E 11. These are source revisions. No specific Unity application build is verified. CoreRPG manager_actor_common, manager_token, manager_actor and manager_image_distance establish footprint, range distance and HRDD conventions. 5E manager_combat2 registers the native 5E space callback and parses NPC actions. manager_char_weapon supplies type and property ranges. Unknown weapons stay unknown. `five.lua` accepts exact unique PC entries and explicit action data. Spells need a reliable native range type. Reach properties or explicit melee reach can override the base for a query. The CT radius does not infer a currently equipped weapon.

The 5E options MG5_COVER and MG5_FLANK are independent and default to None. `MGAttack` asks the host for each pair before entering native modAttack. A player receives only the authorized decision for their own visible pair. Temporary keys are released around the chained handler, including errors. One or two blocked corners of four use DEF_COVER. Three or four use DEF_SCOVER if effect survives. Larger footprints use the same proportion across all four-corner sets from one origin. These are grid conventions, not an exact silhouette. Total cover warns the GM and leaves the attack under native control.

Native ActionAttack.setupRollMod, applyRangeToRollMod and finalizeRollMod read the keys, handle cover bypass and apply −2 or −5. Native bADV for the optional adjacent opposite-side flank is combined with bDIS via ActionD20.encodeAdvantage. No +2 flank or PF range penalty is inserted. Native long range, out-of-range notification, HRFFM close-enemy handling and effect checks stay in the original pipeline. Planning reports range disadvantage alone, using native record predicates for Sharpshooter and the separate 2014 and 2024 Spell Sniper rules when available. It cannot predict all live roll effects. Unclassified or stale attacks receive no guessed modifier. Optional flanking is geometric and cannot establish all senses, incapacitation, special sizes, immunity or table exceptions. No automatic Dexterity save adjustment was attempted without a reliable origin and per-target context.

### Consumer coordination

Combat Minion retains PF1 tactical ordering, safe movement and per-transition exemptions. Continue to use height-qualified `movementExposure`, not planar exposure, for reaction risk. Trigger Manager 0.1.18 already checks attack eligibility and qualified exposures. Neither extension is needed for the new modes. Auto Damage already provides the opening handoff. Spell Targeting and Wall Drawing retain their existing independent workflows. Consumers can use the new capability and distance queries without changing their current d20 calls. Other extensions were not modified or ported. Time Warp coordination around native space, linked movement spend, pending actions and restoration still requires a joint live test. No snapshot schema or suppression protocol changed.

## Verification performed

All runs used Lua 5.1 with simulated engine services. The combined runner executed 44 independent Lua entry points across root tests, Geo, Combat Minion and Trigger Manager. Shared child fixtures were loaded by their parents. It also ran the mounted suite with the Initiative Nanny source and the two Power Words history and API tests. Additional comparisons used separate clean worktrees for 251b42f and 4f3538b.

| Check | Observed result |
| --- | --- |
| Original ordered replay | Both d20 systems matched both references over five isolated runs each. All 62 signatures and 132 ordered observations per system passed. The deliberate alternative route and duplicate callback were both detected. |
| Replay work per system | 8 searches, 149 states, 138 cover evaluations, 130 area samples, 8 flank checks, 37 reach builds, 0 listener errors |
| Current volume supplement | 70 cover evaluations, 82 area samples, 29 flank checks and 13 reach builds on each system. The test freezes these counters alongside the geometry assertions. |
| Static obstacles | 720 wall-only comparisons with the pre-migration implementation passed. |
| Action and movement regressions | Passed native d20 modifier and critical functions, per-target Point-Blank Shot, Auto Damage caller tests, tactical ties and continuations, overlays, exposure and suppression leases, steps, Withdraw, Acrobatics, mounted travel, teleport rollback and State v1 ordering, interruption and restoration. |
| XML and startup | Native class and anchor checks passed. 26 simulated starts covered both peers, early and late rule identity, absent transport, chained handlers, shutdown and unknown systems. Restricted startup also passed. |
| Portable callbacks | Simulated CT hydration, two map reopenings, hex rejection, mismatched system/map scale, three HRDD modes, terrain, passage, client restrictions, registration, within-reach movement, exits, forced moves, suppression, elevation, disjoint placement and teleport passed. |
| 5E native Lua | Ran the private ActionAttack.modAttack chain, CoreRPG modifier keys and advantage encoding with simulated actor, effect and platform services. Tested two cover grades, total warning, manual and effect overlap, legacy/revised spell ranges, Sharpshooter, adjacent enemies, long range, maximum, melee reach, ADV/DIS cancellation and a two-target client reply delivered twice. |
| Packaging | The repository builder validated 7 XML files and 54 Lua chunks, built and verified PF1-Map-Geometry-Manager-v0.12.0.ext. No native source is bundled. |

The original frozen fixture remains intact. The current baseline is the combination of that replay, the new volume counter assertions and the attack, exposure, mounted, startup and State fixtures. This avoids replacing historical expectations with outputs from the migrated code.

### Timings and work counts

Times are CPU milliseconds measured with os.clock in a shared environment. They are unsuitable for predicting a particular FGU frame time. The d20 comparison used the same version of tests/volume_perf.lua in both worktrees with an explicit increment in 3.5E. Each measurement used five actors, two targets and two attack profiles. After a warm-up the runner collected five samples per process in three repetitions of old, new, new, old. Each median below uses 30 samples. Direct batches contain 200 iterations of melee and projected ranged eligibility, weapon range, indexed threats and path validation. Tactical batches contain ten searches over requested objectives with normal and safe alternatives.

| Ruleset and elevations | Direct 4f3538b | Direct 0.12.0 | Tactical 4f3538b | Tactical 0.12.0 |
| --- | ---: | ---: | ---: | ---: |
| PFRPG equal | 40.41 | 41.03 | 55.68 | 60.69 |
| PFRPG mixed | 43.53 | 48.80 | 59.22 | 64.48 |
| 3.5E equal | 33.61 | 39.45 | 48.19 | 47.06 |
| 3.5E mixed | 38.15 | 39.25 | 55.42 | 46.91 |

Each warmed batch on both revisions performed exactly 20 path searches, 1,040 states, 870 cover evaluations, 210 flanking checks and zero new area samples. The cold sample count is covered by the separate baseline. Some CPU medians rose, particularly equal-level 3.5E direct calls and mixed PFRPG. An earlier paired series on the development build gave 43.66 → 34.91 and 38.74 → 36.02 ms for those direct cases. To separate interpreter work from timing variance, a local test-only Lua debug hook counted approximately one tick per 100 instructions on the same warmed batches. PFRPG direct equal/mixed changed from 19,526/21,145 to 19,791/21,422 ticks. Tactical changed from 24,519/25,383 to 24,755/25,713. 3.5E direct changed from 19,439/21,057 to 19,703/21,335. The increase was about 1–1.4%, with no extra searches or samples. No debug hooks ship in the package. A stable-machine retest is warranted before asserting timing parity.

The initial unpaired 80-objective benchmark varied from 69.00 to 102.26 ms. Rerunning tests/map_geometry_perf.lua old/new/new/old gave medians 102.64 / 107.22 / 85.28 / 104.96 ms. Every run produced 26 actions, 2 searches, 410 states, 1,044 cover checks, 1,624 total cover calls and 8 flank checks. The 105-actor, 100-wall scenario retained 18 searches and 23,166 states. The 200-transition batches cost 0.276 / 0.303 / 0.182 / 0.221 ms per transition. Timing variation was larger than the small instruction increase. No speculative heap, tie-breaking or geometry rewrite was introduced.

Portable measurements below are new workloads. Each row is the median of five warmed batches from tests/portable_perf.lua, with 200 direct iterations plus ten 20-unit safe movement trees. Every batch visited 240 states, performed 200 cover calls and hit the cover cache 200 times.

| System | Direct | Safe trees |
| --- | ---: | ---: |
| CoreRPG equal | 22.22 | 32.36 |
| CoreRPG mixed | 17.44 | 27.48 |
| 5E equal | 20.68 | 27.47 |
| 5E mixed | 17.48 | 29.58 |

The separate native 5E modifier test took 26.07, 31.36, 8.60, 17.44 and 20.70 ms per 200 rolls. It performed 1,000 cover evaluations, 999 result cache hits and zero path searches.

## Live verification and next work

1. **First run** — Use a disposable CoreRPG campaign, then 5E. Verify launcher availability, a single announcement, no missing templates, the GM toolbar, absent d20 sheet controls and correct options. Join as owner and observer. Reload, reopen a map and change HRDD. Verify only one callback per move and that settings persist.
2. **Map** — Compare one-unit and five-unit grids, native token underlays, overlay zoom, small and large tokens, positive and negative elevation, targeting arrows and direct estimates. Try `/mgreach 10`, reset, manual drags and a paced and zero-delay route. Compare registered exits with whole-body contact. Change a door and use Refresh Map Geometry. Automatic door detection remains on hold. Check campaign and module maps, unavailable geometry, GM review, cancel, Force and rollback.
3. **5E** — Compare native manual half and superior cover with automatic runs for PC, NPC and player actions. Test different results on a multi-target roll, full effects, critical hits, hidden blockers, lost host replies, ordinary and long range, HRFFM, 2014 and 2024 feat records, opportunity attacks, optional flanking and disadvantage cancellation. Verify that toggling automation never changes unrelated keys.
4. **PFRPG and 3.5E** — Use a campaign copy with existing settings. Check the successful Clear shot and Max. (ft) layout, reach profiles, mounts and dismounts, State and ordinary AoO separation, interrupted Minion movement, Point-Blank Shot where applicable, linked damage after movement and restoration. Repeat with optional extensions absent and present in different load orders.
5. **Continuation** — Prioritize live evidence on scaling, permissions, client latency and frame times. Only then consider 5E save origins, special passage and flanking exceptions, generic mounted space restoration and owner teleport. Hex topology, gridless movement, finite walls and porting other extensions remain outside this build.
