-- Financial settings are whole dollars.
local C = {
  legacyMaximum=100, version=2, enabled=true, billing=true, enforcement=true, filter=true,
  -- Old names remain valid in saves only.
  policies={Economy=true,Standard=true,Comprehensive=true},
  -- Licence order L C LC TrC LR MR HR HC MC RT. MC and RT share the top tier.
  excess={},
  componentReplacementRate=1.00,
  geometryDeformationMetres=0.10, geometryMinimumAffectedBeams=3, geometryAffectedRatio=0.15,
  day=86400, renewal=100,
  jobCap=.5,
  maxShift=8, maxHeading=35, minUp=.75, speed=.18, dwell=1.5, poll=1,
  stale=3, verify=2, timeout=18, falling=15, ray=100
}
function C.configure(settings)
  local defaults=require('earthFreight/config').points
  local function get(k) return settings and settings[k] or defaults[k] end
  for i,class in ipairs(require('earthFreight/licence').CLASSES) do
    -- Build 530 splits light towing out of LC. Keep its existing insurance tier.
    C.excess[i]=get('excess'..(class.id=='TrC' and 'LC' or class.id))
  end
  C.maximum=get('licenceMaxPoints')
  local function fraction(n) return math.max(1,math.floor(C.maximum*n+.5)) end
  C.start=math.min(C.maximum,get('licenceStartingPoints'))
  C.amber,C.red,C.critical=fraction(.30),fraction(.10),fraction(.05)
  C.deduction=math.min(C.maximum,get('licenceClaimDeduction'))
  C.reward,C.clean,C.daily=get('licenceCleanRecoveryPoints'),get('licenceCleanRecoveryKm'),get('licenceDailyRecoveryPoints')
end
C.configure()
function C.validate()
  for k,v in pairs(C) do
    if type(v)=='number' then assert(v>0 and v<math.huge,k) end
  end
  assert(C.jobCap==.5)
  assert(C.critical<C.red and C.red<C.amber and C.amber<C.maximum)
  assert(C.verify<C.timeout and C.poll<C.stale)
  for i=1,#require('earthFreight/licence').CLASSES do assert(C.excess[i]>0 and C.excess[i]==math.floor(C.excess[i])) end
end
C.validate()
return C
