-- Sanitised matrix, layer and size observations from the five live 0.12.4
-- reports. Synthetic XML, asset handles and token writes, no native content.
local function matrix(x,y,scale)
    return "<matrix>1,0,0,0,0,"..(scale or 1)..",0,0,0,0,1,0,"..x..","..y..",0,1</matrix>"
end
local function layer(id,parent,asset,x,y,scale,name)
    return "<layer><id>"..id.."</id><parentid>"..parent.."</parentid><type>image</type>"..
        "<name>"..(name or asset).."</name><bitmap>"..asset.."</bitmap>"..
        (x and matrix(x,y,scale) or "<lights/>").."</layer>"
end
local token="<layer><id>8</id><parentid>-1</parentid><type>token</type>"..matrix(8000,9000).."</layer>"
local function board(rows)
    local out={}
    for i,row in ipairs(rows) do
        out[i]=layer(i-1,i-10,i==7 and "small" or "tile",row[1],row[2],i==5 and 1.034546 or 1)
    end
    return out
end
local before=board({{225,450},{800,450},{800,1050},{200,1050},{-400,1044.828},{-350,450},{1000,50},{-350,-100}})
local after=board({{2080,2181},{2650,2200},{2655,2781},{2055,2781},{1455,2775.828},{1505,2181},{2855,1781},{1505,1631}})
local function fixture(grid,width,height,module)
    Session={RulesetName="PFRPG"}
    local add,ct,events,initial,_,node=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
    local A,G=PF1MapGeometry,MGGrid
    local id=module and "image.id-00015.image@fixture" or node.path
    node.path=id
    initial.ox,initial.oy,initial.grid=0,0,grid
    local reads,exports,temp,xml=0,0,nil,nil
    Interface={getDistanceDiagMult=function() return 1.5 end,getAssetSize=function(asset)
        reads=reads+1
        local side=({floor=1200,tile=600,small=300,empty=0})[asset]
        return side,side
    end}
    Image={getGridSize=function() return grid,grid end,getSize=function() return width,height end,
        getDistanceBaseUnits=function() return 5 end,getDistanceSuffix=function() return "ft" end}
    local image={getDatabaseNode=function() return node end,getGridSize=function() return grid end,
        getGridOffset=function() return 0,0 end,getGridType=function() return "square" end}
    local output
    File={getCampaignFolder=function() return "fixture" end,openTextFile=function() return output end,
        saveTextFile=function(_,value) output=value end}
    CombatManager.getCombatantNodes=function() return ct end
    DB.removeHandler=function() end
    DB.getParent=function() return {path="image.id-00001"} end
    DB.createNode=function() assert(not temp); temp={}; return temp end
    DB.copyNode=function(_,t) assert(temp==t); return true end
    DB.deleteNode=function(t) assert(temp==t); temp=nil end
    DB.export=function(_,key,tag)
        assert(module and temp and key=="pf1mg_private_export" or not module and key=="image.id-00001")
        exports=exports+1
        output='<root version="4.6"><'..tag..'><image type="image"><layers>'..xml..
            '</layers></image></'..tag..'></root>'
    end
    local function load(layout,l,t,r,b)
        xml=layout
        local prior=exports
        if prior==0 then events.onImageInit(image) else MGNative.refresh(id) end
        local m=assert(A.getMap(id))
        assert(not temp and exports==prior+1 and not m.problem,m.problem)
        assert(not m.boundsWarning,m.boundsWarning)
        local q=m.bounds
        assert(m.ox==0 and m.oy==0 and q.left==l and q.top==t and q.right==r and q.bottom==b)
        assert(G.inside(m,l,t,1) and G.inside(m,r-2,b-2,2))
        assert(not G.inside(m,l-1,t,1) and not G.inside(m,r-1,b-2,2))
        return m
    end
    local function check(x,y)
        local p=add("mover",x,y,1)
        local dest=G.point(x+1,y)
        local n,e=reads,exports
        assert(#A.reach(p,"raw").cells==8 and #A.reach(p).cells==8)
        assert(A.threats(id,{dest},false)[p.id])
        local shown=0
        MGOverlay.reachCells(A.getMap(id),p,"hover",nil,{},function(cell,kind)
            assert(kind=="geometric" and math.max(math.abs(cell.x-x),math.abs(cell.y-y))==1)
            shown=shown+1
        end)
        assert(shown==8)
        local target=add("target",x+3,y,1)
        ct.mover["speed.final"]=30
        local positions,results=MGRanged.nearest(p,target,{
            type=1,rangeincrement=30,mg_nearest=1,mg_range_steps=1,mg_target_distance="10"})
        assert(positions and #positions==3 and results[1].cost==5 and A.isCurrent(results[1]))
        local path=assert(A.path(p,dest,5))
        assert(A.validateTeleport({anchor=p.id,tokens={p.id},position=dest,radius=0}).valid)
        local _,state=A.executeMovement(p,path.path,{delayMs=0})
        assert(state.status=="completed" and p.instance.px==(x+1.5)*grid and p.instance.py==(y+.5)*grid)
        assert(n==reads and e==exports,"recomputed image bounds in the hot path")
    end
    return load,check,A,G,id
end

local load,check,A,G,id=fixture(50,1200,1200)
local m=load(layer(0,-2,"floor",1275,-200)..token,14,-8,37,16)
check(19,2)
local rev=m.revision
load(layer(0,-2,"floor",1625,350)..token,21,-19,44,5)
assert(m.revision>rev and not G.inside(m,19,2,1))
check(24,-2)
print("Passed both single-image translations")

load,check,A,G,id=fixture(50,1366,1200,true)
local lights=layer(1,-23,"empty",nil,nil,nil,"Lights")
local ground=layer(0,-24,"floor",600,-600)
local wall="<occluders><occluder><points>0,600,0,-600</points></occluder></occluders>"
ground=ground:gsub("</layer>",wall.."</layer>")
m=load(ground..lights,0,0,24,24)
assert(A.measure(id,G.point(11,4),G.point(12,4),"blocked"))
check(5,5)
load(lights:gsub("Lights","Base")..ground,0,0,24,24)
print("Passed module image and zero-size light layer")

load,check,A,G,id=fixture(100,1850,1755)
m=load(table.concat(before)..token,-7,-13,11,4)
check(4,-9)
rev=m.revision
load(table.concat(after)..token,12,-30,30,-14)
assert(m.revision>rev and #A.reach("mover","raw").cells==0)
assert(not A.threats(id,{G.point(4,-9)},false).mover)
check(18,-20)
rev=m.revision
after[1],after[8]=after[8],after[1]
load(table.concat(after)..token,12,-30,30,-14)
assert(m.revision==rev,"serialization order is not a transform change")
-- Manual refresh expires plans even on a stable snapshot. Capture a new
-- plan, then check the actual revision change on an interior edit.
local plan=assert(A.tacticalSearch("mover",{speed=30,profiles={{id="bow",type="ranged",increment=30,increments=10}},
    objectives={{id="shoot",movement="stationary",target="target",profile="bow"}}}))
assert(A.isCurrent(plan) and plan.results[1])
after[8]=layer(0,-9,"tile",2081,2181)
load(table.concat(after)..token,12,-30,30,-14)
assert(m.revision>rev and not A.isCurrent(plan) and not A.continueTactical(plan.context),
    "inner tile transform changed without moving the outer edges")
print("Passed eight tiles before and after translation and inner tile invalidation")

-- A tile named Base alone does not cover the canvas. Include the other
-- tile under a rotated and scaled ancestor whose actual ID is zero.
load,check,A,G,id=fixture(50,1200,600)
local parent="<layer><id>0</id><parentid>-17</parentid><type>folder</type>"..
    "<matrix>0,2,0,0,-2,0,0,0,0,0,1,0,-900,300,0,1</matrix></layer>"
local siblings=layer(2,0,"small",0,-150)..layer(1,0,"small",0,150,nil,"Base")
local empty=layer(3,-2,"empty",6000,6000)
m=load(siblings..parent..empty,-30,-12,-6,0)
assert(m.boundsSource=="combined images" and G.inside(m,-19,-10,2))
check(-19,-10)

-- An actual parent record takes precedence even when its ID is negative.
local explicit=parent:gsub("<id>0</id>","<id>-10</id>")
load(siblings:gsub("<parentid>0","<parentid>-10")..explicit,-30,-12,-6,0)
print("Passed shared tile edges, empty assets, named tile and explicit parent chains")
