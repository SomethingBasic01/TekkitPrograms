-- Genesis / Fabric 1.21.1. One image for founder, workers and station.
local LIMIT=12
local T=turtle
local function read(path)
 local h=fs.open(path,"r")
 if h then local v=h.readAll() h.close() return v end
end
local function write(path,s)
 local h=assert(fs.open(path,"w")) h.write(s) h.close()
end
local function get(p) return textutils.unserialize(read(p) or "") end
local function put(p,v) write(p,textutils.serialize(v,{compact=true})) end
local function mount()
 for _,n in ipairs(peripheral.getNames()) do
  if peripheral.getType(n)=="drive" then
   local p=disk.getMountPath(n)
   if p then return p.."/" end
  end
 end
end
local function init(role,index,parent)
 return {role=role,index=index,parent=parent,generation=parent and 1 or 0,
 id=os.getComputerID(),x=0,y=0,z=0,d=0,steps=0,blocks=0,attacks=0,
 trips=0,pop=1,history={},map={},runs={},seq=0,stage=0}
end
local S
for _,p in ipairs({"gen.a","gen.b"}) do
 local a=get(p)
 if a and (not S or a.seq>S.seq) then S=a end
end
local function save()
 S.seq=S.seq+1
 put(S.seq%2==0 and "gen.a" or "gen.b",S)
end
if not S then
 assert(not fs.exists("gen.a") and not fs.exists("gen.b"),"Unreadable checkpoints")
 -- Resolve the disk which actually launched us, even if peripheral discovery lags.
 local program=shell and shell.getRunningProgram() or "startup.lua"
 local p=program:match("^(.-/)image$")
 if p then
  local ticket
  for attempt=1,20 do
   ticket=get(p.."ticket")
   if type(ticket)=="table" and ticket.role and ticket.index and ticket.parent then break end
   ticket=nil sleep(0.25)
  end
  assert(ticket,"Genesis: missing ticket on "..p)
  assert((ticket.role=="CPU")== (not T),"Wrong machine")
  if fs.exists("startup.lua") then
   assert(read("startup.lua")==read(p.."image"),"Occupied computer")
  else fs.copy(p.."image","startup.lua") end
  S=init(ticket.role,ticket.index,ticket.parent)
  S.kit=ticket.kit S.north=ticket.north
  save()
  put(p.."ack",{id=S.id,index=S.index})
 else
  assert(T and T.craft,"Need mining crafty turtle")
  S=init("EVE",0) save()
 end
end
assert(S.id==os.getComputerID(),"Foreign checkpoint")
local label=("%s-%06d"):format(S.role,S.id)
os.setComputerLabel(label)
local status,page,paused="Starting",1,false
local function note(s)
 status=s
 table.insert(S.history,1,s)
 S.history[10]=nil
end
local function display()
 local w,h=term.getSize()
 local function row(y,s,c)
  if y>h then return end
  term.setCursorPos(1,y)
  term.setTextColor(term.isColor() and (c or colors.white) or colors.white)
  term.clearLine() term.write(tostring(s):sub(1,w))
 end
 term.setBackgroundColor(colors.black) term.clear()
 row(1,"GENESIS  /  "..label,colors.cyan)
 if page==1 then
  row(3,("XYZ %d %d %d   D%d"):format(S.x,S.y,S.z,S.d))
  row(4,"Fuel "..(T and T.getFuelLevel() or "grid").."  Steps "..S.steps)
  row(5,"Dug "..S.blocks.."  Hits "..S.attacks)
  row(6,"Trips "..S.trips.."  Gen "..S.generation)
  row(7,S.parent and "Parent "..S.parent or "Units built "..(S.pop-1))
  row(8,S.goal or "Local operation",colors.yellow)
  for i=0,2 do row(9+i,status:sub(i*w+1,(i+1)*w),colors.lime) end
 elseif page==2 then
  for i,v in ipairs(S.history) do row(i+2,v) end
 else
  local i=3
  for k,v in pairs(S.runs) do row(i,k.." "..v.n.." trips / "..v.yield.." ore") i=i+1 end
  row(i,"Phase "..S.stage.."  Save "..S.seq)
 end
 row(h,paused and "PAUSED  P resume" or "Tab page   P pause",colors.lightBlue)
end
local function ui()
 while true do
  display()
  local timer=os.startTimer(0.6)
  repeat
   local e,k=os.pullEvent()
   if e=="key" then
    if k==keys.p then paused=not paused elseif k==keys.tab then page=page%3+1 end
    display()
   end
  until e=="timer" and k==timer
 end
end
local function gate() while paused do sleep(0.5) end end
local function station()
 while true do
  gate()
  local p=mount()
  local a=p and get(p.."survey")
  if a then
   local best,score
   for k,v in pairs(a.runs) do
    local q=(v.yield+1)/(v.cost+40)+0.012/math.sqrt(v.n+1)
    if not score or q>score then best,score=k,q end
   end
   S.runs=a.runs S.trips=a.trips S.pop=a.pop
   status="Recommended shaft: "..tostring(best)
   if S.last~=a.serial then
    put(p.."plan",{shaft=best,serial=a.serial})
    put("archive",a) S.last=a.serial save()
   end
  end
  sleep(2)
 end
end
local vec={{0,-1},{1,0},{0,1},{-1,0}}
local function face(d)
 while S.d~=d do
  gate()
  local r=(d-S.d)%4~=3
  S.pending="turn" save()
  assert((r and T.turnRight or T.turnLeft)())
  S.d=(S.d+(r and 1 or -1))%4 S.pending=nil save()
 end
end
local function item(i)
 local a=T.getItemDetail(i)
 return a and a.name:gsub("^minecraft:",""):gsub("^computercraft:","") or ""
end
local function count(n)
 local a=0
 for i=1,16 do if item(i)==n then a=a+T.getItemCount(i) end end
 return a
end
local function pick(n)
 for i=1,16 do if item(i)==n then T.select(i) return true end end
end
local function fuel()
 local n=T.getFuelLevel()
 return n=="unlimited" and 1000000 or n
end
local function burn(target)
 while fuel()<target and (pick("charcoal") or pick("coal") or pick("oak_planks")) do
  if not T.refuel(1) then break end
 end
end
local function peek(v)
 local ok,b=(v==1 and T.inspectUp or v==-1 and T.inspectDown or T.inspect)()
 return ok and b.name:gsub("^minecraft:","") or ""
end
local function safe(n)
 return n=="" or n:match("_ore$") or n:match("_log$") or n:match("_leaves$") or
 (" dirt grass_block grass short_grass tall_grass stone andesite granite diorite deepslate tuff cobblestone gravel sand clay sugar_cane snow moss_block rooted_dirt coarse_dirt sandstone calcite "):find(" "..n.." ",1,true)
end
local function dig(v)
 gate()
 local n=peek(v)
 if n=="" then return true end
 if not safe(n) then return false end
 local ok=(v==1 and T.digUp or v==-1 and T.digDown or T.dig)()
 if ok then S.blocks=S.blocks+1 end
 return ok
end
local function hit(v)
 gate()
 if (v==1 and T.attackUp or v==-1 and T.attackDown or T.attack)() then S.attacks=S.attacks+1 end
end
local obstacle
local function move(d,cut)
 local v=d==4 and 1 or d==5 and -1 or 0
 if v==0 then face(d) end
 local x,y,z=S.x+(v==0 and vec[d+1][1] or 0),S.y+v,S.z+(v==0 and vec[d+1][2] or 0)
 for i=1,4 do
  gate()
  local n=peek(v)
  if n~="" and n~="water" and n~="bubble_column" then
   if not cut or not dig(v) then obstacle=n return false end
   sleep(0.35)
  end
  if fuel()==0 then burn(10) end
  S.pending="step "..d save()
  local ok,reason=(v==1 and T.up or v==-1 and T.down or T.forward)()
  S.pending=nil
  obstacle=reason or n
  if ok then S.x,S.y,S.z=x,y,z S.steps=S.steps+1
   if S.returnLeg then table.remove(S.path) S.returnLeg=nil
   elseif S.outbound then table.insert(S.path,d) S.outbound=nil end
   save() return true end
  save()
  if S.role=="HUNTER" or S.role=="GUARD" then hit(v) end
  sleep(0.5)
 end
 return false
end
local function go(d)
 local delay=1
 while true do
  if move(d,true) then return end
  status="Blocked D"..d.." "..tostring(obstacle).."; retry "..delay.."s"
  sleep(delay)
  delay=math.min(10,delay*2)
 end
end
local rev={[0]=2,3,0,1,5,4}
local function out(d)
 if S.role~="EVE" and d==2 and S.z>=-1 then return false end
 if fuel()<#S.path+12 then burn(#S.path+90) end
 if fuel()<#S.path+12 then return false end
 S.outbound=true
 if not move(d,true) then S.outbound=nil save() return false end
 return true
end
-- Migrate only an old, confirmed failure on the next leg of a recorded return.
local function recover()
 if not S.intent or S.pending or not S.path then return end
 local f=get("gen.fault")
 local a=f and f.state
 if not a or a.id~=S.id or a.seq~=S.seq or a.pending or a.intent~=S.intent
  or a.steps~=S.steps or a.d~=S.d or a.x~=S.x or a.y~=S.y or a.z~=S.z
  or rev[S.path[#S.path]]~=S.intent
  or not tostring(f.error):match("Route blocked heading "..S.intent.."$") then return end
 local x,y,z=0,0,0
 for _,d in ipairs(S.path) do
  if d==4 then y=y+1 elseif d==5 then y=y-1
  else x=x+vec[d+1][1] z=z+vec[d+1][2] end
 end
 if x==S.x and y==S.y and z==S.z then
  S.intent=nil note("Resuming blocked return") save()
 end
end
local function home()
 status="Retracing route"
 while #S.path>0 do
  local d=rev[S.path[#S.path]]
  -- Commit the route and pose together after each successful return step.
  S.returnLeg=true go(d) S.returnLeg=nil save()
 end
 S.path=nil save()
end
local function empty()
 for i=1,16 do if T.getItemCount(i)==0 then return i end end
end
local stock={}
local function add(n,q) stock[n]=(stock[n] or 0)+q end
local function dump(up)
 for i=1,16 do
  if T.getItemCount(i)>0 then
   local name,qty=item(i),T.getItemCount(i)
   T.select(i) assert((up and T.dropUp or T.dropDown)(),"Storage full")
   if not up then add(name,qty) end
  end
 end
end
local function place(n,v)
 gate() assert(pick(n),"Missing "..n)
 assert((v==1 and T.placeUp or v==-1 and T.placeDown or T.place)(),"Cannot place "..n)
end
local function grid(cells)
 -- Bootstrap two logs with no other items in the grid.
 for _,i in ipairs(cells) do
  if i~=1 then T.select(1) assert(T.transferTo(i,1)) end
 end
 T.select(16) assert(T.craft(1))
end
local function bootstrap()
 note("Preparing workshop")
 assert(fuel()>=150,"Charge EVE")
 assert(fs.exists("startup.lua"),"Install as startup.lua")
 -- Search four clear rays, preserving the empty crafting grid.
 local found=false
 for r=0,3 do
  face(r)
  local length=0
  while length<12 and peek(0)=="" and move(r,false) do length=length+1 end
  if peek(0)=="oak_log" and peek(1)=="" and safe(peek(-1)) then
   found=true break
  end
  for j=1,length do assert(move(rev[r],false),"Search path obstructed") end
 end
 assert(found,"No accessible oak in 12 blocks")
 S.x,S.y,S.z,S.d=0,0,0,0
 save()
 for i=1,16 do assert(item(i)=="","Start empty") end
 S.building=true save()
 T.select(1) assert(dig(0)) go(4) assert(peek(0)=="oak_log" and dig(0)) go(5)
 T.select(1) assert(T.craft(2)) grid({1,2,3,5,7,9,10,11})
 assert(dig(-1)) place("chest",-1) dump()
 -- Remaining trunk starts two blocks above the ground.
 go(4) go(4) face(0) T.select(1)
 assert(peek(0)=="oak_log" and dig(0))
 go(4) assert(peek(0)=="oak_log" and dig(0))
 go(5) go(5) go(5)
 for i=1,16 do
  if item(i)~="" and item(i)~="oak_log" then T.select(i) assert(T.dropDown()) end
 end
 for i=2,16 do if item(i)=="oak_log" then T.select(i) assert(T.transferTo(1)) end end
 T.select(1) assert(T.craft(2)) grid({1,2,3,5,7,9,10,11})
 place("chest",1) S.building=nil S.stage=1 save()
end
-- Lower chest is inventory, upper chest temporarily holds skipped stacks.
local function restore()
 T.select(16)
 while T.suckUp() do assert(T.dropDown(),"Stock overflow") end
end
local function census()
 dump() restore() stock={}
 T.select(16)
 while T.suckDown() do
  local n=item(16) stock[n]=(stock[n] or 0)+T.getItemCount(16)
  assert(T.dropUp())
 end
 restore()
end
-- Each request is {item, quantity, destination}. Reserve grid slots,
-- park skipped stacks locally and use the upper chest only on overflow.
local function gather(requests)
 local todo,used,total={},{},0
 for _,r in ipairs(requests) do
  local n,q,i=r[1],r[2],r[3]
  assert(not used[i] and item(i)=="","Occupied target "..i)
  used[i]=true
  todo[n]=todo[n] or {}
  table.insert(todo[n],{slot=i,left=q})
  total=total+q
 end
 local free,parked,spill={},{},false
 for i=1,16 do if not used[i] and item(i)=="" then free[#free+1]=i end end
 local slot=assert(table.remove(free),"No working slot")
 while total>0 do
  gate()
  T.select(slot)
  if not T.suckDown() then
   dump() if spill then restore() end
   error("Inventory changed; reboot to recount")
  end
  local n=item(slot)
  local queue=todo[n]
  while queue and #queue>0 and T.getItemCount(slot)>0 do
   local r=queue[#queue]
   local k=math.min(r.left,T.getItemCount(slot))
   assert(T.transferTo(r.slot,k),"Ingredient transfer "..n)
   add(n,-k) total=total-k r.left=r.left-k
   if r.left==0 then table.remove(queue) end
  end
  if T.getItemCount(slot)>0 then
   if total==0 then assert(T.dropDown())
   elseif #free>0 then
    parked[#parked+1]=slot slot=table.remove(free)
   else
    assert(T.dropUp()) spill=true
   end
  end
 end
 for _,i in ipairs(parked) do T.select(i) assert(T.dropDown()) end
 if spill then restore() end
end
local function take(n,q,slot) gather({{n,q,slot}}) end
local R={}
local function recipe(n,pattern,ingredients,yield)
 local r={cells={},needs={},yield=yield or 1}
 for i=1,#pattern do
  local a=ingredients[pattern:sub(i,i)]
  if a then r.cells[i+math.floor((i-1)/3)]=a r.needs[a]=(r.needs[a] or 0)+1 end
 end
 R[n]=r
end
recipe("oak_planks","l",{l="oak_log"},4)
recipe("stick","p  p",{p="oak_planks"},4)
recipe("chest","pppp pppp",{p="oak_planks"})
recipe("furnace","cccc cccc",{c="cobblestone"})
recipe("glass_pane","gggggg",{g="glass"},16)
recipe("disk_drive","ssssrssrs",{s="stone",r="redstone"})
recipe("computer_normal","ssssrssgs",{s="stone",r="redstone",g="glass_pane"})
recipe("turtle_normal","iiiiciibi",{i="iron_ingot",c="computer_normal",b="chest"})
recipe("paper","ccc",{c="sugar_cane"},3)
recipe("disk","pr",{p="paper",r="redstone"})
recipe("diamond_pickaxe","ddd s  s ",{d="diamond",s="stick"})
recipe("diamond_sword","d  d  s",{d="diamond",s="stick"})
recipe("crafting_table","pp pp",{p="oak_planks"})
recipe("observer","cccrrqccc",{c="cobblestone",r="redstone",q="quartz"})
recipe("plethora:module_sensor","efeioiiii",{e="ender_eye",f="rotten_flesh",i="iron_ingot",o="observer"})
local smelt={stone="cobblestone",glass="sand",iron_ingot="raw_iron",charcoal="oak_log"}
local function forge(n,q,f)
 S.transaction="Inspect furnace" save()
 local raw=smelt[n]
 gather({{raw,q,1},{f,1,2}})
 face(1) T.select(2) assert(T.drop())
 go(0) go(4) go(1) go(2)
 T.select(1) assert(T.dropDown())
 go(0) go(5) go(5) go(2)
 status="Smelting "..n
 for i=1,120 do
  gate() T.select(1) T.suckUp()
  if count(n)>=q then break end
  sleep(1)
 end
 assert(count(n)>=q,"Furnace timeout")
 go(0) go(4) go(3) go(2)
 dump() S.transaction=nil save()
end
local function need(n,q)
 while (stock[n] or 0)<q do
  gate()
  if smelt[n] then
   local f=(stock.coal or 0)>0 and "coal" or (stock.charcoal or 0)>0 and "charcoal" or "oak_planks"
   local k=math.min(q-(stock[n] or 0),f=="oak_planks" and 1 or 8)
   local miss=need(f,1) or need(smelt[n],k)
   if miss then return miss end
   forge(n,k,f)
  else
   local r=R[n]
   if not r then return n end
   local batches=math.min(16,math.ceil((q-(stock[n] or 0))/r.yield))
   local missing
   for a,k in pairs(r.needs) do
    local m=need(a,k*batches)
    if m then missing=m break end
   end
   if missing then return missing end
   local ready=true
   for a,k in pairs(r.needs) do if (stock[a] or 0)<k*batches then ready=false end end
   if ready then
    status="Crafting "..n
    local requests={}
    for i,a in pairs(r.cells) do requests[#requests+1]={a,batches,i} end
    gather(requests)
    T.select(16) assert(T.craft(batches),"Recipe "..n)
    assert(count(n)>=r.yield*batches,"Unexpected craft "..n)
    dump()
   end
  end
 end
end
local keep={oak_planks=40,oak_log=32,oak_sapling=8,coal=48,cobblestone=40,raw_iron=48,redstone=32,
 sand=24,sugar_cane=12,diamond=48,ender_pearl=16,quartz=8,rotten_flesh=8,ender_eye=8}
local function trim()
 for i=1,16 do
  local n=item(i)
  if n~="" then
   local q=math.max(0,T.getItemCount(i)+ (stock[n] or 0)-(keep[n] or 0))
   if q>0 then T.select(i) T.drop(math.min(q,T.getItemCount(i))) end
  end
 end
end
local function sample()
 local a={}
 for _,d in ipairs({0,1,2,3}) do
  face(d) local n=peek(0)
  a[d+1]=n
  if n:match("_ore$") or n=="sugar_cane" or n=="sand" or n=="oak_log" then
   dig(0)
   if n=="oak_log" and pick("oak_sapling") then T.place() end
  end
 end
 for _,v in ipairs({-1,1}) do
  local n=peek(v)
  if n:match("_ore$") or n=="sand" or n=="oak_log" or n=="sugar_cane" then dig(v) end
 end
 S.map[S.steps%24+1]={S.x,S.y,S.z,a}
end
local function expedition(want)
 if want=="oak_log" and (stock.oak_sapling or 0)>0 then take("oak_sapling",1,1) end
 local surface=want=="oak_log" or want=="sand" or want=="sugar_cane"
 local deep=want=="redstone" or want=="diamond"
 S.trips=S.trips+1
 S.goal="Find "..want
 note("Scout trip "..S.trips)
 local start=S.steps
 S.path={}
 local lane=(S.trips%2==0 and 1 or 3)
 face(3)
 local plan=mount() and get(mount().."plan")
 if plan and S.trips%4~=0 and not surface then lane=tonumber(plan.shaft) or lane end
 local key=tostring(lane)
 if surface then S.sweep=(S.sweep or 0)+1 else S.mine=(S.mine or 0)+1 end
 local function walk(d,k,scan)
  for i=1,k do
   if not out(d) then return false end
   if scan then sample() end
   if not empty() or count(want)>=10 then return false end
   if i%6==0 then face(d) trim() end
  end
  return true
 end
 if surface then
  local t=S.sweep-1
  local dir=t%4
  -- Use south exit, then skirt the workshop.
  if walk(2,3) then
   local side=dir%2==0 and 1 or 3
   if walk(side,3+3*(math.floor(t/4)%12),true) then
    local offset=math.floor(t/48)%5
    if offset>0 then walk(offset%2==1 and 5 or 4,math.ceil(offset/2),true) end
    walk(dir<2 and 0 or 2,36,true)
   end
  end
 else
  if walk(2,4) and walk(lane,4) then
   local depth=deep and 119 or want=="cobblestone" and (7+S.mine%6) or 49
   if S.mine>8 and S.mine%3==0 then walk(lane,3*(math.floor(S.mine/3)%6),false) end
   local ok=true
   for i=1,depth do
    if not out(5) then ok=false break end
    sample()
    if i%5==0 then face(0) trim() end
    if count(want)>=12 then ok=false break end
   end
   if ok or #S.path>12 then
    if walk(2,3*((S.mine-1)%12+1),true) then walk(lane,42,true) end
   end
  end
 end
 face(2) trim() home()
 local y=count("raw_iron")+count("diamond")+count("redstone")+count("coal")
 if not surface then
  local r=S.runs[key] or {n=0,cost=0,yield=0}
  r.n=r.n+1 r.cost=r.cost+S.steps-start r.yield=r.yield+y S.runs[key]=r
 end
 face(2) trim() dump() save()
end
local function broadcast()
 face(3)
 local p=mount()
 if p then put(p.."survey",{serial=S.seq,trips=S.trips,pop=S.pop,runs=S.runs,map=S.map}) end
end
local function waiting()
 face(3)
 local p=mount()
 if not p then return end
 for i=1,S.pop-1 do
  local unit=S.roster and S.roster[i]
  if unit then
   local msg=get(p.."unit"..unit.id)
   if msg and msg.fuel<180 then return unit.id end
  end
 end
end
local function service(id,f)
 take(f,6,1)
 go(0) face(3)
 local u=peripheral.wrap("front")
 if u and u.getID and u.getID()==id then
  T.select(1) assert(T.drop()) sleep(2)
 end
 go(2) dump()
end
local function collect()
 go(0) face(3)
 if peek(0)=="" then
  go(3)
  while empty() and T.suckDown() do end
  go(1)
 end
 go(2) face(2) trim() dump()
end
local function diskReady()
 for i=1,40 do
  local p=mount()
  if p and (not fs.getDrive or fs.getDrive(p)~="hdd") then return p end
  sleep(0.2)
 end
 error("Drive not mounted")
end
local function prepareDisk(ticket)
 local p=diskReady()
 local src=assert(read("startup.lua"))
 if read(p.."image")~=src then write(p.."image",src) end
 assert(read(p.."image")==src,"Disk image mismatch")
 local loader=[[local p=fs.getDir(shell.getRunningProgram())
if fs.exists("gen.a") or fs.exists("gen.b") then shell.run("/startup.lua")
else shell.run("/"..fs.combine(p,"image")) end]]
 if read(p.."startup.lua")~=loader then write(p.."startup.lua",loader) end
 if fs.exists(p.."ack") then fs.delete(p.."ack") end
 put(p.."ticket",ticket)
 local check=get(p.."ticket")
 assert(check and check.index==ticket.index and check.parent==S.id and check.role==ticket.role,"Ticket verification failed")
end
local function finishBoot(child,role,id,retry)
 local cid=child.getID()
 if retry and child.isOn() then child.reboot() else child.turnOn() end
 local label=("%s-%06d"):format(role,cid)
 for i=1,60 do
  sleep(0.5)
  if child.getLabel()==label then break end
 end
 assert(child.getLabel()==label,"Boot failed")
 if role=="CPU" then go(1) go(5) end
 go(2) face(3)
 local p=diskReady()
 local ack=get(p.."ack")
 assert(ack and ack.index==id and ack.id==cid,"Missing or wrong receipt")
 S.pop=id+1 S.roster=S.roster or {} S.roster[id]={id=ack.id,role=role}
 S.transaction=nil S.repairID=nil
 note("Online "..label) save()
end
local function repairCPU()
 if S.role~="EVE" or S.stage~=3 or S.pop~=1 or S.transaction~="Check child at dock"
  or S.pending or S.intent or S.path or S.x~=-1 or S.z~=-1 or S.d~=2 then return end
 if S.y==1 then
  local child=peripheral.wrap("front")
  assert(child and child.getID and child.getLabel,"CPU missing at dock")
  local id=child.getID()
  assert(not child.getLabel() or child.getLabel()==("CPU-%06d"):format(id),"Unexpected computer")
  S.repairID=id save()
  note("Refreshing CPU disk")
  go(5)
 end
 if S.y~=0 or not S.repairID then return end
 assert(peripheral.getType("front")=="drive","Expected drive below CPU")
 prepareDisk({role="CPU",index=1,parent=S.id,kit={}})
 go(4)
 local child=assert(peripheral.wrap("front"),"CPU missing")
 assert(child.getID()==S.repairID,"CPU identity changed")
 finishBoot(child,"CPU",1,true)
end
local function commission(role,kit,charge)
 face(3)
 local cpu=role=="CPU"
 local id=S.pop
 face(1)
 local _,block=T.inspect()
 local west=({north=0,east=1,south=2,west=3})[block.facing or (block.state or {}).facing]
 local ticket={role=role,index=id,parent=S.id,kit=kit,north=west and (west+1)%4}
 face(3)
 prepareDisk(ticket)
 local order={{cpu and "computer_normal" or "turtle_normal",1,1}}
 if not cpu then
  order[2]={charge,8,2}
  for i,n in ipairs(kit) do order[i+2]={n,n=="cobblestone" and 16 or 1,i+2} end
 end
 gather(order)
 S.transaction="Check child at dock" save()
 note("Commission "..role)
 go(0)
 if cpu then go(4) go(3) face(2) else face(3) end
 assert(peek(0)=="","Dock occupied")
 T.select(1) assert(T.place())
 sleep(0.6)
 local child=assert(peripheral.wrap("front"),"No child peripheral")
 if not cpu then
  for i=2,2+#kit do T.select(i) assert(T.drop(),"Kit transfer") end
 end
 finishBoot(child,role,id,false)
end
local function install()
 S.transaction="Inspect disk dock" save()
 gather({{"disk_drive",1,1},{"disk",1,2},{"chest",1,3}})
 face(3) assert(dig(0)) place("disk_drive")
 T.select(2) assert(T.drop()) sleep(1)
 local p=assert(mount(),"Drive unavailable")
 write(p.."image",assert(read("startup.lua")))
 write(p.."startup.lua",[[local p=fs.getDir(shell.getRunningProgram())
if fs.exists("gen.a") or fs.exists("gen.b") then shell.run("/startup.lua")
else shell.run(fs.combine(p,"image")) end]])
 go(0) go(3) assert(dig(-1)) place("chest",-1)
 go(1) go(2) dump()
 S.stage=3 S.transaction=nil save()
end
local roles={"CPU","MINER","BUILDER","GUARD","HUNTER","MANAGER","GENERAL","CRAFTER","HUNTER","BUILDER","GUARD"}
local function founder()
 if S.stage==0 then bootstrap() end
 census()
 while true do
  gate()
  dump()
  if S.stage>=3 then collect() broadcast() end
  local miss
  if fuel()<400 then
   local f=(stock.coal or 0)>0 and "coal" or "charcoal"
   if (stock[f] or 0)==0 and (stock.oak_log or 0)<2 then
    miss="oak_log"
   elseif S.stage==1 and f=="charcoal" then
    miss=need("oak_planks",4)
    if not miss then take("oak_planks",4,1) burn(450) dump() end
   else
    miss=need(f,1)
    if not miss then take(f,1,1) burn(500) dump() end
   end
  elseif S.stage==1 then
   miss=need("furnace",1)
   if not miss then
    take("furnace",1,1) face(1) assert(dig(0)) place("furnace") dump()
    S.stage=2 save()
   end
  elseif S.stage==2 then
   miss=need("disk_drive",1) or need("disk",1) or need("chest",1)
   if not miss then install() end
  elseif waiting() then
   local id=waiting()
   local f=(stock.coal or 0)>=6 and "coal" or "charcoal"
   miss=need(f,6)
   if not miss and id then service(id,f) end
  elseif S.pop<LIMIT then
   local role=roles[S.pop] or "MINER"
   S.goal="Build "..role
   local kit={}
   local f=(stock.coal or 0)>=8 and "coal" or "charcoal"
   if role=="CPU" then miss=need("computer_normal",1)
   else
    if role=="CRAFTER" then kit={"diamond_pickaxe","crafting_table"}
    elseif role=="BUILDER" then kit={"diamond_pickaxe","cobblestone"}
    elseif role=="GUARD" or role=="HUNTER" or role=="GENERAL" then
     kit={"diamond_sword","diamond_pickaxe"}
     if (stock.ender_eye or 0)>=2 and (stock.quartz or 0)>0 and (stock.rotten_flesh or 0)>0 then
      kit[2]="plethora:module_sensor"
     end
    else kit={"diamond_pickaxe"} end
    miss=need("turtle_normal",1) or need(f,8)
    for _,n in ipairs(kit) do miss=miss or need(n,n=="cobblestone" and 16 or 1) end
    if not miss then miss=need(f,8) end
   end
   if not miss then
    go(0) face(3) local clear=peek(0)=="" go(2)
    if clear then commission(role,kit,f) else sleep(3) end
   end
  else
   note("Settlement at capacity") sleep(30)
  end
  if miss then
   if fuel()<35 then error("Insufficient return fuel") end
   expedition(miss)
  end
 end
end
-- The drive lies immediately south of the launch pad.
local function align()
 for i=0,3 do
  if peripheral.getType("front")=="drive" then S.d=2 save() return end
  face((S.d+1)%4)
 end
 error("No launch reference")
end
local function hunt()
 for i=1,4 do
  hit(0) face((S.d+1)%4)
 end
 hit(1) hit(-1)
 local sensor=peripheral.find("plethora:sensor") or peripheral.wrap("right")
 if sensor and sensor.sense then
  local ok,list=pcall(sensor.sense)
  if ok then
   local nearest,dist
   for _,e in pairs(list) do
    if e.x and e.z and e.y and e.key~="minecraft:item" then
     local q=e.x^2+e.z^2+e.y^2
     if q>0.25 and (not dist or q<dist) then nearest,dist=e,q end
    end
   end
   if nearest then
    local a,b=nearest.x,nearest.z
    local dir=math.abs(a)>math.abs(b) and (a>0 and 1 or 3) or (b>0 and 2 or 0)
    if S.north then
     dir=(dir-S.north)%4
     face(dir) hit(0)
     return dir
    end
   end
  end
 end
end
local function worker()
 if S.stage==0 then
  align() burn(700)
  for i,n in ipairs(S.kit) do
   if n~="cobblestone" then assert(pick(n)) assert((i==1 and T.equipLeft or T.equipRight)()) end
  end
  S.stage=1 save()
 end
 local fighter=S.role=="GUARD" or S.role=="HUNTER" or S.role=="GENERAL"
 while true do
  S.path={} S.trips=S.trips+1
  face(0)
  local p=mount()
  local order=p and get(p.."orders")
  local lane=order and order.lane or (S.index+S.trips)%2
  if p and (S.role=="MANAGER" or S.role=="GENERAL") then
   local a=get(p.."survey") or {}
   put(p.."orders",{lane=(S.trips+(a.pop or 0))%2,issuer=S.id})
  end
  S.goal=fighter and "Territory patrol" or S.role=="BUILDER" and "Pave west road" or "Extract ore"
  note("Sortie "..S.trips)
  if out(0) and out(0) then
   if S.role=="CRAFTER" then
    for i=1,26 do
     if not out(3) then break end
     sample()
    end
    face(0)
    for i=1,16 do
     if item(i)~="" and item(i)~="oak_log" then T.select(i) T.drop() end
    end
    if pick("oak_log") then
     local slot=T.getSelectedSlot()
     if slot~=1 then T.transferTo(1) end
     T.select(16) T.craft()
    end
   else
   if S.role=="BUILDER" then
    for i=1,16 do
     if not out(3) then break end
     if pick("cobblestone") and dig(-1) and pick("cobblestone") then T.placeDown() end
    end
   elseif fighter then
    for i=1,(S.role=="GUARD" and 8 or 26) do
     local d=hunt() or (i%4==0 and (lane==0 and 3 or 1) or 0)
     if d==2 and S.z>=-2 then d=0 end
     if not out(d) then break end
    end
   else
    for i=1,4+S.index do if not out(0) then break end end
    for i=1,48 do if not out(5) then break end sample() end
    for i=1,24 do if not out(lane==0 and 3 or 1) then break end sample() end
   end
  end
  end
  home()
  if S.role~="CRAFTER" or fuel()<180 then burn(700) end
  face(0) trim()
  for i=1,16 do if item(i)~="" then T.select(i) T.dropDown() end end
  p=mount()
  if p then put(p.."unit"..S.id,{hits=S.attacks,blocks=S.blocks,trips=S.trips,fuel=fuel()}) end
  if fuel()<180 then
   status="Low fuel at launch pad"
   while fuel()<180 do sleep(2) burn(700) end
   if p then put(p.."unit"..S.id,{fuel=fuel(),trips=S.trips}) end
  end
  sleep(1)
 end
end
local function run()
 assert(not S.building,"Incomplete bootstrap")
 repairCPU()
 assert(not S.transaction,S.transaction)
 recover()
 assert(not S.pending and not S.intent,"Interrupted motion: verify pose")
 S.outbound=nil S.returnLeg=nil
 if S.path then home() end
 if S.role=="CPU" then station() elseif S.role=="EVE" then
  assert(S.x==0 and S.y==0 and S.z==0,"Off station: verify pose")
  founder()
 else worker() end
end
local function main()
 local ok,err=pcall(run)
 if not ok then
  if tostring(err):find("Terminated") then error(err) end
  note(tostring(err)) put("gen.fault",{error=status,state=S})
  while true do sleep(60) end
 end
end
parallel.waitForAny(main,ui)
