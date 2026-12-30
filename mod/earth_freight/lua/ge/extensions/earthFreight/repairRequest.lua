-- Save a valid quote before reset. Post payment and points only after verification.
local L=require('earthFreight/policyLedger')
local R=require('earthFreight/rigSurvey')
local parts=require('earthFreight/componentCost')
local M={}
local function copy(x)
  if type(x)~='table' then return x end
  local y={}
  for k,v in pairs(x) do y[k]=copy(v) end
  return y
end

-- The race vehicle is temporary. Persist against the parked career, never its pose.
function M.save(c,units)
  local r=c.survey
  r.committing=units
  local ok,result=pcall(function()
    if c.trial then
      local saved=copy(assert(c.store.current))
      saved.progression=copy(c.profile.progression)
      return c:record(saved)
    end
    return c:manualSave(true)
  end)
  r.committing=nil
  if not ok then c.diag:event('repair_save',result,'E') end
  return ok and result
end

function M.summary(s,units,cash,class,atHome)
  local first,paid,total,waiting=nil,nil,0,false
  local ids,names,components={},{},{}
  for i,u in ipairs(units) do
    local a=s.damage[u.key]
    ids[i]=u.key
    names[i]=parts.name(u.name,u.model,'Vehicle')
    if a then
      if first and (first.job~=a.job or first.paidId~=a.paidId) then
        return {reason='Separate the units with different outstanding repair terms.',waiting=true}
      end
      first=first or a
      paid=a.paidId
      if a.cost==nil or a.outdated then waiting=true else total=total+a.cost end
      components[#components+1]={asset=u.key,raw=a.raw,cost=a.cost,name=names[i],position=i,
        lines=parts.lines(a)}
    end
  end
  if not first then return {} end
  local q
  if paid then
    q={id=paid,retry=true,cost=total,plan=first.plan,job=first.job}
  elseif not waiting then
    q=L.quote(s,first.request,first.plan,total,first.job,cash,class,atHome)
    if not q then return {waiting=true,reason='Original contract unavailable. Invoice retained.'} end
  else
    q={waiting=true,id=first.request,plan=first.plan,job=first.job}
  end
  q.signature,q.units,q.components=R.signature(units),ids,components
  q.vehicle=table.concat(names,' + ')
  return q
end

function M.holdInput(c)
  local filter=core_input_actionFilter
  if not filter or not filter.setGroup or not filter.addAction then return end
  local group='earthFreightRepair'
  filter.setGroup(group,{'accelerate','throttle','steering','steer_left','steer_right','toggleWalkingMode','switch_next_vehicle','switch_previous_vehicle'})
  c.survey.inputGroup=group
  filter.addAction(0,group,true)
end

function M.cancel(c)
  if c.survey.inputGroup and core_input_actionFilter then
    core_input_actionFilter.addAction(0,c.survey.inputGroup,false)
    c.survey.inputGroup=nil
  end
end

function M.begin(c,s,units,q)
  if q.waiting or not q.units then return false,q.reason or 'No outstanding repair damage.' end
  if not q.retry then q.id=L.request(s,units) end
  c.survey.quote=q
  return true
end

-- Exercise exactly the same ledger checks on a throwaway copy before
-- committing to a physical reset, including request IDs and job terms.
function M.payable(c,q,full)
  if q.retry then return not full end
  local p=copy(c.profile.progression)
  local _,created=L.post(p.policy,p,copy(q),full,c:atHome())
  return created==true
end

-- Save only observed successes. A clean spawn on the next load is never
-- evidence that an earlier reset worked. Use the accepted career snapshot
-- while normal saves are blocked by the transaction or a loose hitch.
local function checkpoint(c,proof)
  local saved=copy(c.store.current)
  saved.progression=copy(c.profile.progression)
  saved.progression.policy.repairProof=copy(proof)
  return c.store:save(saved)
end

function M.prove(c,tx)
  local s=c:policyState()
  local count,total,keys,components=0,0,{},{}
  local remaining
  for _,item in ipairs(tx.q.components) do
    local result=tx.success[item.asset]
    if result then
      local paid,left=parts.split(item,type(result)=='table' and result or nil)
      if paid then
        count=count+1
        keys[count],components[count]=item.asset,paid
        total=total+paid.cost
        if left then
          remaining=remaining or {}
          remaining[item.asset]=left
        end
      end
    end
  end
  if count==0 then return end
  if not tx.proof or total>tx.proof.total then
    local q=copy(tx.q)
    if (remaining or count<#tx.q.components) and not q.retry then
      local terms=L.quote(s,q.id,q.plan,total,q.job,tx.cash,tx.class,tx.home)
      if not terms then return end
      for k,v in pairs(terms) do q[k]=v end
      q.authorised,q.authorisedComponents=tx.q.original,copy(tx.q.components)
    end
    q.units,q.components=keys,components
    tx.proof={q=q,full=tx.full,home=tx.home,at=c.now(),remaining=remaining,total=total}
    s.repairProof=tx.proof
    local ok,saved=pcall(checkpoint,c,tx.proof)
    if not ok or not saved then c.diag:event('repair_save','Could not checkpoint physical results','E') end
  end
  return tx.proof
end

local function clearLive(c,units,keys)
  for _,u in ipairs(units) do
    if keys[u.key] then
      if u.out then
        u.out.damage,u.asset.damage,u.out.baseline,u.out.settleCarried=0,nil,nil,0
      elseif not c.trial then
        c.owedDamage,c.rawDamage,c.quote,c.lastDamage=0,nil,nil,nil
        c.settleBaseline,c.settleCarried=nil,0
      end
    end
  end
  c.survey.live={}
end

function M.complete(c,units,proof)
  local s,p=c:policyState(),c.profile.progression
  local q=copy(proof.q)
  local previous=copy(p)
  local keys={}
  for _,key in ipairs(q.units) do keys[key]=true end
  if not q.retry then
    q.at=proof.at
    if q.licence~=(p.licence and p.licence.class or 'L') then return false end
    q.licence=nil
    -- Present only the reconciled portion to the ordinary posting code.
    for _,item in ipairs(q.components) do
      if proof.remaining and proof.remaining[item.asset] then
        local a=s.damage[item.asset]
        a.lines,a.cost=item.lines,item.cost
      end
    end
    local _,created=L.post(s,p,q,proof.full,proof.home)
    if not created then c.profile.progression=previous return false end
  end
  for key,a in pairs(s.damage) do
    if keys[key] and a.paidId==q.id then s.damage[key]=nil
    elseif a.request==q.id then a.request=nil end
  end
  for key,left in pairs(proof.remaining or {}) do
    local a=previous.policy.damage[key]
    s.damage[key]={plan=a.plan,job=a.job,raw=a.raw,model=a.model,covered=a.covered,cost=left.cost,lines=left.lines}
    keys[key]=nil
  end
  s.repairProof=nil
  -- Commit cash, claim, licence, invoice removal and receipt together.
  -- No dependency on the driver, live trailer registry or current GPS.
  local ok,saved=pcall(function()
    local snapshot=copy(c.store.current)
    snapshot.progression=copy(p)
    local function clear(t,prefix)
      if t and keys[prefix..tostring(t.assetId)] then t.damage=nil end
    end
    clear(snapshot.vehicle,'truck:')
    clear(snapshot.trailer,'tow:')
    for _,t in ipairs(snapshot.train or {}) do clear(t,'tow:') end
    return c:record(snapshot)
  end)
  if not ok or not saved then
    c.profile.progression=previous
    return false
  end
  clearLive(c,units,keys)
  return true
end
return M
