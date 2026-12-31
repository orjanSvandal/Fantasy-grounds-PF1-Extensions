# Generic teleportation in PF1 Map & Geometry Manager 0.12.5

In CoreRPG and 5E all four teleport functions require the host. The same request formats, placement checks and GM dialog apply. Client projection, player requests and mounted reconciliation below are specific to PFRPG and 3.5E. Check `MGStartup.capabilities().clientTeleport` before offering player actions.

## Mounted participants

Every coordinate and footprint in this API is native, including the rider's anchor. Only listed CT actors move. A rider and mount may share the same destination anchor. Other occupancy, limits and barriers still apply. The host keeps the link if both arrive at the same anchor. Successful solo or separated placement ends it and retains the selection. Validation uses current mounted space, including for a stationary partner. A smaller rider can therefore require extra clearance. Check the restored footprint manually when a rider is larger than its mount. A separated rider keeps its requested top-left cell when changing size. Review, cancellation and complete rollback leave the pair intact. Partial writes reconcile observed positions. Nearest alternatives may separate the pair. Player authorization is still checked separately for every participant.

Use the dot functions on `PF1MapGeometry` at tabletop initialization or later. Check `PF1MapGeometry and PF1MapGeometry.teleportVersion == 2` before using compass bearings or individual destinations. Version 0.4.0 lacks that field. Each function takes the same request table. Do not pass a preview back as authorization.

## Request and projection

- `tokens` is a required dense nonempty array of unique CT references. `anchor` is a required CT reference on the same open square-grid map. Prefer CT path strings. Native actor, CT node and linked token references resolve as in `getActor`. Include the anchor in the list to move it. Otherwise it remains a stationary reference and obstacle.
- X increases right and Y down. Given image pixels for a desired token centre, use `x=(pixelX-map.ox)/map.grid-size/2` and the equivalent Y formula. All returned positions are `{x,y,size}` in grid cells. Size is the token's own square side length. Each token keeps its footprint, facing and height.
- Optional `radius` bounds alternative placement. Use exactly one of the following methods.

| Destination method | Required fields | Snapping |
| --- | --- | --- |
| Anchor position | `position={x=12,y=8}` | Snap the anchor's top-left cell and apply its displacement to the whole group. |
| Direction and distance | `direction=90, distance=30` | Project a straight vector from the anchor, snap once and translate the group. Distance is nonnegative, in feet on a feet map or the map's base units otherwise. |
| Individual | `destinations={[creatureA]={x=12,y=8}, [creatureB]={x=4,y=15}}` | Snap every participant's explicit top-left cell independently. No common offset is applied. |

Use finite numeric inputs. Each coordinate rounds to the nearest integer, ties toward increasing coordinates. Snapped coordinates have magnitude below one million. Snapping and grid diagonal rules can make the final grid distance differ from the input.

### Compass migration from 0.4.0

**Breaking change in 0.5.0** for `direction` and `/mgteleport ... dir`. Zero used to mean east. It now means north. Angles increase clockwise and wrap modulo 360. Convert old inputs with `direction=(oldDirection + 90) % 360` to preserve the intended heading. This affects only teleportation.

| North | NE | East | SE | South | SW | West | NW |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0° | 45° | 90° | 135° | 180° | 225° | 270° | 315° |

### Projection results

`calculateTeleport(request)` returns `{type="teleport",cost=0,map,anchor,tokens}` without collision checks or writes. The two formation methods also return `destination,dx,dy` for the anchor. Each row, in input order, contains `id,original,requested,footprint`. The footprint is an array of all requested unit cells. A client projects only locally rendered participants and anchor, with no host geometry. Failure returns `nil,reason`.

```lua
local geo = PF1MapGeometry
local caster = "combattracker.list.id-00001"
local ally = "combattracker.list.id-00002"
local group = {anchor=caster, tokens={caster,ally}, position={x=12,y=8}}
local preview = assert(geo.calculateTeleport(group))
for _,row in ipairs(preview.tokens) do
    for _,cell in ipairs(row.footprint) do Debug.console(row.id,cell.x,cell.y) end
end
local angled = assert(geo.calculateTeleport({
    anchor=caster, tokens={caster,ally}, distance=30, direction=45  -- northeast
}))
```

### Individual destinations

The same format works with all four calls, from one token to a group. Key `destinations` by CT reference. Geo resolves the keys to CT paths before sending a client request. Each participant must have exactly one entry. A missing key, an extra key (including a stationary anchor), two different references to the same CT entry, malformed coordinates or mixed methods cause `nil,reason` before submission. Lua overwrites repeated identical table keys before a function can see them.

```lua
-- Host example. Replace the IDs with those of linked tokens on one map.
local geo = PF1MapGeometry
local caster = "combattracker.list.id-00001"
local creatureA = "combattracker.list.id-00002"
local creatureB = "combattracker.list.id-00003"
local creatureC = "combattracker.list.id-00004"
local individual = {
    anchor=caster, tokens={creatureA,creatureB,creatureC},
    destinations={
        [creatureA]={x=12,y=8},
        [creatureB]={x=4,y=15},
        [creatureC]={x=20,y=3}
    }
}
local preview = assert(geo.calculateTeleport(individual))
for _,row in ipairs(preview.tokens) do
    Debug.console(row.id,row.requested.x,row.requested.y,#row.footprint)
end
local check = assert(geo.validateTeleport(individual))
if check.valid then
    local result = assert(geo.executeTeleport(individual))
    Debug.console(result.status)
else
    local id,why = geo.requestTeleport(individual,function(result)
        Debug.console(result.operationID,result.status)
    end)
    if not id then Debug.console(why) end
end
```

The caster above stays in place. The host checks the complete final arrangement with every participating body removed from its original squares. Destinations can reuse vacated cells, even in cycles. A larger token still needs all its own cells to fit. Conflicting final bodies go through the same alternative placement, review and rollback as formation requests. Player requests retain the same ownership and visibility rules.

The existing host call `executeMovement(caster,{from,to},{type="teleport"},callback)` still uses two integer anchors and its movement handle. It uses the same direct position writer and readback as a batch. No path search, intermediate square, movement hook, physical departure, movement AoO or movement cost applies. It retains final status and completion. Use the group API below for resolution of invalid destinations.

## Host validation and direct execution

`validateTeleport(request)` recomputes the projection without moving anything. Optional `radius` bounds alternative displacement in map units from each requested destination. Default 30, capped at 32 grid lengths. Zero permits no displacement. A supplied value over the cap is an error.

In addition to projection fields, validation returns `valid` (all requests legal), `status` (valid or invalid), `revision,epoch,radius`, `canForce` (within known bounds), `canPlace` (complete legal solution) and `search` (unneeded, found, none or limit). Each row adds `name,size,faction,valid,status,conflicts,found` and, for a solved conflict, `alternative,alternativeDistance`. Conflicts are an array of labels including occupied, wall, outside map and group overlap. The host rejects unavailable live geometry with `nil,reason`. No fallback to estimated walls.

Only landing footprints matter. A blocking segment inside the body, even along an internal cell seam, conflicts. A wall touching only an outer edge does not. A closed polygon can surround floor. FGU segments provide no reliable solid-material mask or terrain classification inside polygons. Bounds cover complete image cells. On tiled maps gaps inside the combined rectangle can be legal landings. Only registered CT bodies count. Difficult terrain does not prohibit landing. There is no origin check, path, LoS or LoE requirement.

Valid requests reserve their complete footprints. The solver minimises summed map-grid displacement for conflicting rows as a group. It may assign one token its second choice to avoid stranding another. Equal solutions break ties deterministically by candidate count, CT ID, distance, Y and X. Limits of two million candidate/assignment cell units and 65,536 stored options bound work. A limit is inconclusive and offers no unproven alternative.

`executeTeleport(request)` is the host-only synchronous strict operation. It validates afresh and returns an execution result. Invalid placement returns status `invalid` with no writes or dialog. There is no caller-supplied force flag. Both host-only calls return `nil,reason` on bad input or on a client.

```lua
group.radius = 20
local validation = assert(geo.validateTeleport(group))
for _,row in ipairs(validation.tokens) do
    Debug.console(row.id,row.valid,row.alternativeDistance)
end
-- For a strict transaction only, use geo.executeTeleport(group).
```

## Complete operation and result

Call `PF1MapGeometry.requestTeleport(request,callback)` on the GM or player machine. This is the preferred integration. The optional callback is a function accepting one final record. The return value is a session-local operation ID. A rejected submission returns `nil,reason` without a callback. An accepted submission completes once, possibly **inside the call** on the host. Set up callback state first. A player always waits for the host. Never assume that returning an ID means movement succeeded.

A valid group moves immediately. Otherwise the host alone sees a paged review. **Place in nearest valid positions** preserves every valid request and uses the entire assignment for affected tokens. Offsets can change the original formation. This option is disabled without a proven solution. **Force original placement** explicitly bypasses wall and occupancy conflicts, including group overlap. It cannot bypass known map bounds, missing geometry, active movement or engine refusal. **Cancel teleportation** and closing the window perform no writes. A second conflicting request while the GM reviews a group fails with a busy reason. Independent valid submissions can proceed.

The host recomputes placement on every decision. A changed revision, occupancy epoch, token position, size or proposal requires another review, even if the new positions are valid. Deletion, token replacement and map closure invalidate the operation. Use the map toolbar's **Refresh Map Geometry** or `/mgrefresh` after editing walls or toggling doors, including during review. Geo sees the latest loaded snapshot. It cannot detect unreported edits.

Final host results retain the validation data above when available. `valid` still refers to the originally requested landing. Check **status** for execution.

| Field | Meaning |
| --- | --- |
| `operationID` | Local request handle for the high-level API. |
| `type,cost` | Always teleport and 0. |
| `status` | completed, cancelled, failed, partial, or invalid for the strict API. A partial result means the group could not be restored or fully verified. |
| `reason,override` | Optional host diagnostic and a boolean for explicit forced placement. |
| `tokens[i].id,original,requested` | CT path and positions in input order. The array may be empty on early failure or lost authorization. |
| `tokens[i].actual` | Observed final position after execution, rollback or cancellation. Absent if the token is gone. |
| `tokens[i].distance,displacement` | Requested-to-actual offset and original-to-actual translation respectively, if known. Both use the map grid diagonal rule between corresponding top-left cells. |
| `tokens[i].usedAlternative` | True if the final position is the chosen, displaced alternative. |

The host preflights every write. A refusal triggers best-effort restoration of the previous pixel centres in reverse order. Inspect each final position on failure. The engine has no atomic multi-token primitive. Third-party native token observers may still see individual position changes. Geo emits no physical traversal or departure signals and updates its spatial indexes after readback. Do not replay on timeout or treat a client reply as authority for another host-side action.

```lua
-- Use the group from the projection example, or pass a direction request.
local function finished(result)
    Debug.console(result.operationID,result.status,result.override)
    for _,row in ipairs(result.tokens) do
        if row.actual then
            Debug.console(row.id,row.actual.x,row.actual.y,
                row.distance,row.displacement,row.usedAlternative)
        end
    end
    if result.status ~= "completed" then return end
    -- The calling extension can now apply its own consequences.
end
local operation,why = geo.requestTeleport(group,finished)
if not operation then Debug.console(why) end
```

### Authority and transport

The host can request any registered group, including NPCs and mixed ownership. A player submits from their own PC anchor. The host requires that **every participant is a PC owned by that same player**. Initiate mixed groups in the host portion of the calling extension. No player-facing API returns occupancy, conflict details, hidden participants, geometry, suggested alternatives, map metadata or GM chat. Player callbacks contain only operation ID, type, cost, outcome, override and the final per-token fields above for authorized PCs. Positions and offsets necessarily describe where the owned pieces ended up.

Both sides need this version. The player projects locally rendered tokens and sends only the normalized request, local ID and map in the anchor sheet's temporary `pf1mg_teleport_request` string. The host clears the contents on receipt, derives the recipient from native DB ownership and rechecks ownership at approval. The private OOB result does not move tokens. Each client has one outstanding request per anchor sheet. Request payloads are limited to 65536 bytes. Disconnect during review cancels the pending host decision. Duplicate replies are ignored. Session shutdown fails outstanding local requests. There is no durable delivery, automatic retry or guaranteed notification across a connection loss.

The owning player can request valid landings directly. This service does not decide whether a particular ability or spell is available. Keep game-specific authorization and effects with the calling extension.

## GM testing commands

Select all participating CT tokens on one map. Use `/mgteleport list` after changing selection. The one-based index follows sorted CT paths. Every selected token, including the named anchor, participates.

```text
/mgteleport list
/mgteleport calc|check|go INDEX xy X Y [RADIUS]
/mgteleport calc|check|go INDEX dir DISTANCE BEARING [RADIUS]
/mgteleport calc|check|go INDEX each X1 Y1 X2 Y2 ... [RADIUS]
```

For `each`, give one X Y pair per selected token in list order, regardless of the anchor index. For example, with two tokens use `/mgteleport check 1 each 12 8 4 15` and then `/mgteleport go 1 each 12 8 4 15`. One selected token needs only one pair. A final unpaired number is the optional radius.

Use one verb per invocation. **calc** projects only, **check** validates including alternatives, **go** uses the complete API. Try `/mgteleport calc 1 dir 30 45`, `/mgteleport check 1 xy 12 8 15` and `/mgteleport go 1 xy 12 8 15`. To test no fallback, use radius 0 on an occupied square. See the [live checklist](TESTING.md).
