local C=require('earthFreight/policyConfig')
local L=require('earthFreight/policyLedger')
local R=require('earthFreight/rigSurvey')
local licence=require('earthFreight/licence')
local modswap=require('earthFreight/modswap')
local A=require('earthFreight/repairAssessment')
local components=require('earthFreight/componentCost')
local M={}
local function fresh() return {samples={},breaks={}} end
local function notify(c,line)
  c.survey.message=line
  c:toast('info','Insurance',line,4)
  c.survey.untilAt=c.clock+4
end
local function save(c)
  c:saveNowOrSoon('insurance')
end
local function hint(c,s,key,text)
  s.hints=s.hints or {}
  if s.hints[key] then return end
  s.hints[key]=true
  c:toast('info','Insurance',text,7)
  c:autoSaveSoon('insurance hint')
end
local function unavailable(c,line)
  local r=c.survey
  if not r.notice or c.clock-r.notice>=3 then
    r.notice=c.clock
    notify(c,line)
  end
  return false
end
local function driving(c)
  if R.trial(c) then return c:policyActive() and not c.onFoot end
  return c:policyActive() and c.state=='READY' and c.arrived and c.vehicleProvided and c.ownedParts
    and not (c.onFoot or c.trial or c.hire or c:ownAircraft() or c.error)
end
local function vehicleServices()
  return type(getObjectByID)=='function' and type(getPlayerVehicle)=='function'
end
local function check(c,units)
  if not vehicleServices() then return 'Waiting for vehicle services.' end
  if c.trial and c.trial.run and (c.trial.run.state=='staged' or c.trial.run.state=='running') then return 'Finish the timed run first.' end
  if c.survey.carHeld then return 'Earth is holding the vehicle.' end
  if c.foreignTrailer then return 'Register the attached trailer before repair.' end
  if not driving(c) then return 'Return to your own vehicle.' end
  -- watchTrain cannot start until the lead is hitched. Only the truck
  -- participates in a repair while the entire tail is still queued.
  local out=c.trailerOut
  local waiting=#units==1 and out and out.id and not out.hitched and c.trailer and c.trailer.assetId
    and not c.trailer.stored and not (c.train and #c.train>0)
  if c.rigOperation or c.stranded or c.booking or c.pendingParts or c.pendingCar or c.pendingTrailer or c.pendingTrailerParts
    or c.insideDepotRigHold or c.trailerReturning or (c.trainComing and #c.trainComing>0 and not waiting) then
    return 'Finish the move, assembly or Garage bill first.'
  end
  local v=getPlayerVehicle(0)
  if not v or v:getID()~=units[1].id then return 'Return to the insured truck.' end
  local speed=R.motion(units)
  if not speed then return 'Waiting for every registered unit.' end
  local r=c.survey
  if speed>C.speed or not r.still or c.clock-r.still<C.dwell or R.signature(units)~=r.signature then
    if speed>C.speed then return 'Stop your vehicle before resetting.' end
    return string.format('Stopping · %.1f s',math.max(0,C.dwell-(r.still and c.clock-r.still or 0)))
  end
  for _,u in ipairs(units) do
    local a=r.samples[u.id]
    if not a or a.key~=u.key or a.object~=getObjectByID(u.id) or a.at<r.still or c.clock-a.at>C.stale then return 'Reading components…' end
    if u.hitched==false and not r.breaks[u.id] then return 'Rehitch or store loose units before repair.' end
  end
end
local Q=require('earthFreight/repairRequest')
local function estimate(c,s,units)
  local p=c.profile.progression
  local held=(p.licence or {}).class or 'L'
  local q=Q.summary(s,units,p.balance,licence.index(held),c:atHome())
  q.licence=held
  if not q.units and not q.reason then q.reason='No outstanding damage. Use roadside recovery to move a stuck vehicle.' end
  return q
end
-- Physical work is measured against the authorised assets, even when
-- trailerRespawn registers a rear fifth wheel in the reverse direction.
local function repairUnits(c,tx)
  local list={}
  if not c.ownedParts and not R.trial(c) then return list end
  for _,u in ipairs(R.units(c,true)) do
    local before=tx.before[u.key]
    if before and u.id and before.model==u.model then list[#list+1]=u end
  end
  return list
end

local function watchFuel(c,proof)
  if not c.ownedParts or c.trial or not getObjectByID then return end
  local r=c.survey
  for _,key in ipairs(proof.q.units) do
    if key==R.key(c) and not (proof.remaining and proof.remaining[key]) then
      local id=c.ownedParts.id
      r.fuelCheck={key=key,id=id,object=getObjectByID(id),at=c.clock}
    end
  end
end

local function verify(c,s,units,interrupt)
  local r=c.survey
  local tx=r.pending
  local age=c.clock-tx.at
  local expired=interrupt or age>=C.timeout
  local linked=true
  if tx.rig and tx.reset and age>=C.verify then
    linked=require('earthFreight/rigOperation').repaired(c,tx.rig)
  end
  for _,u in ipairs(units) do
    local before=tx.before[u.key]
    local v=getObjectByID and getObjectByID(u.id)
    local sample=r.samples[u.id]
    local fresh=sample and sample.key==u.key and sample.at>tx.at and sample.object==v and c.clock-sample.at<=C.stale
    if v and v:getJBeamFilename()==before.model and (before.id==u.id or not getObjectByID(before.id)) then
      local physical=c.garage:inspect(u.id)
      local clean=physical and physical.id==u.id and physical.damage<require('earthFreight/pricing').REPAIR_MIN_DAMAGE
      if before.components then
        local outstanding=fresh and components.damaged(sample.parts)
        if outstanding and not sample.parts.fallback and (tx.reset or tx.restored) and physical and physical.id==u.id then
          if not next(outstanding) and not sample.status.failure then
            tx.success[u.key]=true
          elseif not tx.q.retry and tx.reset and tx.success[u.key]~=true then
            tx.success[u.key]=outstanding
          end
          if u.out and before.id~=u.id then u.out.rigObject=v end
        end
      else
        -- An authorised reset can remove damage before the next one-second
        -- probe. Record the drop before a subsequent hitch impact. A known
        -- mechanical fault still requires a fresh clear component reading.
        local dropped=clean and before.raw>=require('earthFreight/pricing').REPAIR_MIN_DAMAGE
        local cleared=fresh and not sample.status.failure
        if clean and (tx.restored or tx.reset and (cleared or dropped and not before.fault and not fresh)
            or dropped and cleared and age>=C.verify) then
          tx.success[u.key]=true
          if u.out and before.id~=u.id then u.out.rigObject=v end
        end
      end
    end
  end
  local proof=Q.prove(c,tx)
  local all=proof and not proof.remaining and #proof.q.components==#tx.q.components
  if not expired and (not all or not tx.restored and age<C.verify) then return end
  r.pending,r.quote,r.still=nil,nil,nil
  Q.cancel(c)
  local resume=r.resumeParts
  r.resumeParts=nil
  if not proof then
    notify(c,'Repair unconfirmed. Invoice retained. No new charge.')
    return
  end
  r.waiting,r.samples,r.polled={}, {},nil
  if not Q.complete(c,units,proof) then
    r.retryProof=c.clock+3
    notify(c,'Settlement save failed. Verified work queued for retry.')
    return
  end
  local message=(all and 'Repair verified #' or 'Partial repair #')..tx.q.id
  if not all then message=message..' - remaining invoices retained.' end
  if tx.rig and (not linked or not R.registered(units,r.breaks)) then
    message=message..' Check hitches or use Recover rig.'
    if not linked and not interrupt then r.reconnect=tx.rig end
  end
  notify(c,message..' - Insurance Points '..s.score..'/'..C.maximum)
  if not interrupt and not c.trial then
    c:applyWeight(true)
    watchFuel(c,proof)
  end
  if resume and all and not interrupt and not c:policyIllegal() then
    if not pcall(resume) then c:toast('warning','Workshop','Reopen the parts menu to continue.',6) end
  end
end

-- Wait for two independent, settled Garage readings. Never write fuel.
function M.checkFuel(c)
  local r,f=c.survey,c.fuel
  local w=r.fuelCheck
  if not w then return end
  if c.clock-w.at>15 or r.pending or not c.ownedParts or c.ownedParts.id~=w.id or R.key(c)~=w.key
      or getObjectByID(w.id)~=w.object or getPlayerVehicle(0)~=w.object then
    r.fuelCheck=nil
    return
  end
  local a=r.samples[w.id]
  if not a or a.key~=w.key or a.object~=w.object or a.at<=w.at or c.clock-a.at>C.stale
      or not a.status.combustion or a.status.electric or not f or f.restore or c.refuelPending
      or f.vehicleId~=w.id or not f.at or f.at<w.at+2 or not (f.capacity and f.capacity>0)
      or f.litres~=0 then
    w.first=nil
    return
  end
  w.first=w.first or f.at
  if f.at-w.first>=1 then
    r.fuelCheck=nil
    notify(c,'Repairs complete. Your fuel tank is empty. Refuel through the Garage before driving.')
  end
end

function M.attach(c)
  A.attach(c)
  c.survey=fresh()
  function c:canResetFinance()
    local s=self.profile and self.profile.progression.policy
    return not self.survey.pending and not (s and s.repairProof)
  end
  function c:resetFinance(p,old)
    local previous=old and old.policy
    p.policy=L.new(self.now())
    if previous then
      p.policy.score,p.policy.clean,p.policy.since=previous.score,previous.clean,previous.since
    end
  end
  function c:financeSummary()
    local s=self:policyState()
    if s then return s.plan..' · '..s.score..'/'..C.maximum..' points · unpaid $'..(s.debt+s.repairs)..' · accrued $'..math.floor(s.accrued+.5) end
  end
  function c:policyActive()
    return C.enabled and not self.mp and not modswap.sessionOn() and self.profile~=nil
  end
  function c:policyState()
    if not self:policyActive() then return end
    local p=self.profile.progression
    if not p.policy then p.policy=L.new(self.now()) end
    p.policy.billing,p.policy.enforcement,p.policy.modeVersion=C.billing,C.enforcement,2
    p.policy.confirmed=true
    return L.migrate(p.policy)
  end
  function c:policyIllegal()
    local s=self:policyState()
    local l=s and self.profile.progression.licence
    return not self.trial and s and s.enforcement and l and (self:rigClass() or 0)>(licence.index(l.class) or 1)
  end
  function c:policyStart()
    local s=self:policyState()
    if self.survey.pending or s and s.repairProof or self.trial or self.hire or self:jobCarParked() then return end
    if s and s.job and not L.freight(self.load) then
      L.close(s,self.profile.progression,s.job.id,true)
    end
    if s and L.freight(self.load) and not s.job then
      L.start(s,self.profile.progression,self.load.pay)
      self:policyObserve()
    end
  end
  function c:policyClose(cancel)
    local s=self:policyState()
    if self.survey.pending then self:finishRepairOnExit() s=self:policyState() end
    if not s or not s.job or not L.freight(self.load) then return 0 end
    local n=L.close(s,self.profile.progression,s.job.id,cancel,self.load.pay)
    if cancel then notify(self,'Freight cancelled · contract repairs $'..n) end
    return n
  end
  function c:policyDrive(km)
    if not driving(self) or self.survey.pending or self:policyIllegal() or self:ownMove() or self:jobCarParked() then return end
    local s=self:policyState()
    if s.repairProof then return end
    local before=s.score
    R.identify(self,s)
    L.drive(s,self.profile.progression,km)
    if s.score~=before then notify(self,'Distance renewal · Insurance Points '..s.score) end
  end
  function c:policyDetached(a,b,force)
    if not self.ownedParts then return end
    local list=R.units(self,true)
    for i=2,#list do
      local parent,child=list[i-1].id,list[i].id
      if (a==parent and b==child) or (a==child and b==parent) then
        self.survey.breaks[child]=type(force)=='number' and force>0 and parent or nil
        self.licenceRig=nil
        self.survey.lastDetach={parent=parent,child=child,force=force,at=self.clock}
      end
    end
  end
  function c:policyLock(id)
    local r=self.survey
    if not self.garage or not self.garage.holdDepotTruck then return end
    local reason=id and 'Licence insufficient' or nil
    r.reason=reason
    if id==r.lock then
      if id and self.clock>=(r.checkHold or 0) then
        self.garage:holdDepotTruck(id,true)
        r.checkHold=self.clock+1
      end
      return
    end
    if r.lock then self.garage:holdDepotTruck(r.lock,false) r.lock=nil end
    if id and self.garage:holdDepotTruck(id,true) then r.lock,r.checkHold=id,self.clock+1 end
  end
  function c:rigNeedsRepair(restoredOnly)
    if not self:policyActive() or self.trial or self.hire or not self.ownedParts or not self.vehicleProvided then return false end
    local r=self.survey
    if r.pending then return true end
    self:policyObserve()
    local s=self:policyState()
    if not s then return false end
    for _,u in ipairs(R.units(self)) do
      local live=r.live and r.live[u.key]
      if s.damage[u.key] and (not restoredOnly or live and live.restored) then return true end
    end
    return false
  end
  function c:partsNeedRepair(resume)
    if not self:rigNeedsRepair() then return false end
    local r=self.survey
    if not r.pending then
      r.partsPrompt=(r.partsPrompt or 0)+1
      r.resumeParts=r.resumeParts or resume
    end
    return true
  end

  -- The game hook runs inside setPartsTreeConfig and cannot veto respawn.
  -- Guard the exported menu calls, then restore only our own wrappers.
  function c:guardParts(enable)
    local r=self.survey
    if not enable then
      for _,entry in ipairs(r.guards or {}) do
        if entry.api[entry.name]==entry.wrapper then entry.api[entry.name]=entry.original end
      end
      r.guards=nil
      return
    end
    local api=extensions and extensions.core_vehicle_partmgmt or core_vehicle_partmgmt
    if not api or r.guards or not self:policyActive() then return end
    r.guards={}
    for _,name in ipairs({'setPartsTreeConfig','setConfig','setConfigVars','loadLocal','resetConfig','resetPartsToLoadedConfig','resetAllToLoadedConfig'}) do
      local original=api[name]
      if type(original)=='function' then
        local function wrapper(data,respawn,...)
          local args,n={...},select('#',...)
          local function resume() return original(data,respawn,unpack(args,1,n)) end
          if (name=='loadLocal' or respawn~=false) and self:partsNeedRepair(resume) then
            if guihooks then guihooks.trigger('ChangeState',{state='play'}) end
            return false
          end
          return original(data,respawn,...)
        end
        table.insert(r.guards,{api=api,name=name,wrapper=wrapper,original=original})
        api[name]=wrapper
      end
    end
  end
  function c:finishRepairOnExit()
    local tx=self.survey.pending
    if tx and self:policyActive() then verify(self,self:policyState(),repairUnits(self,tx),true) end
  end
  function c:policyRelease()
    self:finishRepairOnExit()
    self:guardParts(false)
    Q.cancel(self)
    self:policyLock(nil)
    if self.survey.blocked then R.filter(self.survey,false) end
    self.survey=fresh()
  end
  function c:policyTick()
    local r=self.survey
    local ledger=self:policyActive() and self.profile.progression.policy
    if ledger and ledger.repairProof and not r.pending then
      if not r.retryProof or self.clock>=r.retryProof then
        r.retryProof=self.clock+3
        local current=self.ownedParts and R.units(self,true) or {}
        local proof=ledger.repairProof
        if Q.complete(self,current,proof) then
          notify(self,'Verified repair settlement saved.')
          watchFuel(self,proof)
        end
      end
      return
    end
    if r.reconnect then
      if self.rigOperation or self.rigStage or r.pending or self.clock-r.reconnect.moved>6
        or require('earthFreight/rigOperation').repaired(self,r.reconnect) then r.reconnect=nil end
    end
    if not driving(self) or self:jobCarParked() then
      self:finishRepairOnExit()
      Q.cancel(self)
      r.pending,r.resumeParts=nil,nil
      self:policyLock(nil)
      if r.blocked then R.filter(r,false) end
      r.still,r.quote,r.spinAt,r.stuckUntil=nil,nil,nil,nil
      return
    end
    if not vehicleServices() then
      self:finishRepairOnExit()
      Q.cancel(self)
      r.pending,r.quote=nil,nil
      r.problem,r.still='Waiting for vehicle services.',nil
      return
    end
    if r.fuelCheck then M.checkFuel(self) end
    local s=self:policyState()
    if not (self.pendingCar or self.pendingTrailer or self:jobCarParked()) then R.identify(self,s) end
    self:policyStart()
    local before=s.score
    if not r.pending then L.elapsed(s,self.now()) end
    if s.score~=before then notify(self,'Daily recovery · Insurance Points '..s.score) end
    local units=r.pending and repairUnits(self,r.pending) or R.units(self)
    if r.pending and #units==0 then verify(self,s,units,true) return end
    if not r.pending then self:policyObserve(units) end
    if self.policyFault then return end
    if r.lock and r.lock~=units[1].id then self:policyLock(nil) end
    self:policyLock(self:policyIllegal() and not self.insideDepotRigHold and units[1].id or nil)
    local now=self.clock
    local sig=R.signature(units)
    if sig~=r.signature then
      r.message=nil
      r.samples,r.still,r.signature,r.polled,r.quote,r.spinAt,r.stuckUntil,r.resumeParts={},nil,sig,nil,nil,nil,nil,nil
    end
    local speed,fall=R.motion(units)
    r.speed,r.fall=speed,fall
    if speed and speed<=C.speed then r.still=r.still or now else r.still=nil end
    if not r.polled or now-r.polled>=C.poll then
      local hold=package.loaded['beamngEarth/simhold']
      r.paused=hold and hold.paused and hold.paused() or false
      r.carHeld=hold and hold.carHeld and hold.carHeld() or false
      R.poll(r,units,now)
      local v=getObjectByID(units[1].id)
      local ok,dist=pcall(function() return castRayStatic(v:getPosition(),vec3(0,0,-1),C.ray) end)
      r.ground=ok and dist or nil
      r.emergency=fall and fall>C.falling and r.ground and r.ground>=C.ray or false
    end
    if r.untilAt and now>=r.untilAt then r.message,r.untilAt=nil,nil end
    if speed and speed>C.speed then r.quote,r.spinAt,r.stuckUntil=nil,nil,nil end
    if not r.pending then
      local lead=r.samples[units[1].id]
      local status=lead and lead.status or {}
      if status.hot and status.noRadiator and units[1].model=='burnside' then
        hint(self,s,'heat','Engine overheating! Stop and allow the engine to cool. Installing a radiator will help prevent overheating.')
      end
      if r.still and status.spin and now-lead.at<=C.stale and not status.hot and not r.carHeld then
        r.spinAt=r.spinAt or now
        if now-r.spinAt>=5 then r.stuckUntil=now+15 end
      else r.spinAt=nil end
      for _,u in ipairs(units) do
        local a=r.samples[u.id]
        if a and a.status.failure then
          hint(self,s,'failure','Your vehicle requires repairs. Stop and select Repair on the HUD to review your options.')
        end

      end
    else verify(self,s,units) end
    r.problem=check(self,units)
    if R.filter(r,C.filter and getPlayerVehicle(0)==getObjectByID(units[1].id))==false then
      self:toast('warning','Recovery','Recovery shortcuts unavailable. Use the HUD to recover your rig.',6)
    end
  end
  function c:policyAction(action)
    if action~='quote' and action~='claim' and action~='full' and action~='cancel' and action~='assess'
      and action~='shortcut' and action~='rescue' and action~='dismiss' then return false end
    local s=self:policyState()
    local r=self.survey
    if s and action=='dismiss' and s.notice then s.notice=nil save(self) return true end
    if not s or s.repairProof or not driving(self) or r.pending or self.rigOperation or self:jobCarParked() then return false end
    if not vehicleServices() and action~='quote' and action~='cancel' then return false end
    if action=='shortcut' then
      if not r.blocked then return false end
      action='assess'
    end
    if action=='cancel' then Q.cancel(self) r.quote,r.message,r.resumeParts=nil,nil,nil return true end
    local units=R.units(self)
    if action=='rescue' then
      if r.quote then return false end
      local speed,fall=R.motion(units)
      if #units~=1 or not speed or not r.emergency or fall<=C.falling or self:recoverProblem()
        or self.foreignTrailer or not R.registered(units) then return false end
      spawn.teleportToLastRoad(getObjectByID(units[1].id),{resetVehicle=false})
      self.recoveredAt,self.recoverUntil=self.clock,self.clock+C.timeout
      self.odometer:reset()
      notify(self,'Requested position-only rescue. Assessment retained.')
      return true
    end
    self:policyStart()
    r.workshop=nil
    if vehicleServices() then self:policyObserve(units) end
    local q=estimate(self,s,units)
    if q.reason then r.quote=nil return unavailable(self,q.reason) end
    if action=='assess' or action=='quote' then
      r.message,r.polled=nil,nil
      local ok,why=Q.begin(self,s,units,q)
      if not ok then return unavailable(self,why) end
      if self.rigStage and r.quote then
        self.rigStage.cancel,self.rigStage.nextCheck='Finish insurance before hitching.',self.clock
        require('earthFreight/rigOperation').settleStage(self)
      end
      return true
    end
    local problem=check(self,units)
    if problem then r.quote=nil return unavailable(self,problem) end
    if (action~='full' and action~='claim') or not r.quote or q.waiting or not q.id
      or q.job~=r.quote.job or q.signature~=r.quote.signature or q.retry~=r.quote.retry or q.plan~=r.quote.plan
      or q.licence~=r.quote.licence or q.original~=r.quote.original or q.score~=r.quote.score or q.assisted~=r.quote.assisted or q.cost~=r.quote.cost or q.charge~=r.quote.charge or q.id~=r.quote.id then
      r.quote=nil
      return unavailable(self,'Request a fresh quote.')
    end
    r.quote=nil
    if action=='full' and (q.retry or self.profile.progression.balance<q.cost) then return false end
    local at=self.lastSample
    if at and at.latitude and at.longitude then q.location=string.format('%.5f, %.5f',at.latitude,at.longitude) end
    if not R.matchesRepair(self,units) then
      notify(self,'Physical and registered rig differ. Use Recover rig or reconnect from front to rear.')
      return false
    end
    local vehicle=getObjectByID(units[1].id)
    if not R.pose(vehicle) then notify(self,'Cannot determine current heading. No reset requested.') return false end
    if (not q.retry and (not s.billing or q.cost<=0)) or not Q.payable(self,q,action=='full') then
      return unavailable(self,'This payment is unavailable.')
    end
    local clean,before=true,{}
    for _,u in ipairs(units) do
      local native=self.garage:inspect(u.id)
      if not native or native.id~=u.id then
        return unavailable(self,'Vehicle reading unavailable. Your balance is saved.')
      end
      local sample=r.samples[u.id]
      local damaged=components.damaged(sample.parts)
      local bill=s.damage[u.key]
      local itemised=false
      for _,line in ipairs(bill and bill.lines or {}) do if line.path then itemised=true end end
      if itemised and not damaged and not (sample.parts and (sample.parts.reason=='no eligible structure' or sample.parts.reason=='no part API')) then
        return unavailable(self,'Waiting for a fresh component reading.')
      end
      before[u.key]={id=u.id,model=u.model,raw=native.damage,fault=sample.status.failure,
        components=itemised and damaged~=nil and not sample.parts.fallback}
      if damaged and next(damaged) then clean=false end
      if native.damage>=require('earthFreight/pricing').REPAIR_MIN_DAMAGE or r.samples[u.id].status.failure
        or getObjectByID(u.id):getDirectionVectorUp().z<C.minUp then clean=false end
    end
    if not Q.save(self,units) then
      r.quote=nil
      return unavailable(self,'Repair could not be saved. Check your Garage and retry. No payment taken.')
    end
    r.pending={at=self.clock,vehicleId=units[1].id,q=q,full=action=='full',
      cash=self.profile.progression.balance,class=licence.index(q.licence),home=self:atHome(),
      before=before,success={}}
    r.polled=nil
    if clean then
      r.pending.restored=true
      return true
    end
    self.odometer:reset()
    if self.trial then self.trial.ownResetUntil=self.clock+C.timeout end
    Q.holdInput(self)
    local moved,problem
    if #units>1 then
      -- Native trailer respawn cascades from the lead, even across a retained broken link.
      r.pending.rig,problem=require('earthFreight/rigOperation').repair(self,units)
      moved=r.pending.rig~=nil
    else
      local registry=core_trailerRespawn and core_trailerRespawn.getTrailerData and core_trailerRespawn.getTrailerData()
      if registry and registry[units[1].id] then
        problem='Wait for the hitch to release, then retry.'
        moved=false
      else
        local ok,result=pcall(R.reset,vehicle)
        moved=ok and result~=false
      end
    end
    if moved then
      r.still=nil
    else
      r.pending=nil
      Q.cancel(self)
      r.quote,r.resumeParts=nil,nil
      notify(self,(problem or 'Reset failed.')..' No new charge.')
    end
    return moved
  end
  function c:policyView()
    local s=self:policyState()
    if not s then return end
    local r=self.survey
    local j=s.job
    local abandon=(j and j.cut-(j.prepaid or 0) or 0)+require('earthFreight/jobs').ABANDON_FEE
    local cash=self.profile.progression.balance
    local totals={full=0,paid=0,covered=0,points=0}
    for _,v in ipairs(s.history) do
      if v.cost and v.charge then
        totals.full,totals.paid=totals.full+v.cost,totals.paid+v.charge
        totals.covered=totals.covered+(v.insurer or v.cost-v.charge)
        totals.points=totals.points+(v.points or 0)
      end
    end
    local driver=self.profile.progression.licence or {}
    local level=licence.index(driver.class) or 1
    local details={}
    local units=(self.ownedParts or R.trial(self)) and R.units(self)
    local current=units and estimate(self,s,units)
    local class=self:rigClass()
    local outstanding={}
    for _,a in ipairs(s.unpriced or {}) do
      table.insert(outstanding,{asset=a.asset,model=a.model,id=a.request,job=a.job,historical=true})
    end
    for key,a in pairs(s.damage) do
      table.insert(outstanding,{asset=key,model=a.model,cost=not a.outdated and a.cost or nil,id=a.request,approved=a.paidId,job=a.job})
    end
    if self.ownedParts or R.trial(self) then
      for i,u in ipairs(units) do
        for _,old in ipairs(s.unpriced or {}) do
          if old.asset==u.key then current.historical=true break end
        end
        details[i]={id=u.id,key=u.key,model=u.model}
      end
    end
    local wait=r.still and math.max(0,C.dwell-(self.clock-r.still))
    local mode=r.pending and 'Checking' or not r.speed and 'Waiting' or r.speed>C.speed and 'Moving'
      or wait and wait>0 and 'Stopping' or current and current.reason and 'Insurance' or r.problem and 'Waiting'
      or current and current.units and 'Repair' or 'Insurance'
    return {mode=mode,wait=wait and math.ceil(wait*10)/10,plan=s.plan,confirmed=s.confirmed,billing=s.billing,
      maximum=C.maximum,claimPoints=C.deduction,deduction=math.min(C.deduction,s.score),daily=C.daily,reward=C.reward,
      after=s.score-(current and current.points or 0),
      history=s.history,account=s.account,totals=totals,
      restriction=r.reason or r.carHeld and 'Earth terrain hold' or self.insideDepotRigHold and 'Depot assembly',
      outstanding=outstanding,
      startExcess=C.excess[level],baseDiscount=math.floor(100*(1-require('earthFreight/home').REPAIR_SHARE)+.5),jobPercent=C.jobCap*100,jobLimit=j and math.floor(j.gross*C.jobCap),
      heldClass=(self.profile.progression.licence or {}).class or 'L',
      class=class and licence.CLASSES[class].id,score=s.score,
      critical=s.score<=C.critical,red=s.score<=C.red,amber=s.score<=C.amber,
      clean=s.clean,cleanTarget=C.clean,accrued=s.accrued,owed=s.debt+s.repairs,
      job=j,net=j and math.max(0,(self.load and self.load.pay or j.gross)-j.cut+(j.prepaid or 0)),
      current=current,
      refund=self.load and self.load.contract and not self.load.started and self.load.fee or nil,
      abandonCost=math.min(cash,abandon),abandonWaiver=math.max(0,abandon-cash),
      jobDue=j and j.cut-(j.prepaid or 0) or 0,partsPrompt=r.partsPrompt,quote=r.quote,problem=r.problem,repairing=r.pending~=nil,pending=r.pending~=nil,message=r.message,units=details,
      emergency=r.emergency,illegal=self:policyIllegal(),cash=self.profile.progression.balance}
  end
end
return M
