-- Watch a player live: the player's choice, and their spot sent only while someone watches.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local MPC = require('earthFreight/multiplayer')

-- A server link that keeps what the game sends: { event, body } each.
local function server(io)
  local sent, kept = {}, {}
  local s = MPC.new({ send = function(event, text) sent[#sent + 1] = { event = event, body = kept[text] or text } end,
    encode = function(t) kept[#kept + 1] = t; return '#' .. #kept end, decode = function(t) return t end, io = io or F.io() })
  setmetatable(kept, { __index = function(_, k) return type(k) == 'string' and k:match('^#%d+$') and rawget(kept, tonumber(k:sub(2))) or nil end })
  s.state = 'server'
  function s.count(event)
    local n = 0
    for _, m in ipairs(sent) do if m.event == event then n = n + 1 end end
    return n
  end
  function s.last(event)
    for i = #sent, 1, -1 do if sent[i].event == event then return sent[i].body end end
  end
  return s, sent
end

-- The choice: off until turned on, kept on this PC next to the relocate one.
do
  local io = F.io()
  local s = server(io)
  T.eq(s:watchable(), false, 'nobody can watch you until you turn it on')
  T.eq(s:findable(), true, 'relocating to you stays on')
  s:setWatchable(true)
  s:setFindable(false)
  local again = server(io)
  T.eq(again:watchable(), true, 'the choice is kept for next time')
  T.eq(again:findable(), false, 'and the other one with it')
  T.check(s:receive('wwtcWatch', { on = true, viewers = 2 }), 'the watch count is taken')
  T.eq(s.watch.viewers, 2, 'kept'); T.eq(s.watch.on, true, 'on')
  T.check(s:receive('wwtcWatch', { on = true, viewers = 0 }), 'no viewers')
  T.eq(s.watch.on, false, 'is not watching')
end

-- The game: nothing is sent until someone watches, then the spot every 6 seconds, and nothing once it's turned off.
do
  local c = F.controller()
  c:tick(0.1); c:tick(0.6); c:tick(0.6)
  local s = server()
  c.mp = s
  c.whereSent = nil; c:reportWhere(c.lastSample)
  T.eq(s.last('wwtcWhere').watchable, nil, 'the server hears nobody may watch')
  s:setWatchable(true)
  c:reportWhere(c.lastSample)
  T.eq(s.last('wwtcWhere').watchable, true, 'turning it on tells the server straight away')
  for _ = 1, 20 do c:tick(1) end
  T.eq(s.count('wwtcLive'), 0, 'no spot while nobody watches')
  c:multiplayerEvent('wwtcWatch', { on = true, viewers = 1 })
  T.eq(c:view().liveViewers, 1, 'the dash shows LIVE 1')
  c:tick(0.1)
  local spot = s.last('wwtcLive')
  T.check(spot and spot.latitude and spot.longitude, 'the spot goes to the server')
  T.near(spot.latitude, c.lastSample.latitude, 1e-9, 'exactly where the car is')
  for _ = 1, 12 do c:tick(1) end
  T.eq(s.count('wwtcLive'), 3, 'then every 6 seconds')
  s:setWatchable(false)
  for _ = 1, 12 do c:tick(1) end
  T.eq(s.count('wwtcLive'), 3, 'nothing once the player turns it off')
  T.eq(c:view().liveViewers, nil, 'and LIVE goes from the dash')
end
T.done('watch live')
