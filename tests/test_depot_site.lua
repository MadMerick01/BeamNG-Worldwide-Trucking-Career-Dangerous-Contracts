local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local layout = require('earthFreight/depotLayout')
local site = require('earthFreight/depotSite')
local design = layout.design('classic')
local forest = { hiders = {} }
local earth = { anchor = {}, anchorId = 'first' }
local refreshes = {}
local traffic = function(group) return group == 'signal' end
forest.suppress = traffic
function forest.refreshNear(anchor, x, y, radius)
  refreshes[#refreshes + 1] = { anchor = anchor, x = x, y = y, radius = radius }
end
local lease = site.new(function() return forest, earth end)
local frame = layout.frame(200, 400, 30, 25)

T.check(lease:supported(), 'Earth exposes the local forest refresh and filter contract')
T.check(lease:set('preview', frame, 20, design), 'confirmation can temporarily clear the site')
for _, category in ipairs({'deciduous', 'shrub', 'fern', 'rock', 'bench', 'eucalyptus', 'eucalyptus_clump', 'oak', 'leafoff_s'}) do
  T.check(forest.suppress(category, 200, 400), category .. ' is excluded from site rows')
end
for _, category in ipairs({'road', 'building', 'door', 'fence', 'guardrail', 'pylon', 'wall', 'gasstation', 'cliff'}) do
  T.check(not forest.suppress(category, 200, 400), category .. ' remains protected')
end
T.check(forest.suppress('signal', 200, 400), 'Earth traffic callback remains active')
T.check(not forest.suppress('rock', 500, 400), 'objects outside the footprint survive')
T.check(refreshes[1].anchor == 'first' and refreshes[2].anchor == nil, 'legacy and geographic tiles are refreshed')

lease:set('owned', frame, 20, design)
lease:remove('preview')
T.check(forest.suppress('deciduous', 200, 400), 'owned site retains clearance after the trial ends')
forest.suppress = function(group) return group == 'giveway' end
local replaced = forest.suppress
lease:sync()
T.check(forest.suppress('giveway', 200, 400) and forest.suppress('conifer', 200, 400), 'a regenerated Earth callback is preserved')
earth.anchor = {}
earth.anchorId = 'rebased'
T.check(not forest.suppress('rock', 200, 400), 'stale world coordinates do not clear someone else’s terrain')
local moved = layout.frame(-100, 20, 30, 25)
lease:set('owned', moved, 20, design)
T.check(forest.suppress('rock', -100, 20) and not forest.suppress('rock', 200, 400), 'suppression follows only the reconstructed site after streaming')
local before = #refreshes
lease:remove('owned')
T.eq(forest.suppress, replaced, 'relocation/restart restores the exact Earth callback')
T.check(#refreshes > before, 'released rows are refreshed to bring the original objects back')
T.check(not forest.suppress('conifer', -100, 20), 'the original site is no longer suppressed')

do
  local tile={cx=0,cy=0,s=8,n=2,geo=true,pl={},made={true,true},solid={true,true},
    groups={'rock','pylon'},f={0,0,0,0,0,1,1,0,1,1,1,1,0,1,1,0}}
  local earthTrees={STRIDE=8,debugTiles=function() return {tile} end}
  local readOnly=site.new(function() return earthTrees,{}, {apply=function(_,x,y,z) return x+10,y,z end} end)
  local scan=readOnly:inspect(layout.frame(10,0,0,0),20,design)
  T.eq(#scan,2,'inspect packed geo rows')
  local byName={}
  for _,row in ipairs(scan) do byName[row.category]=row end
  T.check(byName.rock.clearable and not byName.pylon.clearable,'protect infrastructure')
  T.check(tile.made[1] and tile.made[2] and not earthTrees.suppress,'preview is read only')
end
-- Issue 391: current Earth asks trees.suppress only about the groups in trees.suppressGroups (navgraph sets its signal
-- groups with its own suppress). The yard's trees have to be asked about too, or they all stay.
do
  local trees = { hiders = {}, TREE_GROUPS = { tropical = true, nz_palm = true } }
  local world = { anchor = {}, anchorId = 'a' }
  function trees.refreshNear() end
  local signals = { signal = true, signal_left = true }
  local navgraph = function(g) return g == 'signal' end
  trees.suppress, trees.suppressGroups = navgraph, signals
  -- Earth's own rule (trees.lua's hidden): suppress only for a group in suppressGroups, or any when it is nil.
  local function hidden(g, x, y)
    local sg = trees.suppressGroups
    return trees.suppress ~= nil and (sg == nil or sg[g] == true) and trees.suppress(g, x, y) or false
  end
  local yard = site.new(function() return trees, world end)
  local f = layout.frame(200, 400, 30, 25)
  yard:set('owned', f, 20, design)
  T.check(hidden('tropical', 200, 400), 'a tropical tree in the yard is hidden by Earth')
  T.check(hidden('nz_palm', 200, 400), 'and any tree group Earth lists')
  T.check(hidden('signal', 900, 900) and not hidden('signal_left', 900, 900), 'navgraph still hides what it hides, and nothing more')
  T.check(not hidden('building', 200, 400), 'buildings are still kept')
  -- navgraph puts in a new pair a few times a minute: the yard wraps it again.
  local fresh = function(g) return g == 'signal_left' end
  trees.suppress, trees.suppressGroups = fresh, signals
  T.check(not hidden('tropical', 200, 400), '(before the next tick)')
  yard:sync()
  T.check(hidden('tropical', 200, 400) and hidden('signal_left', 900, 900), 'after it, both work again')
  yard:remove('owned')
  T.check(trees.suppress == fresh and trees.suppressGroups == signals, 'removing the yard gives Earth its own pair back')
  T.check(not hidden('tropical', 200, 400), 'and the trees come back')
end
T.done('Protected and reversible depot scenery clearance')
