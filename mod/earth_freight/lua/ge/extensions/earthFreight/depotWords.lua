-- What the depot screens say, in plain English. The placement checks (depotPlacement.lua, depotRoad.lua, ...) explain
-- themselves in engineer's terms, which the game log keeps; this turns them into what a player needs to know and do,
-- for the HUD (depotController's infrastructureView). Anything it doesn't know passes through unchanged.
local M = {}

local LOADING = 'The map is still loading here. Give it a moment, or bring the yard closer to your truck.'
local NO_ROAD = 'No driveway reaches a road from here. Turn the yard so a gate faces a nearby road, or try flatter ground.'

-- Whole messages, as the checks write them.
local EXACT = {
  -- Placing.
  ['Checking the depot footprint...'] = 'Checking this spot...',
  ['Checking the moving footprint...'] = 'Checking this spot...',
  ['Checking the new layout...'] = 'Checking the new layout...',
  ['Site is ready to develop.'] = 'It fits here.',
  ['Scenery needs inspection. Confirm to try reversible clearance and recheck collision.'] =
    'It fits, but trees or objects may be in the way. Press the button below to clear them and check again.',
  ['Clearing the site and checking collision...'] = 'Clearing the ground and checking it...',
  ['Verifying the new foundation collision.'] = 'Building your yard...',
  ['The slab or a driveway would obstruct a road.'] = 'It would block a road. Move it off the road.',
  ['The foundation would obstruct an existing road.'] = 'It would block a road. Move it off the road.',
  ['Standard ramp would obstruct an existing road.'] = 'A driveway would block a road. Move or turn the yard.',
  ['The footprint overlaps a mapped building.'] = 'A building is in the way. Move or turn the yard.',
  ['Move the marked vehicle clear of the slab and driveways.'] = 'A vehicle is in the way. Move it out of the marked area.',
  ['Move closer to the depot or place it ahead of you.'] = 'Too far from your truck. Bring the yard closer.',
  ['Building coverage unavailable or incomplete. Move and retry.'] = 'The buildings here haven\'t loaded yet. Move a little and try again.',
  ['The entire site including ramps must fit inside your base circle.'] =
    'The whole yard, driveways included, has to fit inside your base circle.',
  ['Leave clearance around the other installation.'] = 'Too close to your fuel station or your old yard. Leave a gap.',
  ['Waiting for your base circle.'] = 'Waiting for your base circle...',
  ['Choose a location clear of the old depot.'] = 'Pick a spot clear of your old yard.',
  ['Invalid entrance geometry.'] = NO_ROAD,
  ['No safe vehicle access. Try moving clear of obstacles.'] = NO_ROAD,
  ['Protected scenery remains in the footprint. Move clear of the marked object.'] =
    'Something that can\'t be cleared is in the way. Move the yard off the marked object.',
  ['Earth could not anchor the depot here. Adjust the position and retry.'] = 'Couldn\'t build here. Move the yard a little and try again.',
  ['The depot mesh could not be registered. Adjust the position or retry. See the game log for details.'] =
    'Couldn\'t build here. Move the yard a little and try again.',
  ['Earth moved the world frame during construction. Confirm the site again.'] = 'The map shifted while building. Press the button below again.',
  ['A vehicle entered the construction area.'] = 'A vehicle drove into the yard while it was building. Move it out and press Buy again.',
  ['The new foundation did not register supporting collision. Adjust the site and retry.'] =
    'The new ground didn\'t settle. Move the yard a little and try again.',
  ['Station reconstruction failed. Original depot retained.'] = 'Couldn\'t move the fuel station, so your old yard stays as it was.',
  ['Parked vehicles still in use.'] = 'Put away or drive off the trailers you took out first.',
  -- Before placing.
  ['Physical depots are not available in this game.'] = 'Depots aren\'t available in this game.',
  ['An active owned base is required.'] = 'You need a base of your own first. A depot goes inside its circle.',
  ['Purchase a physical depot first.'] = 'Build your depot first.',
  ['Fuel facility already installed.'] = 'Your fuel station is already built.',
  ['You already own a depot here.'] = 'You already have a depot.',
  ['Finish your current vehicle operation first.'] = 'Finish what you\'re doing with your car first.',
  ['Insufficient funds.'] = 'You don\'t have enough money for this.',
  ['Stay near your vehicle.'] = 'Stay near your truck.',
  ['Stop to place the depot.'] = 'Stop your truck first.',
  ['Waiting for a valid position.'] = 'Waiting for your position...',
  ['No fuel socket on this layout.'] = 'This layout has no room for a fuel station.',
  ['Approach the depot and wait for collision checks.'] = 'Drive to your depot and wait a moment for it to load.',
  ['Clear vehicles from the station beside the shed.'] = 'Move vehicles off the fuel station spot beside the shed.',
  -- Moving or rebuilding.
  ['Install a current layout before relocation.'] = 'This older yard can\'t be moved. Change its layout instead.',
  ['Finish the driveway rebuild first.'] = 'Wait for the driveway rebuild to finish.',
  ['Finish the fuel replenishment before relocation.'] = 'Deliver the fuel you\'re hauling home first.',
  ['Finish fleet retrieval or trailer parking first.'] = 'Finish parking or taking out a trailer first.',
  ['Finish freight, refuelling and rig operations before moving.'] = 'Finish your job, refuelling and hitching first.',
  ['Finish retrieving or uncoupling parked vehicles.'] = 'Finish taking out or unhitching parked trailers first.',
  ['Leave the old foundation before moving it.'] = 'Drive off the old yard before moving it.',
  ['Move active vehicles off the old foundation and approaches.'] = 'Move vehicles off the old yard and its driveways.',
}

-- Messages that start the same way (they add a gate's name or details).
local STARTS = {
  { 'Ready with road access', 'It fits, with a driveway to the road.' },
  { 'Ready with off-road ramp', 'It fits, with a ramp onto open ground but no road. You can still build it.' },
  { 'Waiting', LOADING }, { 'Loading', LOADING }, { 'Checking ground', LOADING },
  { 'Road shoulder unavailable', NO_ROAD }, { 'Unsafe driveway', NO_ROAD }, { 'No suitable road connection', NO_ROAD },
  { 'No safe link', NO_ROAD }, { 'Uneven ground', NO_ROAD }, { 'Road shoulder elevation', NO_ROAD },
  { 'The road connection has', NO_ROAD },
  { 'Road connection cross slope is too steep', 'Too steep for a driveway here. Try flatter ground or turn a gate towards the road.' },
  { 'The road connection is too steep', 'Too steep for a driveway here. Try flatter ground or turn a gate towards the road.' },
  { 'Clear the saved yard and ramps', 'A vehicle is parked where the yard goes. Move it out and the yard builds itself.' },
  { 'Construction interrupted', 'Building stopped. Check your parked car and press Place depot again.' },
  { 'The clearance check did not finish', 'Couldn\'t finish clearing the ground. Move clear of the marked area and press Buy again.' },
}

-- A placement or depot message as the player should read it.
function M.say(text)
  if type(text) ~= 'string' or text == '' then return text end
  if EXACT[text] then return EXACT[text] end
  for _, s in ipairs(STARTS) do
    if text:sub(1, #s[1]) == s[1] then return s[2] end
  end
  return text
end

-- What a built depot is doing, from depotPlacement's state.
local STATES = {
  out_of_range = 'Your yard appears when you drive within about a kilometre of it.',
  waiting_for_player = 'Your yard appears when you drive within about a kilometre of it.',
  waiting_for_earth_frame = 'Building your yard as the map loads...',
  waiting_for_collision_terrain = 'Building your yard as the map loads...',
  waiting_for_road_safety_check = 'Building your yard as the map loads...',
  checking_collision = 'Building your yard as the map loads...',
  retrying_collision = 'Building your yard as the map loads...',
  vehicle_in_unbuilt_footprint = 'A vehicle is parked where the yard goes. Move it out and the yard builds itself.',
  protected_road_in_saved_footprint = 'A road now runs through your yard. Move the depot to fix it.',
  construction_failed = 'Couldn\'t build your yard just now. It tries again by itself.',
  waiting_for_station = 'Building your fuel station...',
}
function M.state(state)
  if state == nil or state == 'no_depot' then return nil end
  if state == 'ready' then return 'Your yard is built and ready.' end
  if STATES[state] then return STATES[state] end
  -- Any other code is the yard still loading: never show a code to a player.
  if type(state) == 'string' and state:match('^[a-z_]+$') then return 'Building your yard as the map loads...' end
  return M.say(state)
end

return M
