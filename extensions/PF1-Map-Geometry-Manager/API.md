# PF1MapGeometry API v1

Check `PF1MapGeometry and PF1MapGeometry.version == 1` at tabletop initialization or later. Call functions with a dot. The namespace and version can be checked on either side. **Host only**, except in PFRPG and 3.5E for the two client entry points in the [teleportation API](TELEPORT.md). Host-only calls return `nil, "host only"` on clients. Keep spatial records and debug output private. Owned PC reach previews use private OOB messages on all four rulesets. Clear shot routes and teleport results remain specific to PFRPG and 3.5E. Overlay replies contain token-relative cell offsets grouped by shade. They expose no new public calls or movement authority. The host includes hidden occupancy in geometry, which can indirectly affect the displayed result.

## Ruleset support

Version 0.12.5 retains the 62 v1 function declarations. Check the public `MGStartup.capabilities()` on either peer at tabletop initialization or later. It returns a new table describing the ruleset policy, independent of campaign option values or current map readiness. The function is separate from the frozen facade. Earlier builds do not export it. Use `freshness` and `isCurrent` for live data.

```lua
local geo = PF1MapGeometry
local caps = MGStartup and MGStartup.capabilities and MGStartup.capabilities()
if not geo or geo.version ~= 1 or not caps or not caps.square or not Session.IsHost then return end
local a = assert(geo.getActor("combattracker.list.id-00001"))
local b = assert(geo.getActor("combattracker.list.id-00002"))
local separation = assert(geo.measure(a.map, a.id, b.id, "occupied"))
local targeting, method = geo.measure(a.map, a.id, b.id, "spatial")
local cover = assert(geo.cover(a.map, a.id, b.id, {ranged=true}))
if cover.obstruction then Debug.console(cover.kind,cover.clearSamples,cover.sampleCount) end
```

`version` is the discovery schema (1). `ruleset` is the session name. Boolean fields are `square`, `pathfinding`, `movement`, `teleport`, `clientTeleport`, `mounted`, `tacticalSearch`, `stateV1` (producer support), `obstruction`, `spatialDistance`, `manualReach` (GM command), `attackEligibility`, `weaponRange`, `flanking`, `pointBlankShot`, `nativeAdvantage` and `automaticOpportunityAttacks` (always false). `cover` is `"d20"`, `"obstruction"` or `"5E"`. `exposure` is `"departure"` or `"exit"`. Unknown sessions lack these two policies. See the [matrix](Geo-CoreRPG-5E-Migration-Report.md).

All four systems support two additional measurement kinds. `"occupied"` returns nearest occupied layer distance. `"spatial"` returns distance and `"native"` or `"estimated"` using targeting distance when available and the three-axis grid estimate otherwise. Planar `"distance"` stays unchanged. Supply CT references, a current hypothetical record or top-left cells with optional `size` and `elevation` in map units. Use `z` only for raw image height.

### CoreRPG and 5E square maps

Both modes are experimental. Only the host has spatial access including all teleport calls. Keep the client teleport and PC weapon hover protocols confined to the two original rulesets. CT space is measured in system units and converted to map units. The occupied size is rounded up to cells with native token sizing. Height uses unrounded space. Native reach follows the same scale. Absent reach falls back to zero for CoreRPG and one cell for 5E. The host command `/mgreach N` stores `mg_mapreach` on this CT entry in map units, 0 through 64 cells. `/mgreach reset` writes −1 to follow native input. Neither changes native reach. Path budgets are caller-supplied map units. All stationary occupants block CoreRPG passage. 5E permits same-side non-neutral traversal without ending there. Terrain providers and wall sweeps are shared.

`cover` returns the best single origin's four rays per occupied target square. `obstruction=true`, `clearSamples`, `sampleCount`, `blockedFraction`, `visible` (wall-clear), `softVisible`, `softAlly`, `softOther` and `effect` report evidence where available. A slit can preserve effect even with zero clear corners. `kind` is `none`, `obstructed` or `total` on CoreRPG. On 5E, replace `obstructed` with `half` (AC 2) or `threeQuarters` (AC 5) when at least 75% of the corner rays are blocked. Only hard geometry can yield `total`. Neither mode supplies a PF Reflex bonus.

Use `reachable`, `path`, `hypothetical(ref,p,{max=optionalReach})`, `placement`, `occupants`, `nativeOverlaps`, `overlappingPairs`, `reach` and `threats` for positioning. A hypothetical record supplies the projected actor, occupancy and reach. Combat profiles, d20 tactical and profile searches, charge, step, Withdraw, mount controls and profile switching are unavailable. CoreRPG also excludes weapon, attack eligibility, handler registration and flanking calls. An unsupported call returns `nil,reason`. Do not use function presence alone.

`reach` uses occupied distance and an open line of effect, independent of registration. `registerReaction` explicitly opts a source into exit reporting. `safe` checks registered eligible exits only. The default filter compares factions. Use `relevant` for other relationships. Use `{disengage=true}` consistently in planning, validation and execution, or `{type="forced"}` for forced movement. These remove reaction risk from `movementExposure` while preserving `exposure`. Suppression leases still apply. Teleportation never generates path reactions. No reaction use, senses, visibility, speed expenditure or action economy is inferred.

```lua
local geo = PF1MapGeometry
if Session.IsHost and MGStartup.capabilities().exposure=="exit" then
    geo.subscribe("example.edges",function(event)
        if not event.exact or event.freshness~="valid" then return end
        for _,step in ipairs(event.transitions) do
            for owner in pairs(step.reachExited or {}) do Debug.console(owner,event.id,"left") end
            for owner in pairs(step.reachEntered or {}) do Debug.console(owner,event.id,"entered") end
        end
    end)
    -- Later remove with geo.subscribe("example.edges",nil)
end
```

The sets on exact committed and traced XY transitions map incoming reach owners' CT IDs to true. The mover is `event.id`. These sets include allies and unregistered actors and ignore suppression. They are absent for uncertain observations. They are geometric evidence only. A movement controller must validate any actual reaction separately.

### 5E query adapter

`rangedWeapon(weapon,source)` also accepts melee inputs in 5E. Pass an unambiguous PC weapon name, a native action or roll, or a table with `range` or `sRange` equal to `M` or `R`. Supply `nRange`, optional `nRangeLong`, `bWeapon` or `bSpell` as appropriate. Explicit `reach` and English `properties` containing reach or range are supported. NPC names alone and unknown ranged distances fail. The result contains `type`, `sRange`, `weapon`, `spell`, optional `name`, and `normal` and `long` or `reach`. Pass that record back to the queries. `getActor(ref).speed` reports PC speed.total or a leading numeric NPC land speed when known. Pass a deliberate budget to pathfinding.

```lua
local geo = PF1MapGeometry
if Session.IsHost and MGStartup.capabilities().ruleset=="5E" then
    local a,b="combattracker.list.id-00001","combattracker.list.id-00002"
    local w=assert(geo.rangedWeapon({sRange="R",nRange=80,nRangeLong=320,bWeapon=true},a))
    local opt={type="ranged",weapon=w,position={x=4,y=6,elevation=10}}
    local bands=assert(geo.rangedAttack(a,b,w,opt))
    local q=assert(geo.attackEligibility(a,b,opt))
    Debug.console(bands.distance,bands.inRange,q.range.disadvantage,q.effective.cover)
    local melee=assert(geo.attackEligibility(a,b,{type="melee",weapon={range="M",reach=10}}))
    Debug.console(melee.geometry.inReach,melee.geometry.flanking.flanking)
end
```

The range result includes `weapon`, `distance`, `distanceSource`, `normalRange`, `maxRange`, `inRange`, `longRange` and `disadvantage` from range alone. The optional `weapon` on eligibility fills `range` for ranged attacks or the melee maximum unless explicitly set. Use the existing `position` and `targetPosition` options. Eligibility handlers may return 5E cover names or suppress flanking. Planning reads native sheet feat predicates when available. Native roll-only effects, adjacent enemies, other advantage sources and cancellation are resolved at dispatch. Optional flanking requires adjacent opposite positions with reach and effect. Its automated use is disabled by default. No PF numeric range penalty, firearm rule or Point-Blank Shot applies.

The rest of this reference describes the original PFRPG and 3.5E contracts. Use the exceptions above for CoreRPG and 5E.

## Teleportation in 0.5.0

See [request schema, results, working examples and commands](TELEPORT.md). Both sides can project visible footprints with `calculateTeleport(request)` and submit `requestTeleport(request,callback)`. The host also provides `validateTeleport(request)` and strict `executeTeleport(request)`. The high-level request handles GM review internally. Only the host validates, resolves collisions and moves tokens.

Check `PF1MapGeometry.teleportVersion == 2` for individual destinations and compass bearings. In 0.4.0 this field was absent. The shared API stays at v1.

Every teleport call takes `{anchor=ctRef, tokens={ctRef,...}, radius=optionalMapDistance, ...}`. Choose exactly one destination method.

| Method | Fields | Effect |
| --- | --- | --- |
| Anchor position | `position={x=12,y=8}` | Translate the formation to the anchor's top-left cell. |
| Compass bearing | `distance=30, direction=90` | Translate the formation 30 map units east before snapping. |
| Individual | `destinations={[a]={x=12,y=8}, [b]={x=4,y=15}}` | Snap each participant's own top-left cell independently. |

**Teleport direction changed in 0.5.0.** Use clockwise bearings with north 0°, east 90°, south 180°, west 270°. To preserve a 0.4.0 direction use `(oldDirection + 90) % 360`. Other geometry and movement angles are unchanged.

Use exactly one destination key per participating CT actor. The anchor is required and moves only if listed. Keys can be CT paths, nodes, actors or linked token references. Missing, extra or duplicate resolved IDs and mixed methods return `nil,reason`. Individual results use `tokens[i].requested` and `tokens[i].footprint` in input order. There is no shared `destination,dx,dy` for this method. Host validation treats original participant cells as vacated and checks all final footprints together.

```lua
-- Host example. Replace CT paths with the actors on your map.
local geo = PF1MapGeometry
local caster = "combattracker.list.id-00001"
local a, b = "combattracker.list.id-00002", "combattracker.list.id-00003"
local request = {
    anchor=caster, tokens={a,b}, radius=15,
    destinations={[a]={x=12,y=8}, [b]={x=4,y=15}}
}
local preview = assert(geo.calculateTeleport(request))
local check = assert(geo.validateTeleport(request))
Debug.console(preview.tokens[1].requested.x,check.valid)
local id,why = geo.requestTeleport(request,function(result)
    Debug.console(result.operationID,result.status)
end)
if not id then Debug.console(why) end
```

Use `executeTeleport(request)` for strict host execution without GM review. Client submissions retain the [owned-PC and visibility restrictions](TELEPORT.md#authority-and-transport).

## Values and lifetime

- An actor reference is a CT path, CT node, native actor table or linked token instance. Prefer the CT path. A map ID is the full image field path including module suffix. Only images open on the host participate. A token key combines map and native token ID. Reacquire records on move, transfer, grid edits, removal or closure.
- A position is `{x=12,y=8,size=2}` with integer top-left grid coordinates and optional side length in cells (default 1, maximum 32). X increases right, Y down. A cell's pixel center is `ox + (x+.5)*grid, oy + (y+.5)*grid`. A cell list is a dense array. Budgets and ranges use the map's distance units. Queries are planar unless explicitly native or documented as elevation-aware.
- Records, search trees, arrays and registration payloads are borrowed read-only. Never store them in DB. Search and combat results are snapshots. Requery after movement, edits or registration changes. A map revision covers obstacles and export health only. The GM commands can show labeled estimates from saved walls. These are isolated from the public API, movement events and reaction index.
- A failed call returns **nil and a reason string** such as `unknown actor`, `unknown map`, `different map`, `invalid search`, `search limit` or a live export error. False is a successful negative test. A pending actor does not contribute geometric or active threats. Safe queries withhold results until pending threats resolve. Callbacks must be fast, synchronous and free of state changes during searches.

## Registry and queries

| Call | Successful result |
| --- | --- |
| `listMaps()` | Sorted map IDs. |
| `getMap(id)` | id, gridType, grid in pixels, ox, oy, units, suffix, diagonal, bounds (left/top inclusive, right/bottom exclusive), actors by CT path, walls by signature, checked time, source, problem and revision. |
| `getActor(ref)` | id, token key, map, name, owner, faction, x, y, size, space, z in image units, px/py, previous anchor if known, cells, base, effective, minimum, config and status. |
| `freshness(map)` | Three returns. valid, pending or unavailable, then optional export problem and map revision. This describes the last snapshot and outstanding reach work. |
| `squares(map,ref)` | Occupied cells. Here and for measurement endpoints, ref may also be a position. |
| `measure(map,from,to,kind,limit)` | Number or boolean as below. |
| `batch(map,from,targets,kinds,limit)` | Array in input order. Each row has target, one value per requested kind and optional error. Default kinds are distance, sight and effect. |
| `nearby(map,ref,radius)` | Actor ID to distance, excluding a supplied actor source. |
| `occupants(map,position)` | IDs to actor records for overlapping bodies. |
| `placement(actor,position)` | traverse, finish, optional terrain multiplier and terrainStatus, using the actor's size. Checks this location independently of the route. |
| `intersections(map,fromCell,toCell,kind)` | Unique blocking segments crossed between the two specified cell centers for move, sight or effect. Endpoints ax, ay, bx, by are continuous grid coordinates. Other fields include open, door, move, sight and effect. |

Host `getMap(id)` also reports `boundsSource` (layer asset, layer + image size, combined images, or zero-origin estimate) and optional `boundsWarning`. A warning indicates uncertain clipping independently of wall freshness. Use the existing signed grid coordinates without adding the layer translation. `bounds` is the enclosing rectangle of complete grid intervals. For combined images the rectangle encloses all contributing image corners, including possible gaps. A moved interior tile invalidates cached geometry even when the rectangle stays fixed. For a single oblique image, the optional `bounds.spans[y]` gives inclusive left and exclusive right limits at grid line y. A footprint must fit both its top and bottom spans. Use normal path and placement validation for final legality. Refresh after a layer edit and check `isCurrent` before reusing search results. No client map export or public function signature changes.

Measurement kinds are **distance** (default, closest footprint squares with grid rules), **direct** (Euclidean between closest occupied centers), **native** (Token.getDistanceBetween for two real tokens), **sight** (any clear pair of occupied centers), **effect** (a direct line from an eligible corner, including a narrow opening), **blocked** (a movement wall intersects the straight sweep of the source footprint, ignoring tokens and bounds) and **spread** (minimum grid cost around effect barriers, no terrain or creature cost, default limit 100 grid units of movement multiplied by map scale). Use placement and a path query to decide legality. Sight is a geometric test independent of fog, lighting, senses and ownership.

```lua
local g = PF1MapGeometry
local source = g.getActor(ctPath)
if not source then return end
local where = {x=6, y=4, size=source.size}
local rows, err = g.batch(source.map, source.id, {targetPath, where},
    {"distance", "direct", "sight", "effect"})
if rows and rows[1].effect then
    local fromThere = g.measure(source.map, where, targetPath, "distance")
    local spread = g.measure(source.map, source.id, targetPath, "spread", 60)
end
```

## Cover and cached geometry

`cover(map,from,to,opts)` accepts the same endpoints as measure. Prefer actor IDs for correct factions and body exclusions. Options are optional. Use `ranged=true` to apply the ranged rule even when adjacent. Pass `ignoreAllies=true` or `false` to override the attacker's sheet setting. An optional nonnegative `limit` restricts eligible square pairs by range. Check distance separately before using a limit. If there is no eligible pair the call returns nil and `out of range`.

The selected result has `kind` (none, partial, cover or total), `hard` (wall classification alone), `softAlly`, `softOther`, `ignoreAllies`, `adjacent`, `visible` and `rays` (wall-clear and tested lines), `combinedVisible` (rays clear of both walls and non-ignored creatures), and suggested `ac` and `reflex` bonuses when attackable. The optional `origin` is a grid corner. `source` identifies the chosen source cell. `target` is a chosen melee cell or the complete ranged footprint. Partial cover is a GM judgment. For nonadjacent melee, each ray counts once even when both walls and creatures obstruct it. Four clear rays give no cover, three give partial (+2 AC), and zero to two give regular (+4 AC) if line of effect exists. Only hard geometry determines total cover and Reflex. Adjacent melee ignores creatures. Only none permits an opportunity attack on cover grounds. Other eligibility is external.

### Ranged area estimates (0.7.0)

`PF1MapGeometry.cover(map,from,to,{ranged=true})` estimates exposure at one origin across every occupied target square. For normal ranged samples the following fields supplement the existing immutable result.

| Field | Meaning |
| --- | --- |
| `samples` | Equal-area sample count for the selected origin at the final level, one, four or sixteen per cell |
| `exposed` | Samples clear after applying all requested filters |
| `hardExposed` | Samples clear of walls |
| `softExposed` | Samples clear of applicable creatures |
| `visible`, `combinedVisible`, `softVisible`, `rays`, `softRays` | Corner diagnostics across the footprint. Shared cell corners can appear multiple times. |

Read `kind` for the actual grade. A clear final grid can still have partial cover if earlier rays hit an obstacle. When any obstruction exists, more than half exposed gives partial cover and at most half gives regular cover. Hard-only exposure determines Reflex. Total and gap-only results may omit area counts. A range limit still gates the attack but cannot crop a large target into a smaller one. Ranged traces cover corner checks only. Boolean effect queries, threat lanes and melee never run the area sampler.

```lua
local r = PF1MapGeometry.cover(mapId, attackerId, targetId, {ranged=true})
if r and r.samples then
    local fraction = r.exposed / r.samples
    -- Use r.kind for eligibility. The fraction is an estimate.
end
```

The same result feeds ranged profiles, owner previews through host validation, actual native modifier selection and hypothetical `attackEligibility` calls. Existing integrations need no new parameter. Results are read-only. Combined cache keys include both identities and footprints, source faction, range and filters. Hypothetical endpoint IDs exclude their real bodies. Visibility-filtered occupancy views have separate result caches. `areaHits` and `areaSamples` count combined cache hits and area points tested.

### Independent cover filters

`hard`, `soft` and `kind` describe walls alone, applicable creatures alone and the effective union **at the same chosen origin and target**. They are not three independently optimized firing positions. All use the same thresholds. A positive clear count above half gives partial unless all are clear. At most half gives regular, except that zero wall-clear rays can give total when no edge gap exists. An adjacent melee edge gap retains the existing synthetic 0/4 count. For adjacent melee the soft grade is always none.

- `visible/rays` and `combinedVisible/rays` retain the existing wall and effective counts. `softVisible/softRays` counts eligible outward rays clear of applicable creatures, even behind walls. A restricted origin can have fewer eligible soft rays than the four required target corners. `softAlly` and `softOther` report raw intersections even on ignored or wall-blocked rays.
- `ignoreAllies=true` filters only allies from soft and combined grades. `ignoreSoft=true` selects wall-only cover for the effective result and origin selection while still reporting independent creature information. Both options also work on `attackEligibility` queries. To suppress all creature cover at the chosen origin an eligibility handler can return `{cover=ctx.geometry.cover.hard}`. Do not add the separate bonuses or obstruction counts.
- `trace=true` on `cover` returns a host-only `trace` array for diagnostics. Omit this option on routine calls. Match `sourceCell`, `targetCell` and `x,y` against the chosen cells and origin. `u,v` is the target corner. Each eligible ray has booleans `hardBlocked` (including origin veto), `softAllyBlocked`, `softOtherBlocked` and filtered `blocked`. `direct` and `reason` describe wall geometry only. Inward rays are marked ineligible. The trace can stop at a perfect origin. It can include hidden information and must stay on the host.

```lua
local r = PF1MapGeometry.cover(mapId, attackerId, targetId, {ranged=true, trace=true})
if r then
    for _, ray in ipairs(r.trace) do
        if ray.eligible and ray.hardBlocked and ray.softAllyBlocked then
            -- Both the wall and the ally obstruct this line.
        end
    end
end
```

The wall cache stores static geometry, validated origins, hard ranged samples and wall-only line-of-effect results. The creature walk reads current occupied cells or the hypothetical occupancy view. Moving a creature updates occupancy and the map epoch without discarding static walls. Discard prior results after an epoch change. Tactical caches and preview shades are scoped to current state.

A closed door, toggleable wall or window blocks effect and movement. Windows permit sight. Illusions permit effect and movement, and pits block them only with an explicit triggered, trapped or sprung flag. Point placement is strict. A path may start with a pre-existing wall graze on the receding outer edge of the mover. It must clear the wall on its first step.

Freshness refers to the last capture. After door or wall changes the GM must click Refresh Map Geometry for that image or run /mgrefresh for all images before planning or executing a route. Recheck isCurrent and discard stale previews. Hovering does not refresh geometry.

## Actor inputs in 0.10.2

The API remains v1. Use `getActor(ref)`, `reach(ref,level)` and `mountedMovement(ref)` for current actor data. The tracker supplies space, base reach and faction. Linked PCs use their sheet for reach profiles and NPCs use their individual tracker records. A zero reach or speed remains zero. A missing movement speed can remain nil. A caller that already knows a legal movement allowance can still provide its own budget. The internal reader is not an extension integration point.

## Reach and reactions

`reach(actor,level)` defaults to geometric. Other levels are raw and active. The result contains cells, covered (additional attackable squares with cover, excluded from threats), status, config, base, effective, minimum and registrations. Config holds enabled, ignoreAllies, active (1 or 2) and two indexed profiles with mode (empty for default, add or static), value and minimum. `switchProfile(actor,index)` writes the selected profile to the underlying record and returns true. Native sheet changes flow through the same watchers.

Status is **valid**, **pending**, **disabled**, **untracked** (non-friendly), **unsupported** (safety limit), or **unavailable** (map read failure). Pending raw cells are current. Pending geometric and active cells are nil. Valid empty cells are an empty array. Geometric cells exclude all cover after any ally exception. Active cells reuse geometric cells when at least one globally eligible registration exists.

`registerReaction(actor,key,payload)` sets one nonempty namespaced string key, with truthy payload or true. `unregisterReaction(actor,key)` clears only that key. Both return true on success. Registrations persist across movement and profile changes while the actor remains tracked. Re-register after removal, relinking, grid reset, map reopen or reload. Non-friendly registrations retain their original untracked behavior unless the optional fourth argument is `{index=true}`. This explicitly maintains the index until the last such registration is removed.

`threats(map,cells,active)` returns a union and map freshness. For false or omitted active, the union maps IDs to true. For true it maps IDs to registration dictionaries. It includes all factions tracked for reach. Apply the consumer's own eligibility checks.

`subscribe(key,fn)` replaces one listener. Pass nil to remove it. Listener failures increment listenerErrors without aborting other callbacks. One event describes a committed grid anchor change. Fields are id, token, map, size, previous, position, before, after, path, exact, entered, departed, transitions, exposure and freshness. Each transition has from, to, entered, departed and exposure. Departed cells use footprint set subtraction. Exposure maps opposing reactor IDs to their registration dictionaries. A jump with unknown intermediate cells has exact=false and only observed endpoint deltas. Never infer a full path from that event. `traceMovement(actor,anchors)` derives the same event from a known dense array of adjacent anchors including both endpoints, without moving or notifying anyone.

```lua
local g = PF1MapGeometry
g.registerReaction(guardID, "trm.aoo", {kind="departure"}, {index=true})
g.registerReaction(guardID, "trm.patrol")
g.subscribe("trm.movement", function(event)
    if not event.exact or event.freshness ~= "valid" then return end
    for _,step in ipairs(event.transitions) do
        local candidates = step.movementExposure
        -- For a linked pair inspect step.members[memberID].movementExposure.
        -- Check faction, eligibility and remaining uses in the consumer.
    end
end)
g.unregisterReaction(guardID, "trm.aoo") -- Patrol remains registered.
-- On consumer shutdown call g.subscribe("trm.movement", nil).
```

## Temporary path previews in 0.2.8

On the host, call `PF1MapGeometry.previewPath(actor,path,snapshot[,kind])` with an actor reference, a dense grid path including the origin and a current report from `evaluate`, `evaluateProfiles` or `fiveFootSteps`. The optional kind is `normal` (default), `double` or `step`. The map must be open with overlays enabled. Always feature-test this additive v1 function.

The result is a release function, or nil and a reason if the preview is unavailable. Hold the function for the hover lifetime and call it on leave, page change and close. It returns true only if it removed the current preview. A new preview replaces the previous one. Out-of-order cleanup is harmless. Changing the map geometry, moving a token or switching overlay modes can clear the preview early.

The overlay copies anchors, paints entered footprints blue and the destination gold, and preserves staged GM commands. It sends no client messages and starts no movement. Validate budget, attack legality and the current path separately before execution.

## Movement

- `path(actor,destination,budget,opts)` returns destination, path (including origin), distance before terrain, cost after terrain, exposure and freshness. Failures include invalid start, invalid destination, outside search budget, unreachable and search limit.
- `reachable(actor,budget,opts)` returns order (cost-ordered legal stops with x, y, size, distance and cost), positions (keyed by "x,y"), explored, budget, safe, revision, freshness and optional truncated flag. Truncated results are partial. `reconstruct(search,position)` returns destination, path, distance, cost and exposure for one included stop without a second search.
- Optional settings include minimum (filter by shortest cost), maxStates (default 12000), safe (exclude movement AoO exposure) and relevant(mover,reactor,key,payload), a boolean predicate replacing the default different-faction rule. Self is always excluded. Path avoidance considers only registered threats at query time.

## Combat positioning

```lua
local g = PF1MapGeometry
local report, err = g.evaluate(npcID, {
    speed=30, meleeMin=0, meleeMax=5, increment=80, increments=10,
    targets={pcOne, pcTwo}
})
if report and report.freshness == "valid" then
    local shot = report.targets[report.order[1]][4]
    if shot.available and not next(shot.attackExposure) then
        -- The NPC controller can now compare shot.path and shot.penalty.
    end
end
```

From 0.2.8, pass `safe=false` to `evaluate` to skip the safe search. Read the odd-numbered rows directly. The default still runs both searches.

Speed is required. Attack numbers default to zero. A zero maximum, increment or increment count disables its attack family. Optional maxRange caps the increment product. Supply targets or default to all friendly actors on this map. An optional filter(actor) narrows candidates. Optional relevant, attackRelevant (defaults to relevant), maxStates and lookahead customize exposure and bounded search. The result has order (sorted target CT IDs), targets, freshness and revision.

| Index normal / safe | Objective |
| --- | --- |
| 1 / 2 | Least-cost melee attack within one move. |
| 3 / 4 | Least-cost ranged attack within one move. |
| 5 / 6 | Closest legal ranged attack within one move. |
| 7 / 8 | Furthest legal ranged attack within one move. |
| 9 / 10 | Last legal stop on a shortest route to adjacent contact within two moves. |
| 11 / 12 | Furthest reachable stop within two moves. |

Each entry includes available, target and freshness. Available entries add path, destination, cost, distance, remaining, targetDistance, exposure (departure registrations), geometric and active (unfiltered unions on the destination). Melee and ranged results include `cover` for the attack from the chosen stop. The input option `ignoreAllies` overrides the attacker setting for this attack. Ranged entries also include increment, penalty and attackExposure for firing at the destination. An unavailable entry has reason disabled, needs more movement (a valid attack beyond speed was found), unreachable (exhausted search) or search limit (unknown beyond the bounded horizon). A missing image or untrusted export fails the entire call with nil and a reason. This service makes no attack rolls or tactical decisions.

## Combat elevation and Point-Blank Shot

### Occupied space

In 0.11.0 a registered actor's `z` is its native bottom in image units. Multiply by map units per cell divided by grid pixels to obtain feet. `getActor(ref).bodyHeight` is in feet. The top is bottom plus height. Geo follows Spell Targeting's dimension convention without loading it. A positive custom space other than 5 is authoritative. At a default or missing 5-foot space, read size name or abbreviation, type words outside parentheses, then the native size predicate where available. Fine through Colossal heights are 0.5, 1, 2.5, 5, 5, 10, 15, 20 and 30 feet. Unknown size defaults to 5. The rider uses synchronized CT space and its own bottom. Horizontal cells, token scale and path costs do not change.

Melee uses nearest occupied grid layers. From the absolute difference of bottoms subtract the lower body's height beyond its first grid layer, clamping both the subtraction and the result at zero. Thus a Huge body at 10–25 and a Medium at 25 are one layer apart on a five-foot grid. Combine this separation with the nearest X and Y cells. Alternating diagonals add half the second-longest axis rounded down to the longest. Equal-cost diagonals take the maximum and direct mode uses Euclidean distance. Both profile limits use the result, retaining the 10-foot second-diagonal exception. Both flanking partners must qualify. The opposed-face and corner tests remain planar.

`attackEligibility(a,b,{type="melee",min=0,max=10})` returns `geometry.distance` and `geometry.inReach`. This flag checks the band only. Inspect cover and line of effect separately. For either attack type and for `flanking`, `position` and `targetPosition` accept top-left cells with optional signed `elevation` in feet or `z` in image units. Omitting both inherits the actor's registered height. `hypothetical` uses the same convention for the moving actor. Use each profile's `distance` or a tactical attack's `targetDistance`. The generic `measure(...,"distance")` and movement-only objectives remain planar.

`reach(ref,"raw")` is the original planar template. Geometric shading tests occupants at their own height. Empty cells represent the attacker's plane. A single displayed square cannot distinguish stacked targets. Query the particular actor via `threats(map,squares(map,ref),active)` or supply `{mover=ctID}` for mover-specific rules. Each square from an actor carries elevation and bodyHeight. A bare XY list without a mover keeps planar semantics. The reverse index also checks vertically separated occupants inside a reach weapon's planar minimum and directly above or below. State reach and attack exposure use qualified cells.

### Soft screens

The existing corner or area sample first traverses the planar occupancy index. For a crossed cell use the interval between entering and leaving its horizontal slab. Linearly interpolate between attacker and target mid-heights at both ends. A nonzero overlap with the screen's vertical interior obstructs the ray. Tangency alone does not. When all three bases coincide, keep the established floor-level screening rule regardless of size. Missing height data keeps planar screening. Stacked attackers can shoot through their top or bottom face. Hard intersections, gap tests, adjacent melee, ally filters and hard-only Reflex bonuses keep their existing roles. Native barriers extend indefinitely above and below the map. No height fields or additional wall queries are required.

### Ranged bonuses

PFRPG weapon attacks qualify at a native or estimated distance of **30 feet or less** with a case-insensitive Point-Blank Shot or Point Blank Shot in PC feat names or NPC feats. The GM's Automatic Range Penalties option controls live application by attacker faction. It has no effect on eligibility queries. Melee, marked spells, ongoing damage and 3.5E receive no automatic bonus.

`rangedAttack`, ranged profile results, immediate tactical ranged actions and legacy ranged objectives expose `pointBlankShot` (boolean), `attackBonus` and `damageBonus` (0 or 1). `attackEligibility` exposes those fields in `effective`, with `geometry.distance` and `geometry.distanceSource`. Set `properties.spell=true` or profile `spell=true` for nonweapon spells. The values express entitlement before duplicate checks. Existing signed range penalties remain separate.

```lua
local g = PF1MapGeometry
local q = assert(g.rangedAttack(archerID, targetID, "Longbow",
    {position={x=4,y=7,elevation=10},targetPosition={x=9,y=7,elevation=10}}))
local predictedAttack = baseAttack + q.penalty + q.attackBonus
local predictedDamage = baseDamage + q.damageBonus
```

Combat Minion should add these values once in predictions and submit unadjusted rolls for automation. Count the damage bonus in the critical base. Requery after feat edits. Geo checks explicit `sMGPBSApplied`, named roll annotations and active CT effects named Point-Blank Shot with ATK or DMG independently. It cannot attribute an anonymous numeric adjustment or evaluate every conditional effect. Do not pre-apply the same bonus. The native damage modifier receives the bonus in the first damage clause and total before native critical multiplication. A manual ranged weapon damage roll uses the targets' current distances. A shared native damage group needing a bonus is split into individual native rolls, so dice can differ per target.

### Optional delayed damage handoff

Geo never matches delayed damage by name or last attack. Auto Damage 1.9.0 performs the handoff in `manager_auto_damage.lua`, `playLinkedAction`, after a successful damage build and before `ActionsManager.actionDirect`. Only for eligible weapon damage, call on the rolling peer with the actual actor objects and that specific per-target attack roll.

```lua
if MGAttack and MGAttack.linkDamage then
    MGAttack.linkDamage(ticket.source, target, ticket.openingRoll, roll, ticket.weaponBases)
end
```

`MGAttack.linkDamage(source,target,opening,roll[,bases])` stamps the damage roll. True means a matching eligible opening. False means no transfer. The modifier verifies both CT IDs again. Call once per eligible native application, including separate additional arrows. Since 0.12.1, `bases` optionally lists strictly increasing 1-based indexes of eligible weapon base clauses before critical expansion. Omit it for the first clause only. For example, `{1,3}` skips the intervening precision clause. Geo adds one per selected base to the clauses and roll total with a single annotation. Never include riders or precision. Older builds handle only the first base. Geo never reads pending tickets or installs an Auto Damage hook. Recognizable unlinked tickets receive no bonus. Without any link marker a direct damage roll is a fresh query. Both the Geo simulation and the Auto Damage integration fixture exercise this handoff.

Trigger Manager 0.1.18 uses height-bearing squares, qualified movement exposure and the melee eligibility result in its spatial adapter. Preserve its cover and effect checks. Never substitute planar exposure for a height-qualified miss.

## Movement elevation

The v1 API keeps `exposure` as the general departure registrations. Use **`movementExposure`** for ordinary movement AoO candidates. The latter is now available on route and reconstructed path results, original combat objectives, manual movement events, trace results and their transitions as well as the planner and executor. It is empty for step and teleport. Withdraw and forced movement policies remain with the consumer. Check freshness and exactness before resolving a reaction.

Apply the melee layer test to each departed cell using departure elevation. Token `z` is in image units. Event and transition `fromHeight` and `toHeight` are in map distance units. Zero is assumed for missing native elevation in distance calculations. Planned paths assume level travel. Manual moves use the previous elevation for departure. Pure elevation changes invalidate snapshots without emitting horizontal steps.

Safe searches and validation reject height-qualified movement threats. Never merge general exposure into movement AoO candidates. A consumer declining an AoO should call `resume(true)`. Use `resume(false,reason)` only when the movement itself must stop.

## Combat automation additions in 0.2.0

These are additive v1 calls. Check for the function you need, since earlier v1 releases lack them. The original `evaluate` keeps twelve entries per target. While indexed threats are pending, safe entries are unavailable with reason `pending threats`, and safe `path` and `reachable` return nil with that reason. Normal results may carry incomplete exposure. Check freshness before acting.

### Profiles and candidate reports

| Host call | Scope |
| --- | --- |
| `evaluateProfiles(actor,opt)`, `attackPositions(actor,opt)` | Stationary plus all bounded attack stops. Include steps and charges with `steps=true, charges=true`. |
| `fiveFootSteps(actor,opt)` | Stationary and all legal one-step destinations, even without a valid attack. Failures appear in `rejectedSteps["x,y"]`. |
| `chargeOptions(actor,opt)` | Stationary and one charge result per target and melee profile. |
| `candidatePath(report,row)` | Dense array of anchors including origin, reconstructed on demand. Fails on stale or unavailable candidates. |
| `isCurrent(snapshot)` | Boolean for a tagged report, candidate, path result or search. Check freshness separately. |
| `hypothetical(actor,position,opt)` | A legal placement and its candidate details, prospective occupancy and reach. No route check. |
| `flanking(actor,target,opt)` | Geometric flanking now or from `opt.position`. |

Supply an options table. Distances are in map units. Use CT paths for actor lists.

- `targets` defaults to all friendly actors other than the mover. Each `profiles` entry needs a unique string `id`, a `type` of melee or ranged, and an optional inclusive `min` (default zero). Melee needs positive `max`. Ranged needs positive `increment` and a positive integer `increments`. Optional `maxRange` caps the result. `requireEffect` defaults true. `requireSight` and `requireClear` default false. `ignoreAllies` overrides the sheet's soft cover option. `provokes` defaults true for ranged and false for melee. A combination has a unique string `id` and an ordered `components` array of profile IDs.
- `speed` defaults to zero. Set `double=true` for two moves or supply an explicit `budget`. Both normal and safe searches run unless disabled with `normal=false` or `safe=false`. `maxStates` defaults to 12000 per search. Omit `maxCandidates` for all attack destinations or supply a nonnegative integer limit per mode. `filter(node,mode)` and `less(nodeA,nodeB)` run before expensive checks. Nodes have x, y, size, distance and cost. Default order is cheapest first. The controller supplies its own comparisons.
- `relevant` filters movement registrations as in pathfinding. `attackRelevant` defaults to that predicate for attack exposure. `allowed(actor,event)` is a transition veto used in step and charge checks and route validation or execution. It does not change the Dijkstra search. Validate any chosen path before use.
- Supply a previous `report.searches` as `searches` to inspect other profiles or targets. Reuse requires the same live map, actor, epoch, terrain policy, relevance function and mode, with sufficient budget. Refresh after any change in a predicate's backing data. `isCurrent` checks map identity, revision, export health and epoch. Occupancy, reach, registrations and terrain revisions invalidate plans. The host cannot detect edits outside its last capture. Use `/mgrefresh` after wall or door changes. Search trees and all returned tables are read-only, session-local values.
- Step evaluation checks adjacent anchors, swept footprint, terrain and a five-unit budget. Charge uses a straight center approach and the first in-range attack anchor, with `minimum` default 10 and `maximum` default twice speed. It tests obstructions including diagonal side cells. Each unavailable result has `available=false,target,profile,reason`. Available rows add `available=true,target,profile`. Set `allowDifficult` to relax the difficult-terrain veto. Budget checks still apply. These calls leave action economy, Pounce and other abilities to the consumer.

Reports include `actor` (CT path), `map, epoch, revision, freshness, profiles, targets` (actor array), `stationary`, optional `steps, charges`, `positions` and `searches.normal` and/or `searches.safe`. Check `safeUnavailable`, `truncated` (state cap) and `limited` (candidate cap) before drawing conclusions from missing results.

Each successful candidate supplies the following data.

- `kind, destination, actor, occupiable, terrain, terrainStatus, cost, distance, remaining, freshness`. Alternatives include `mode` and `node`. Steps and charges include `path`. Use `candidatePath` for either form. Pass the candidate's `options` to validation and execution so charge target, geometry, restrictions and budget are preserved.
- `geometric` maps threatening IDs to true. `active` maps IDs to registrations. Both reflect indexed actors, excluding self. `exposure` reports potential departure triggers. `movementExposure` excludes ordinary departure AoOs for steps and teleports. `attackExposure` is the relevant destination union. Check the specific profile for whether it provokes.
- `validTargets` lists CT IDs. `targets[id]` contains `distance, sight, effect, valid` (profile IDs), `profiles` and `combinations`. Moving alternatives omit targets with no usable attack. `profiles[id]` contains `valid, reason, provokes`, plus applicable `cover` (including suggested modifiers), `increment, penalty, flanking, attackExposure`. Range and line failures can short-circuit later fields. `combinations[id]` supplies `all`, `valid` IDs and ordered `components` with individual results. Check each target separately.
- `hypothetical` also returns `occupied["x,y"]` (actor dictionary) and `reach` (raw, geometric and covered). Pass its `actor` as a measurement or cover endpoint to retain identity and faction. Use the returned occupancy for prospective queries. The registry and actual targeting remain unchanged.
- `flanking` returns `flanking, freshness, partners[ctID]={source,partner}` with the occupied squares that satisfy opposite sides or corners. Set `min,max` for the attacker's melee band or hypothetical reach. Optional `partners` narrows same-faction non-neutral candidates. Override a partner's band with `partnerRanges[ctID]={min=10,max=15}`. Defaults use effective reach. Hostile partners are evaluated on demand. Check capability and actual threat eligibility in the caller.

### Terrain

`setTerrainProvider(mapID, fn)` installs one synchronous callback for the open map. Return a finite number at least 1 from `fn(mapID,x,y)` for **known** cost. Missing data or nil uses **assumed** cost 1. Invalid output or an error gives **unavailable** and fallback 1. Pass nil instead of a callback to remove it. Re-register after provider data changes and on map reopen. The largest multiplier under the arriving footprint applies. Native terrain art and occluders provide no reliable multiplier. Use `requireTerrain=true` to reject unknown cells in planning, validation and movement. Search results flag `unknownTerrain` if encountered. Placement and candidate terrain describe the destination. A path or validation result's `terrainStatus` includes the route.

### Validation and execution

`validatePath(actor,path,opt)` takes ordered adjacent grid anchors including the current origin. Include size and map for additional checks. Use `start=i` to check the remainder starting at the actor's current anchor in the full path, preserving diagonal parity. `nextOnly=true` checks the next transition. Budget applies to the portion being checked. Check both returns. Malformed requests or unavailable geometry give nil and an error. A validation record contains `valid, firstInvalid` (1-based index of the departure anchor), `reason, transitions, cost, distance, exposure, movementExposure, terrainStatus, freshness, revision, epoch`. On failure, cost covers the valid prefix.

`executeMovement(actor,path,opt,callback)` requires a complete path. Use `type` of normal (default), double, step, charge, withdraw, forced or teleport. Supply optional `map, budget, context, safe, relevant, requireTerrain, allowed, before`. Step and teleport take exactly two anchors. Teleport checks the destination and consumes zero movement cost without sweeping intervening cells. It skips all physical movement hooks and events, including opt.before and registered departures. Only the legacy terminal movement status and callback are published. Withdraw and forced tag the event for consumer rules. For a charge use the returned candidate options to bind the target and profile. An unbound charge checks lane geometry only. A caller authorizing a special route can set `allowTurns=true` on a manually supplied charge. A pure `allowed(actor,event)` must return true or false and an optional reason. Use it to recheck conditions and death, including after a pause.

### Timing in 0.2.4

Pass `delayMs` in the options to `executeMovement`. It is an integer from 0 to 60000, default 100. For example, `PF1MapGeometry.executeMovement(actor, path, {budget=30, delayMs=150}, finished)` requests 150 ms between confirmed steps. GM test settings do not change other callers' defaults. Zero executes synchronously until a hook suspends. Timing does not change path, cost, parity or transition IDs. The first transition can commit immediately. One-step moves and teleports need no timer.

The requested `delayMs` is preserved. A deferred callback uses `status="running"`, `waitingFor="timer"` and `timing="timer"`. The optional host function is `Timer.start(seconds, callback)`. No native scheduler is confirmed in the inspected FGU rulesets. If the function is missing, throws, declines or calls back inline, the job continues immediately in the same loop with `timing="instant"` and a diagnostic `timingReason`. Zero selects instant execution without polling for a timer. Timing may be unset before the first interval. No timer failure emits a suspension.

`advanceMovement(id)` can still consume a pending timer early. It returns true on dispatch or nil and a reason if no timer is pending. It cannot release a suspended hook (`waitingFor="reaction"`). Only its continuation or cancellation can end that wait. No timer runs during reaction resolution.

Initial rejection returns `nil,reason[,validation]` and never starts a job. Otherwise the result is `movementID,state`. Only one job per actor runs at a time. The callback receives the terminal state once, possibly **before the call returns**. `getMovementStatus(id)` returns the live state, one of the last 64 terminal states or nil for an unknown ID. `cancelMovement(id,reason)` cancels active work and leaves committed steps in place. Cancellation during a native write takes effect after that transition. There is no automatic rerouting.

State fields include `movementID, actor, map, type, context, status, position, completedPath, remainingPath, distance, cost, remaining, reason, freshness` and the proposed `transition` while suspended. The remaining path starts at the current planned anchor. Remaining budget exists only with a budget. Position may be absent after removal. States progress through planned, running, optionally suspended, then completed, interrupted, cancelled or failed. An unconfirmed native move fails the job. Reacquire the actor before further actions.

### Reaction consumer

- `subscribeMovement(key,fn)` observes `fn(stage,movementID,data)`. Planned and terminal stages carry state. Before and suspended carry a proposed transition. Only a hook can request suspension. Committed carries the original movement event enriched with transition identity, movement type and full path. The established `subscribe` API still receives one committed event per observed anchor. Native manual drags have no pre-transition hook.
- `beforeMovement(key,fn)` installs `fn(event,resume)` for executor moves. Hooks are captured at job start, in key order, followed by optional `opt.before`. Pass nil to unregister either listener. The event includes `actor, id, map, movementID, transitionID, index, type, context, from, to, path, entered, departed, exposure, movementExposure, cost, distance, terrain, terrainStatus, freshness`. IDs are unique within a session. Never mutate event tables.
- Return normally to proceed, return `false,reason` to interrupt or return `"suspend"` to wait without blocking Lua. Call the supplied continuation once with `resume(true)` or `resume(false,reason)`. An inline continuation is supported. A late or repeated continuation returns false. Hook errors fail the move. Observational listener errors are counted. The next transition is validated again before committing.
- Trigger & Reaction Manager 0.1.3 registers a pre-departure hook for eligible reactions and filters movement AoOs with `movementExposure`. It uses `transitionID` to skip a duplicate leave event after commit while retaining other committed triggers. Its continuation checks that the mover is still available. Manual token drags remain post-movement observations.

### Example NPC controller

The host controller supplies `choose`, `mayMove` and `nativeAttack`. Its chooser compares rows using cover, penalty, flanking, movement and attack exposure. It returns a row, target CT path and ordered component IDs, possibly a subset of a full attack. The controller owns rule eligibility and the native action call.

```lua
local function act(npcID, targetIDs, choose, mayMove, nativeAttack)
    local g = PF1MapGeometry
    if not g or not g.evaluateProfiles then return nil, "geometry unavailable" end
    local a, err = g.getActor(npcID)
    if not a then return nil, err end
    local o = {
        speed=30, targets=targetIDs, steps=true, charges=true, allowed=mayMove,
        profiles={
            {id="bite",type="melee",max=5},
            {id="pole",type="melee",min=10,max=10},
            {id="throw",type="ranged",increment=30,increments=5},
            {id="bow",type="ranged",increment=100,increments=10,requireSight=true}
        },
        combinations={{id="full",components={"bite","pole"}}}
    }
    local r, why = g.evaluateProfiles(a.id,o)
    if not r or r.freshness ~= "valid" then return nil, why or "pending" end
    -- Stationary and step rows expose full-attack components. Positions
    -- contain single-move alternatives. Charges carry their own options.
    local row, target, ids = choose(r.stationary,r.steps,r.positions,r.charges)
    if not row or not ids or #ids == 0 or not g.isCurrent(r) then return end
    local function after(s)
        if s.status ~= "completed" then return end
        local fresh = g.fiveFootSteps(a.id,{targets={target},profiles=o.profiles})
        if not fresh or fresh.freshness ~= "valid" or fresh.map ~= a.map then return end
        local here = fresh.stationary
        if here.destination.x ~= row.destination.x or here.destination.y ~= row.destination.y then return end
        local details = here.targets[target]
        if not details then return end
        for _, id in ipairs(ids) do
            if not details.profiles[id] or not details.profiles[id].valid then return end
        end
        nativeAttack(a.id,target,ids,details)
    end
    if row == r.stationary then return after({status="completed"}) end
    local path, problem = g.candidatePath(r,row)
    if not path then return nil, problem end
    local check, failure = g.validatePath(a.id,path,row.options)
    if not check or not check.valid then return nil, failure or check.reason end
    return g.executeMovement(a.id,path,row.options,after)
end
```

To inspect alternatives again with a different filter or limit, pass `searches=r.searches` to `attackPositions` with the same mover and compatible options. Requery after any movement. A suspended move completes only when resumed, interrupted or cancelled.

## Ordered tactical searches in 0.3.0

These are additive host-only API v1 functions. Check for `tacticalSearch` before use. The twelve legacy `evaluate` options and the profile report API remain available. A caller such as Minion Combat Manager chooses the order, weapon and budget. No attack is rolled. No movement occurs during a search.

### Example with a priority list

Here mover, enemy and guard are CT path strings. Use existing profiles from the controller. The optional preview cap of 110 feet applies only to Actions hover.

```lua
local g = PF1MapGeometry
local request = {
    speed=30, maxUniqueResults=1, maxStates=12000,
    profiles={
        {id="sword",type="melee",max=5},
        {id="bow",type="ranged",increment=110,increments=10},
    },
    objectives={
        {id="hold",target=enemy,profile="sword",movement="stationary"},
        {id="step",target=enemy,profile="sword",movement="step",flanking=true},
        {id="flank",target=enemy,profile="sword",movement="normal",
         budget=30,threatPolicy="safe",cover="none",flanking=true},
        {id="shot",target=enemy,profile="bow",movement="normal",
         goal="minimum",cover="none",maxDistance=80,allOptimal=true},
        {id="advance",target=enemy,profile="sword",movement="double",
         goal="approach",budget=60,lookahead=30,flanking=true},
        {id="retreat",targets={enemy,guard},goal="away",movement="normal"},
    }
}
local report,err = g.tacticalSearch(mover,request)
if not report or report.status=="inconclusive" then
    return nil,err or report.reason
end
local first = report.results[1]
if not first then return nil,"no feasible action" end
-- Request up to five total unique choices using the same frontier.
local more,why = g.continueTactical(report.context,5)
if not more or more.status=="inconclusive" then return nil,why or more.reason end
return first,more.results
```

### Contract

- Supply a dense, ordered array with unique string objective IDs. Each attack uses a profile ID and a same-map CT path in `target`. Pass `profiles`, `partners`, `partnerRanges`, `relevant`, `attackRelevant`, `requireTerrain` and `speed` as for evaluateProfiles. The tactical API owns its own search trees. Custom allowed callbacks and prebuilt searches are unsupported here.
- `movement` is stationary, step, normal (default), double or charge. Stationary checks only the actor's current footprint. All other modes require a different anchor. Step validates a single adjacent transition with the five-foot rules. Charge uses the existing melee center approach and minimum distance. `budget` is the total permitted movement cost, defaulting to speed for normal, twice speed for double and charge, and five for a step. Supply positive speed or an explicit budget for ordinary movement.
- `threatPolicy` is normal (default), safe, or a conditional function as described below. The movement searches for one and two moves use normal or safe independently. Five-foot steps intrinsically exclude ordinary movement AoO. Safety does not remove attack exposure.
- `cover` is any (default, excludes total), partial (partial or none) or none. `maxDistance` is an additional inclusive target-distance cap, independent of the weapon profile. `flanking=true` requires a qualifying partner and is invalid for ranged attacks. Melee minimum with three cover levels, two flanking requirements and five movement choices gives 30 combinations.
- `goal` defaults to minimum actual movement cost. Ranged also supports closest and furthest by target distance. Three goals, three cover levels and three movement choices (normal, safe normal, step) give 27 combinations. Stationary attacks are separate. Ranged never checks flanking.
- `goal="approach"` with double or normal finds the cheapest future position meeting the attack, distance and flank requirements within budget plus optional lookahead. It returns a legal prefix within budget. The future destination, total cost, distance, cover and partners are under `future`. No attack is implied. `goal="away"` maximizes the minimum distance from the supplied nonempty array of `targets`, or a single target. It needs no profile. Both movement-only goals require an actual move.
- Set `allOptimal=true` on a request or objective for all tied optimum destinations. Otherwise deterministic order breaks ties by cost, y, x and diagonal parity for tree searches. Closest and furthest inspect the reachable budget. Minimum stops at the first valid label or finishes only its cost tier for ties. The first choice is independent of the requested result count.
- `maxUniqueResults` is a positive total count. Omit it for unlimited. Results preserve earliest priority, merging matching IDs and objective records into `objectiveIDs` and `objectives`. Identity includes target list, profile, movement and action kinds, execution scope, path and exposure. A second criterion on the same action adds metadata only when encountered. No later objective is evaluated once the limit is reached.
- `status` is feasible, impossible or inconclusive. `complete` indicates exhaustion of the list. Check the ordered `objectives` records and `reason`. A state limit, unresolved lookahead, pending threats, required unknown terrain or missing live geometry stops progress at that priority. Earlier results can remain present. Invalid input can return nil and an error. Retry inconclusive searches with updated data or limits. Never infer impossibility from truncation.
- `continueTactical(context,newTotal)` extends the same live request. Omit newTotal to finish. Retain it only while the map, actor, threat policy, closure data, profiles and objective list remain unchanged. Treat request and returned tables as read-only. Continuation appends to the shared result and status arrays. Discard the context after use. No global search cache or external release is required.
- Every result includes `id`, `kind`, `action`, `target` or `targets`, `destination`, `path`, `cost`, movement `distance`, `targetDistance`, `exposure`, `movementExposure`, `conditionalExposure`, `attackExposure`, `freshness`, and `options`. Attack rows include `profile`, `cover`, `partners`, `flanking`, signed `penalty` and ranged `increment` when applicable. A double movement attack position describes geometry only. The caller decides whether any attack is permitted.
- The context shares an incremental Dijkstra cursor per compatible safety policy and execution. The cursor retains its frontier when a larger budget is requested. Stationary, step and charge need no tree. Distance, cover, flanking, attack exposure, path reconstruction and edge exposures are reused. Step-indexed suppression adds depth to the safe state until the last selected transition. Costly policies may reach maxStates sooner.

### Executing a selected movement

```lua
local g = PF1MapGeometry
if not g.isCurrent(report) then return nil,"replan" end
local row = report.results[choice]
if not row or row.kind=="stationary" then return nil,"no move" end
local path,err = g.candidatePath(report,row)
if not path then return nil,err end
local v,why = g.validatePath(mover,path,row.options)
if not v or not v.valid then return nil,why or v.reason end
return g.executeMovement(mover,path,row.options,onFinished)
```

Keep the returned options including snapshot, safety, execution and charge constraints. A refresh invalidates tactical options even if the wall list is identical. Movement checks each transition again after pauses. Re-evaluate the attack after movement. A raw path supplied without the snapshot is treated as a new movement request and is validated as such.

### Matching movement predictions to reactions

For ordinary movement AoOs, use `movementExposure` from each validated transition or movement hook. The union covers both linked actors. Use `transition.members[id]` for a specific rider or mount. Earlier mounted builds through 0.10.1 lost partner identity in `traceMovement` and could omit a still-exposed member when the leader had a personal exemption. This also affected the detached trace on routes with a member-specific predicate. The executor already used the pair. No signature change is required.

An unscoped `threats(map,cells,true)` cannot reproduce a step exemption, elevation check or execution-specific lease. Keep `type="step"` through execution. A normal five-foot move is different. In Trigger Manager's `space.lua`, `provokes` tests movement exposure for registrations with positive AoO cost. A zero-cost Movement / Leave record is a general trigger and can still fire. Use the Movement opportunity preset for an ordinary AoO. A State reach exit is a separate observation.

For Acrobatics, inspect `conditionalExposure`, resolve the check externally, apply leases only for successful checks and validate the locked path again without the stale snapshot or planning predicate. For Withdraw use a matching initial departure lease. Keep leases until terminal completion, including across pauses. See the lifecycle below.

## External threat suppression

`suppressThreat(mapID,scope)` returns a unique lease ID or nil and an error. `releaseSuppression(id)` releases exactly that ID and returns false for an unknown ID. Both functions are host-only. Multiple matching leases combine by union. No lease expires automatically during play. Release each explicitly, including on cancellation, combat removal and controller shutdown. Leases are in memory and must be re-established after a session reload. IDs refer to CT paths within a map, so release obsolete leases before reusing those paths.

Specify at least one of `source` (reactor CT path), `registration` (exact key), `mover` (CT path), or `execution` (caller-chosen unique string). Fields are conjunctive. Omit timing for all matching departures or set either `initial=true` or `transitions={2,4}` for one-based departures. An actor or registration lease without movement constraints also affects global active eligibility. Raw reach, geometric threat cells, wall caches and geometric flank checks stay intact. Leases and registration changes advance the map epoch. No Acrobatics roll, AoO counter or turn reset is performed here.

```lua
local g = PF1MapGeometry
local id = assert(g.suppressThreat(mapID,{
    source=guard,registration="controller.aoo",mover=mover,
    execution="controller/turn42/move1",initial=true
}))
local opt = {safe=true,execution="controller/turn42/move1",budget=30}
local route,reason = g.path(mover,destination,30,opt)
if not route then
    g.releaseSuppression(id)
    return nil,reason
end
local job,state = g.executeMovement(mover,route.path,opt,function(result)
    g.releaseSuppression(id)
    onFinished(result)
end)
if not job then g.releaseSuppression(id) end
return job,state
```

Use the same `execution` in search, validation and execution. It can also be set per tactical objective. The executor's generated movement ID is available for later transitions if no caller key was supplied. Use a caller key for planning before execution. `context` remains available to carry independent consumer data. Manual drags have no execution identity. `traceMovement(actor,anchors,opt)` accepts execution, relevant, conditional and movement type. For a contextual active lookup use `threats(mapID,cells,true,{mover=mover,execution=key,index=1})`.

For conditional safe movement pass a pure predicate as `objective.threatPolicy`, or `safe=true, conditional=predicate` to reachable, path, validation and execution. It receives mover, reactor, registration key and payload. True allows that threat through the safety filter and reports it separately in `conditionalExposure[reactorID][key]`. Other height-qualified registrations remain in `movementExposure`. General `exposure` includes unsuppressed non-AoO triggers. Steps and teleports never produce ordinary or conditional movement AoO. Resolve conditionals externally in a pre-movement hook and suspend or cancel before departure when needed.

```lua
local function conditional(actor,reactor,key,data)
    return reactor.id==guard and key=="controller.aoo"
end
local route = PF1MapGeometry.path(mover,destination,30,{
    safe=true,conditional=conditional
})
-- The controller can inspect route.conditionalExposure before committing.
```

## Ranged weapons and attacks

Available on the host from 0.8.0. Both functions return a snapshot or `nil,reason`. They work with all campaign options disabled. They never change actors, query effects, roll dice, plan paths or move tokens.

### PF1MapGeometry.rangedWeapon(weapon, source)

`weapon` is a required attack label string or a table with `name` (or `label`). Optional table fields are a positive `increment` in feet (also `rangeincrement` or `rangeIncrement`), `kind` and positive integer `increments` for a custom maximum. `source` is an optional registered CT path, actor or record with an id. With a source, an exact case-insensitive name match on a unique ranged `weaponlist` entry takes priority. Duplicate matching entries return an error. Native `rangeincrement` wins over supplied values, explicit “range increment 30 ft” label text and catalogue values. Native properties and linked item subtypes can specify the kind.

The result contains `name`, `kind`, `increment`, `increments`, `maxRange`, `firearm` and `touchIncrements`. Unknown increments fail. A custom native increment without a reliable type can still yield a penalty. In that case kind is `unknown` and maximum fields are absent unless supplied. Never assume an absent maximum means unlimited range.

| PF1 kind | Standard maximum increments | Touch increments | Examples in feet |
| --- | ---: | ---: | --- |
| thrown | 5 | 0 | dagger 10, spear 20, javelin 30. Nets have a one-increment limit |
| projectile | 10 | 0 | shortbow 60, light crossbow 80, longbow 100, composite longbow 110 |
| early | 5 | 1 | coat pistol 10, pistol 20, musket 40 |
| advanced | 10 | 5 | revolver 20, shotgun 20, rifle 80 |

`src/scripts/weapons.lua` is Geo's single catalogue. Entries group names by kind and increment with slash-separated aliases. It matches complete normalized names, including common masterwork, enhancement, material, size, iterative bonus and ranged prefixes or suffixes. It does not infer unknown names from arbitrary fragments. Standard single shots only. Scatter templates, ammunition, misfires, weapon enchantments that change range and other special rules require explicit data or GM adjudication. The clear-shot preview retains its own manual increment count, 110-foot cap and legacy ten-increment fallback for unclassified entries.

### PF1MapGeometry.rangedAttack(source, target, weapon, opt)

Both actors are required registered CT references on one map. Weapon input is as above. Optional `opt.position` and `opt.targetPosition` use integer top-left grid coordinates and the corresponding actor's real footprint. An incompatible, stale or out-of-bounds hypothetical position fails. The function checks range only. Check placement, sight, effect and cover separately.

Since 0.8.1, live shots use CoreRPG’s `Token.getDistanceBetween` for the two token instances. The engine handles elevation, size, diagonal rules and campaign distance settings. Range penalties, maximum range and firearm Touch AC all use this single distance.

Each hypothetical endpoint inherits its token’s elevation. Supply optional signed `elevation` in feet (including zero) or raw `z` in image pixels, never both. The latter converts using map units per grid square divided by grid pixels. Overriding either height or moving either endpoint uses an estimate without moving any token. Missing or invalid engine results also use this fallback. Missing height defaults to the registered height, then zero.

The estimate uses the nearest occupied cells on X and Y and the absolute elevation difference. In grid units, raw distance uses the Euclidean length, equal-cost diagonals use the longest axis and alternating diagonals add half the second-longest axis rounded down. A three-axis step counts as one diagonal. Engine rounding, nonstandard settings and vertical size handling may differ. Compare live results with the native value in `/mgdistance`.

The result has `weapon` (the record above), `distance` (feet), `distanceSource` (`"native"` or `"estimated"`), `increment` (feet), `band` (one-based), `penalty` (signed), `farShot`, `maxRange`, `inRange` and `touch` (firearm qualification only). Use maps scaled in feet. `inRange` is nil when maximum range is unknown. Reject `inRange == false` before scoring a candidate. The mathematical penalty is returned even beyond maximum, where live automation only warns. A manual touch property can independently qualify an attack.

```lua
local geo = PF1MapGeometry
local source, target = "combattracker.list.id-00001", "combattracker.list.id-00002"
local weapon = assert(geo.rangedWeapon("+1 mwk composite longbow +12/+7 ranged"))
local actual = assert(geo.rangedAttack(source, target, "Pistol"))
local candidate = assert(geo.rangedAttack(source, target,
    {label="Revolver", rangeincrement=20},
    {position={x=2,y=3,elevation=-5}, targetPosition={x=2,y=3,elevation=20}}))
if candidate.inRange then
    local attackAdjustment = candidate.penalty
    local useTouchAC = candidate.touch
end
```

Ranged profiles from `evaluateProfiles` and `hypothetical` expose their own `distance` and `distanceSource`. Read the individual profile for mixed melee/ranged plans, where the shared target row retains planar `distance` alongside `rangedDistance`. Tactical ranged objectives use the shot distance for range checks and target distance. Movement costs remain planar. Melee and soft screens use occupied heights.

The ordinary cost is −2 per extra band. PF1 uses −1 for a case-insensitive literal “far shot” substring in PC `featlist.*.name` or NPC CT `feats`. Descriptions and effects are ignored. Two bounded caches store normalized weapon matches and feat-name matches by input string. Current sheet values are read on each request so edits take effect immediately. In 3.5E only explicit increments are used. A Far Shot record or explicitly classified firearm returns an unsupported-rules error rather than applying PF1 rules.

### Range integration

The host decodes a ranged weapon label from the attack roll. An explicit host roll `rangeincrement` or `rangeIncrement` can supply a missing increment. The client supplies the label, never a database path. Identified spells and melee rolls bypass these rules. An eligible gun receives the same roll-local `[TOUCH]` marker as the native weapon touch property before modAttack. Native ATT_TCH checks that marker and native defence reads it. Beyond the threshold Geo adds nothing and never strips manual touch. After modAttack, Geo uses CoreRPG's addRollEffectDiceMod and appends `[RANGE -2]` or the relevant amount before rolling. Native confirmation reuses that modifier and the resolved AC.

The inspected PFRPG and 3.5E attack scripts do not calculate a distance penalty. An existing numeric [RANGE] tag, `nRangePenalty` or `sMGRangeApplied` on the roll prevents Geo adding a second penalty. An external controller should use the query for planning and dispatch the unadjusted attack, or set `roll.sMGRangeApplied="1"` if already adjusted. An unmarked numeric change to the attack bonus cannot be detected. Current Minion plans have a separate legacy catalogue and pre-adjusted attacks. Leave automatic penalties off for those attackers until that extension migrates to the shared API. Existing tactical profiles still use their own increment and penalty fields.

## Attack eligibility and automatic modifiers

The following v1 additions are host-only. Check for `PF1MapGeometry.attackEligibility` before use. All four campaign options can be None during every query. The settings gate automatic application only.

### Query

`attackEligibility(attacker,target,opt)` accepts the usual CT references on the same open map. Supply `type="melee"` or `type="ranged"`. The following fields are optional.

- `position` and `targetPosition` are top-left integer grid positions for the respective actors. Omit either for its current location. Use the actor's actual footprint. Stale hypothetical records are rejected. This is an attack query, so check legal movement and occupancy separately.
- `min,max` specify the melee reach band in map units. Defaults are the attacker's configured minimum and effective reach. `partners` and `partnerRanges` follow the existing flanking API. `ignoreAllies` controls ally soft cover, defaulting to the attacker's configured preference.
- `properties` is a string-keyed table of scalar strings, booleans or numbers. Live attacks provide range (M or R), description, full and touch where encoded. Treat client descriptions as untrusted hints. No inferred feats or weapon abilities.

The return value is a snapshot or `nil,reason` for unavailable geometry, pending reach, incompatible actors or invalid input. Snapshot fields are `attacker,target` (CT IDs), `map,type,properties,position,targetPosition,hypothetical,geometry,effective,errors`. Geometry contains the original `cover` record (including hard, softAlly and softOther) and `flanking` record with partners. Ranged attacks have no flanking. The effective fields are a category `cover` (none, partial, cover, soft or total) and boolean `flanking`. Soft denotes creature cover raising a lesser hard category to ordinary cover. Partial soft cover returns `partial`. Compare `geometry.cover.combinedVisible` to `geometry.cover.visible` to detect additional obstruction by creatures. Check raw hard cover before granting an exception. Errors list failed handler keys.

The evaluator uses direct cover rays and the existing opposite-face and reach checks, with both hypothetical footprints overlaid on a local occupancy view. It excludes disabled partners and, where available, native unconscious, dying, dead or destroyed partners. It does no pathfinding, movement, rolls, effect consumption or modifier writes. It does not establish weapon range, attack legality or action economy.

```lua
local geo = PF1MapGeometry
local attacker = "combattracker.list.id-00001"
local target = "combattracker.list.id-00002"
local live = assert(geo.attackEligibility(attacker,target,{type="melee"}))
local future = assert(geo.attackEligibility(attacker,target,{
    type="melee", position={x=8,y=6}, targetPosition={x=10,y=6},
    min=10, max=15, properties={preview=true}
}))
Debug.console(live.geometry.cover.kind,future.effective.cover,future.effective.flanking)
```

### Policy registration

`registerAttackEligibility(key,fn[,priority])` installs or replaces a session handler under a nonempty unique string. Integer priority defaults to zero. `unregisterAttackEligibility(key)` removes it. Both return true or `nil,reason`. Evaluation snapshots handlers in ascending priority, breaking ties by ascending key. Each receives a private copy of the context and current effective values. Return nil to abstain or a patch containing cover and/or flanking. Later explicit fields win independently. A true flanking value can restore only a geometric flank. Invalid patches and thrown errors are skipped. Handlers must be synchronous, deterministic and read-only. Do not mutate campaign data, consume effects, call the evaluator recursively or change registrations during evaluation. Lua cannot sandbox arbitrary external code.

```lua
local geo = PF1MapGeometry
local key = "example.previewPolicy"
assert(geo.registerAttackEligibility(key,function(ctx)
    if ctx.properties.preview and ctx.effective.cover=="soft" then
        return {cover=ctx.geometry.cover.hard,flanking=false}
    end
end,20))
local preview = assert(geo.attackEligibility("combattracker.list.id-00001",
    "combattracker.list.id-00002",{type="melee",properties={preview=true}}))
Debug.console(preview.geometry.cover.kind,preview.effective.cover)
assert(geo.unregisterAttackEligibility(key))
```

### Resolution and stacking

1. The GM controls `PF1MG_COVER`, `PF1MG_FLANK`, `PF1MG_RANGE` and `PF1MG_FIREARM` under Map & Geometry Manager. Values none, all, foe and friend refer to the attacker. Only all includes neutral. All four default to all unless the campaign stores a value.
2. CoreRPG normally targets attacks individually. For an owned PC the client requests host decisions for visible CT pairs before the original actionRoll locks modifiers. The host checks current source record, ownership for reply routing, visibility and supplied token positions. A private reply carries only the cover key, flank flag, range penalty, out-of-range flag, Point-Blank Shot flags and touch decision per pair. No maps, partners, blocker identities or raw evaluations are returned. A bonus or penalty can itself imply that a circumstance exists. OOB lacks an authenticated sender parameter. Replies go only to the sheet owner. The rolling client rechecks token positions. Manual controls are read at native dispatch time, so leave them unchanged while waiting.
3. Geo wraps the registered attack **modifier** callback. It calls the previous handler once with the appropriate native boolean key, releasing only a key Geo added. Identical manual selections use that same boolean. A different manual cover selection wins to preserve mutual exclusion. The native 3.5E handler inherited by PFRPG uses DEF_PCOVER for partial and DEF_COVER for ordinary cover, including the respective soft grades. DEF_SCOVER means superior cover. No soft-only button exists. The ruleset emits its own cover tag and adjusts the roll by −2 or −4. Native defender cover effects account for that tag. Geo adds [Auto Cover] for its own selection. Total cover only warns in GM chat.
4. Neither reference has a flanking key. ATT_CA is combat advantage and changes defence. Geo uses CoreRPG's roll modifier helper for the approved [Flanke +2] melee bonus. It never edits the actor's base bonus or writes temporary effects. Arbitrary numeric modifiers and ATK effects cannot be identified as flanking and can stack.
5. Dice, preliminary comparison, reaction pauses and outcome changes follow the original chain. Trigger & Reaction Manager can call native onAttack for its preliminary comparison and replay delivery. Auto Damage observes results. Geo never replaces either result path. Confirmation copies the modified native roll and bypasses this attack hook. Geo does not transfer client-side results to host-only reaction hooks or add new reaction phases.

Only normal independently targeted attack rolls passing the modifier callback are supported. Missing tokens, stale positions, bypassed callbacks and shared groups without an individual target fall back to native behaviour. Distance uses the grid even if wall data is unavailable. Unknown weapon increments affect only range and firearm automation. Refresh manually after LOS edits. An attack uses the snapshot at modifier time, including across pauses. The client preflight supports up to 512 roll/target pairs and 64 KiB queries. Timer-capable clients fall back after three seconds. Without a timer, use `/mgattackresume` if a reply is lost. Duplicate and late replies are ignored.

Existing tactical queries remain geometric. Future controllers can call the eligibility query per candidate with the same attack properties and use the effective result for planning. Supply unadjusted rolls when using automatic resolution. Current Minion plans may already include numeric cover and flanking. Keep automation off for those attackers until that controller delegates resolution. No other extension is required.

## Mounted combat

Available on the host under `PF1MapGeometry`. These functions accept the same registered CT references as `getActor`. Use CT paths across calls and treat actor records as read-only. A map must be open on the host. Errors return `nil,reason` except the boolean relationship predicate, which returns false for unavailable actors. No faction, relative size or creature type checks apply.

| Function | Result and contract |
| --- | --- |
| `mountedStatus(ref)` | Snapshot with `id`, `mounted` (rider only), `mount` (active mount CT path), `rider` (active rider CT path), retained `selected`, `native` and `effective`. Absent roles are nil. Each footprint is `{x,y,size}` in top-left grid cells. |
| `shareMount(a,b)` | True for an active pair in either order. |
| `setMount(rider,"select",mount)` | Save a same-map candidate. Selecting a different mount ends a current link. |
| `setMount(rider,"on"[,mount])` | Activate the given or saved mount. Requires overlapping native footprints, two distinct idle actors and no conflicting roles. Validates before changing the selection. |
| `setMount(rider,"off")` or `setMount(rider,"remove")` | Dismount in place. Only remove clears the selection. All successful mutations return the new rider status. |
| `mountedMovement(ref)` | `id` of budget owner, `actors` array in rider/mount order or a singleton, `modes` keyed by name, selected `mode`, `speed`, `limit`, `spent`, `remaining`. Distances use map units. A missing speed or allowance is nil. |
| `setMountedMode(ref,name)` | Change to an available mode without clearing expenditure. Returns movement data. |
| `resetMountedMovement(ref[,limit[,mode]])` | Explicitly grant a fresh shared allowance, optionally with a nonnegative limit and mode. Defaults to the selected speed. Returns movement data. |
| `mountedTurn(ref)` | `linked`, `rider`, `mount`, rider `initiative`, rider `active` flag and `sharedTurn` for a verified SHARETURN link. For a singleton both IDs are the actor. |
| `occupants(mapId,position)` | CT path to actor table for any intersection with the effective footprint. Includes both members. For irregular AoEs union results by CT path over the template cells. |
| `nativeOverlaps(ref)` | Other CT actors keyed by CT path sharing at least one native cell. Read `mountedStatus(id).native.size` for actual side length. |
| `overlappingPairs(mapId,npcOnly)` | Unordered array of `{first,second,firstSize,secondSize}`, one per native overlap. The first two fields are CT paths. Optional true requires both NPCs. Sizes are side lengths in cells. |

```lua
local geo = PF1MapGeometry
local rider, horse = "combattracker.list.id-00001", "combattracker.list.id-00002"
local state = assert(geo.setMount(rider, "on", horse))
local map = geo.getActor(rider).map
local hit = assert(geo.occupants(map, state.effective))
assert(hit[rider] and hit[horse] and geo.shareMount(horse, rider))
local move = assert(geo.mountedMovement(horse))
if move.remaining and move.remaining >= 5 then
    local p = state.effective
    local route = geo.path(rider, {x=p.x+1,y=p.y}, move.remaining)
    if route then
        local id, result = geo.executeMovement(rider, route.path, {budget=move.remaining})
        -- Track this single movement ID for both creatures.
    end
end
```

**Movement and reactions.** Use the effective top-left anchor of either actor for physical paths. One execution locks both IDs. Each transition retains the initiating actor and one transition ID. Its `members[ctPath]` gives that actor’s `exposure`, `movementExposure` and `conditionalExposure`. The outer fields are unions for safe searches. Process the members once, then resume the one shared continuation. Never process the union again as a second reaction. Manual drags report committed endpoints only. Each member retains its own height and moves by the same height delta. No Mounted Combat feat reaction is implemented.

The mount supplies PC speed.final or speed.total plus speed.special, or the NPC speed string. Geo recognizes common English land, fly, climb, swim and burrow forms. It does not infer feat modifiers or mode-specific terrain rules. Unknown speed leaves explicit caller budgets in control. A rider activation clears the mount’s expenditure and any override. Grant extra distance explicitly for double moves or charges. Native manual drags remain subject to FGU permissions and are accounted after movement. Geo does not grant token ownership or spend actions.

**Geometry in 0.9.1.** Both `native` and `effective` return the current native CT footprint. Neither refers to the pre-mount size. Use the same coordinates for `getActor`, hypothetical positions and attacks. The mount represents the physical unit and determines the obstruction faction. Never enumerate raw map occupancy for AoE targets. The pair never screens its own attack or target. Live ranged attacks use the actual rider token with its own elevation and updated grid size. External tools reading CT space and token centres receive the same inputs. Use `occupants` for separate AoE identities. Client arrow labels and tools that cache old positions require live verification. [Teleportation](TELEPORT.md) always uses explicitly named participants and their native anchors.

**Authority and turns.** Campaign CT paths persist through map reopening. Removing or transferring tokens deactivates a link. Deleting a CT mount clears its saved selections. The host accepts owner requests only through the owned PC sheet and resolves both CT records again. A GM selection grants permission for that specific mount. An owner-selected PC mount requires continuing ownership at activation. The public mutators are host-only.

Initiative Nanny is optional. Geo recognizes the [CombatManagerTF implementation at 89148b5](https://github.com/Farratto/InitiativeNanny/blob/89148b5/scripts/manager_combat_tf.lua). It adds an untargeted, indefinite SHARETURN effect on the mount sourced from the rider, with a Geo ownership marker. Nanny handles sorting, skip/start and linked end callbacks. Geo never dispatches extra turn events. Conflicting initiative overrides, unavailable effect creation or missing Nanny leave only numeric initiative synchronization. Existing compatible external links can be used and are never removed. Dismounting preserves current initiative. Native fast-forward, skipped combatants and third-party action or effect processing remain dependent on the installed ruleset and Nanny version.

## Spatial State Change v1

Geo 0.11.0 is an optional producer for [Trigger Manager State v1](../PF1-Trigger-Reaction-Manager/STATE.md). Geo registers picker metadata with TRState on each peer. Only the host evaluates positions and publishes. No State service is required for existing Geo APIs. Power Words 2.2 historical conditions are optional.

| Category | Properties | Timing |
| --- | --- | --- |
| position | x, y | Before each physical executor transition, After observed changes |
| position | elevation | After observed height changes, in map distance units |
| mounted | mounted, hasRider, mount, rider | After authoritative pair reconciliation |
| reach | inside | After exact directed membership changes |

The producer is `pf1geo`. The action is a movement ID or a fresh operation ID. A step key combines movement ID, transition ID and member CT path across both phases. Reach keys also include the reach owner. TARGET and SUBJECT are the affected CT actor. SOURCE is absent unless the host caller explicitly supplies a known responsible actor. The optional table `executeMovement(..., {context={stateSource=responsibleCT, stateParent=liveEventId, parentAction=actionId, originEvent=priorId}}, ...)` accepts these four string fields independently. Use CT paths registered in Geo for stateSource. Omit uncertain attribution. The adapter captures the executing TR event when available and checks live parent IDs before publication. Completed references are historical only. Never supply player claims as authority.

Use `PF1TR.api.state.history(eventId,reactionId)` during the reaction or continuation. Example for a committed position change:

```lua
local st = PF1TR.api.state
local h = assert(st.history(eventId, reactionId))
if h.producer == "pf1geo" and h.category == "position" and h.after then
    local oldX = st.read(eventId, reactionId, "TARGET", "before", "x")
    local newX = h.after.x
    local height = h.after.elevation
    local token = h.context.token
end
```

Position maps use the same top-left grid cells as movement. Before supplies proposed x/y and unchanged elevation. After reads committed values. Context includes actor and token keys, map, operation, type, exactness, current native and effective footprint, elevation, available previous footprint, previousPartner and partner. Guided steps add movementID, transitionID, index and exposure sets keyed by CT path then registration name. Registration payloads, live tokens, actor objects and arbitrary caller context are excluded. One diagonal step changes two fields in one envelope. Members share an operation, with separate histories. Manual jumps attest endpoints only. A change of native space can change the top-left anchor without a drag.

**Reach roles.** TARGET is the creature inside or outside the other actor’s reach. `context.reachOwner` identifies whose reach was evaluated. `context.reachTarget` equals TARGET. Each direction is independent. The reach owner gets a historical `reachOwner=true` projection on both endpoints, usable through SELF if that actor owns the reaction. Other actors have no such projection. Owner and target can each be stationary. A whole footprint is inside if at least one cell qualifies in the geometric index using the occupied-layer reach band. No event for another step remaining inside. Cover, reach presets, footprint changes, partner exclusion and the occupied-layer band apply. Missing, estimated or unsupported geometry cannot establish a crossing. Detection covers relations involving changed members, not unrelated stationary pairs when only a third-party screen or wall changes. Manual jumps do not imply traversed cells.

**Mount roles.** Every changed member is a TARGET. Presence booleans distinguish absence from unknown history. An absent mount or rider ID is omitted, with an unknown entry for the changed identity. A direct replacement can change identity without toggling presence. Selection, overlap, hydration, restoration and removal cleanup do not constitute mounting. Pair movement stays atomic. Dismounting during a State pause invalidates subsequent steps.

**Continuation.** The Before hook runs ahead of the existing TR departure hook. A declined prompt permits normal processing. A cancelled proposal or rejected publication stops the sequence. After events hold the guided executor after accounting the committed cost, including the last step. Cancellation cannot undo a committed step. Remaining movement reuses route, token, mount, allowance and caller `allowed` validation. Keep actor-specific restrictions in that callback. Manual drags, sheet edits, independent teleport batches and relationship operations are observational. Executor teleports wait for committed State reactions only. Teleports never run physical departure hooks. AoOs remain on the movement exposure channel. Do not attach a second ordinary AoO to reach changes.

**Performance and lifecycle.** No polling, tactical simulations or persistent history. The first real observation after reach interest changes updates tracking for otherwise unindexed NPCs once per map. While watched, reach updates are immediate. The reverse and occupied cell indexes supply incident relationships without new reaction registrations. A cold adapter skips historical snapshots. Property registration is peer-local. State writes and restoration scopes cover synchronous mutations only. Delayed external callbacks after restoration cannot be attributed to a rewind automatically.

### Six editor examples

Use the host map and a CT owner. Open **Combat → Reactions**, or activate an NPC and use `/trmanage`. Choose **Add Trigger → Blank reaction**. Use **Trigger...** for the picker entry below, **Responsible → All**, **Action link... → Manual resolution**, **Action target → Reaction owner**, **Do not modify**, unlimited range and zero usage limits. Leave **Automatic** and AoO consumption clear. Add each expression separately via **Add condition → Power Words State**. Enable and reopen the row to verify it. FIELD names are case-sensitive. These recipes use the [standard editor](../PF1-Trigger-Reaction-Manager/STATE-SETUP.md).

| Intent | Trigger | Affected | Power Words State rows |
| --- | --- | --- | --- |
| Before any guided physical step | State / Before / Any position | Self | None. To limit to increasing X use `[PROPOSED.T.FIELD:x] > [BEFORE.T.FIELD:x]` |
| After any position or elevation change | State / After / Any position | Self | None. For increasing X only use `[AFTER.T.FIELD:x] > [BEFORE.T.FIELD:x]` |
| Enemy enters this owner's reach | State / After / Inside reach | Enemy | `[AFTER.SELF.FIELD:reachOwner] = 1`, `[BEFORE.T.FIELD:inside] = 0`, `[AFTER.T.FIELD:inside] = 1` |
| Enemy leaves this owner's reach | State / After / Inside reach | Enemy | `[AFTER.SELF.FIELD:reachOwner] = 1`, `[BEFORE.T.FIELD:inside] = 1`, `[AFTER.T.FIELD:inside] = 0` |
| Mount or dismount | State / After / Mounted | Self | None for both. For dismount use `[BEFORE.T.FIELD:mounted] = 1` and `[AFTER.T.FIELD:mounted] = 0`. Reverse both numbers for mounting |
| Elevation changes | State / After / Elevation | Self | None for either direction. For ascent use `[AFTER.T.FIELD:elevation] > [BEFORE.T.FIELD:elevation]` |

For horizontal movement alone use **Grid X** or **Grid Y**. For the mount side use **Has rider**. A missing owner projection fails closed and can produce a Power Words missing-input diagnostic on unrelated owners. A dedicated reach-owner filter would improve this in a future TR editor. No new expression syntax is needed. A future CoreRPG port must adapt native actor health, CT space and speed, factions, PF1 diagonal reach, cover and AoO policies separately. State publication uses no new ruleset-specific CT fields.
