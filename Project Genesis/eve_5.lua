-- Genesis / Fabric 1.21.1. One image for founder, workers and station.
local LIMIT=12
local BUILD=5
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
 trips=0,pop=1,history={},map={},runs={},deposits={},seq=0,stage=0,schema=5}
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
  S.awaitLaunch={path=p,index=ticket.index,parent=ticket.parent}
  save()
  put(p.."ack",{id=S.id,index=S.index})
 else
  assert(T and T.craft,"Need mining crafty turtle")
  S=init("EVE",0) save()
 end
end
S.schema=math.max(S.schema or 1,5)
S.deposits=S.deposits or {}
S.depositSeen=S.depositSeen or {}
S.minePlan=S.minePlan or {shallow=0,deep=0}
S.smelted=S.smelted or {}
S.build=BUILD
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
local function now()
 if os.epoch then return os.epoch("utc") end
 return math.floor((os.clock and os.clock() or 0)*1000)
end
local function waitLaunch()
 if not S.awaitLaunch then return end
 status="Awaiting launch receipt"
 while true do
  gate()
  local p=mount() or S.awaitLaunch.path
  local launch=p and get(p.."launch"..S.index)
  if launch and launch.id==S.id and launch.parent==S.parent then
   if fs.exists(p.."launch"..S.index) then fs.delete(p.."launch"..S.index) end
   S.awaitLaunch=nil note("Launch authorized") save() return
  end
  sleep(0.25)
 end
end
local function updateSelf()
 local p=mount()
 local version=p and get(p.."version")
 if type(version)~="number" or version<=BUILD then return false end
 local image=p and read(p.."image")
 if not image or image==read("startup.lua") then return false end
 write("startup.next",image)
 assert(read("startup.next")==image,"Update verification failed")
 if fs.exists("startup.lua") then fs.delete("startup.lua") end
 fs.move("startup.next","startup.lua")
 note("Updated; rebooting") save()
 os.reboot()
 return true
end
local function hasType(name,want)
 if peripheral.hasType then return peripheral.hasType(name,want) end
 local types={peripheral.getType(name)}
 for _,kind in ipairs(types) do if kind==want then return true end end
 return false
end
local function inventoryCell()
 local cell={}
 local localSide={top=true,bottom=true,left=true,right=true,front=true,back=true}
 for _,name in ipairs(peripheral.getNames()) do
  if hasType(name,"inventory") then
   local kind=peripheral.getType(name) or ""
   if tostring(kind):find("furnace") then
    -- Prefer the dedicated adjacent furnace over any furnace exported by a
    -- larger wired network. Remote furnaces remain visible, but are not
    -- allowed to steal the production slot from the CPU cell.
    if not cell.furnace or (localSide[name] and not localSide[cell.furnace]) then
     cell.furnace=name
    end
   elseif name=="top" then cell.main=name
   elseif localSide[name] and not cell.stage then cell.stage=name
   else
    cell.warehouses=cell.warehouses or {}
    cell.warehouses[#cell.warehouses+1]=name
   end
  end
 end
 if cell.main then
  cell.mainP=peripheral.wrap(cell.main)
  cell.stageP=cell.stage and peripheral.wrap(cell.stage)
  cell.furnaceP=cell.furnace and peripheral.wrap(cell.furnace)
 end
 cell.storage={}
 if cell.mainP then cell.storage[1]={name=cell.main,inventory=cell.mainP} end
 for _,name in ipairs(cell.warehouses or {}) do
  cell.storage[#cell.storage+1]={name=name,inventory=peripheral.wrap(name)}
 end
 cell.ready=not not (cell.mainP and cell.stageP)
 return cell
end
local function cleanName(name)
 return name and name:gsub("^minecraft:",""):gsub("^computercraft:","")
end
local function inventoryCounts(inv)
 local counts={}
 if not inv then return counts end
 for _,entry in pairs(inv.list()) do
  local name=cleanName(entry.name)
  counts[name]=(counts[name] or 0)+entry.count
 end
 return counts
end
local function cellCounts(cell)
 local counts={}
 for _,store in ipairs(cell.storage or {}) do
  for name,q in pairs(inventoryCounts(store.inventory)) do counts[name]=(counts[name] or 0)+q end
 end
 return counts
end
local function pushNamed(from,toName,item,quantity,toSlot)
 local moved=0
 for slot,entry in pairs(from.list()) do
  if cleanName(entry.name)==item and moved<quantity then
   moved=moved+from.pushItems(toName,slot,quantity-moved,toSlot)
  end
 end
 return moved
end
local function pushCell(cell,toName,item,quantity,toSlot)
 local moved=0
 for _,store in ipairs(cell.storage or {}) do
  moved=moved+pushNamed(store.inventory,toName,item,quantity-moved,toSlot)
  if moved>=quantity then break end
 end
 return moved
end
local function clearInventory(from,toName)
 local moved=0
 for slot in pairs(from.list()) do moved=moved+from.pushItems(toName,slot) end
 return moved
end
local function depositCell(from,cell)
 local moved=0
 for slot,entry in pairs(from.list()) do
  local left=entry.count
  for _,store in ipairs(cell.storage or {}) do
   local q=from.pushItems(store.name,slot,left)
   moved=moved+q left=left-q
   if left==0 then break end
  end
 end
 return moved
end
local function depositSlotCell(from,slot,cell)
 local moved=0
 local entry=from.list()[slot]
 local left=entry and entry.count or 0
 for _,store in ipairs(cell.storage or {}) do
  local q=from.pushItems(store.name,slot,left)
  moved=moved+q left=left-q
  if left==0 then break end
 end
 return moved
end
local function openWireless()
 if S.radioOpen then return true end
 for _,name in ipairs(peripheral.getNames()) do
  if hasType(name,"modem") then
   local modem=peripheral.wrap(name)
   if modem and modem.isWireless and modem.isWireless() then
    rednet.open(name) S.radioOpen=true return true
   end
  end
 end
 return false
end
local productionTargets={
 {"raw_iron",96},{"coal",64},{"redstone",64},{"diamond",32},{"raw_gold",32},
 {"raw_copper",32},{"sand",32},{"oak_log",48},{"sugar_cane",16}
}
local function chooseTarget(counts)
 local choice,score
 for _,target in ipairs(productionTargets) do
  local q=(counts[target[1]] or 0)/target[2]
  if not score or q<score then choice,score=target[1],q end
 end
 return choice,score or 0
end
local function chooseMiningTarget(counts)
 local choice,score
 for _,target in ipairs({{"raw_iron",96},{"coal",64},{"redstone",64},{"diamond",32},
  {"raw_gold",32},{"raw_copper",32}}) do
  local q=(counts[target[1]] or 0)/target[2]
  if not score or q<score then choice,score=target[1],q end
 end
 return choice
end
local function chooseRole(roster,pop,counts)
 local roles={}
 for _,unit in pairs(roster or {}) do roles[unit.role]=(roles[unit.role] or 0)+1 end
 if (roles.MINER or 0)<2 then return "MINER" end
 if (roles.BUILDER or 0)<1 then return "BUILDER" end
 if (roles.GUARD or 0)<1 then return "GUARD" end
 if (roles.CRAFTER or 0)<1 then return "CRAFTER" end
 if (roles.HUNTER or 0)<1 then return "HUNTER" end
 if (roles.RELAY or 0)<1 and counts and
  ((counts.ender_pearl or 0)>0 or (counts.ender_eye or 0)>0 or
   (counts.wireless_modem_normal or 0)>0 or (counts.wireless_modem_advanced or 0)>0) then
  return "RELAY"
 end
 if (roles.MANAGER or 0)<1 then return "MANAGER" end
 if (roles.GENERAL or 0)<1 then return "GENERAL" end
 if (roles.MINER or 0)<math.max(2,math.floor(pop/3)) then return "MINER" end
 if (roles.HUNTER or 0)<math.max(1,math.floor(pop/4)) then return "HUNTER" end
 return "MINER"
end
local function station()
 S.director=S.director or {lastRequest=0,completed=0}
 local cycle=0
 while true do
  gate()
  updateSelf()
  local p=mount()
  local survey=p and get(p.."survey")
  local cell=inventoryCell()
  local D=S.director
  if cell.ready and D.stageID then
   D.stageWait=(D.stageWait or 0)+1
   local done=get(p.."stage_done")
   local expired=D.stageWait>=240
   if done and done.id==D.stageID or expired then
    depositCell(cell.stageP,cell)
    local old=D.stageID
    D.stageID=nil D.stageWait=0
    if expired then
     local pending=get(p.."request")
     if pending and pending.id==old then fs.delete(p.."request") end
     local response=get(p.."response")
     if response and response.id==old then fs.delete(p.."response") end
     note("Reclaimed abandoned staging lease")
    elseif fs.exists(p.."stage_done") then fs.delete(p.."stage_done") end
    save()
   end
  elseif cell.ready then depositCell(cell.stageP,cell) end
  local request=p and get(p.."request")
  if request and D.receipt and request.id==D.receipt.id then
   put(p.."response",D.receipt)
  end
  if cell.ready and request and request.id and request.id~=D.lastRequest then
   if request.op=="stage" and not D.stageID then
    depositCell(cell.stageP,cell)
    local moved,missing={},{}
    for item,quantity in pairs(request.items or {}) do
     local q=pushCell(cell,cell.stage,item,quantity)
     moved[item]=q
     if q<quantity then missing[item]=quantity-q end
    end
    D.lastRequest=request.id D.stageID=request.id D.stageWait=0
    put(p.."response",{id=request.id,ok=next(missing)==nil,moved=moved,missing=missing})
    save()
   elseif request.op=="smelt" and cell.furnaceP and not D.smelt then
    -- A previous interrupted job may have left reclaimable input or output.
    -- Empty it before reserving a new batch, then verify the reservation
    -- against the live warehouse index before moving either ingredient.
    depositSlotCell(cell.furnaceP,1,cell)
    depositSlotCell(cell.furnaceP,2,cell)
    depositSlotCell(cell.furnaceP,3,cell)
    local available=cellCounts(cell)
    local missing={}
    if (available[request.raw] or 0)<request.quantity then
     missing[request.raw]=request.quantity-(available[request.raw] or 0)
    end
    if (available[request.fuel] or 0)<request.fuelQuantity then
     missing[request.fuel]=request.fuelQuantity-(available[request.fuel] or 0)
    end
    D.lastRequest=request.id
    if next(missing) then
     D.receipt={id=request.id,ok=false,missing=missing}
     save() put(p.."response",D.receipt)
    else
     local raw=pushCell(cell,cell.furnace,request.raw,request.quantity,1)
     local fuel=pushCell(cell,cell.furnace,request.fuel,request.fuelQuantity,2)
     if raw==request.quantity and fuel==request.fuelQuantity then
      D.receipt=nil
      D.smelt={id=request.id,output=request.output,quantity=request.quantity,done=0}
      save()
     else
      depositSlotCell(cell.furnaceP,1,cell)
      depositSlotCell(cell.furnaceP,2,cell)
      D.receipt={id=request.id,ok=false,missing={transfer=true}}
      save() put(p.."response",D.receipt)
     end
    end
   end
  end
  if cell.mainP and cell.furnaceP and D.smelt then
   local moved=depositSlotCell(cell.furnaceP,3,cell)
   D.smelt.done=D.smelt.done+moved
   if D.smelt.done>=D.smelt.quantity then
    D.receipt={id=D.smelt.id,ok=true,produced=D.smelt.done}
    D.completed=D.completed+1 D.smelt=nil save()
    put(p.."response",D.receipt)
   elseif moved>0 then save() end
  end
  local counts=cell.mainP and cellCounts(cell) or survey and survey.stock or {}
  local target,ratio=chooseTarget(counts)
  local miningTarget=chooseMiningTarget(counts)
  if survey then
   local best,score
   for k,v in pairs(survey.runs or {}) do
    local q=(v.yield+1)/(v.cost+40)+0.012/math.sqrt(v.n+1)
    if not score or q>score then best,score=k,q end
   end
   S.runs=survey.runs or {} S.trips=survey.trips or 0 S.pop=survey.pop or S.pop
   if S.last~=survey.serial then
    put(p.."plan",{shaft=best,serial=survey.serial})
    put("archive",survey) S.last=survey.serial save()
   end
   for id,unit in pairs(survey.roster or {}) do
    local heartbeat=get(p.."radio"..unit.id)
    if heartbeat then D.units=D.units or {} D.units[unit.id]=heartbeat end
    local job=unit.role=="MINER" and {kind="mine",resource=miningTarget}
     or unit.role=="MANAGER" and {kind="survey",resource=miningTarget}
     or unit.role=="BUILDER" and {kind="build",project="logistics"}
     or (unit.role=="GUARD" or unit.role=="HUNTER" or unit.role=="GENERAL") and {kind="hunt"}
     or {kind="support"}
    job.epoch=survey.serial
    put(p.."job"..unit.id,job)
   end
  end
  local directRadio=openWireless()
  local relay=p and get(p.."relay")
  local radio=directRadio or relay and relay.time and now()-relay.time<5000
  if directRadio then
   local sender,message=rednet.receive("genesis:unit",0)
   if sender and type(message)=="table" and message.id then
    D.units=D.units or {} message.seen=cycle D.units[message.id]=message
   end
  end
  local director={ready=true,logistics=cell.ready,furnace=not not cell.furnaceP,
   counts=counts,target=target,miningTarget=miningTarget,deficit=1-ratio,
   nextRole=chooseRole(survey and survey.roster,S.pop,counts),
   population=S.pop,completed=D.completed,stageID=D.stageID,radio=radio,
   units=D.units,epoch=S.seq}
  if p then put(p.."director",director) end
  if directRadio and cycle%10==0 then rednet.broadcast(director,"genesis:director") end
  status=(cell.ready and "DIRECTING " or "AWAITING LOGISTICS ")..tostring(target)
   ..(radio and " / RADIO" or "")
  cycle=cycle+1 sleep(0.5)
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
local resourceYield={
 coal_ore="coal",deepslate_coal_ore="coal",
 iron_ore="raw_iron",deepslate_iron_ore="raw_iron",
 gold_ore="raw_gold",deepslate_gold_ore="raw_gold",nether_gold_ore="gold_nugget",
 copper_ore="raw_copper",deepslate_copper_ore="raw_copper",
 redstone_ore="redstone",deepslate_redstone_ore="redstone",
 lapis_ore="lapis_lazuli",deepslate_lapis_ore="lapis_lazuli",
 diamond_ore="diamond",deepslate_diamond_ore="diamond",
 emerald_ore="emerald",deepslate_emerald_ore="emerald",
 nether_quartz_ore="quartz",ancient_debris="ancient_debris",
 oak_log="oak_log",sand="sand",sugar_cane="sugar_cane"
}
local valuable={
 coal=true,raw_iron=true,raw_gold=true,raw_copper=true,redstone=true,
 lapis_lazuli=true,diamond=true,emerald=true,quartz=true,ancient_debris=true,
 gold_nugget=true,iron_ingot=true,gold_ingot=true,copper_ingot=true
}
local fieldLimit={coal=48,raw_iron=48,raw_gold=32,raw_copper=32,redstone=64,
 lapis_lazuli=64,diamond=32,emerald=32,quartz=32,ancient_debris=16,gold_nugget=64}
local function blockPos(d)
 if d==4 then return S.x,S.y+1,S.z end
 if d==5 then return S.x,S.y-1,S.z end
 return S.x+vec[d+1][1],S.y,S.z+vec[d+1][2]
end
local function inspectDir(d)
 if d<4 then face(d) end
 local ok,b=(d==4 and T.inspectUp or d==5 and T.inspectDown or T.inspect)()
 return ok and b.name:gsub("^minecraft:","") or ""
end
local function rememberResource(block,d)
 local output=resourceYield[block]
 if not output or not S.path then return end
 local x,y,z=blockPos(d)
 local key=x..","..y..","..z
 if S.depositSeen[key] then return end
 local route={}
 for _,v in ipairs(S.path) do
  local last=route[#route]
  if last and last[1]==v then last[2]=last[2]+1 else route[#route+1]={v,1} end
 end
 S.deposits[output]=S.deposits[output] or {}
 local list=S.deposits[output]
 list[#list+1]={x=x,y=y,z=z,ax=S.x,ay=S.y,az=S.z,dir=d,block=block,route=route,distance=#S.path}
 S.depositSeen[key]=output
 while #list>12 do
  local old=table.remove(list,1)
  S.depositSeen[old.x..","..old.y..","..old.z]=nil
 end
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
   if S.veinOut then table.insert(S.vein.path,d) S.veinOut=nil
   elseif S.veinBack then table.remove(S.vein.path) S.veinBack=nil end
   save() return true end
  save()
  hit(v)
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
local function rewind(mark)
 while S.path and #S.path>mark do
  S.returnLeg=true go(rev[S.path[#S.path]])
 end
end
local function advance(d,adaptive)
 if out(d) then return true end
 if not adaptive then return false end
 local mark=#S.path
 local options={4,(d+3)%4,(d+1)%4}
 for _,side in ipairs(options) do
  if out(side) then
   if out(d) then
    local back=side==4 and 5 or rev[side]
    out(back)
    return true
   end
   rewind(mark)
  end
 end
 return false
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
local function recoverVein()
 if not S.vein then return end
 S.vein.path=S.vein.path or {}
 while #S.vein.path>0 do
  local d=rev[S.vein.path[#S.vein.path]]
  S.veinBack=true go(d)
 end
 S.vein=nil S.veinOut=nil S.veinBack=nil save()
end
local function mineVein(first,target)
 local originD=S.d
 S.vein={path={},target=target,mined=0} save()
 local visited={}
 local function scan(depth)
  if depth>48 or S.vein.mined>=48 then return end
  local here=S.x..","..S.y..","..S.z
  if visited[here] then return end
  visited[here]=true
  for _,d in ipairs({0,1,2,3,4,5}) do
   local block=inspectDir(d)
   if resourceYield[block]==target then
    local x,y,z=blockPos(d)
    local key=x..","..y..","..z
    if not visited[key] then
     S.veinOut=true
     if move(d,true) then
      S.vein.mined=S.vein.mined+1
      S.depositSeen[key]=nil
      scan(depth+1)
      S.veinBack=true go(rev[d])
     else S.veinOut=nil end
    end
   end
  end
 end
 if resourceYield[inspectDir(first)]==target then
  S.veinOut=true
  if move(first,true) then
   S.vein.mined=1 scan(1)
   S.veinBack=true go(rev[first])
  else S.veinOut=nil end
 end
 S.vein=nil S.veinOut=nil S.veinBack=nil face(originD) save()
end
local function empty()
 for i=1,16 do if T.getItemCount(i)==0 then return i end end
end
local stock={}
local function add(n,q) stock[n]=(stock[n] or 0)+q end
local function dump(up)
 local network=S.storageMode=="network"
 if network and up==nil then up=true end
 for i=1,16 do
  if T.getItemCount(i)>0 then
   local name,qty=item(i),T.getItemCount(i)
   T.select(i) assert((up and T.dropUp or T.dropDown)(),"Storage full")
   -- The CPU deposits staging-chest contents asynchronously. Account for the
   -- successful handoff immediately so a just-crafted batch is not planned a
   -- second time before the next director census.
   if network or not up then add(name,qty) end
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
 if S.storageMode=="network" then
  local p=mount()
  local director=p and get(p.."director")
  if director and director.logistics and director.counts then
   stock=director.counts
   return
  end
 end
 dump() restore() stock={}
 T.select(16)
 while T.suckDown() do
  local n=item(16) stock[n]=(stock[n] or 0)+T.getItemCount(16)
  assert(T.dropUp())
 end
 restore()
end
local function cpuRequest(op,payload,timeout)
 local p=assert(mount(),"CPU disk unavailable")
 local id=payload and payload.id
 if not id then
  S.requestSeq=(S.requestSeq or 0)+1 save()
  id=S.id*1000000+S.requestSeq
 end
 payload=payload or {} payload.id=id payload.op=op payload.sender=S.id
 if fs.exists(p.."response") then fs.delete(p.."response") end
 put(p.."request",payload)
 for i=1,(timeout or 600) do
  gate()
  local response=get(p.."response")
  if response and response.id==id then return response,p end
  sleep(0.1)
 end
 error("CPU request timeout: "..op)
end
local function networkGather(requests)
 local todo,used,totals,total={},{},{},0
 for _,r in ipairs(requests) do
  local n,q,i=r[1],r[2],r[3]
  assert(not used[i] and item(i)=="","Occupied target "..i)
  used[i]=true totals[n]=(totals[n] or 0)+q total=total+q
  todo[n]=todo[n] or {} todo[n][#todo[n]+1]={slot=i,left=q}
 end
 local response,p=cpuRequest("stage",{items=totals})
 if not response.ok then
  put(p.."stage_done",{id=response.id})
  local name=next(response.missing or {})
  error("Network stock changed: "..tostring(name))
 end
 local free={}
 for i=1,16 do if not used[i] and item(i)=="" then free[#free+1]=i end end
 local slot=assert(table.remove(free),"No network transfer slot")
 while total>0 do
  T.select(slot)
  assert(T.suckUp(),"Staging chest emptied early")
  local n=item(slot)
  local queue=assert(todo[n],"Unexpected staged item "..n)
  while #queue>0 and T.getItemCount(slot)>0 do
   local r=queue[#queue]
   local k=math.min(r.left,T.getItemCount(slot))
   assert(T.transferTo(r.slot,k))
   add(n,-k) total=total-k r.left=r.left-k
   if r.left==0 then table.remove(queue) end
  end
  assert(T.getItemCount(slot)==0,"Staged excess for "..n)
 end
 put(p.."stage_done",{id=response.id})
 return true
end
-- Each request is {item, quantity, destination}. Reserve grid slots,
-- park skipped stacks locally and use the upper chest only on overflow.
local function gather(requests)
 if S.storageMode=="network" then return networkGather(requests) end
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
recipe("wired_modem","ssssrssss",{s="stone",r="redstone"})
recipe("wired_modem_full","m",{m="wired_modem"})
recipe("cable"," s srs s ",{s="stone",r="redstone"},6)
recipe("wireless_modem_normal","ssssessss",{s="stone",e="ender_pearl"})
recipe("wireless_modem_advanced","ggggegggg",{g="gold_ingot",e="ender_eye"})
recipe("observer","cccrrqccc",{c="cobblestone",r="redstone",q="quartz"})
recipe("plethora:module_sensor","efeioiiii",{e="ender_eye",f="rotten_flesh",i="iron_ingot",o="observer"})
local smelt={stone="cobblestone",glass="sand",iron_ingot="raw_iron",
 gold_ingot="raw_gold",copper_ingot="raw_copper",charcoal="oak_log"}
local smeltBatch={stone=16,glass=8,iron_ingot=16,gold_ingot=16,copper_ingot=16,charcoal=8}
local furnaceValue={coal=8,charcoal=8,oak_planks=1.5}
local function furnaceFuel(q,product)
 for _,f in ipairs({"coal","charcoal"}) do
  local k=math.ceil(q/furnaceValue[f])
  if (stock[f] or 0)>=k then return f,k end
 end
 local f=product~="charcoal" and "charcoal" or "oak_planks"
 return f,math.ceil(q/furnaceValue[f])
end
local function forge(n,q,f,fq)
 local raw=smelt[n]
 if S.storageMode=="network" then
  S.requestSeq=(S.requestSeq or 0)+1
  local id=S.id*1000000+S.requestSeq
  S.transaction={kind="smelt",id=id,raw=raw,quantity=q,fuel=f,fuelQuantity=fq,output=n}
  save()
  local response=cpuRequest("smelt",{id=id,raw=raw,quantity=q,fuel=f,fuelQuantity=fq,output=n},q*120+600)
  if not response.ok then
   S.transaction=nil note("CPU rejected smelting reservation") save()
   sleep(0.6) census()
   return false
  end
  add(raw,-q) add(f,-fq) add(n,response.produced or q)
  S.transaction=nil S.smelted[n]=(S.smelted[n] or 0)+q save()
  return true
 end
 S.transaction="Inspect furnace" save()
 gather({{raw,q,1},{f,fq,2}})
 face(1) T.select(2) assert(T.drop())
 go(0) go(4) go(1) go(2)
 T.select(1) assert(T.dropDown())
 go(0) go(5) go(5) go(2)
 status="Smelting "..n
 for i=1,q*12+60 do
  gate() T.select(1) T.suckUp()
  if count(n)>=q then break end
  sleep(1)
 end
 assert(count(n)>=q,"Furnace timeout")
 go(0) go(4) go(3) go(2)
 dump() S.transaction=nil save()
 S.smelted[n]=(S.smelted[n] or 0)+q save()
end
local function recoverNetworkTransaction()
 local tr=S.transaction
 if type(tr)~="table" or tr.kind~="smelt" then return end
 assert(S.storageMode=="network","Network transaction without logistics")
 local p=assert(mount(),"CPU disk unavailable")
 local request=get(p.."request")
 if not request or request.id~=tr.id then
  local copy={}
  for k,v in pairs(tr) do copy[k]=v end
  copy.op="smelt" copy.sender=S.id
  put(p.."request",copy)
 end
 for i=1,tr.quantity*120+600 do
  local response=get(p.."response")
  if response and response.id==tr.id then
   if response.ok then
    S.smelted[tr.output]=(S.smelted[tr.output] or 0)+tr.quantity
    note("Recovered "..tr.output.." batch")
   else note("Released rejected smelting reservation") end
   S.transaction=nil save() return
  end
  sleep(0.1)
 end
 error("Recovered smelting request timed out")
end
local function need(n,q)
 while (stock[n] or 0)<q do
  gate()
  if smelt[n] then
   local k=math.min(64,math.max(q-(stock[n] or 0),smeltBatch[n] or 8))
   local f,fq=furnaceFuel(k,n)
   local miss=need(f,fq) or need(smelt[n],k)
   if miss then return miss end
   f,fq=furnaceFuel(k,n)
   forge(n,k,f,fq)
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
local keep={oak_planks=40,oak_log=32,oak_sapling=8,coal=48,cobblestone=40,raw_iron=64,
 raw_gold=32,raw_copper=32,redstone=64,lapis_lazuli=64,diamond=48,emerald=32,
 sand=32,sugar_cane=16,ender_pearl=16,quartz=32,rotten_flesh=8,ender_eye=8}
local function trim()
 for i=1,16 do
  local n=item(i)
  if n~="" and not valuable[n] then
   local q=math.max(0,T.getItemCount(i)+ (stock[n] or 0)-(keep[n] or 0))
   if q>0 then T.select(i) T.drop(math.min(q,T.getItemCount(i))) end
  end
 end
end
local function sample(want)
 local a={}
 for _,d in ipairs({0,1,2,3,4,5}) do
  local n=inspectDir(d)
  if d<4 then a[d+1]=n end
  local output=resourceYield[n]
  if output then
   local collect=output==want
   if not collect and S.role~="EVE" and valuable[output] then
    collect=count(output)<(fieldLimit[output] or 32)
   end
   if collect then
    if n:match("_ore$") or n=="ancient_debris" then
     mineVein(d,output)
    else
     local v=d==4 and 1 or d==5 and -1 or 0
     if d<4 then face(d) end
     dig(v)
     if output=="oak_log" and pick("oak_sapling") then
      if d==4 then T.placeUp() elseif d==5 then T.placeDown() else T.place() end
     end
    end
   else rememberResource(n,d) end
  end
 end
 S.map[S.steps%24+1]={S.x,S.y,S.z,a}
end
local function useWaypoint(want)
 local list=S.deposits[want]
 if not list or #list==0 then return false end
 local best=1
 for i=2,#list do if list[i].distance<list[best].distance then best=i end end
 local w=table.remove(list,best)
 S.depositSeen[w.x..","..w.y..","..w.z]=nil
 S.goal="Recover known "..want
 note("Waypoint "..w.x..","..w.y..","..w.z)
 for _,run in ipairs(w.route) do
  for i=1,run[2] do
   if not advance(run[1],true) then home() return false end
  end
 end
 local block=inspectDir(w.dir)
 if resourceYield[block]==want then
  if block:match("_ore$") or block=="ancient_debris" then mineVein(w.dir,want)
  else
   local v=w.dir==4 and 1 or w.dir==5 and -1 or 0
   if w.dir<4 then face(w.dir) end
   dig(v)
  end
 end
 face(2) trim() home()
 face(2) trim() dump() save()
 return true
end
local function expedition(want)
 if want=="oak_log" and (stock.oak_sapling or 0)>0 then take("oak_sapling",1,1) end
 local surface=want=="oak_log" or want=="sand" or want=="sugar_cane"
 local tier=(want=="redstone" or want=="diamond") and "deep"
  or (want=="raw_gold" or want=="lapis_lazuli") and "mid" or "shallow"
 S.trips=S.trips+1
 S.goal="Find "..want
 note("Scout trip "..S.trips)
 local start=S.steps
 S.path={}
 if useWaypoint(want) then return end
 local lane=(S.trips%2==0 and 1 or 3)
 face(3)
 local plan=mount() and get(mount().."plan")
 if plan and S.trips%4~=0 and not surface then lane=tonumber(plan.shaft) or lane end
 local key=tostring(lane)
 if surface then S.sweep=(S.sweep or 0)+1
 else
  S.mine=(S.mine or 0)+1
  S.minePlan[tier]=(S.minePlan[tier] or 0)+1
 end
 local function walk(d,k,scan,adaptive)
  for i=1,k do
   if not advance(d,adaptive) then return false end
   if scan then sample(want) end
   if not empty() or count(want)>=(keep[want] or 24) then return false end
   if i%6==0 then if d<4 then face(d) else face(0) end trim() end
  end
  return true
 end
 if surface then
  local t=S.sweep-1
  local dir=t%4
  -- Use south exit, then skirt the workshop.
  if walk(2,3) then
   local side=dir%2==0 and 1 or 3
   if walk(side,3+3*(math.floor(t/4)%12),true,true) then
    local offset=math.floor(t/48)%5
    if offset>0 then walk(offset%2==1 and 5 or 4,math.ceil(offset/2),true,true) end
    walk(dir<2 and 0 or 2,36,true,true)
   end
  end
 else
  if walk(2,4) and walk(lane,4) then
   local index=S.minePlan[tier]
   local depth=tier=="deep" and 119 or tier=="mid" and 72
    or want=="cobblestone" and 7 or 48
   if index>10 and index%4==0 then walk(lane,3*(math.floor(index/4)%8),false) end
   local ok=true
   for i=1,depth do
    if not out(5) then ok=false break end
    sample(want)
    if i%5==0 then face(0) trim() end
    if count(want)>=12 then ok=false break end
   end
   if ok or #S.path>12 then
    local branch=math.floor((index-1)/2)
    local offset=3*(branch%20+1)
    local length=48+24*math.floor(branch/20)
    if walk(2,offset,true) then walk(lane,length,true) end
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
local function publishImage(p)
 local version=get(p.."version")
 if type(version)=="number" and version>BUILD then return end
 local image=assert(read("startup.lua"))
 if read(p.."image")~=image then
  write(p.."image.next",image)
  assert(read(p.."image.next")==image,"Disk update verification failed")
  if fs.exists(p.."image") then fs.delete(p.."image") end
  fs.move(p.."image.next",p.."image")
 end
 if version~=BUILD then put(p.."version",BUILD) end
end
local function broadcast()
 face(3)
 local p=mount()
 if p then
  publishImage(p)
  put(p.."survey",{serial=S.seq,trips=S.trips,pop=S.pop,runs=S.runs,map=S.map,
   stock=stock,roster=S.roster,deposits=S.deposits,build=BUILD})
 end
end
local function waiting()
 face(3)
 local p=mount()
 if not p then return end
 for i=1,S.pop-1 do
  local unit=S.roster and S.roster[i]
  if unit then
   local msg=get(p.."unit"..unit.id)
   if msg and (msg.fuel<180 or type(msg.request)=="table" and next(msg.request)) then
    return unit.id,msg
   end
  end
 end
end
local function supplyPlan(msg)
 local plan={}
 if msg.fuel<180 then
  local f=(stock.coal or 0)>=6 and "coal" or "charcoal"
  plan[#plan+1]={f,6}
 end
 for n,q in pairs(msg.request or {}) do
  plan[#plan+1]={n,math.max(1,math.min(64,q))}
 end
 return plan
end
local function service(id,plan)
 local requests={}
 for i,r in ipairs(plan) do requests[i]={r[1],r[2],i} end
 gather(requests)
 go(0) face(3)
 local u=peripheral.wrap("front")
 if u and u.getID and u.getID()==id then
  for i=1,#plan do T.select(i) assert(T.drop(),"Unit supply transfer") end
  sleep(2)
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
 put(p.."version",BUILD)
 local loader=[[local p=fs.getDir(shell.getRunningProgram())
if fs.exists("gen.a") or fs.exists("gen.b") then shell.run("/startup.lua")
else shell.run("/"..fs.combine(p,"image")) end]]
 if read(p.."startup.lua")~=loader then write(p.."startup.lua",loader) end
 if fs.exists(p.."ack") then fs.delete(p.."ack") end
 if fs.exists(p.."launch"..ticket.index) then fs.delete(p.."launch"..ticket.index) end
 put(p.."ticket",ticket)
 local check=get(p.."ticket")
 assert(check and check.index==ticket.index and check.parent==S.id and check.role==ticket.role,"Ticket verification failed")
end
local function finishBoot(child,role,id,retry)
 local cid=child.getID()
 if retry and child.isOn() then child.reboot() else child.turnOn() end
 if role=="CPU" then go(1) go(5) end
 go(2) face(3)
 local p=diskReady()
 local ack
 for i=1,120 do
  ack=get(p.."ack")
  if ack and ack.index==id and ack.id==cid then break end
  sleep(0.25)
 end
 assert(ack and ack.index==id and ack.id==cid,"Missing or wrong receipt")
 put(p.."launch"..id,{id=cid,parent=S.id})
 local label=("%s-%06d"):format(role,cid)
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
local function repairCommission()
 if S.role~="EVE" or S.stage~=3 or S.transaction~="Check child at dock"
  or S.pending or S.intent or S.path or S.y~=0 then return end
 if S.x==0 and S.z==-1 then go(2) end
 if S.x~=0 or S.z~=0 then return end
 face(3)
 local p=diskReady()
 local ticket,ack=get(p.."ticket"),get(p.."ack")
 assert(ticket and ticket.parent==S.id,"Missing child assignment")
 assert(ack and ack.index==ticket.index and ack.id,"Child did not leave a receipt")
 put(p.."launch"..ticket.index,{id=ack.id,parent=S.id})
 S.pop=math.max(S.pop,ticket.index+1)
 S.roster=S.roster or {}
 S.roster[ticket.index]={id=ack.id,role=ticket.role}
 S.transaction=nil S.repairID=nil
 note("Adopted "..ticket.role.."-"..("%06d"):format(ack.id)) save()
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
 put(p.."version",BUILD)
 write(p.."startup.lua",[[local p=fs.getDir(shell.getRunningProgram())
if fs.exists("gen.a") or fs.exists("gen.b") then shell.run("/startup.lua")
else shell.run(fs.combine(p,"image")) end]])
 go(0) go(3) assert(dig(-1)) place("chest",-1)
 go(1) go(2) dump()
 S.stage=3 S.transaction=nil save()
end
local function logisticsHome()
 assert(not S.pending and not S.intent,"Interrupted logistics motion: verify pose")
 while S.x~=0 or S.y~=0 or S.z~=0 do
  if S.x==-1 and S.y==2 and S.z==-1 then go(5)
  elseif S.x==-2 and S.y==1 and S.z==-1 then go(1)
  elseif S.x==-1 and S.y==1 and S.z==-1 then go(1)
  elseif S.x==0 and S.y==1 and S.z==-1 then go(5)
  elseif S.x==0 and S.y==0 and S.z==-1 then go(2)
  else error(("Logistics recovery at unexpected XYZ %d %d %d"):format(S.x,S.y,S.z)) end
 end
end
local function logisticsWarehouse()
 assert(S.x==0 and S.y==0 and S.z==0,"Logistics route must start home")
 go(0) go(4) go(3) go(4) face(2)
end
local function migrateWarehouse()
 note("Migrating warehouse")
 while true do
  local moved=false
  for i=1,16 do if T.getItemCount(i)>0 then moved=true break end end
  for i=1,16 do
   T.select(i)
   if T.getItemCount(i)==0 and T.suckDown() then moved=true end
  end
  if not moved then break end
  logisticsWarehouse()
  for i=1,16 do
   if T.getItemCount(i)>0 then T.select(i) assert(T.drop(),"Main warehouse full") end
  end
  logisticsHome()
 end
end
local function continueLogistics()
 logisticsHome()
 S.transaction={kind="logistics",phase="structure"} save()
 logisticsWarehouse()
 local block=peek(0)
 if block=="" then place("chest",0)
 else assert(block=="chest" or block=="trapped_chest","Warehouse position contains "..block) end
 go(5) go(3) face(2)
 block=peek(0)
 if block=="" then place("furnace",0)
 else assert(block=="furnace" or block=="blast_furnace","Furnace position contains "..block) end
 logisticsHome()
 S.transaction.phase="migration" save()
 migrateWarehouse()
 S.logistics=true S.storageMode="network" S.transaction.phase="await_cpu" save()
 local p=mount()
 for i=1,600 do
  local director=p and get(p.."director")
  if director and director.logistics then
   S.transaction=nil census() note("CPU logistics online") save() return
  end
  sleep(0.1)
 end
 error("CPU did not discover logistics cell")
end
local function repairLogistics()
 if S.transaction=="Inspect logistics cell" then
  S.transaction={kind="logistics",phase="legacy"} save()
 end
 if type(S.transaction)=="table" and S.transaction.kind=="logistics" then
  continueLogistics()
 end
end
local function buildLogistics()
 if S.logistics then return end
 local miss=need("chest",1) or need("furnace",1)
 if miss then return miss end
 gather({{"chest",1,1},{"furnace",1,2}})
 S.transaction={kind="logistics",phase="materials"} save()
 continueLogistics()
end
local roles={"CPU","MINER","BUILDER","GUARD","HUNTER","MANAGER","GENERAL","CRAFTER","HUNTER","BUILDER","GUARD"}
local function founder()
 if S.stage==0 then bootstrap() end
 census()
 while true do
  gate()
  dump()
  local waitingID,waitingMsg
  if S.stage>=3 then collect() broadcast() waitingID,waitingMsg=waiting() end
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
  elseif S.stage>=3 and not S.logistics and S.pop>=2 then
   miss=buildLogistics()
  elseif waitingID then
   local plan=supplyPlan(waitingMsg)
   for _,r in ipairs(plan) do miss=miss or need(r[1],r[2]) end
   if not miss then service(waitingID,plan) end
  elseif S.pop<LIMIT then
   local p=mount()
   local director=p and get(p.."director")
   local role=director and director.nextRole or roles[S.pop] or "MINER"
   S.goal="Build "..role
   local kit={}
   local f=(stock.coal or 0)>=8 and "coal" or "charcoal"
   if role=="CPU" then miss=need("computer_normal",1)
   else
    if role=="CRAFTER" then kit={"diamond_pickaxe","crafting_table"}
    elseif role=="BUILDER" then kit={"diamond_pickaxe","cobblestone"}
    elseif role=="RELAY" then
     local modem=(stock.wireless_modem_advanced or 0)>0 and "wireless_modem_advanced"
      or (stock.wireless_modem_normal or 0)>0 and "wireless_modem_normal"
      or (stock.ender_eye or 0)>0 and "wireless_modem_advanced" or "wireless_modem_normal"
     kit={"diamond_pickaxe",modem}
    elseif role=="GUARD" or role=="HUNTER" or role=="GENERAL" then
     kit={"diamond_sword","diamond_pickaxe"}
     if (stock.ender_eye or 0)>=2 and (stock.quartz or 0)>0 and (stock.rotten_flesh or 0)>0 then
      kit[2]="plethora:module_sensor"
     end
    else kit={"diamond_pickaxe"} end
    local upgrades=0
    for _,n in ipairs(kit) do if n~="cobblestone" then upgrades=upgrades+1 end end
    if role~="RELAY" and upgrades<2 and (stock.ender_eye or 0)>0 then
     kit[#kit+1]="wireless_modem_advanced"
    elseif role~="RELAY" and upgrades<2 and (stock.ender_pearl or 0)>0 then
     kit[#kit+1]="wireless_modem_normal"
    end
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
  hit(0) T.suck() face((S.d+1)%4)
 end
 hit(1) T.suckUp() hit(-1) T.suckDown()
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
local function radioHeartbeat(job)
 if not openWireless() then return job end
 rednet.broadcast({type="heartbeat",id=S.id,role=S.role,x=S.x,y=S.y,z=S.z,
  fuel=fuel(),trip=S.trips,job=job},"genesis:unit")
 local _,message=rednet.receive("genesis:director",0.1)
 if type(message)=="table" and S.role=="MINER" and message.miningTarget then
  if not job or not job.epoch or (message.epoch or 0)>=job.epoch then
   return {kind="mine",resource=message.miningTarget,epoch=message.epoch,wireless=true}
  end
 end
 return job
end
local function relay()
 local route={3,2,2,1}
 S.relayStep=S.relayStep or 0
 for i=S.relayStep+1,#route do
  go(route[i]) S.relayStep=i save()
 end
 face(0) S.stage=2 S.goal="Wireless command relay" save()
 while true do
  gate() updateSelf()
  local p=assert(mount(),"Relay lost command disk")
  assert(openWireless(),"Relay modem unavailable")
  put(p.."relay",{id=S.id,role=S.role,time=now(),build=BUILD})
  local director=get(p.."director") or {ready=false,epoch=S.seq}
  rednet.broadcast(director,"genesis:director")
  local _,message=rednet.receive("genesis:unit",0.25)
  if type(message)=="table" and message.id then
   message.seen=now() put(p.."radio"..message.id,message)
  end
  status="RELAY / "..tostring(director.miningTarget or director.target or "standby")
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
 if S.role=="RELAY" then relay() return end
 local fighter=S.role=="GUARD" or S.role=="HUNTER" or S.role=="GENERAL"
 while true do
  S.path={} S.trips=S.trips+1
  face(0)
  local p=mount()
  local order=p and get(p.."orders")
  local job=p and get(p.."job"..S.id)
  S.job=radioHeartbeat(job or S.job)
  local lane=order and order.lane or (S.index+S.trips)%2
  if p and (S.role=="MANAGER" or S.role=="GENERAL") then
   local a=get(p.."survey") or {}
   put(p.."orders",{lane=(S.trips+(a.pop or 0))%2,issuer=S.id})
  end
  local wanted=S.job and S.job.resource
  S.goal=fighter and "Territory patrol" or S.role=="BUILDER" and "Extend road grid"
   or wanted and ("Extract "..wanted) or "Extract ore"
  note("Sortie "..S.trips)
  local handled=false
  if S.role=="MINER" then
   local known,best
   for n,list in pairs(S.deposits) do
    if valuable[n] and #list>0 and (not wanted or n==wanted) then
     local distance=list[1].distance or 999999
     if not best or distance<best then known,best=n,distance end
    end
   end
   if known then handled=useWaypoint(known) end
  end
  if not handled and out(0) and out(0) then
   if S.role=="CRAFTER" then
    local gatherDirs={3,1,0}
    local gatherDir=gatherDirs[(S.trips-1)%#gatherDirs+1]
    local completed=math.floor((S.trips-1)/#gatherDirs)*24
    for i=1,completed do if not out(gatherDir) then break end end
    for i=1,32 do
     if not out(gatherDir) then break end
     sample("oak_log")
    end
    face(0)
    for i=1,16 do
     if item(i)~="" and item(i)~="oak_log" then T.select(i) T.drop() end
    end
    local logs=count("oak_log")
    if logs>0 and logs<=64 then
     for i=1,16 do
      if item(i)=="oak_log" and i~=1 then
       T.select(i) assert(T.transferTo(1))
      end
     end
     T.select(16) assert(T.craft(logs),"Lumber batch")
    end
   else
   if S.role=="BUILDER" then
    local roadDirs={3,1,0}
    local road=roadDirs[(S.trips-1)%#roadDirs+1]
    local completed=math.floor((S.trips-1)/#roadDirs)*16
    for i=1,completed do if not out(road) then break end end
    for i=1,16 do
     if not out(road) then break end
     if pick("cobblestone") then
      local below=peek(-1)
      if (below=="" or below=="water" or dig(-1)) and pick("cobblestone") then T.placeDown() end
     end
    end
   elseif fighter then
    for i=1,(S.role=="GUARD" and 8 or 26) do
     local d=hunt() or (i%4==0 and (lane==0 and 3 or 1) or 0)
     if d==2 and S.z>=-2 then d=0 end
     if not out(d) then break end
    end
   else
    local tiers={"shallow","mid","deep"}
    local tier=(wanted=="diamond" or wanted=="redstone") and "deep"
     or (wanted=="raw_gold" or wanted=="lapis_lazuli") and "mid"
     or wanted and "shallow" or tiers[(S.trips-1)%#tiers+1]
    S.minePlan[tier]=(S.minePlan[tier] or 0)+1
    local index=S.minePlan[tier]
    local depth=tier=="deep" and 119 or tier=="mid" and 72 or 48
    local function tunnel(dir,length)
     for i=1,length do
      if not out(dir) then return false end
      sample(wanted)
      if not empty() then return false end
      if i%8==0 then
       if dir<4 then face(dir) else face(0) end
       trim()
       S.job=radioHeartbeat(S.job)
       wanted=S.job and S.job.resource or wanted
      end
     end
     return true
    end
    for i=1,4+S.index do if not out(0) then break end end
    if tunnel(5,depth) then
     local branch=math.floor((index-1)/2)
     local offset=3*(branch%20+1)
     local length=48+24*math.floor(branch/20)
     if tunnel(0,offset) then tunnel(lane==0 and 3 or 1,length) end
    end
   end
  end
  end
  if S.path then home() end
  if S.role~="CRAFTER" or fuel()<180 then burn(700) end
  face(0) trim()
  local keptStone=0
  for i=1,16 do
   local n=item(i)
   if n~="" then
    T.select(i)
    if S.role=="BUILDER" and n=="cobblestone" then
     local keep=math.min(T.getItemCount(i),math.max(0,32-keptStone))
     local excess=T.getItemCount(i)-keep
     if excess>0 then T.dropDown(excess) end
     keptStone=keptStone+keep
    else T.dropDown() end
   end
  end
  p=mount()
  local request
  if S.role=="BUILDER" and count("cobblestone")<16 then
   request={cobblestone=32-count("cobblestone")}
  end
  if p then put(p.."unit"..S.id,{id=S.id,role=S.role,hits=S.attacks,blocks=S.blocks,
   trips=S.trips,fuel=fuel(),job=S.job,deposits=S.deposits,request=request,build=BUILD}) end
  updateSelf()
  if fuel()<180 or request then
   status=request and "Awaiting construction supply" or "Low fuel at launch pad"
   while fuel()<180 or S.role=="BUILDER" and count("cobblestone")<16 do
    sleep(2) burn(700)
   end
   if p then put(p.."unit"..S.id,{id=S.id,role=S.role,fuel=fuel(),trips=S.trips,
    job=S.job,deposits=S.deposits,build=BUILD}) end
  end
  sleep(1)
 end
end
local function run()
 assert(not S.building,"Incomplete bootstrap")
 repairCPU()
 repairCommission()
 recoverNetworkTransaction()
 repairLogistics()
 assert(not S.transaction,S.transaction)
 recover()
 assert(not S.pending and not S.intent,"Interrupted motion: verify pose")
 S.outbound=nil S.returnLeg=nil
 recoverVein()
 if S.path then home() end
 waitLaunch()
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
