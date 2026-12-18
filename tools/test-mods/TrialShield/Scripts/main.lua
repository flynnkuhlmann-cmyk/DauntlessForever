-- TrialShield 1.0 (Dauntless 1.14.7, UE4SS Lua mod + trialshield.dll)
--
-- In a trial, every player starts with the full shield of each shield source they wear, given on the start
-- platform and topped up once more when the fight starts, without using anything:
--   Skarn's Defiance (lantern)   600   (the game: +30 per tick, priority 10, 25 s, at most 600)
--   Frostwulf weapon unique      600   (the game: +125 per geyser, priority 50, 25 s, at most 600)
--                                      settings.txt can lower it: start_shield = 1350 / 1475 / 1600 / 1700
--   Conservation cell            500   (the game: +40 per tick, priority 50, 60 s, at most 500)
--   Bastion omnicell             500   (the game: +25 per proc, priority 50, 25 s, at most 500)
-- Bastion's +15% makes every gain bigger but does not raise any limit.
--
-- How. The shield is given by the game's own shieldable_bpc_C:AddShield, called as the game's abilities call it,
-- with the source's tag and its limit as the amount; the game caps every source at its limit, so using the
-- lantern, cell or weapon on the platform adds nothing more. UE4SS 3.0.1 cannot pass the tag container that call
-- needs, so the call is made by trialshield.dll (source in native\trialshield.cpp), loaded with package.loadlib
-- and run on the game thread. Which gear is worn: native\trialshield.cpp, "which gear is worn".
--
-- Runs in the game and in the server copy (the server decides shields, the game shows them). It does nothing until
-- a trial's state changes. No hotkeys.

local VERSION = "TrialShield 1.0"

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

local function Report(why)
    if not DllPath then return end
    local f = io.open(DllPath:gsub("[^\\]+$", "") .. "trialshield-" .. Role .. ".txt", "rb")
    if not f then Log("  (no report from trialshield.dll)"); return end
    for raw in f:lines() do
        local line = raw:gsub("\r$", "")
        if line ~= "" then Log("%s (%s): %s", why, Role, line) end
    end
    f:close()
end

local function GrantAll(why)
    if not Grant then Log("%s: trialshield.dll not loaded, nothing given", why); return end
    local ok, err = pcall(Grant)
    if not ok then Log("%s: trialshield.dll FAILED: %s", why, ErrText(err)); return end
    Report(why)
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

-- The Conservation cell's and the Frostwulf weapon's effects are made a moment after control on the platform, so
-- the server copy repeats the platform grant 3 s and 8 s later. The timing comes from the player character's tick
-- (game thread): this mod runs no Lua on UE4SS's own thread once a trial has started, as that thread runs at the
-- same time as the game's.
local Platform = nil        -- os.time() when the platform phase began, nil once the fight starts
local Rechecks = { 3, 8 }   -- seconds after the platform grant
local NextRecheck = 1
local TICK = "/Game/Blueprints/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceiveTick"
local TickHooked = false
local function OnTick()
    if not Platform then return end
    local at = Rechecks[NextRecheck]
    if not at or os.time() - Platform < at then return end
    NextRecheck = NextRecheck + 1
    local okG, errG = pcall(GrantAll, string.format("platform recheck after %d s", at))
    if not okG then Log("grant FAILED: %s", ErrText(errG)) end
end
local function StartRechecks()
    -- only the server copy rechecks: the game copy shows the server's shield anyway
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
    Log("%s ready in the %s (%s): start shield on the trial platform for the shield gear you wear%s", VERSION, IsServer and "server copy" or "game", Role, DllPath and (", helper " .. DllPath) or "")
    return true
end)
