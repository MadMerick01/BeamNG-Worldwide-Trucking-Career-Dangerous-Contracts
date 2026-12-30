-- merick500Log: writes the Merick 500's ride logs (MadMerick's dirt bike) to the BeamNG user folder. The bike's
-- logger (vehicles/merick500/lua/controller/merick500Logger.lua) sends a chunk of CSV rows about once a second.
-- Chunks are kept in memory and the whole file is written each time, so nothing depends on appending to a file.
local M = {}

local files = {}                  -- path: list of chunks

function M.append(path, chunk, final)
  if type(path) ~= 'string' or not path:match('^/merick500_logs/[%w_%-]+%.csv$') then return false end
  local parts = files[path] or {}
  files[path] = parts
  if chunk and chunk ~= '' then parts[#parts + 1] = chunk end
  local ok = writeFile and writeFile(path, table.concat(parts, '\n') .. '\n')
  if final then files[path] = nil end
  return ok and true or false
end

return M
