-- atena-bridge-entry — SERVER: wire std-entry into atena's spawn flow + fill its seams. ROBUST
-- REGISTRATION (bridge-registration.md §5a): NO permanent top-of-file bail — bind every handler always,
-- gate each cross-resource call at call-time, re-arm on (re)start of atena/std-entry. The entry sequence
-- plays during atena's pre-spawn hold: hold the spawn, drop the player into a private bucket, begin the
-- scene; when std-entry says the scene ended, release the bucket and the spawn so atena spawns them for real.

local HOLD = 'entry'   -- the named spawn-hold this bridge places/clears (atena Players.holdSpawn/releaseSpawn)

local function entryUp() return GetResourceState('std-entry') == 'started' end
local function atenaUp() return GetResourceState('atena') == 'started' end

-- Narrate the entry/spawn flow into atena's log (std-entry stays headless — the bridge is the only layer that
-- logs). Gated at call-time; a transient (atena mid-restart) just drops the line. tag groups it in docker.
local function logFlow(level, msg)
    if atenaUp() then pcall(function() exports.atena:log(level, 'entry', msg) end) end
end

-- Fill std-entry's seams with atena's policy (authorizer + centralized inbound guard). pcall + state-guard:
-- a re-arm can fire while std-entry's export host is mid-restart (the call would throw a transient error).
local function arm()
    if not entryUp() or not atenaUp() then return end
    pcall(function()
        exports['std-entry']:setAuthorizer(function(src, action) return exports.atena:can(src, action) end)
        exports['std-entry']:setGuard(function(opts, src, args) return exports.atena:checkInbound(opts, src, args) end)
        -- claim spawn delegation: atena must NOT auto-spawn anyone — the entry char-select/intro owns the
        -- spawn and releases it via spawnPlayer at sceneEnded. Re-armed on every atena/std-entry (re)start.
        exports.atena:setSpawnDelegated(true)
    end)
end

-- atena's pre-spawn dispatch (synchronous): place the hold NOW so atena's prepare() loop waits for us, put
-- the player in a private bucket (isolated cinematic), and start the scene. Guard std-entry being down — then
-- we simply don't intercept and atena spawns normally.
AddEventHandler('atena:player:preSpawn', function(src)
    -- CEDE to the join conductor: when atena-bridge-charselect is present it OWNS the pre-spawn decision
    -- (entry-vs-select) and drives entry itself (via std-entry:begin) only on the create routes. Without it,
    -- entry stays the standalone join flow it was — backward-compat, this auto-begin runs as before.
    if GetResourceState('atena-bridge-charselect') == 'started' then return end
    if not entryUp() or not atenaUp() then return end
    pcall(function()
        exports.atena:holdSpawn(src, HOLD)
        exports.atena:bucketAcquire(src)
        exports['std-entry']:begin(src)
    end)
end)

-- Relay each beat transition to THIS player's CEF so MNEME's subtitle tracks the scene (presentation only).
AddEventHandler('std-entry:phaseChanged', function(src, phase)
    TriggerClientEvent('atena-bridge-entry:beat', src, phase)
end)

-- RE-SLEEVE → make the REAL spawn use the chosen body. Fires BEFORE sceneEnded (so atena's doSpawn picks up
-- the model). setModel makes atena spawn the chosen freemode model; we stash the appearance blob and paint it
-- onto the spawned ped on atena:player:spawned (SET_PLAYER_MODEL resets components, so the face goes on after).
local pendingSleeve = {}   -- [src] = appearance blob, applied once the player actually spawns
AddEventHandler('std-entry:resleeveComplete', function(src, gender, blob)
    if not atenaUp() then return end
    pendingSleeve[src] = blob
    local model = (Bridge.sleeveModel and Bridge.sleeveModel[gender]) or 'mp_m_freemode_01'
    pcall(function() exports.atena:setModel(src, model) end)
end)
AddEventHandler('atena:player:spawned', function(src)
    local blob = pendingSleeve[src]
    if not blob then return end
    pendingSleeve[src] = nil
    TriggerClientEvent('atena-bridge-entry:applySleeve', src, blob)   -- bridge client paints it on the new ped
end)
AddEventHandler('playerDropped', function() pendingSleeve[source] = nil end)

-- The client finished painting the re-sleeve onto the new ped. If the spawn was GATED (the create flow spawns
-- the player HIDDEN so the bare base ped is never seen), this is the cue to REVEAL: atena drops the private
-- bucket + shows + fades the player in. Idempotent server-side — a non-gated spawn just no-ops. Net inbound →
-- guarded (rate); acts on `source` only (a player reveals only itself). Mirrors atena-bridge-custodia:applied.
RegisterNetEvent('atena-bridge-entry:applied')
AddEventHandler('atena-bridge-entry:applied', function()
    local src = source
    if atenaUp() and not exports.atena:checkInbound({ name = 'atena-bridge-entry:applied', rate = 500 }, src, {}) then return end
    if not atenaUp() then return end
    logFlow('info', ('reveal fired for src %d'):format(src))
    pcall(function() exports.atena:revealPlayer(src) end)
end)

-- Scene finished: clear the subtitle, return the player to the shared world, release the spawn → atena
-- spawns them for real (as the chosen sleeve — model set above; face applied on spawned). bucket back to 0 first.
AddEventHandler('std-entry:sceneEnded', function(src, _sleeveId)
    TriggerClientEvent('atena-bridge-entry:beat', src, nil)
    if not atenaUp() then return end
    pcall(function()
        exports.atena:bucketRelease(src)                       -- back to the shared world first
        exports.atena:releaseSpawn(src, HOLD)                  -- clear our named hold (tidiness)
        -- EXPLICIT GATED spawn at the entry-chosen point: this is the only path that spawns a delegated player,
        -- and it runs AFTER resleeveComplete set the model, so atena's doSpawn uses the chosen sleeve. gate=true
        -- lands the new ped HIDDEN (black until reveal) so the base-ped model swap is never seen; applySleeve
        -- paints the face on atena:player:spawned and signals applied → atena revealPlayer fades it in. Falls back
        -- to atena's point if Bridge.spawn unset.
        exports.atena:spawnPlayer(src, Bridge.spawn, true)
    end)
    logFlow('info', ('scene ended src %d -> gated spawn'):format(src))
end)

-- DEBUG (gated): replay the entry cinematic on demand for the requester. Re-begins the scene; the normal
-- sceneEnded path tears it down. The player is already in-world, so the spawn release at the end is a
-- harmless no-op. Net inbound → atena's centralized guard (rate) + can('debug') deny-by-default.
RegisterNetEvent('atena-bridge-entry:replay')
AddEventHandler('atena-bridge-entry:replay', function()
    local src = source
    if not entryUp() or not atenaUp() then return end
    if not exports.atena:checkInbound({ name = 'atena-bridge-entry:replay', rate = 2000 }, src, {}) then return end
    if not exports.atena:can(src, 'debug') then return end
    pcall(function()
        exports.atena:bucketAcquire(src)
        exports['std-entry']:begin(src)
    end)
end)

-- DEBUG (gated): replay the cinematic starting at a NAMED beat (skip the lead-up). Lets a dev iterate on a
-- later beat (e.g. the sleeve bay) without sitting through the doctor's intro every time. Same guard as replay.
RegisterNetEvent('atena-bridge-entry:replayFrom')
AddEventHandler('atena-bridge-entry:replayFrom', function(phase)
    local src = source
    if not entryUp() or not atenaUp() then return end
    if not exports.atena:checkInbound({ name = 'atena-bridge-entry:replayFrom', rate = 2000, schema = { { 'string', max = 24 } } }, src, { phase }) then return end
    if not exports.atena:can(src, 'debug') then return end
    pcall(function()
        exports.atena:bucketAcquire(src)
        exports['std-entry']:beginAt(src, phase)
    end)
end)

-- DEBUG (gated): skip/cancel the running scene NOW. finish() fires the normal sceneEnded path (subtitle
-- cleared, bucket released, spawn released → atena spawns them for real), so this both skips the intro
-- mid-play and cancels a replay. Same guard as replay: centralized rate guard + can('debug') deny-by-default.
RegisterNetEvent('atena-bridge-entry:skip')
AddEventHandler('atena-bridge-entry:skip', function()
    local src = source
    if not entryUp() or not atenaUp() then return end
    if not exports.atena:checkInbound({ name = 'atena-bridge-entry:skip', rate = 1000 }, src, {}) then return end
    if not exports.atena:can(src, 'debug') then return end
    pcall(function() exports['std-entry']:finish(src) end)
end)

arm()
AddEventHandler('onResourceStart', function(res) if res == 'atena' or res == 'std-entry' then arm() end end)
