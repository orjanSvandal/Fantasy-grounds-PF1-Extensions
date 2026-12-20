local review,first
local function xy(p) return "("..p.x..", "..p.y..")" end
function onInit()
    if not Session.IsHost then close() end
end
function turn(delta)
    if not review then return end
    local n=#review.tokens
    first=math.max(1,math.min(1+4*math.floor((n-1)/4),first+4*delta))
    back.setEnabled(first>1)
    forward.setEnabled(first+4<=n)
    page.setValue(first.." - "..math.min(first+3,n).." of "..n)
    local headings,lines={name1,name2,name3,name4},{detail1,detail2,detail3,detail4}
    for i=1,4 do
        local t=review.tokens[first+i-1]
        local titleText,detail="",""
        if t then
            local name=t.name and t.name~="" and t.name or t.id
            titleText=(t.valid and "Valid" or table.concat(t.conflicts,", ")).."  |  "..name
            detail="Requested "..xy(t.requested)
            if t.found then
                local suffix=MGRegistry.maps[review.map].suffix or "ft"
                detail=detail.."    Nearest "..xy(t.alternative).."    Offset "..string.format("%.2f",t.alternativeDistance).." "..suffix
            elseif not t.valid then detail=detail.."    No complete placement available" end
        end
        headings[i].setValue(titleText)
        lines[i].setValue(detail)
    end
end
function present(r,changed)
    if not Session.IsHost then return end
    review,first=r,1
    local text="Review the group before moving any tokens."
    if r.search=="none" then text="No complete placement within the search radius."
    elseif r.search=="limit" then text="Search limit reached. Nearest placement unavailable."
    elseif r.valid then text="All requested placements are now valid." end
    notice.setValue((changed and "Map changed. " or "")..text)
    nearest.setEnabled(r.canPlace)
    force.setEnabled(r.canForce and not r.valid)
    turn(0)
end
function choose(choice) MGTeleportRequest.decide(self,choice) end
function onClose() MGTeleportRequest.closed(self) end
