-- From repository root. Exercise Add Trigger, persistence and the real queue.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local function load(file)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(root..file)),env)()
    return env
end
for name,file in assert(io.open(root.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=load(file)
end
local menu=load("campaign/list.lua")
local owner={path="charsheet.owner"}
local saved,rows,prompt,spent,finished=nil,nil,nil,0,0
Session={IsHost=true,RulesetName="PFRPG"}
ActorManager={isOwner=function() return true end}
menu.getDatabaseNode=function() return owner end
DB={createChild=function(n,k)
        local child={path=n.path.."."..(k or "id")}
        if k then n[k]=child else n[#n+1]=child end
        return child
    end,getPath=function(n) return n.path end,getChildList=function(n,k) return n[k] or {} end,
    setValue=function(n,k,_,v) n[k]=v end,getValue=function(n,k,d) return n[k] or d end}
Interface={openWindow=function(name,node)
    if name=="pf1tr_picker" then return {loadOptions=function(_,items,choose)
        rows={}
        for _,item in ipairs(items) do rows[item.preset or "blank"]=function() choose(item) end end
    end} end
    return {selectAction=function() saved=TRRecords.readReaction(node) end}
end}
local api=PF1TR.new({error=error,user=function() return "Ada" end,live=function() return true end,
    prompt=function(e,p) prompt={e=e,p=p} end,close=function() end,
    relation=function(_,s) return s=="enemy" and "enemy" or "ally" end,
    aoo=function() return spent,3 end,useAoO=function() spent=spent+1 end,
    count=function() return 0 end,spend=function() end,
    execute=function(r,e,_,begin,done) assert(r.destination=="source" and e.source=="enemy" and begin());done() end})
TRNative.catalog(api)
TRRecords.conditions(api)
PF1TR.catalog=api.events
menu.choosePreset()
assert(not rows.stand and not rows.movement and rows.cleave)
rows.cleave()
assert(owner.pf1tr[1].enabled==0 and owner.pf1tr[1].link=="@attack" and #owner.pf1tr[1].conditions==3)
PF1MapGeometry={version=1}
menu.choosePreset()
assert(rows.movement and rows.ranged and not rows.stand)
api.registerEvent("mcm_provoke",{stand={}})
menu.choosePreset()
for _,kind in ipairs({"movement","ranged","stand"}) do
    rows[kind]()
    assert(not saved.enabled and not saved.auto and saved.costs.aoo==1)
    assert(saved.range=="reach" and saved.endpoint=="source" and saved.source=="enemy" and saved.target=="all")
    assert((saved.costs.once==1)==(kind=="movement"))
    saved.enabled=true
    api.register(saved)
    local function fire(attack)
        prompt=nil
        api.publish({event=saved.event,phase=saved.phase,source="enemy",attack=attack},function() finished=finished+1 end)
    end
    if kind=="ranged" then
        assert(saved.event=="attack" and saved.phase=="before")
        fire("melee");assert(not prompt)
    elseif kind=="stand" then
        assert(saved.event=="mcm_provoke" and saved.phase=="stand" and not api.has("effect","removed"))
    else assert(saved.event=="movement" and saved.phase=="leave") end
    local n,used=finished,spent
    fire("ranged")
    assert(prompt and finished==n and api.declinePlayers()==1 and spent==used and finished==n+1)
    fire("ranged")
    assert(api.answer(prompt.e.id,prompt.p.key,"Ada",{[saved.id]=true}))
    assert(finished==n+2 and spent==used+1)
    api.remove(saved.id)
end
print("Movement, ranged and declared stand presets, ownership, cost and continuation passed")
