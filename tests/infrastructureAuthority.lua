-- Internal boundary only. An online implementation must authenticate the caller
-- independently and atomically commit the debit, asset mutation and receipt.
local M={}
local actions={depot=true,pump=true,buy=true,unload=true,dispense=true,gate=true,
  reserveVehicle=true,returnVehicle=true}
function M.request(service,command,reply)
  if not service or type(service.submit)~='function' then return reply(nil,'offline') end
  if type(command)~='table' or not actions[command.action] or type(command.baseId)~='string'
      or type(command.requestId)~='string' or command.requestId=='' or type(command.revision)~='number' then
    return reply(nil,'invalid')
  end
  return service:submit(command,reply)
end
return M
