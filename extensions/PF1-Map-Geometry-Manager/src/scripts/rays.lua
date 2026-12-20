-- Render the trace emitted by MGCover. No independent visibility test.
local widgets,map,selected={},nil,nil
enabled=false
function clear(id)
    if id and id~=map then return end
    for _,w in ipairs(widgets) do pcall(w.destroy) end
    if map then widgets,map={},nil end
end
function configure(arg)
    local n=tonumber(arg)
    if arg~="on" and arg~="off" and not (n and n>=1 and n<=16 and n%1==0) then return false end
    clear()
    enabled,selected=arg~="off",n
    return true
end
local function dot(a,x,y,color,size)
    local w=a.instance.addBitmapWidget({icon="pf1mg_cell",displaymode="2D"})
    widgets[#widgets+1]=w
    w.setBitmap("pf1mg_cell")
    if w.setEnabled then w.setEnabled(false) end
    w.setPosition("center",100*(x-a.x-.5),100*(y-a.y-.5))
    w.setSize(size,size)
    w.setColor(color)
    w.setVisible(true)
end
function draw(a,trace,result,say)
    clear()
    map=a.map
    say("Corners 1-4 clockwise from top left. Amber = rejected source. /mgcoverdebug 1-16 isolates a ray.")
    local marks={}
    for i,r in ipairs(trace) do
        if not selected or selected==i then
            local color=r.reason=="clear" and "FF20EE70" or "FFFF3547"
            local dx,dy=r.bx-r.ax,r.by-r.ay
            local count=math.max(1,math.ceil(math.sqrt(dx*dx+dy*dy)*22))
            if a.instance and a.instance.addBitmapWidget then
                for k=0,count do dot(a,r.ax+dx*k/count,r.ay+dy*k/count,color,5) end
                if r.rejected then marks[r.source]=r end
            end
            local hit=r.hits[1]
            local why=r.reason
            if hit then why=why..string.format(" | %s (%.2f,%.2f)-(%.2f,%.2f)",hit.kind or "barrier",hit.ax,hit.ay,hit.bx,hit.by)
            elseif r.reason~="clear" then why=why.." | no direct intersection" end
            say(i.." ["..r.source.." to "..r.target.."] "..why)
        end
    end
    for _,r in pairs(marks) do dot(a,r.ax,r.ay,"FFFFC340",12) end
    say(result.kind.." | "..(trace.seen or 0).."/"..(trace.total or 0).." eligible rays clear"
        ..(trace.gap and " | edge gap from corner "..trace.gap or ""))
end
function onClose() clear() end
