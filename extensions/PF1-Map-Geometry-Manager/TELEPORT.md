# Generic teleportation in PF1 Map & Geometry Manager 0.4.0

Use the dot functions on `PF1MapGeometry` at tabletop initialization or later. Check for the specific function, since older v1 providers lack teleport requests. Each function takes the same request table. Do not pass a preview back as authorization.

## Request and projection

- `tokens` is a required dense nonempty array of unique CT references. `anchor` is a required CT reference on the same open square-grid map. Prefer CT path strings. Native actor, CT node and linked token references resolve as in `getActor`. Include the anchor in the list to move it. Otherwise it remains a stationary reference and obstacle.
- Supply either `position={x=number,y=number}` for the anchor's **top-left** grid cell, or both `distance` (nonnegative feet on a feet map) and `direction` (degrees clockwise from east, 90 south, 180 west, 270 north, wrapped at 360). Use the map's base distance units on other scales. Direction projects a straight vector in cell units. Round each component of the resulting position to the nearest grid coordinate, ties toward increasing coordinates. Snapping and grid diagonal rules can make the final grid distance differ from the input. Coordinates have magnitude below one million.
- X increases right and Y down. Given image pixels for a desired token centre, use `x=(pixelX-map.ox)/map.grid-size/2` and the equivalent Y formula. All returned positions are `{x,y,size}` in grid cells. Size is a square side length, not a radius. Only the anchor displacement is snapped. Every participant keeps its full footprint, facing, height and offset.

`calculateTeleport(request)` returns `{type="teleport",cost=0,map,anchor,destination,dx,dy,tokens}` without collision checks or writes. Each row, in input order, contains `id,original,requested,footprint`. The footprint is an array of all requested unit cells. A client projects only locally rendered participants and anchor, with no host geometry. Failure returns `nil,reason`.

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
    anchor=caster, tokens={caster,ally}, distance=30, direction=315
}))
```

The existing host call `executeMovement(caster,{from,to},{type="teleport"},callback)` still uses two integer anchors and its movement handle. It uses the same direct position writer and readback as a batch. No path search, intermediate square, movement hook, physical departure, movement AoO or movement cost applies. It retains final status and completion. Use the group API below for resolution of invalid destinations.

## Host validation and direct execution

`validateTeleport(request)` recomputes the projection without moving anything. Optional `radius` bounds alternative displacement in map units from each requested destination. Default 30, capped at 32 grid lengths. Zero permits no displacement. A supplied value over the cap is an error.

In addition to projection fields, validation returns `valid` (all requests legal), `status` (valid or invalid), `revision,epoch,radius`, `canForce` (within known bounds), `canPlace` (complete legal solution) and `search` (unneeded, found, none or limit). Each row adds `name,size,faction,valid,status,conflicts,found` and, for a solved conflict, `alternative,alternativeDistance`. Conflicts are an array of labels including occupied, wall, outside map and group overlap. The host rejects unavailable live geometry with `nil,reason`. No fallback to estimated walls.

Only landing footprints matter. A blocking segment inside the body, even along an internal cell seam, conflicts. A wall touching only an outer edge does not. A closed polygon can surround floor. FGU segments provide no reliable solid-material mask or terrain classification inside polygons. Bounds cover full cells in the image, not the playable part of the artwork. Only registered CT bodies count. Difficult terrain does not prohibit landing. There is no origin check, path, LoS or LoE requirement.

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
/mgteleport calc|check|go INDEX dir DISTANCE DEGREES [RADIUS]
```

Use one verb per invocation. **calc** projects only, **check** validates including alternatives, **go** uses the complete API. Try `/mgteleport calc 1 dir 30 315`, `/mgteleport check 1 xy 12 8 15` and `/mgteleport go 1 xy 12 8 15`. To test no fallback, use radius 0 on an occupied square. See the [live checklist](TESTING.md).
