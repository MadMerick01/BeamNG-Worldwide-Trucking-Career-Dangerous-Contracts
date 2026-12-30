local T=dofile((arg[0]:match('^(.*)[/\\]') or '.')..'/testlib.lua')
local F=require('fixtures')
local c,io=F.controller()
for i=1,6 do c:tick(.5) end
local p=c.profile.progression
p.balance,p.totalDistanceKm,p.jobsDone,p.licence=17,409,11,{class='MR',km=900.123456789}
p.insuranceOwed=89
p.worldTour={stop='invercargill',metres=1250,jobs=2}
local cover=c.policyState and c:policyState()
if cover then
  cover.debt,cover.score,cover.clean=480,3,34.567
  cover.damage.test={raw=500,cost=150,plan=cover.plan}
  cover.job={id=1,plan=cover.plan,gross=1000,count=1,cut=100}
  cover.history={{id=1,cost=1000,charge=100}}
  cover.seq=1
end
c.profile.trials={week=2,best={},medals={},records={}}
T.check(c:manualSave(),'original save')
local old=c.store.current
T.check(not c:bankruptcy('confirm'),'review required')
T.check(c:bankruptcy('review') and c.declaration.balance==17,'review')
T.check(c:bankruptcy('cancel') and c.store.current==old,'cancel unchanged')
c.mp={}
T.check(not c:bankruptcy('review'),'offline only')
c.mp=nil
c:bankruptcy('review')
c.profile.progression.balance=12
T.check(not c:bankruptcy('confirm'),'changed declaration rejected')
local write=c.store.save
c.store.save=function() return nil,'failed' end
c:bankruptcy('review')
T.check(not c:bankruptcy('confirm') and c.profile.progression.balance==12,'write failure')
c.store.save=write
c:bankruptcy('review')
T.check(c:bankruptcy('confirm'),'confirmed')
T.check(not c:bankruptcy('confirm'),'no replay')
p=c.profile.progression
T.eq(p.balance,require('earthFreight/core').STARTING_MONEY,'starter funds')
T.eq(p.totalDistanceKm,409,'lifetime')
T.eq(p.jobsDone,11,'completed jobs')
T.eq(p.licence.class,'MR','held licence')
T.eq(p.licence.km,900.123456789,'licence km')
T.check(not p.insuranceOwed and not c.profile.load and not c.profile.property,'debts and assets')
T.eq(c.profile.trials.week,2,'trial records')
T.eq(p.worldTour.stop,'invercargill','tour retained')
T.eq(p.worldTour.metres,1250,'tour distance retained')
if cover then
  T.eq(p.policy.debt,0,'insurance cleared')
  T.eq(#p.policy.history,0,'claims cleared')
  T.eq(p.policy.score,3,'no point recovery')
  T.eq(p.policy.clean,34.567,'clean progress')
  T.check(not p.policy.job and not next(p.policy.damage),'contract and bills cleared')
end
p.licence={class='L',km=99}
p.policy.score=1
T.check(c:bankruptcy('review') and c:bankruptcy('confirm'),'second declaration')
T.eq(c.profile.progression.licence.km,99,'one km before promotion')
T.eq(c.profile.progression.policy.score,1,'last point stays')
T.done('Bankruptcy')
