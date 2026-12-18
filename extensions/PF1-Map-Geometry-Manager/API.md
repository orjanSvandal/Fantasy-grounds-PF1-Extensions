# PF1MapGeometry API v1

Check `PF1MapGeometry and PF1MapGeometry.version == 1` at tabletop initialization or later. Call functions with a dot. The namespace and version can be checked on either side. **All functions below are host-only** and return `nil, "host only"` on clients. No automatic network requests. Never relay these records or debug output to players. Only the sheet controls read and write native PC fields on clients.

## Values and lifetime

- An actor reference is a CT path, CT node, native actor table or linked token instance. Prefer the CT path. A map ID is the full image field path including module suffix. Only images open on the host participate. A token key combines map and native token ID. Reacquire records on move, transfer, grid edits, removal or closure.
- A position is `{x=12,y=8,size=2}` with integer top-left grid coordinates and optional side length in cells (default 1, maximum 32). X increases right, Y down. A cell's pixel center is `ox + (x+.5)*grid, oy + (y+.5)*grid`. A cell list is a dense array. Budgets and ranges use the map's distance units. Queries are planar unless explicitly native.
- Records, search trees, arrays and registration payloads are borrowed read-only. Never store them in DB. Search and combat results are snapshots. Requery after movement, edits or registration changes. A map revision covers obstacles and export health only. The GM commands can show labeled estimates from saved walls. These are isolated from the public API, movement events and reaction index.
- A failed call returns **nil and a reason string** such as `unknown actor`, `unknown map`, `different map`, `invalid search`, `search limit` or a live export error. False is a successful negative test. A pending actor does not contribute geometric or active threats. Treat a safe path with pending geometry as provisional. Callbacks must be fast, synchronous and free of state changes during searches.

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
| `placement(actor,position)` | traverse, finish and optional terrain multiplier, using the actor's size. Checks this location independently of the route. |
| `intersections(map,fromCell,toCell,kind)` | Unique blocking segments crossed between the two specified cell centers for move, sight or effect. Endpoints ax, ay, bx, by are continuous grid coordinates. Other fields include open, door, move, sight and effect. |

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

The best square pair has `kind` (none, partial, cover or total), `hard` (wall classification alone), `softAlly`, `softOther`, `ignoreAllies`, `adjacent`, `visible` and `rays` (wall-clear and tested lines), and suggested `ac` and `reflex` bonuses when attackable. The optional `origin` is a grid corner. `source` and `target` identify the chosen cells. Partial cover is a GM judgment. Soft cover grants no Reflex bonus by itself. Only none permits an opportunity attack on cover grounds. Other eligibility is external.

Freshness refers to the last capture. The default cache survives movement, focus changes and elapsed time. Use /mgrefresh after any door, wall or LoS edit. /mgwatch on opts into generic image notifications for the current session.

## Reach and reactions

`reach(actor,level)` defaults to geometric. Other levels are raw and active. The result contains cells, status, config, base, effective, minimum and registrations. Config holds enabled, ignoreAllies, active (1 or 2) and two indexed profiles with mode (empty for default, add or static), value and minimum. `switchProfile(actor,index)` writes the selected profile to the underlying record and returns true. Native sheet changes flow through the same watchers.

Status is **valid**, **pending**, **disabled**, **untracked** (non-friendly), **unsupported** (safety limit), or **unavailable** (map read failure). Pending raw cells are current. Pending geometric and active cells are nil. Valid empty cells are an empty array. Geometric cells exclude all cover after any ally exception. Active cells reuse geometric cells whenever at least one registration exists.

`registerReaction(actor,key,payload)` sets one nonempty namespaced string key, with truthy payload or true. `unregisterReaction(actor,key)` clears only that key. Both return true on success. Registrations persist across movement and profile changes while the actor remains tracked. Re-register after removal, relinking, grid reset, map reopen or reload. Non-friendly registrations do not opt enemies into automatic indexing.

`threats(map,cells,active)` returns a union and map freshness. For false or omitted active, the union maps IDs to true. For true it maps IDs to registration dictionaries. It includes all factions tracked for reach. Apply the consumer's own eligibility checks.

`subscribe(key,fn)` replaces one listener. Pass nil to remove it. Listener failures increment listenerErrors without aborting other callbacks. One event describes a committed grid anchor change. Fields are id, token, map, size, previous, position, before, after, path, exact, entered, departed, transitions, exposure and freshness. Each transition has from, to, entered, departed and exposure. Departed cells use footprint set subtraction. Exposure maps opposing reactor IDs to their registration dictionaries. A jump with unknown intermediate cells has exact=false and only observed endpoint deltas. Never infer a full path from that event. `traceMovement(actor,anchors)` derives the same event from a known dense array of adjacent anchors including both endpoints, without moving or notifying anyone.

```lua
local g = PF1MapGeometry
g.registerReaction(guardID, "trm.aoo", {kind="departure"})
g.registerReaction(guardID, "trm.patrol")
g.subscribe("trm.movement", function(event)
    if not event.exact or event.freshness ~= "valid" then return end
    for _,step in ipairs(event.transitions) do
        local candidates = g.threats(event.map, step.departed, true)
        -- Check faction, eligibility and remaining uses in the consumer.
    end
end)
g.unregisterReaction(guardID, "trm.aoo") -- Patrol remains registered.
-- On consumer shutdown call g.subscribe("trm.movement", nil).
```

## Movement

- `path(actor,destination,budget,opts)` returns destination, path (including origin), distance before terrain, cost after terrain, exposure and freshness. Failures include invalid start, invalid destination, outside search budget, unreachable and search limit.
- `reachable(actor,budget,opts)` returns order (cost-ordered legal stops with x, y, size, distance and cost), positions (keyed by "x,y"), explored, budget, safe, revision, freshness and optional truncated flag. Truncated results are partial. `reconstruct(search,position)` returns destination, path, distance, cost and exposure for one included stop without a second search.
- Optional settings include minimum (filter by shortest cost), maxStates (default 12000), safe (exclude departure exposure) and relevant(mover,reactor,key,payload), a boolean predicate replacing the default different-faction rule. Self is always excluded. Path avoidance considers only registered threats at query time.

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
