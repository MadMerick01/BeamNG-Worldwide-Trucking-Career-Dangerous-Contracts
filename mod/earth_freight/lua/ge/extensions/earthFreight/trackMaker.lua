-- Time Trials' track maker, for the server's admins: on the Time Trials tab they drive a road and press Add checkpoint
-- at the start and at each checkpoint, name it, pick sprint or circuit and send it. The server checks it, keeps it and
-- puts it in the weekly pick from the next week. Based on the route recorder in Time Trials for BeamNG.Earth by logicbox
-- (WillTheConker), MIT licence, included with the author's permission (recorder.lua there). Attached by trialRuns.lua.
local trials = require('earthFreight/trials')
local M = {}

local function round(v, places)
  local m = 10 ^ places
  return math.floor(v * m + 0.5) / m
end

-- The checkpoint at the car, from BeamNG.Earth's pose { lat, lon, alt, heading }: nil when there isn't one.
function M.pointFromPose(pose, width)
  if type(pose) ~= 'table' or type(pose.lat) ~= 'number' or type(pose.lon) ~= 'number' or pose.camera then return nil end
  return { lat = round(pose.lat, 7), lon = round(pose.lon, 7), alt = round(tonumber(pose.alt) or 0, 2),
    heading = type(pose.heading) == 'number' and round(pose.heading % 360, 1) % 360 or 0, width = width }
end

function M.attach(c)
  -- Only the server's admins (the server sends them the admin list) see the maker, and the server checks again.
  function c:makerAllowed()
    return self.mp ~= nil and self.mp.state == 'server' and self.mp.admin ~= nil
  end
  local function maker(self)
    if not self.maker then self.maker = { points = {}, name = '', circuit = false, width = trials.DEFAULT_WIDTH } end
    return self.maker
  end

  function c:makerAddProblem()
    if not self:makerAllowed() then return 'Only the server\'s admins can make tracks.' end
    if self.state ~= 'READY' or not self.arrived or self.error then return 'Get to your car first.' end
    if self.trial or (self.hire and self.hire.trial) then return 'Finish your Time Trials run first.' end
    if #maker(self).points >= trials.MAX_CHECKPOINTS then return 'That\'s the most checkpoints a track can have.' end
    return nil
  end

  -- Adds a checkpoint where the car is: the first is the start, and faces the way the car does.
  function c:makerAdd()
    local m = maker(self)
    local problem = self:makerAddProblem()
    if problem then m.feedback = problem; return false end
    local p = M.pointFromPose(self.trialWorld:pose(), m.width)
    if not p then m.feedback = 'BeamNG.Earth has no position for your car yet. Try again in a moment.'; return false end
    local last = m.points[#m.points]
    if last and trials.sections({ type = 'sprint', checkpoints = { last, p } })[1] < 20 then
      m.feedback = 'Too close to the last checkpoint. Drive on a bit first.'
      return false
    end
    m.points[#m.points + 1] = p
    m.feedback = #m.points == 1 and 'Start added. The car is set down facing this way.' or ('Checkpoint ' .. (#m.points - 1) .. ' added.')
    return true
  end

  function c:makerUndo()
    local m = maker(self)
    if #m.points == 0 then return false end
    table.remove(m.points)
    m.feedback = #m.points == 0 and 'The start is removed.' or 'The last checkpoint is removed.'
    return true
  end

  -- Start over asks twice.
  function c:makerClear()
    local m = maker(self)
    if #m.points == 0 then return false end
    if not m.clearArmed then m.clearArmed = true; m.feedback = 'Press Start over again to remove every checkpoint.'; return false end
    m.points, m.clearArmed, m.feedback = {}, nil, 'Every checkpoint is removed.'
    return true
  end

  -- The name, sprint or circuit, and the width of the checkpoints added from now on (metres across).
  function c:makerSet(name, circuit, width)
    local m = maker(self)
    m.name = trials.trackName(name) or ''
    m.circuit = circuit == true
    local w = tonumber(width)
    if w then m.width = math.max(trials.MIN_WIDTH, math.min(trials.MAX_WIDTH, math.floor(w + 0.5))) end
    m.clearArmed = nil
    return true
  end

  local function draft(self)
    local m = maker(self)
    return { id = 'new', name = m.name, type = m.circuit and 'circuit' or 'sprint', checkpoints = m.points }
  end

  function c:makerSendProblem()
    if not self:makerAllowed() then return 'Only the server\'s admins can make tracks.' end
    if maker(self).sending then return 'Sending...' end
    local _, why = trials.checkTrack(draft(self))
    return why
  end

  function c:makerSend()
    local m = maker(self)
    local problem = self:makerSendProblem()
    if problem then m.feedback = problem; return false end
    local d = draft(self)
    if not (self.mp.trackAdd and self.mp:trackAdd({ name = trials.trackName(d.name), type = d.type, checkpoints = d.checkpoints })) then
      m.feedback = 'Not connected to the server.'
      return false
    end
    m.sending, m.feedback = self.clock, 'Sending to the server...'
    return true
  end

  -- The server's answer: { ok, why, name, id }.
  function c:makerAnswered(d)
    local m = maker(self)
    if type(d) ~= 'table' then return end
    m.sending = nil
    if d.ok then
      m.points, m.name, m.circuit, m.saved = {}, '', false, (m.saved or 0) + 1
      m.feedback = '"' .. (trials.trackName(d.name) or 'Your track') .. '" is saved on the server. It can be picked from next week.'
    else
      m.feedback = 'The server didn\'t take it: ' .. (type(d.why) == 'string' and d.why:sub(1, 120) or 'no reason given')
    end
  end

  -- For the Time Trials tab, admins only: the checkpoints so far, the length and what can be pressed.
  function c:makerView()
    if not self:makerAllowed() then return nil end
    local m = maker(self)
    if m.sending and self.clock - m.sending > 20 then m.sending, m.feedback = nil, 'No answer from the server. Try sending again.' end
    local list, total = {}, 0
    local sections = trials.sections({ type = m.circuit and 'circuit' or 'sprint', checkpoints = m.points })
    for i, p in ipairs(m.points) do
      list[i] = { n = i - 1, metres = i > 1 and math.floor(sections[i - 1] + 0.5) or nil, width = p.width }
    end
    for _, s in ipairs(sections) do total = total + s end
    local addProblem, sendProblem = self:makerAddProblem(), self:makerSendProblem()
    return { name = m.name, circuit = m.circuit, width = m.width, points = list, count = #m.points,
      km = math.floor(total / 100 + 0.5) / 10, max = trials.MAX_CHECKPOINTS, minKm = trials.MIN_METRES / 1000,
      addAllowed = addProblem == nil, addProblem = addProblem, sendAllowed = sendProblem == nil,
      sendProblem = #m.points > 0 and sendProblem or nil, saved = m.saved, clearArmed = m.clearArmed, sending = m.sending ~= nil or nil,
      feedback = m.feedback }
  end
end

return M
