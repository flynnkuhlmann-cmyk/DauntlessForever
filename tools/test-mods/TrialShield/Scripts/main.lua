-- TrialShield (Dauntless 1.14.7, UE4SS Lua mod) - TEST BUILD
--
-- In a trial, every player has the full shield of these three sources when they reach the start platform, and it
-- is topped up once more when the fight starts, without using anything:
--   Skarn's Defiance (lantern)   600   (the game: +30 per tick, priority 10, 25 s, at most 600)
--   Frostwulf weapon unique      600   (the game: +125 per geyser, priority 50, 25 s, at most 600)
--   Conservation cell            500   (the game: +40 per tick, priority 50, 60 s, at most 500)
-- Each source only gets what is missing up to its limit, and the shields carry the game's own source tag, so the
-- game's own limit check sees them: using the lantern, the cell or the weapon on the platform adds nothing more.
--
-- How (v5). UE4SS 3.0.1 cannot pass a tag container to a game function: a Lua table arrives with empty tag lists
-- (its table-to-TArray code does not write the array) and a struct userdata is refused ("not yet implemented"),
-- see LuaUObject.cpp push_structproperty / push_arrayproperty at v3.0.1. So v1-v4 could not call AddShield.
-- What does work is writing into memory the game already owns: the shield component's ShieldData list. v5 adds one
-- entry per source to that list (value, priority, tags, start time, duration, a Guid), exactly like the entries
-- the game makes itself, then calls the component's InternalAdjustShield(amount), the step the game's AddShield
-- takes after adding an entry (seen in every ShieldWatch v10 log, Dec 17), and UpdateShieldDataFromAbilitySystem.
-- v4's "platform boost" is gone: UE4SS runs blueprint hooks after the function (ProcessLocalScriptFunction post
-- callback), so changing the amount there came too late.
--
-- Runs in the game and in the server copy (the server decides shields, the game shows them). It does nothing until
-- a trial's state changes, then it touches only the players' shield component. No hotkeys.

local VERSION = "TrialShield v5"

local SOURCES = {
    { name = "Skarn lantern",     tag = "Shield.Source.SkarnLantern",     priority = 10, duration = 25, max = 600 },
    { name = "Frostwulf unique",  tag = "Shield.Source.FrostwolfWeapons", priority = 50, duration = 25, max = 600 },
    { name = "Conservation cell", tag = "Shield.Source.ConservationCell", priority = 50, duration = 60, max = 500 },
}
local PARENT_TAGS = { "Shield.Source", "Shield" }   -- what the engine puts in ParentTags for these tags

-- ShieldData entry fields (blueprint struct; names from ShieldWatch v9/v10)
local F_VALUE    = "ShieldValue_2_8B777B93453ED6A3B74F1C98AD8E6A71"
local F_GUID     = "ShieldGUID_6_A885326C4C637F68DE2DCBAFA244C6C7"
local F_PRIORITY = "ShieldPriority_9_4FAB6AE747F522407246EAA339DD0432"
local F_TAGS     = "ShieldTags_12_45CD9D3C44632F310FF75CB8003655BD"
local F_STARTED  = "ShieldStartedTime_17_7DD3C54A490BBC8498C70CA672FA9A95"
local F_DURATION = "ShieldDuration_18_3D1305F642AA442E8C074CAAD648D7DC"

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
local function ErrText(e)
    if type(e) == "string" then return e end
    return "error (" .. type(e) .. ")"
end

---------------------------------------------------------------- arrays
-- UE4SS 3.0.1 TArray indexing (LuaTArray.cpp prepare_to_handle): an empty array grows to 1 element on arr[1]; a
-- non-empty one only grows when the index is past Num+1, and then by one element less than needed. So:
--   empty:     arr[1] is the new element
--   not empty: touch arr[n + 2] once (grows to n + 1; that handle points past the end and is never used),
--              then arr[n + 1] is the new element.
-- Only arrays of structs are grown this way: a struct element handle is just a pointer, nothing is read.
local function Append(arr)
    local n = arr:GetArrayNum()
    if n == 0 then return arr[1] end
    local _ = arr[n + 2]
    if arr:GetArrayNum() ~= n + 1 then error("array did not grow as expected (" .. n .. " -> " .. arr:GetArrayNum() .. ")") end
    return arr[n + 1]
end
local function Each(arr, fn)   -- read-only walk, never grows the array
    pcall(function() arr:ForEach(function(i, e) fn(i, e:get()) end) end)
end
local function TagNamesOf(container)
    local names = {}
    Each(container.GameplayTags, function(_, tg) names[#names + 1] = Get(function() return tg.TagName:ToString() end) or "?" end)
    return names
end
local function HasTag(container, tag)
    for _, n in ipairs(TagNamesOf(container)) do if n == tag then return true end end
    return false
end

---------------------------------------------------------------- time
local Statics = nil
local function Now(ctx)
    if not Valid(Statics) then Statics = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
    return Statics:GetTimeSeconds(ctx)
end

---------------------------------------------------------------- one source
local GuidSeed = math.floor(os.time() % 100000) * 16

-- How much of this source the component holds now (sum of its entries with the source tag).
local function SourceTotal(comp, s)
    local total = 0
    Each(comp.ShieldData, function(_, e)
        if HasTag(e[F_TAGS], s.tag) then total = total + (Get(function() return e[F_VALUE] end) or 0) end
    end)
    return total
end

local function AddEntry(comp, s, amount, now)
    local e = Append(comp.ShieldData)
    -- tags first: an entry without them would not count for its source
    local tags = e[F_TAGS]
    local tg = Append(tags.GameplayTags)
    tg.TagName = FName(s.tag)
    for _, p in ipairs(PARENT_TAGS) do
        local pt = Append(tags.ParentTags)
        pt.TagName = FName(p)
    end
    GuidSeed = GuidSeed + 1
    local g = e[F_GUID]
    g.A = 0x54530000 + (GuidSeed % 0xFFFF)   -- "TS" + a counter: unique, and recognisable as this mod's
    g.B = GuidSeed
    g.C = os.time() % 0x7FFFFFFF
    g.D = s.priority
    e[F_PRIORITY] = s.priority
    e[F_DURATION] = s.duration
    e[F_STARTED] = now
    e[F_VALUE] = amount
    return e
end

local Checked = false
local function Grant(comp, pawnName, s, now)
    local have = SourceTotal(comp, s)
    local amount = s.max - have
    if amount <= 0 then
        Log("  %s: %s already full (%s)", pawnName, s.name, Num(have))
        return true
    end
    local ok, err = pcall(AddEntry, comp, s, amount, now)
    if not ok then
        Log("  %s: %s FAILED writing the entry: %s", pawnName, s.name, ErrText(err))
        return false
    end
    if not Checked then
        Checked = true
        -- read the new entry back once, so the log shows what the game will see
        local last = nil
        Each(comp.ShieldData, function(_, e) last = e end)
        if last then
            Log("  check: new entry reads back: value=%s priority=%s duration=%s started=%s tags={%s} parents={%s}",
                Num(Get(function() return last[F_VALUE] end)), Num(Get(function() return last[F_PRIORITY] end)),
                Num(Get(function() return last[F_DURATION] end)), Num(Get(function() return last[F_STARTED] end)),
                table.concat(TagNamesOf(last[F_TAGS]), ","),
                table.concat((function() local t = {}; Each(last[F_TAGS].ParentTags, function(_, tg) t[#t + 1] = Get(function() return tg.TagName:ToString() end) or "?" end); return t end)(), ","))
        end
    end
    local okA, errA = pcall(function() comp:InternalAdjustShield(amount) end)
    Log("  %s: %s +%s (had %s, limit %d)%s", pawnName, s.name, Num(amount), Num(have), s.max,
        okA and "" or ("  - InternalAdjustShield FAILED: " .. ErrText(errA)))
    return okA
end

local function GrantAll(why)
    local pawns = Get(function() return FindAllOf("BP_PlayerCharacter_C") end) or {}
    local n, given = 0, 0
    for _, pawn in ipairs(pawns) do
        if Live(pawn) then
            local comp = Get(function() return pawn.shieldable_bpc end)
            if Live(comp) then
                n = n + 1
                local pawnName = Get(function() return pawn:GetFName():ToString() end) or "?"
                local before = Get(function() return comp.CachedShieldValue end)
                local entriesBefore = Get(function() return comp.ShieldData:GetArrayNum() end)
                local okT, now = pcall(Now, pawn)
                if not okT or type(now) ~= "number" then
                    Log("  %s: game time not readable (%s), nothing given", pawnName, ErrText(now))
                else
                    for _, s in ipairs(SOURCES) do
                        if Grant(comp, pawnName, s, now) then given = given + 1 end
                    end
                    pcall(function() comp:UpdateShieldDataFromAbilitySystem() end)
                    pcall(function() comp:InternalUpdateShieldActive() end)
                end
                local after = Get(function() return comp.CachedShieldValue end)
                local entriesAfter = Get(function() return comp.ShieldData:GetArrayNum() end)
                Log("  %s: shield %s -> %s, entries %s -> %s, active=%s, time %s", pawnName, Num(before), Num(after),
                    Num(entriesBefore), Num(entriesAfter), tostring(Get(function() return comp.ShieldActive end)), Num(now))
            end
        end
    end
    Log("%s: %d player(s), %d of %d sources full (%s)", why, n, given, n * #SOURCES, Role)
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
                if grant and not ended then
                    local okG, errG = pcall(GrantAll, #txt > 0 and ("trial state " .. table.concat(txt, " -> ")) or ("trial state change " .. Changes))
                    if not okG then Log("grant FAILED: %s", ErrText(errG)) end
                end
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
