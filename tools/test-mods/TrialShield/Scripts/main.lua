-- TrialShield (Dauntless 1.14.7, UE4SS Lua mod) - TEST BUILD
--
-- In a trial, every player gets the full shield of these three sources when they reach the start platform, and
-- once more when the fight starts:
--   Skarn's Defiance (lantern)   600   (the game: +30 per tick, priority 10, 25 s, at most 600)
--   Frostwulf weapon unique      600   (the game: +125 per geyser, priority 50, 25 s, at most 600)
--   Conservation cell            500   (the game: +40 per tick, priority 50, 60 s, at most 500)
-- The shield is given through the game's own shieldable_bpc:AddShield with the same source tag and the same limit
-- the game uses, so using the lantern, the cell or the weapon on the platform tops a source up to its limit and
-- never past it: the game clamps each source to its own maximum (ShieldWatch v10 log, Dec 17).
--
-- v4: v3 showed the tag containers the mod builds arrive empty (0 tags, Dec 17), so a direct grant adds nothing.
-- Until that is solved there is a second way, on the start platform only: the first time the game itself gives
-- shield from one of the three sources (one lantern tick, one geyser, one Conservation tick), that one gift is
-- raised to the source's limit, using the game's own tag. The game still caps the source, so it can never go over.
-- v4 also writes down why the containers are empty (tag name check, what the engine's container holds).
--
-- Runs in the game and in the server copy (the server decides shields, the game shows them). It does nothing until
-- a trial's state changes, then it touches only the players' shield component. No hotkeys.

local VERSION = "TrialShield v4"

local SOURCES = {
    { name = "Skarn lantern",     tag = "Shield.Source.SkarnLantern",     priority = 10, duration = 25, max = 600 },
    { name = "Frostwulf unique",  tag = "Shield.Source.FrostwolfWeapons", priority = 50, duration = 25, max = 600 },
    { name = "Conservation cell", tag = "Shield.Source.ConservationCell", priority = 50, duration = 60, max = 500 },
}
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
local function Valid(o)
    if o == nil then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
end
local function Live(o)
    if not Valid(o) then return false end
    local n = Get(function() return o:GetFName():ToString() end)
    return not (n and n:find("^Default__"))
end
local function Num(v)
    if type(v) == "number" then return string.format("%g", v) end
    return tostring(v)
end
local function Count(arr)
    return Get(function() return arr:GetArrayNum() end) or Get(function() return #arr end)
end

-- What the game sends with a trial state change: its numbers (the old and/or new state).
local function NumbersOf(args)
    local nums = {}
    for _, p in ipairs(args) do
        local v = Get(function() return p:get() end)
        if type(v) == "userdata" then v = Get(function() return v:GetValue() end) or v end
        if type(v) == "number" then nums[#nums + 1] = math.floor(v + 0.5) end
    end
    return nums
end

-- The tag container AddShield takes.
-- v1: a Lua table, 7 arguments: no error, nothing added.
-- v2 (Dec 17): every 7-argument call failed (the error came back as a function, not a message); the Lua table with
--   all 8 arguments ran but added nothing, so the table most likely arrives as an empty container.
-- v3: always all 8 arguments (the last is the shield's Guid). Tried in order until a call adds an entry:
--   1. the container made by the engine (BlueprintGameplayTagLibrary:MakeGameplayTagContainerFromTag)
--   2. the Lua table with the tag name as plain text
-- Before the first grant it writes down, once, what the engine and the table container hold (their tag count).
local TagLib = nil
local function Lib()
    if not Valid(TagLib) then
        TagLib = Get(function() return StaticFindObject("/Script/GameplayTags.Default__BlueprintGameplayTagLibrary") end)
    end
    if not Valid(TagLib) then error("BlueprintGameplayTagLibrary not found") end
    return TagLib
end
local function EngineTags(tag)
    local c = Lib():MakeGameplayTagContainerFromTag({ TagName = FName(tag) })
    if c == nil then error("no container came back") end
    return c
end
local function TableTags(tag)
    return { GameplayTags = { { TagName = tag } }, ParentTags = {} }
end
local function Guid() return { A = 0, B = 0, C = 0, D = 0 } end

local function ErrText(e)
    if type(e) == "string" then return e end
    if type(e) == "function" then
        local info = Get(function() return debug.getinfo(e, "S") end)
        return "error came back as a function" .. (info and (" (" .. tostring(info.short_src) .. ":" .. tostring(info.linedefined) .. ")") or "")
    end
    return tostring(e)
end

local Diagnosed = false
local function Diagnose()
    if Diagnosed then return end
    Diagnosed = true
    local tag = SOURCES[1].tag
    local ok, lib = pcall(Lib)
    Log("  check: tag library %s", ok and "found" or ErrText(lib))
    if not ok then return end
    local okn1, nm = pcall(function() return lib:GetTagName({ TagName = FName(tag) }) end)
    Log("  check: tag name read back: %s", okn1 and Get(function() return nm:ToString() end) or tostring(okn1 and nm or ErrText(nm)))
    local okv, valid = pcall(function() return lib:IsGameplayTagValid({ TagName = FName(tag) }) end)
    Log("  check: tag valid: %s", okv and tostring(valid) or ErrText(valid))
    local ok2, c = pcall(EngineTags, tag)
    Log("  check: engine container %s", ok2 and ("made (" .. type(c) .. ")") or ErrText(c))
    if ok2 and type(c) == "table" then
        for k, v in pairs(c) do
            local n = Get(function() return v:GetArrayNum() end)
            Log("  check:   field %s = %s%s", tostring(k), type(v), n and (" with " .. n .. " item(s)") or (type(v) == "table" and (" with " .. #v .. " item(s)") or ""))
        end
    end
    if ok2 then
        local okn, n = pcall(function() return lib:GetNumGameplayTagsInContainer(c) end)
        Log("  check: engine container holds %s tag(s)", okn and tostring(n) or ErrText(n))
    end
    local okt, nt = pcall(function() return lib:GetNumGameplayTagsInContainer(TableTags(tag)) end)
    Log("  check: table container holds %s tag(s)", okt and tostring(nt) or ErrText(nt))
end

local FORMS = {
    { name = "engine tags", call = function(comp, s) comp:AddShield(s.max, s.priority, EngineTags(s.tag), s.duration, s.max, false, true, Guid()) end },
    { name = "table tags", call = function(comp, s) comp:AddShield(s.max, s.priority, TableTags(s.tag), s.duration, s.max, false, true, Guid()) end },
}
local Method = nil   -- index of the form that worked

local function Entries(comp) return Count(Get(function() return comp.ShieldData end)) or -1 end

local function AddShield(comp, s)
    local order = Method and { Method } or { 1, 2 }
    local notes = {}
    for _, i in ipairs(order) do
        local before = Entries(comp)
        local ok, err = pcall(FORMS[i].call, comp, s)
        local after = Entries(comp)
        if ok and Method then return true end   -- the form is known to work; no new entry = that source was already full
        if ok and after > before then
            if not Method then Log("  AddShield works with: %s", FORMS[i].name) end
            Method = i
            return true
        end
        notes[#notes + 1] = string.format("%s: %s", FORMS[i].name, ok and string.format("no entry added (%d -> %d)", before, after) or ErrText(err))
    end
    return false, table.concat(notes, " | ")
end

local function GrantAll(why)
    pcall(Diagnose)
    local pawns = Get(function() return FindAllOf("BP_PlayerCharacter_C") end) or {}
    local n, given = 0, 0
    for _, pawn in ipairs(pawns) do
        if Live(pawn) then
            local comp = Get(function() return pawn.shieldable_bpc end)
            if Live(comp) then
                n = n + 1
                local before = Get(function() return comp.CachedShieldValue end)
                local entriesBefore = Count(Get(function() return comp.ShieldData end))
                for _, s in ipairs(SOURCES) do
                    local ok, info = AddShield(comp, s)
                    if ok then
                        given = given + 1
                        Log("  %s: %s shield given (up to its %d)", Get(function() return pawn:GetFName():ToString() end) or "?", s.name, s.max)
                    else
                        Log("  %s: %s FAILED: %s", Get(function() return pawn:GetFName():ToString() end) or "?", s.name, tostring(info))
                    end
                end
                local after = Get(function() return comp.CachedShieldValue end)
                local entriesAfter = Count(Get(function() return comp.ShieldData end))
                Log("  shield %s -> %s, entries %s -> %s (%s)", Num(before), Num(after), Num(entriesBefore), Num(entriesAfter), Method and FORMS[Method].name or "no form worked")
            end
        end
    end
    Log("%s: %d player(s), %d of %d source shields given (%s)", why, n, given, n * #SOURCES, Role)
end


-- The platform boost (v4). A pre-hook on the game's own AddShield: while the trial is on the start platform, the
-- first gift of each source per player is raised to that source's limit. Registered from the trial hook (game thread).
local ADDSHIELD = "/Game/_shared/blueprints/components/shieldable_bpc.shieldable_bpc_C:AddShield"
local OnPlatform = false
local Boosted = {}            -- component name .. source tag -> true (per trial)
local BoostHooked = false
local RealChecked = false
local function TagNames(v)
    local names = {}
    pcall(function()
        local tags = v.GameplayTags
        tags:ForEach(function(i, e) names[#names + 1] = Get(function() return e:get().TagName:ToString() end) or "?" end)
    end)
    return names
end
local function SourceOf(names)
    for _, n in ipairs(names) do
        for _, s in ipairs(SOURCES) do if n == s.tag then return s end end
    end
    return nil
end
local function BoostHook()
    if BoostHooked then return end
    local ok, err = pcall(function()
        RegisterHook(ADDSHIELD, function(ctx, value, priority, tags, duration, maxv, b6, b7, guid)
            if not OnPlatform then return end
            pcall(function()
                local tv = tags:get()
                if not RealChecked then
                    RealChecked = true
                    local okn, n = pcall(function() return Lib():GetNumGameplayTagsInContainer(tv) end)
                    Log("  check: the game's own container, passed back by the mod, holds %s tag(s)", okn and tostring(n) or ErrText(n))
                end
                local s = SourceOf(TagNames(tv))
                if not s then return end
                local comp = ctx:get()
                local key = (Get(function() return comp:GetFullName() end) or "?") .. "|" .. s.tag
                if Boosted[key] then return end
                local v = value:get()
                local mx = maxv:get()
                if type(v) ~= "number" or type(mx) ~= "number" or v <= 0 or v >= mx then return end
                value:set(mx)
                Boosted[key] = true
                Log("  platform: %s +%s raised to +%s (its limit) (%s)", s.name, Num(v), Num(mx), Role)
            end)
        end)
    end)
    BoostHooked = ok
    Log("platform boost hook %s%s", ok and "ready" or "FAILED: ", ok and "" or ErrText(err))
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
                if arena ~= LastArena then LastArena, Changes, Boosted = arena, 0, {} end
                Changes = Changes + 1
                local grant, ended = false, false
                for _, v in ipairs(nums) do
                    if END_STATES[v] then ended = true end
                    if GRANT_STATES[v] then grant = true end
                end
                local txt = {}
                for i, v in ipairs(nums) do txt[i] = tostring(v) end
                if #nums == 0 then grant = Changes <= 3 end   -- states not readable: the first changes are platform and fight start
                -- on the platform: a change that names 2 but not 3, 4 or 5 (old and new state both come with it)
                local has = {}
                for _, v in ipairs(nums) do has[v] = true end
                OnPlatform = has[2] == true and not has[3] and not has[4] and not has[5]
                if OnPlatform then BoostHook() end
                Log("trial state change %d (%s): %s", Changes, Role, #txt > 0 and table.concat(txt, ", ") or "state not readable")
                if grant and not ended then GrantAll(#txt > 0 and ("trial state " .. table.concat(txt, " -> ")) or ("trial state change " .. Changes)) end
            end)
        end)
    end)
    if not ok then
        if Tries % 15 == 0 then Log("trial hook not ready yet (try %d): %s", Tries, tostring(err)) end
        return false
    end
    Hooked = true
    Log("%s ready in the %s (%s): full shield on the trial platform and at the fight start", VERSION, IsServer and "server copy" or "game", Role)
    return true
end)
