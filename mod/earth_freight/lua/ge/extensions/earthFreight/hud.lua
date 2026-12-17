-- One state payload at <= 4 Hz; periodic snapshots resync a remounted UI.
local M = {}
function M.new(trigger)
  local h = { mountedUntil = -1, lastSend = -math.huge, lastFull = -math.huge }
  local previous
  local function key(value)
    if type(value) ~= 'table' then return type(value) .. ':' .. tostring(value) end
    local keys, pieces = {}, {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do pieces[#pieces + 1] = tostring(k) .. '=' .. key(value[k]) end
    return '{' .. table.concat(pieces, '|') .. '}'
  end
  function h:mount(on, now)
    local fresh = now > self.mountedUntil
    self.mountedUntil = on and now + 5 or -1
    if fresh and on then previous = nil end
    return fresh and on
  end
  -- Whether publish would send now: the HUD is mounted and a quarter of a second has passed. The game asks before
  -- building the view, so the whole HUD state is put together 4 times a second, not every frame.
  function h:due(now)
    return now <= self.mountedUntil and now - self.lastSend >= 0.25
  end
  function h:publish(view, now)
    if not self:due(now) then return false end
    local nextKey = key(view)
    -- An unchanged view counts as a look too, so the next one is a quarter of a second away, not next frame.
    if nextKey == previous and now - self.lastFull < 2 then self.lastSend = now; return false end
    if trigger then
      local ok = pcall(trigger, 'EarthFreightState', view)
      if not ok then return false end
    end
    previous, self.lastSend, self.lastFull = nextKey, now, now
    return true
  end
  return h
end
return M
