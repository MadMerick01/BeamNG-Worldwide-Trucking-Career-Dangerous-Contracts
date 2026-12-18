-- Protecting a career: the server's career only replaces this PC's copy once it is safely written, an old career
-- message can't roll back newer saves, a career that never comes is asked for again, and backups can be restored.
local T = dofile((arg[0]:match('^(.*)[/\\]') or '.') .. '/testlib.lua')
local F = require('fixtures')
local P = require('earthFreight/persistence')
local MP = require('earthFreight/multiplayer')

local SERVER, KEY = string.rep('a', 32), string.rep('b', 32)
local DIR = MP.ROOT .. SERVER .. '/season-1/'

local function saveWith(generation, balance)
  local s = F.save(generation)
  s.progression.balance = balance
  return s
end

-- A game joined to a pretend server: messages are tables passed through as keys, as in test_freight_persistence.
local function session(io)
  local sent, messages = {}, {}
  local function encode(data)
    local key = 'payload-' .. (#messages + 1)
    messages[#messages + 1], messages[key] = key, F.copy(data)
    return key
  end
  local s = MP.new({ io = io, encode = encode, decode = function(key) return messages[key] end,
    send = function(event, text) sent[#sent + 1] = { event = event, text = text } end })
  s:start(0)
  local function career(save, id)
    local text = encode({ key = KEY, season = 1, save = save })
    local ok
    for _, frame in ipairs(MP.frames(id or 1, text)) do ok = s:receive('wwtcCareer', frame) end
    return ok
  end
  local function joins()
    local n, last = 0, nil
    for _, m in ipairs(sent) do if m.event == 'wwtcJoin' then n, last = n + 1, messages[m.text] end end
    return n, last
  end
  T.check(s:receive('wwtcServer', encode({ v = 1, server = SERVER, season = 1 })), 'the server answers')
  return s, career, joins, sent
end

-- Bug: a failed write of the server's career deleted both save slots first, leaving an unreadable career.
do
  local io = F.io({ [DIR .. 'save-a.json'] = saveWith(4, 5000), [DIR .. 'save-b.json'] = saveWith(3, 4000) })
  local s, career, joins = session(io)
  io.writeFails = true
  T.check(career(saveWith(6, 9000)), 'the career arrives')
  T.eq(s.state, 'waiting', 'but it could not be written, so the game keeps waiting')
  T.eq(s:waitingProblem(0), 'write_failed', 'and says why')
  io.writeFails = false
  T.eq(io.files[DIR .. 'save-a.json'].generation, 4, 'save-a is untouched')
  T.eq(io.files[DIR .. 'save-b.json'].generation, 3, 'save-b is untouched')
  T.eq(io.files[DIR .. MP.INCOMING], nil, 'the half-written copy is cleared away')
  -- It asks again, and the second time the write works.
  local before = joins()
  s:tick(MP.JOIN_EVERY + 1)
  local after, join = joins()
  T.eq(after, before + 1, 'the join is sent again')
  T.eq(join.retry, true, 'marked as a retry')
  T.check(career(saveWith(6, 9000), 2), 'the career comes again')
  T.eq(s.state, 'server', 'and is in')
  T.eq(io.files[DIR .. 'save-a.json'].generation, 6, 'save-a is the server career')
  T.eq(io.files[DIR .. 'save-b.json'], nil, 'the old second slot is gone')
  local store = MP.store(s, io)
  local loaded = store:load()
  T.eq(loaded.progression.balance, 9000, 'the server career loads')
  T.eq(store.backups[1].generation, 4, 'the copy this PC had is kept as a backup')
  T.eq(store.backups[1].why, 'server', 'marked as from before the server career')
end

-- A career the server sent that this game can't read leaves this PC's copy alone and isn't asked for again.
do
  local io = F.io({ [DIR .. 'save-a.json'] = saveWith(2, 300) })
  local s, career, joins = session(io)
  local broken = saveWith(5, 100); broken.progression.balance = -7
  career(broken)
  T.eq(s.state, 'waiting', 'an unreadable server career is not used')
  T.eq(s:waitingProblem(0), 'bad_save', 'and the HUD is told why')
  T.eq(io.files[DIR .. 'save-a.json'].progression.balance, 300, 'this PC keeps its copy')
  local before = joins()
  s:tick(MP.JOIN_EVERY * 3)
  T.eq(joins(), before, 'and the same career is not asked for again')
end

-- Bug: an old career message arriving again after joining rolled back newer saves (generation 3 to 2).
do
  local io = F.io()
  local s, career = session(io)
  T.check(career(saveWith(2, 1000)), 'the career arrives')
  local store = MP.store(s, io)
  local profile = assert(store:load())
  local saved = assert(store:save(profile))
  T.eq(saved.generation, 3, 'a save made in game')
  T.check(s:receive('wwtcSaved', '{"ok":true}') ~= nil, 'handled')
  T.eq(career(saveWith(2, 1000), 7), false, 'the old career sent again is ignored')
  local again = MP.store(s, io):load()
  T.eq(again.generation, 3, 'the newer save stays')
end

-- Bug: the server answered but the career never came, and the game waited for ever.
do
  local io = F.io()
  local s, career, joins = session(io)
  T.eq(joins(), 1, 'joined once')
  s:tick(MP.JOIN_EVERY - 1)
  T.eq(joins(), 1, 'not asked again too soon')
  T.eq(s:waitingProblem(), nil, 'nothing to say yet')
  s:tick(MP.JOIN_EVERY)
  T.eq(joins(), 2, 'asked again')
  s:tick(MP.CAREER_SLOW)
  T.eq(s:waitingProblem(), 'slow', 'the HUD says it is still asking')
  local t = MP.CAREER_SLOW
  while t <= 700 do t = t + 1; s:tick(t) end
  local n = joins()
  T.check(n >= MP.JOIN_FOR / MP.JOIN_EVERY - 1, 'it kept asking (' .. n .. ' joins)')
  T.eq(s:waitingProblem(), 'lost', 'then asks the player to join again')
  s:tick(800)
  T.eq(joins(), n, 'and stops asking')
  T.check(career(saveWith(2, 50)), 'a career that comes late is still taken')
  T.eq(s.state, 'server', 'and the game carries on')
  T.eq(s:waitingProblem(), nil, 'with nothing left to say')
end

-- Backups: one at the first save of a session, one every BACKUP_EVERY seconds, the oldest dropped after BACKUPS.
do
  local clock = 1000
  local io = F.io()
  local function store()
    local st = P.new(io, nil, function() return clock end)
    st:load()
    return st
  end
  local st = store()
  local first = assert(st:save(saveWith(1, 100)))
  T.eq(#st.backups, 0, 'a brand new career has nothing to back up yet')
  st = store()
  assert(st:save(saveWith(1, 200)))
  T.eq(#st.backups, 1, 'the next session keeps the career it started with')
  T.eq(st.backups[1].balance, first.progression.balance, 'as it was then')
  T.eq(st.backups[1].why, 'session', 'marked as the start of a session')
  T.eq(st.backups[1].at, 1000, 'with when it was kept')
  assert(st:save(saveWith(1, 300)))
  T.eq(#st.backups, 1, 'not every save is backed up')
  clock = clock + P.BACKUP_EVERY
  assert(st:save(saveWith(1, 400)))
  T.eq(#st.backups, 2, 'one more after BACKUP_EVERY seconds')
  T.eq(st.backups[1].why, 'timed', 'kept during play')
  for i = 1, 10 do
    clock = clock + P.BACKUP_EVERY
    assert(st:save(saveWith(1, 400 + i)))
  end
  T.eq(#st.backups, P.BACKUPS, 'never more than BACKUPS')
  T.eq(st.backups[1].balance, 410, 'the newest is kept')
  T.check(st.backups[P.BACKUPS].balance > 200, 'the oldest went first')

  -- Restore: the career now is kept first, then the backup is written as the next save.
  local now = st.current
  local pick = st.backups[3]
  local restored = assert(st:restore(pick.id))
  T.eq(restored.progression.balance, pick.balance, 'the backup is the career again')
  T.eq(restored.generation, now.generation + 1, 'written as the next save, so it loads')
  T.eq(st.backups[1].balance, now.progression.balance, 'the career before the restore is a backup')
  T.eq(st.backups[1].generation, now.generation, 'once, even when that save was already backed up')
  T.eq(store():load().progression.balance, pick.balance, 'and it loads after a restart')
  -- Restoring again straight away keeps the restored career too.
  local undo = assert(st:restore(st.backups[1].id))
  T.eq(undo.progression.balance, now.progression.balance, 'a restore can be undone')
  T.eq(st.backups[1].why, 'restore', 'the career before it is kept, marked as from before a restore')
  T.eq(st.backups[1].balance, pick.balance, 'with its money')
  T.eq(select(2, st:restore('backup-99')), 'backup_unreadable', 'a backup that is not there is refused')
  T.eq(select(2, st:restore('../save-a')), 'backup_unreadable', 'and so is anything else')
end

-- An unreadable save still leaves the backups, which can be restored.
do
  local io = F.io()
  local st = P.new(io); st:load(); assert(st:save(saveWith(1, 700)))
  st = P.new(io); st:load(); assert(st:save(saveWith(1, 800)))
  io.files[P.DIRECTORY .. 'save-a.json'] = 'broken'; io.files[P.DIRECTORY .. 'save-b.json'] = 'broken'
  st = P.new(io)
  local save, why = st:load()
  T.eq(save, nil, 'the save cannot be read'); T.eq(why, 'unreadable', 'and says so')
  T.eq(#st.backups, 1, 'the backup is still there')
  local restored = assert(st:restore(st.backups[1].id))
  T.eq(restored.progression.balance, 700, 'and restores')
end

-- The start page: Backups with Restore, asked once, and not on a trucking server.
do
  local c, io = F.controller()
  c:tick(0.1); c:addMoney(10000); T.check(c:manualSave(), 'saved')
  T.eq(c:view().backups, nil, 'no backups on a new career')
  -- New game keeps the career as it was.
  c:newGame(); T.check(c:newGame(), 'new game')
  local v = c:view()
  T.check(v.backups and #v.backups == 1, 'the career before New game is a backup')
  T.eq(v.backups[1].why, 'new_game', 'marked as from before New game')
  local id, money = v.backups[1].id, v.backups[1].balance
  T.check(money > v.balance, 'with the money it had')
  T.check(not c:restoreBackup(id), 'the first press asks')
  T.eq(c:view().restoreArmed, id, 'asking')
  T.check(c:view().restoreFeedback:find('Yes, restore', 1, true) ~= nil, 'and says how to confirm')
  T.check(c:cancelRestore(), 'Keep my game'); T.eq(c:view().restoreArmed, nil, 'no longer asking')
  T.check(not c:restoreBackup('backup-9'), 'a backup not listed is refused')
  c:restoreBackup(id)
  T.check(c:restoreBackup(id), 'the second press restores')
  c:tick(0.1)
  T.eq(c:view().balance, money, 'the money is back')
  T.eq(c.mode, 'resume', 'and the player carries on from that save')
  T.eq(#c:view().backups, 2, 'the new game is a backup too, so the restore can be undone')
  -- On a trucking server the career is the server's: no Backups.
  c.mp = { state = 'server', ready = function() return true end, waitingProblem = function() return nil end,
    unconfirmed = function() return nil end }
  T.eq(c:view().backups, nil, 'no backups online on a trucking server')
  c.mp = nil
end

-- The HUD says why the server's career is late.
do
  local c = F.controller()
  c:tick(0.1)
  c.error, c.state = 'mp_waiting', 'ERROR'
  c.mp = { state = 'waiting', ready = function() return false end, waitingProblem = function() return 'lost' end, tick = function() end }
  T.check(c:view().sessionStatus:find('join again', 1, true) ~= nil, 'a career that never came asks to join again')
  c.mp.waitingProblem = function() return nil end
  T.check(c:view().sessionStatus:find('Getting your trucking career', 1, true) ~= nil, 'the usual message otherwise')
  c.mp = nil
end

T.done('Save protection')
