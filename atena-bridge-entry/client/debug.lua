-- atena-bridge-entry — CLIENT: Debug launcher entries (F7) for the entry cinematic. Tooling lives in the
-- BRIDGE (headless doctrine: std-entry ships no debug UI); the actual replay fires server-side, gated
-- (can('debug')). Two entries under the 'entry' group:
--   • Replay scene        (action) — play the cinematic once, now.
--   • Auto-replay on restart (toggle, KVP-persisted) — when ON, the scene auto-plays every time this
--     resource (re)starts, so a dev can iterate on the cutscene without re-picking it each restart.
-- ROBUST REGISTRATION (bridge-registration.md §5a): bind hooks ALWAYS; reg() is a no-op until atena is up.

local REPLAY_ID = 'std-entry:replay'
local SKIP_ID   = 'std-entry:skip'
local AUTO_ID   = 'std-entry:autoreplay'
local AUTO_KVP  = 'entry:autoreplay'        -- persists the toggle across restarts (the whole point)

local function atenaUp()  return GetResourceState('atena') == 'started' end
local function autoOn()   return GetResourceKvpInt(AUTO_KVP) == 1 end          -- frag GET_RESOURCE_KVP_INT
local function setAuto(v) SetResourceKvpInt(AUTO_KVP, v and 1 or 0) end        -- frag SET_RESOURCE_KVP_INT
local function fireReplay()    TriggerServerEvent('atena-bridge-entry:replay') end
local function fireSkip()      TriggerServerEvent('atena-bridge-entry:skip') end
local function fireFrom(phase) TriggerServerEvent('atena-bridge-entry:replayFrom', phase) end
-- DEV jump-to-beat entries: replay starting at a later beat so we skip the doctor's intro while iterating.
local FROM = {
    { id = 'std-entry:from-gender', label = 'Replay from: gender', phase = 'gender' },
    { id = 'std-entry:from-sleeve', label = 'Replay from: sleeve bay', phase = 'sleeve' },
}

-- Register both entries (one group per resource under test). The toggle's badge mirrors the KVP value.
local function reg()
    if not atenaUp() then return end
    exports.atena:debugAdd({ id = REPLAY_ID, group = 'entry', label = 'Replay scene', icon = 'play' })
    for _, f in ipairs(FROM) do
        exports.atena:debugAdd({ id = f.id, group = 'entry', label = f.label, icon = 'play' })
    end
    exports.atena:debugAdd({ id = SKIP_ID, group = 'entry', label = 'Skip / cancel scene', icon = 'x' })
    exports.atena:debugAdd({ id = AUTO_ID, group = 'entry', label = 'Auto-replay on restart',
                             icon = 'repeat', toggle = true, value = autoOn() })
end

AddEventHandler('onResourceStart', function(res) if res == 'atena' then reg() end end)   -- reliable cross-resource hook
AddEventHandler('atena:debug:ready', reg)
AddEventHandler('atena:debug:refresh', reg)

-- Initial: once atena is up, register; and if auto-replay is armed, play the scene now (this fires on every
-- (re)start of THIS resource — the dev loop). Small settle delay so atena's session is ready to hold/begin.
CreateThread(function()
    while not atenaUp() do Wait(250) end
    reg()
    if autoOn() then Wait(1500); fireReplay() end
end)

-- Both entries' activation arrives here (debugAdd routes pick AND toggle through atena:debug:invoke <id>).
AddEventHandler('atena:debug:invoke', function(id)
    if id == REPLAY_ID then
        fireReplay()
    elseif id == SKIP_ID then
        fireSkip()
    elseif id == AUTO_ID then
        setAuto(not autoOn())
        exports.atena:debugSet(AUTO_ID, autoOn())   -- badge follows the real (persisted) state
    else
        for _, f in ipairs(FROM) do
            if id == f.id then fireFrom(f.phase); return end   -- replay from a chosen beat
        end
    end
end)
