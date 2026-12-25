-- Keeps the Options, Controls list in order. The game sorts each section by its actions' "order", but some of its own,
-- such as a vehicle's door toggles, have none, and sorting a number against nothing leaves the whole section shuffled:
-- MadMerick's Packhorse had its cyclic axis far below the rest of its controls. This gives those actions a place after
-- all the others. Only the list changes, never what a control does.
local M = {}

M.LAST = 1000          -- the order of an action that has none

-- Gives every action without an order one. Returns the same table.
function M.fill(actions)
  for _, action in pairs(actions or {}) do
    if type(action) == 'table' and type(action.order) ~= 'number' then action.order = M.LAST end
  end
  return actions
end

-- Wraps the game's list of actions, once; again if the game has loaded it afresh. input = core_input_actions.
local wrapped, filled
function M.install(input)
  if type(input) ~= 'table' or type(input.getActiveActions) ~= 'function' or input.getActiveActions == wrapped then return end
  local real = input.getActiveActions
  wrapped = function(...)
    local actions = real(...)
    if actions ~= filled then filled = M.fill(actions) end       -- the game keeps one table until the vehicle changes
    return actions
  end
  input.getActiveActions = wrapped
end

return M
