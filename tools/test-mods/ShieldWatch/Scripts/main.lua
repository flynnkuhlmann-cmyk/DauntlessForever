-- Dauntless Forever - Dauntless 1.14.7 package
-- Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
-- ShieldWatch for Dauntless 1.14.7 (UE4SS Lua mod) - version 11b - TEST BUILD, LOG ONLY
--
-- Nothing in the game is changed. Writes into UE4SS.log every shield the game gives or adjusts, with its source tag:
--   SHIELD AddShield ...            what was asked: amount, priority, tags, duration, limit (MaxShields)
--   SHIELD InternalAdjustShield ... what was really added (after the game's limit and bonuses)
-- Purpose (Dec 18): find the tag of Bastion's shield and see whether Bastion's +15% raises the source limits.
--
-- v11 is v10 cut down to the shield hooks alone. v10 crashed mid-trial (Dec 17 dump: inside the Lua VM, on a UE4SS
-- background thread); that thread ran FindFirstOf every 2 s and the per-frame player scan. v11 has neither: it only
-- tries RegisterHook on the known class path until the class is loaded, the same way TrialShield hooks the trial.

local VERSION = "ShieldWatch v11b"
local CLASS = "/Game/_shared/blueprints/components/shieldable_bpc.shieldable_bpc_C"
local FNS = { "AddShield", "InternalAdjustShield" }

local IsServer = os.getenv("D1147_SERVER") == "1"
local Role = IsServer and ("server-" .. (os.getenv("D1147_PORT") or "?")) or "game"

local function Log(fmt, ...)
    local ok, s = pcall(string.format, fmt, ...)
    if not ok then s = fmt end
    print("[ShieldWatch] " .. s .. "\n")
end
local function Get(f) local ok, v = pcall(f); if ok then return v end; return nil end
local function Num(v)
    if type(v) == "number" then return string.format("%g", v) end
    return tostring(v)
end

-- a parameter as text: numbers and bools as they are, a tag container as {tag,tag}
local function TagsText(c)
    local names = {}
    pcall(function()
        c.GameplayTags:ForEach(function(_, e)
            names[#names + 1] = Get(function() return e:get().TagName:ToString() end) or "?"
        end)
    end)
    return "{" .. table.concat(names, ",") .. "}"
end
local function ArgText(name, p)
    local v = Get(function() return p:get() end)
    if v == nil then return "nil" end
    if type(v) ~= "userdata" and type(v) ~= "table" then return Num(v) end
    -- v11b: the parameter names were not readable in the game (Dec 18 log), so any struct that has a tag list is
    -- printed as tags
    if Get(function() return v.GameplayTags:GetArrayNum() end) ~= nil then return TagsText(v) end
    return "(struct)"
end

local Hooked, Tries = {}, 0
LoopAsync(2000, function()
    Tries = Tries + 1
    local left = 0
    for _, fn in ipairs(FNS) do
        if not Hooked[fn] then
            local path = CLASS .. ":" .. fn
            local params = nil
            local ok = pcall(function()
                RegisterHook(path, function(ctx, ...)
                    local args = { ... }
                    pcall(function()
                        local comp = ctx:get()
                        local parts = {}
                        for i, a in ipairs(args) do
                            local n = (params and params[i]) or ("arg" .. i)
                            parts[#parts + 1] = n .. "=" .. ArgText(n, a)
                        end
                        Log("SHIELD %s (%s): %s   (shield now %s)", fn, Role, table.concat(parts, " "),
                            Num(Get(function() return comp.CachedShieldValue end)))
                    end)
                end)
            end)
            if ok then
                Hooked[fn] = true
                -- parameter names, read once from the function itself (the hook works without them)
                params = {}
                pcall(function()
                    StaticFindObject(path):ForEachProperty(function(pp)
                        params[#params + 1] = (pp:GetFName():ToString():gsub("_%d+_%x+$", ""))
                    end)
                end)
                Log("hooked %s (%s)", fn, table.concat(params, ", "))
            else
                left = left + 1
            end
        end
    end
    if left == 0 then
        Log("%s ready in the %s (%s): logs every shield given", VERSION, IsServer and "server copy" or "game", Role)
        return true
    end
    if Tries % 30 == 0 then Log("shield class not loaded yet (try %d)", Tries) end
    return false
end)
