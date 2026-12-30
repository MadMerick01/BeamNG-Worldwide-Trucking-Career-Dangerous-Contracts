-- Pure accounting. The controller owns one state per career, saved alongside cash.
local C=require('earthFreight/policyConfig')
local licence=require('earthFreight/licence')
local M={}
local function round(x) return math.floor(x+.5) end
local function valid(x) return type(x)=='number' and x>=0 and x<2^53 end
local function whole(x) return valid(x) and x==math.floor(x) end
function M.new(now)
  return {version=C.version, plan='Standard', confirmed=true, billing=C.billing, enforcement=C.enforcement, modeVersion=2, score=C.start,maximum=C.maximum,
    since=now, clean=0, km=0, accrued=0, debt=0, repairs=0, seq=0, account={}, history={}, damage={}}
end
-- Reject invalid slots so persistence can fall back to the other generation.
function M.migrate(s)
  if s.version==1 then
    s.version=C.version
    s.windows=nil
    for key,a in pairs(s.damage) do
      if type(a)=='number' then a={raw=0,cost=a,plan=s.plan} s.damage[key]=a end
      a.legacy=true
    end
    if s.job then s.job.tier,s.job.clean,s.job.cancel=nil,nil,nil end
  end
  s.account=s.account or {}
  local old=s.maximum or C.legacyMaximum
  if old~=C.maximum then
    local prior=s.score
    s.score=math.min(C.maximum,round(prior*C.maximum/old))
    -- A verified repair waiting for settlement uses the same balance scale.
    local q=s.repairProof and s.repairProof.q
    if q and q.score==prior then q.score=s.score end
    if s.notice and whole(s.notice.points) then s.notice.points=round(s.notice.points*C.maximum/old) end
  end
  s.maximum=C.maximum
  if s.clean>=C.clean then s.clean=s.clean%C.clean end
  return s
end
function M.valid(s)
  local old=type(s)=='table' and (s.maximum or C.legacyMaximum)
  if type(s)~='table' or (s.version~=1 and s.version~=C.version) or not C.policies[s.plan] or type(s.billing)~='boolean'
    or type(s.confirmed)~='boolean' or (s.windows~=nil and type(s.windows)~='table') or type(s.history)~='table'
    or type(s.damage)~='table' or not whole(s.score) or not whole(old) or old<1 or s.score>old then return false end
  for _,k in ipairs({'seq','since','debt','repairs'}) do if not whole(s[k]) then return false end end
  if s.account~=nil and type(s.account)~='table' then return false end
  for _,entry in ipairs(s.account or {}) do
    if type(entry)~='table' or not whole(entry.paid) or not whole(entry.premium) or not whole(entry.owed) then return false end
  end
  if s.enforcement~=nil and type(s.enforcement)~='boolean' then return false end
  if s.assets~=nil and not whole(s.assets) then return false end
  if not valid(s.clean) or not valid(s.km) or s.km>=C.renewal or not valid(s.accrued) then return false end
  for _,w in pairs(s.windows or {}) do
    if type(w)~='table' or not valid(w.km) or not whole(w.used) then return false end
  end
  for _,v in pairs(s.damage) do
    if type(v)=='table' then
      if not require('earthFreight/componentCost').valid(v.lines,v.cost) then return false end
      if v.covered~=nil then
        if type(v.covered)~='table' then return false end
        for path,n in pairs(v.covered) do if type(path)~='string' or not whole(n) then return false end end
      end
    end
    if not (s.version==1 and whole(v)) and (type(v)~='table' or not valid(v.raw) or (v.class~=nil and not C.excess[v.class]) or (v.cost~=nil and not whole(v.cost)) or not C.policies[v.plan]) then return false end
  end
  if s.unpriced~=nil and type(s.unpriced)~='table' then return false end
  for _,a in ipairs(s.unpriced or {}) do
    if type(a)~='table' or type(a.asset)~='string' or not valid(a.raw) or not C.policies[a.plan] then return false end
  end
  local ids={}
  for _,q in ipairs(s.history) do
    if type(q)~='table' or not whole(q.id) or ids[q.id] or q.id>s.seq then return false end
    ids[q.id]=true
    if q.core==2 and (not whole(q.insurer) or not whole(q.cost) or not whole(q.charge) or q.charge>q.cost or not whole(q.waived or 0) or q.insurer~=q.cost-q.charge-(q.waived or 0)) then return false end
  end
  for _,a in pairs(s.damage) do
    if type(a)=='table' and ((a.carried~=nil and not whole(a.carried)) or (a.paidId and not ids[a.paidId]) or
      (a.request and (not whole(a.request) or a.request>s.seq))) then return false end
  end
  local proof=s.repairProof
  if proof~=nil then
    if type(proof)~='table' or type(proof.q)~='table' or type(proof.full)~='boolean' or not valid(proof.at) then return false end
    local q,seen=proof.q,{}
    if not whole(q.id) or q.id>s.seq or type(q.units)~='table' or #q.units==0
      or type(q.components)~='table' or #q.units~=#q.components then return false end
    for i,key in ipairs(q.units) do
      local a,item=s.damage[key],q.components[i]
      local left=proof.remaining and proof.remaining[key]
      local parts=require('earthFreight/componentCost')
      if left and (type(left)~='table' or not whole(left.cost) or not parts.valid(left.lines,left.cost)) then return false end
      if seen[key] or type(a)~='table' or type(item)~='table' or item.asset~=key or not whole(item.cost)
        or not parts.valid(item.lines,item.cost) or item.cost+(left and left.cost or 0)~=a.cost
        or (q.retry and a.paidId~=q.id or not q.retry and (a.request~=q.id or ids[q.id])) then return false end
      seen[key]=true
    end
  end
  local j=s.job
  return j==nil or type(j)=='table' and C.policies[j.plan]~=nil and j.plan==s.plan and whole(j.id) and j.id<=s.seq and valid(j.gross)
    and whole(j.cut) and whole(j.count) and j.cut<=math.floor(j.gross*C.jobCap+.5)
end
function M.freight(load)
  return load and valid(load.pay) and not (load.beacon or load.mayday or load.trial or
    load.contract or load.fuelRun or load.powerRun or load.special) and
    (load.freight==true or load.pickup~=nil or load.good~=nil and load.from~=nil and load.to~=nil) or false
end
function M.elapsed(s,now)
  local days=math.floor((now-s.since)/C.day)
  if days>0 then
    s.since=s.since+days*C.day
    s.score=math.min(C.maximum,s.score+days*C.daily)
  end
end
local function take(p,n)
  local paid=math.min(math.max(0,p.balance),n)
  p.balance=p.balance-paid
  return n-paid
end
function M.drive(s,p,km)
  if not valid(km) then return end
  local distance=s.clean+km
  local awards=math.floor(distance/C.clean)
  s.clean=distance-awards*C.clean
  s.score=math.min(C.maximum,s.score+awards*C.reward)
end
-- Jobs and requests share the career's monotonic sequence, including cancelled quotes.
function M.start(s,p,gross)
  if s.job then return end
  s.seq=s.seq+1
  s.job={id=s.seq,plan=s.plan,gross=gross,count=0,cut=0}
end

function M.request(s,units)
  local id
  for _,u in ipairs(units) do
    local a=s.damage[u.key]
    if a and a.request then id=id and math.min(id,a.request) or a.request end
  end
  -- If the rig split, leave the original request with the absent assets.
  if id then
    local present={}
    for _,u in ipairs(units) do present[u.key]=true end
    for key,a in pairs(s.damage) do
      if a.request==id and not present[key] then id=nil break end
    end
  end
  if not id then s.seq=s.seq+1 id=s.seq end
  for _,u in ipairs(units) do
    local a=s.damage[u.key]
    if a then a.request=id end
  end
  return id
end

function M.quote(s,id,plan,original,job,cash,class,atHome)
  if not whole(original) or original==0 then return end
  local cost=require('earthFreight/home').repairTotal(original,atHome)
  local j=job and s.job
  if job and (not j or j.id~=job) then return end
  local limit=j and math.max(0,math.floor(j.gross*C.jobCap)-j.cut)
  local excess=C.excess[class or 1]
  if not excess then return end
  local due=math.min(cost,excess,limit or cost)
  local available=math.max(0,math.floor(cash or 0))
  local charge=j and due or math.min(due,available)
  if s.score==0 then due,charge=cost,cost end
  local assisted=s.score>0 and (due<cost or available<cost)
  return {core=2,id=id,job=job,plan=plan,original=original,discount=original-cost,cost=cost,charge=charge,insurer=cost-due,
    waived=due-charge,assisted=assisted,score=s.score,points=due<cost and math.min(s.score,C.deduction) or 0,
    remainingLimit=limit}
end

local function collect(s,p,amount,receipt)
  local short=take(p,amount)
  receipt.waived=short
  receipt.paid,receipt.added,receipt.owed=amount-short,0,0
  receipt.premium=0
  table.insert(s.account,receipt)
end

function M.post(s,p,q,full,atHome)
  for _,prior in ipairs(s.history) do
    if prior.id==q.id then return prior,false end
  end
  local class=licence.index((p.licence or {}).class) or 1
  local terms=M.quote(s,q.id,q.plan,q.original,q.job,p.balance,class,atHome)
  if not terms or terms.cost~=q.cost or q.cost<=0 or terms.charge~=q.charge or terms.assisted~=q.assisted or terms.score~=q.score or not q.units or not whole(q.id) or q.id>s.seq then return nil end
  local found,total=false,0
  for _,key in ipairs(q.units) do
    local a=s.damage[key]
    if a then
      if a.request~=q.id or a.paidId or a.outdated or a.job~=q.job or a.plan~=q.plan or not whole(a.cost) then return nil end
      total=total+a.cost
      found=true
    end
  end
  if not found or total~=q.original then return nil end
  local j=q.job and s.job
  if s.score==0 and not full then return nil end
  full=full or not terms.assisted
  if full then
    if p.balance<q.cost then return nil end
    q.waived=0
    q.charge,q.points=q.cost,0
  else
    q.points=terms.points
  end
  q.insurer=q.cost-q.charge-q.waived
  q.selfFunded=full
  if j and j==s.job and not full then
    q.status='allocated'
    j.cut,j.count=j.cut+q.charge,j.count+1
  else
    q.status=full and 'self-funded' or 'posted'
    q.settled=q.charge
    collect(s,p,q.charge,{claim=q.id,contract=q.job,at=q.at,plan=q.plan,reason='Repair #'..q.id,charged=q.charge})
  end
  s.score=s.score-q.points
  q.remaining,q.maximum=s.score,C.maximum
  for _,key in ipairs(q.units) do
    if s.damage[key] then s.damage[key].paidId=q.id end
  end
  table.insert(s.history,q)
  return q,true
end

function M.close(s,p,id,cancel,proceeds)
  local j=s.job
  if not j or j.id~=id then return 0 end
  local due=j.cut-(j.prepaid or 0)
  local withheld=cancel and 0 or math.min(due,math.max(0,proceeds or j.gross))
  for _,q in ipairs(s.history) do
    if q.job==id and not q.settled then
      q.status,q.settled=cancel and 'abandoned' or 'delivered',q.charge
    end
  end
  collect(s,p,due-withheld,{at=os.time(),reason=(cancel and 'Abandoned #' or 'Delivery #')..id,
    job=id,plan=j.plan,count=j.count,gross=j.gross,charged=j.cut,prepaid=j.prepaid,
    cancel=cancel,withheld=withheld,cut=j.cut})
  for _,a in pairs(s.damage) do
    if a.job==id and not a.paidId then a.job,a.request=nil,nil end
  end
  s.job=nil
  return due
end
return M
