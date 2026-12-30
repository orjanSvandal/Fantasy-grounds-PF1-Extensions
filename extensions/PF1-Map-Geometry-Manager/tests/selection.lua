-- Lua 5.1, from repository root. No FGU process or native files required.
local dir="extensions/PF1-Map-Geometry-Manager/tests/"
for _,system in ipairs({"CoreRPG","5E","3.5E","PFRPG"}) do
    Session={RulesetName=system}
    local add,ct,events,map,_,node=dofile(dir.."token_fixture.lua")
    local notify=assert(events.onSelectionChanged)
    local function control(n)
        local im={selected={},reads=0,paints=0,widgets={}}
        im.getDatabaseNode=function() return n end
        im.getViewpoint=function() im.paints=im.paints+1;return 0,0,1 end
        im.getSize=function() return 3000,3000 end
        im.addBitmapWidget=function()
            local function noop() end
            local w={setBitmap=noop,setPosition=noop,setSize=noop,setColor=noop}
            w.setVisible=function(v) w.visible=v end
            w.destroy=function() w.dead=true end
            im.widgets[#im.widgets+1]=w
            return w
        end
        im.count=function()
            local k=0
            for _,w in pairs(im.widgets) do if w.visible and not w.dead then k=k+1 end end
            return k
        end
        MGNative.controls()[n.path]=im
        return im
    end
    local other={path="other.image"}
    local a,b=control(node),control(other)
    MGRegistry.register({id=other.path,grid=50,ox=7,oy=11,bounds=map.bounds})
    Token.getSelectedTokens=function(n)
        local im=assert(MGNative.controls()[n.path])
        im.reads=im.reads+1
        return im.selected
    end
    DB.removeHandler=function() end
    local x,y=add("one",4,4,1),add("two",12,12,1)
    for _,id in ipairs({"one","two"}) do
        ct[id].mg_mapreach=5
        events.onAdd(ct[id].token)
    end
    local registered=0
    Token.addEventHandler=function() registered=registered+1 end
    MGNative.onTabletopInit()
    assert(registered==0)
    MGOverlay.show("selected")
    local before=b.paints
    local epoch,rev=map.epoch,map.revision
    local stats=MGGrid.measurements()
    local builds,exports=stats.reachBuilds,stats.exports
    assert(a.count()==0)
    a.selected={x.instance}
    notify(node)
    local one=a.count()
    assert(one>0,system)
    a.selected={[1]=x.instance,[4]=y.instance}
    notify(node)
    assert(a.count()==2*one)
    local draws=a.paints
    a.selected={y.instance,x.instance}
    notify(node)
    assert(a.paints==draws and b.paints==before and b.reads==1)
    a.selected={}
    notify(node)
    assert(a.count()==0)
    for i=1,100 do
        a.selected=i%2==0 and {} or {x.instance}
        notify(node)
        assert(a.count()==(i%2==0 and 0 or one))
    end
    assert(b.paints==before and b.reads==1)
    assert(map.epoch==epoch and map.revision==rev)
    stats=MGGrid.measurements()
    assert(stats.reachBuilds==builds and stats.exports==exports)
    a.selected={x.instance,y.instance}
    notify(node)
    events.onDelete(x.instance)
    assert(a.count()==one)
    a.selected={y.instance}
    notify(node)
    assert(a.count()==one)
    events.onImageClose(a)
    assert(a.count()==0)
    local reads=a.reads
    notify(node)
    assert(a.reads==reads)
    MGOverlay.show("hover")
    local idle=b.reads
    notify(other)
    assert(b.reads==idle)
    local removed=0
    Token.removeEventHandler=function(k,fn)
        assert(k=="onSelectionChanged" and fn==notify)
        removed=removed+1
    end
    MGNative.onClose()
    MGNative.onClose()
    notify(other)
    assert(removed==1 and b.reads==idle)
    print(system,"selection, two maps, deletion, shutdown, 100 immediate changes passed")
end
