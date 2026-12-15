-- Other players' depots on a server. Each player's game builds every yard near it from the finished shape the
-- server sends with the bases (wwtcBases, multiplayer.lua), so nobody drives through a wall or falls through a
-- foundation that only its owner can see. Visitors only see and drive on them: nothing here buys, moves or stores.
local location = require('earthFreight/location')
local layout = require('earthFreight/depotLayout')
local placement = require('earthFreight/depotPlacement')
local objects = require('earthFreight/depotObjects')
local M = { MAX = 3 }

-- What a depot's shape comes down to: the same text for the same yard, so a fresh bases message doesn't rebuild it.
function M.signature(site)
  local d = site.depot
  return string.format('%.7f/%.7f/%s/%d/%.3f/%.3f/%d', site.latitude, site.longitude, tostring(d.layout), d.bays,
    d.heading, d.height, d.connection and #d.connection.sections or 0)
end

-- The nearest other players' depots within reach, nearest first, at most MAX.
function M.near(bases, point, reach)
  local list = {}
  if not location.valid(point) then return list end
  for _, b in ipairs(bases or {}) do
    local site = not b.mine and b.depot
    if site and b.id then
      local metres = location.distance(point, site)
      if metres and metres <= reach then list[#list + 1] = { id = b.id, site = site, metres = metres, base = b } end
    end
  end
  table.sort(list, function(a, b) return a.metres < b.metres end)
  while #list > M.MAX do table.remove(list) end
  return list
end

-- The BeamMP player ids whose vehicles a yard's gates open for: its owner's and their corp members', matched by name
-- against everyone on the server (wwtcPlayers), and this player's own when they are in that corp.
function M.allowedPlayers(base, players, myId)
  local names, ids = { [base.name] = true }, {}
  for _, m in ipairs(base.members or {}) do names[m.name] = true end
  for _, p in ipairs(players or {}) do if names[p.name] then ids[p.id] = true end end
  if base.corp and myId then ids[myId] = true end
  return ids
end

function M.attach(c)
  -- Other players' yards near this one's truck, by base number: { runtime, site }.
  c.neighbourDepots = {}

  -- Whether a vehicle belongs to the owner or a corp member of a base (whose players: M.allowedPlayers).
  local function owns(game, ids, vehicleId)
    local serverId = game and game.serverCarId and game.serverCarId(vehicleId)
    local owner = serverId and tonumber(serverId:match('^(%d+)%-'))
    return owner ~= nil and ids[owner] == true
  end

  -- Online: whether a vehicle is one of this player's corp members', so their own depot's gates open for it too.
  function c:corpVehicle(vehicleId)
    for _, b in ipairs(self.mp and self.mp.state == 'server' and self.mp.bases or {}) do
      if b.mine then
        if #(b.members or {}) == 0 then return false end
        local ids = M.allowedPlayers(b, self.mp.players, nil)
        if self.mp.myId then ids[self.mp.myId] = nil end
        return owns(self.mpGame, ids, vehicleId)
      end
    end
    return false
  end

  function c:clearNeighbourDepots()
    for id, row in pairs(self.neighbourDepots) do row.runtime:clear(); self.neighbourDepots[id] = nil end
  end

  -- Builds the yards near the truck and takes down the ones left behind (each tick, from watchDepot).
  function c:watchNeighbourDepots(sample)
    local bases = self.mp and self.mp.state == 'server' and self.mp.bases
    if not bases or not self.adapter.depotFrame or not sample or not sample.valid then
      self:clearNeighbourDepots()
      return
    end
    local wanted = {}
    local byId = {}
    for _, n in ipairs(M.near(bases, sample, layout.UNLOAD_RADIUS)) do wanted[n.id] = n.site; byId[n.id] = n.base end
    for id, row in pairs(self.neighbourDepots) do
      if not wanted[id] or M.signature(wanted[id]) ~= row.signature then
        row.runtime:clear()
        self.neighbourDepots[id] = nil
      end
    end
    for id, site in pairs(wanted) do
      local row = self.neighbourDepots[id]
      if not row then
        row = { runtime = placement.new(self.adapter, self.depotSharedSite, 'neighbour' .. id), site = site,
          signature = M.signature(site) }
        self.neighbourDepots[id] = row
      end
      -- The same table every tick: the runtime rebuilds when it's handed a different one.
      row.runtime:update(self.clock, sample, row.site)
      -- Its gates open for the owner's and their corp's vehicles, and stay shut for everyone else.
      local ids = M.allowedPlayers(byId[id], self.mp.players, self.mp.myId)
      objects.update(self, row.runtime, function(vehicleId) return owns(self.mpGame, ids, vehicleId) end)
    end
  end
end

return M
