-- TrialShield (Dauntless 1.14.7, UE4SS Lua mod + trialshield.dll) - TEST BUILD
--
-- In a trial, every player gets the full shield of each of these sources they wear, on the start platform, and it
-- is topped up once more when the fight starts, without using anything (v11: only the gear that is worn):
--   Skarn's Defiance (lantern)   600   (the game: +30 per tick, priority 10, 25 s, at most 600)
--   Frostwulf weapon unique      600   (the game: +125 per geyser, priority 50, 25 s, at most 600)
--   Conservation cell            500   (the game: +40 per tick, priority 50, 60 s, at most 500)
--   Bastion                      500   (the game: +25 per proc, priority 50, 25 s, at most 500; v7, Dec 18)
--                                      (Revenant and the other omnicells give no shield)
-- How the helper sees what is worn: native\trialshield.cpp, "which gear is worn".
-- Bastion's +15% makes every gain bigger but does not raise any limit (ShieldWatch v11 log, Dec 18).
--
-- How (v6). The shield is given by the game's own shieldable_bpc_C:AddShield, called exactly as the game's
-- abilities call it (ShieldWatch v10 logs, Dec 17), with the source's tag and its limit as the amount. The game
-- clamps every source to its own limit, so using the lantern, cell or weapon on the platform adds nothing more.
-- UE4SS 3.0.1 cannot pass the tag container that call needs (LuaUObject.cpp push_structproperty /
-- push_arrayproperty at v3.0.1), so the call is made by trialshield.dll (source in native\trialshield.cpp), which
-- this script loads with package.loadlib and runs from the trial-state hook, on the game thread.
-- v5 wrote shield entries into ShieldData itself: they filled each source's limit without giving any shield, so
-- the real shields were clamped to nothing. v6 writes nothing itself.
--
-- Runs in the game and in the server copy (the server decides shields, the game shows them). It does nothing until
-- a trial's state changes. No hotkeys.

local VERSION = "TrialShield v13"

local GRANT_STATES = { [2] = true, [3] = true }   -- 2 = control on the start platform, 3 = the fight starts
local END_STATES = { [4] = true, [5] = true }

local IsServer = os.getenv("D1147_SERVER") == "1"
local Role = IsServer and ("server-" .. (os.getenv("D1147_PORT") or "?")) or "game"

local function Log(fmt, ...)
    local ok, s = pcall(string.format, fmt, ...)
    if not ok then s = fmt end
    print("[TrialShield] " .. s .. "\n")
end
local function Get(f) local ok, v = pcall(f); if ok then return v end; return nil end
local function ErrText(e)
    if type(e) == "string" then return e end
    return "error (" .. type(e) .. ")"
end

---------------------------------------------------------------- the native helper
-- The folder of this mod: from this script's own path (...\Mods\TrialShield\Scripts\main.lua).
local function ModDir()
    local src = Get(function() return debug.getinfo(1, "S").source end) or ""
    src = src:gsub("^@", ""):gsub("/", "\\")
    local dir = src:match("^(.*)\\[Ss]cripts\\[^\\]+$")
    if dir and dir ~= "" then return dir end
    return nil
end

local Grant, DllPath = nil, nil
local function LoadHelper()
    local tried = {}
    local candidates = {}
    local dir = ModDir()
    if dir then candidates[#candidates + 1] = dir .. "\\trialshield.dll" end
    candidates[#candidates + 1] = "Mods\\TrialShield\\trialshield.dll"
    candidates[#candidates + 1] = "ue4ss\\Mods\\TrialShield\\trialshield.dll"
    for _, path in ipairs(candidates) do
        local f = io.open(path, "rb")
        if f then
            f:close()
            local fn, err = package.loadlib(path, "ts_grant")
            if fn then Grant, DllPath = fn, path; return true end
            tried[#tried + 1] = path .. " (" .. tostring(err) .. ")"
        else
            tried[#tried + 1] = path .. " (not there)"
        end
    end
    Log("trialshield.dll NOT loaded, no shield will be given. Tried: %s", table.concat(tried, "; "))
    return false
end

local function Report()
    if not DllPath then return end
    local f = io.open(DllPath:gsub("[^\\]+$", "") .. "trialshield-" .. Role .. ".txt", "rb")
    if not f then Log("  (no report from trialshield.dll)"); return end
    for raw in f:lines() do
        local line = raw:gsub("\r$", "")
        if line ~= "" then Log("  %s", line) end
    end
    f:close()
end

local function GrantAll(why)
    if not Grant then Log("%s: trialshield.dll not loaded, nothing given", why); return end
    local ok, err = pcall(Grant)
    if not ok then Log("%s: trialshield.dll FAILED: %s", why, ErrText(err)); return end
    Log("%s (%s):", why, Role)
    Report()
end

---------------------------------------------------------------- trial states
-- What the game sends with a trial state change: its numbers (the old and the new state).
local function NumbersOf(args)
    local nums = {}
    for _, p in ipairs(args) do
        local v = Get(function() return p:get() end)
        if type(v) == "userdata" then v = Get(function() return v:GetValue() end) or v end
        if type(v) == "number" then nums[#nums + 1] = math.floor(v + 0.5) end
    end
    return nums
end

-- v11/v12: the Conservation cell's and the Frostwulf weapon's effects are made a moment after control on the
-- platform (v10 gear check, Dec 18), so the platform grant is repeated 3 s and 8 s later, while the trial is still
-- on the platform. v11 timed that with ExecuteWithDelay: its callback runs on UE4SS's own thread, at the same time
-- as the game thread's Lua, and the game stopped right then (Dec 18 log ends 1 s after the platform grant). v12
-- times it from the player character's tick, which runs on the game thread; this mod runs no Lua on UE4SS's
-- thread once a trial has started.
local Platform = nil        -- os.time() when the platform phase began, nil once the fight starts
local Rechecks = { 3, 8 }   -- seconds after the platform grant
local NextRecheck = 1
local TICK = "/Game/Blueprints/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceiveTick"
local TickHooked = false
local Queued = false
local function OnTick()
    if not Platform or Queued then return end
    local at = Rechecks[NextRecheck]
    if not at or os.time() - Platform < at then return end
    NextRecheck = NextRecheck + 1
    -- v13: the tick only notices that it is time. The grant itself is queued with ExecuteInGameThread, which UE4SS
    -- runs from its ProcessEvent hook on this same game thread, the place where the trial-state grants run (they
    -- never crashed). v12 granted inside the tick, a blueprint script hook, and the game crashed right after
    -- (Dec 18 log 22dab26b: game copy, 3 s recheck).
    Queued = true
    local okQ = pcall(ExecuteInGameThread, function()
        Queued = false
        if not Platform then return end
        local okG, errG = pcall(GrantAll, string.format("platform recheck after %d s", at))
        if not okG then Log("grant FAILED: %s", ErrText(errG)) end
    end)
    if not okQ then Queued = false end
end
local function StartRechecks()
    -- v13: only the server copy rechecks. The game copy shows the server's shield anyway (Dec 18 log: the game had
    -- 1700 before its own recheck ran), and its recheck is where the game crashed.
    if not IsServer then return end
    Platform, NextRecheck = os.time(), 1
    if TickHooked then return end
    -- registered here, from the trial hook (game thread), the first time a platform is reached
    local ok, err = pcall(function() RegisterHook(TICK, function() pcall(OnTick) end) end)
    TickHooked = ok
    if not ok then Log("platform rechecks off: player tick not hookable (%s)", ErrText(err)) end
end

local HOOK = "/Script/Archon.ArenaGameStateComponent:MulticastArenaStateChanged"
local Hooked, Tries = false, 0
local LastArena, Changes = nil, 0   -- per trial (arena state component): how many state changes so far
LoopAsync(2000, function()
    if Hooked then return true end
    Tries = Tries + 1
    local ok, err = pcall(function()
        RegisterHook(HOOK, function(self, ...)
            local args = { ... }
            pcall(function()
                local nums = NumbersOf(args)
                local arena = Get(function() return self:get():GetFullName() end) or "?"
                if arena ~= LastArena then LastArena, Changes = arena, 0 end
                Changes = Changes + 1
                local grant, ended = false, false
                for _, v in ipairs(nums) do
                    if END_STATES[v] then ended = true end
                    if GRANT_STATES[v] then grant = true end
                end
                local txt = {}
                for i, v in ipairs(nums) do txt[i] = tostring(v) end
                if #nums == 0 then grant = Changes <= 3 end   -- states not readable: the first changes are platform and fight start
                Log("trial state change %d (%s): %s", Changes, Role, #txt > 0 and table.concat(txt, ", ") or "state not readable")
                local onPlatform = (nums[#nums] == 2)
                if not onPlatform then Platform = nil end
                if grant and not ended then
                    local okG, errG = pcall(GrantAll, #txt > 0 and ("trial state " .. table.concat(txt, " -> ")) or ("trial state change " .. Changes))
                    if not okG then Log("grant FAILED: %s", ErrText(errG)) end
                end
                if onPlatform and not ended then StartRechecks() end
            end)
        end)
    end)
    if not ok then
        if Tries % 15 == 0 then Log("trial hook not ready yet (try %d): %s", Tries, tostring(err)) end
        return false
    end
    Hooked = true
    LoadHelper()
    Log("%s ready in the %s (%s): full shield on the trial platform and at the fight start%s", VERSION, IsServer and "server copy" or "game", Role, DllPath and (", helper " .. DllPath) or "")
    return true
end)
