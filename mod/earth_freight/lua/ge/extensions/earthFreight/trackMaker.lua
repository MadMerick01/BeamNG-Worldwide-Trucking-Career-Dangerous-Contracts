-- Time Trials' track maker and Player tracks, online: on the Time Trials tab any player drives a road and presses Add
-- checkpoint at the start and at each checkpoint, names it, picks sprint or circuit and sends it (a few a week). The
-- server checks it and keeps it on Player tracks, where everyone can race it for fun (a review run, no prize) and rate
-- it once they have finished it. The server's admins decide which go in the weekly prize pick. Based on the route recorder in Time Trials for BeamNG.Earth by logicbox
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

local function text(value, max)
  if type(value) ~= 'string' then return nil end
  value = value:gsub('%c', ' '):gsub('^%s+', ''):gsub('%s+$', '')
  return value ~= '' and value:sub(1, max) or nil
end
local function seconds(v) return type(v) == 'number' and v == v and v > 0 and v < 86400 and v or nil end
local function whole(v, low, high)
  v = tonumber(v)
  return v and v == math.floor(v) and v >= low and v <= high and v or nil
end

-- The server's wwtcCommunity, checked: { tracks = { { id, name, circuit, km, by, stars, votes, top = { { name, time,
-- you } }, best, rated, yours, canRate, pick } }, left, perWeek }. nil when it doesn't add up.
M.MAX_TRACKS = 30
function M.cleanCommunity(d)
  if type(d) ~= 'table' or type(d.tracks) ~= 'table' then return nil end
  local out = { tracks = {}, left = whole(d.left, 0, 100), perWeek = whole(d.perWeek, 0, 100) or trials.SUBMITS_PER_WEEK }
  for i = 1, math.min(#d.tracks, M.MAX_TRACKS) do
    local t = d.tracks[i]
    local id = type(t) == 'table' and type(t.id) == 'string' and t.id:match('^c%d+$') and #t.id <= 12 and t.id
    local name = id and trials.trackName(t.name)
    local length = id and tonumber(t.length)
    if name and length and length > 0 and length < 1e6 then
      local stars = tonumber(t.stars)
      local row = { id = id, name = name, circuit = t.type == 'circuit' or nil, km = math.floor(length / 100 + 0.5) / 10,
        by = text(t.by, 32) or 'A trucker', stars = stars and stars >= 1 and stars <= 5 and math.floor(stars * 10 + 0.5) / 10 or nil,
        votes = whole(t.votes, 0, 100000) or 0, top = {}, best = seconds(t.best), rated = whole(t.rated, 1, 5),
        yours = t.yours == true or nil, canRate = t.canRate == true or nil, pick = t.pick == true or nil }
      if type(t.top) == 'table' then
        for j = 1, math.min(#t.top, 3) do
          local e = t.top[j]
          if type(e) == 'table' and seconds(e.time) then
            row.top[#row.top + 1] = { place = #row.top + 1, name = text(e.name, 32) or 'A trucker', time = e.time, you = e.you == true or nil }
          end
        end
      end
      out.tracks[#out.tracks + 1] = row
    end
  end
  return out
end

function M.attach(c)
  -- Anyone on the server can make tracks; the server says how many more they can send this week, and checks again.
  function c:makerAllowed()
    return self.mp ~= nil and self.mp.state == 'server'
  end
  local function community(self) return self.mp and self.mp.community or nil end
  local function left(self)
    local list = community(self)
    return list and list.left
  end
  local function maker(self)
    if not self.maker then self.maker = { points = {}, name = '', circuit = false, width = trials.DEFAULT_WIDTH } end
    return self.maker
  end

  function c:makerAddProblem()
    if not self:makerAllowed() then return 'Tracks are made on the server.' end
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
    if not self:makerAllowed() then return 'Tracks are made on the server.' end
    if maker(self).sending then return 'Sending...' end
    if left(self) == 0 then
      local per = community(self).perWeek
      return 'You have sent ' .. per .. (per == 1 and ' track' or ' tracks') .. ' this week. You can send more from Monday.'
    end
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
      m.feedback = '"' .. (trials.trackName(d.name) or 'Your track') .. '" is on Player tracks now, for everyone to race and rate.'
    else
      m.feedback = 'The server didn\'t take it: ' .. (type(d.why) == 'string' and d.why:sub(1, 120) or 'no reason given')
    end
  end

  -- For the Time Trials tab, online only: the checkpoints so far, the length and what can be pressed.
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
      feedback = m.feedback, left = left(self) }
  end

  -- Player tracks: the server's list, sent on joining and whenever it changes.
  function c:communityReceived()
    if self.mp then self.mp.community = M.cleanCommunity(self.mp.communityRaw) end
  end
  local function row(self, id)
    local list = community(self)
    for _, t in ipairs(list and list.tracks or {}) do if t.id == id then return t end end
    return nil
  end

  function c:reviewProblem(id)
    if not self:trialsOnline() then return 'Player tracks are on the server.' end
    if not row(self, id) then return 'That track is not on Player tracks any more.' end
    if self.reviewWanted then return 'Getting a track from the server...' end
    return self:raceProblem(id, true)
  end

  -- Race on Player tracks: a review run, for fun and to rate the track. The game asks the server for its checkpoints
  -- first, unless it has them.
  function c:reviewTrack(id)
    local problem = self:reviewProblem(id)
    if problem then self.trialFeedback = problem; return false end
    local known = trials.BY_ID[id]
    if known and known.made then return self:raceTrack(id, true) end
    if not (self.mp.trackGet and self.mp:trackGet(id)) then self.trialFeedback = 'Not connected to the server.'; return false end
    self.reviewWanted = { id = id, at = self.clock }
    self.trialFeedback = 'Getting the track from the server...'
    return true
  end

  -- The server's answer to trackGet: { id, def }.
  function c:trackDefReceived(d)
    local want = self.reviewWanted
    if not want or type(d) ~= 'table' or d.id ~= want.id then return end
    self.reviewWanted = nil
    local def = d.def
    if type(def) ~= 'table' or def.id ~= want.id or trials.register({ def }) == 0 then
      self.trialFeedback = 'The server could not send that track. Try again.'
      return
    end
    self.trialFeedback = nil
    self:raceTrack(want.id, true)
  end

  -- Stars for a track the player has finished, not their own: 1 to 5, and the server keeps their last.
  function c:rateTrack(id, stars)
    local t = row(self, id)
    stars = whole(stars, 1, 5)
    if not t or not t.canRate or not stars then return false end
    if not (self.mp.trackRate and self.mp:trackRate({ id = id, stars = stars })) then
      self.trialFeedback = 'Not connected to the server.'
      return false
    end
    t.rated = stars
    self.trialFeedback = 'You gave ' .. t.name .. ' ' .. stars .. (stars == 1 and ' star.' or ' stars.')
    return true
  end

  -- For the Time Trials tab: Player tracks, with what can be pressed on each.
  function c:communityView()
    if not self:trialsOnline() then return nil end
    if self.reviewWanted and self.clock - self.reviewWanted.at > 20 then
      self.reviewWanted, self.trialFeedback = nil, 'No answer from the server. Try again.'
    end
    local list = community(self)
    if not list then return { waiting = true } end
    local out = { tracks = {}, left = list.left, perWeek = list.perWeek }
    for i, t in ipairs(list.tracks) do
      local problem = self:reviewProblem(t.id)
      local copy = {}
      for k, v in pairs(t) do copy[k] = v end
      copy.raceAllowed, copy.problem = problem == nil, problem
      copy.here = (self.trial and self.trial.track == t.id) or nil
      out.tracks[i] = copy
    end
    return out
  end
end

return M
