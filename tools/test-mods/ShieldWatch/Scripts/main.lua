-- Dauntless Forever - Dauntless 1.14.7 package
-- Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
-- ShieldWatch for Dauntless 1.14.7 (UE4SS Lua mod) - version 1 - TEST BUILD, LOG ONLY
--
-- Nothing in the game is changed. This mod only writes down what the game does with shields, so the "full shield
-- stacks at the start of a trial" feature can be built on the game's own effects and stack limits:
--   1. every gameplay effect a player gets, loses, or gains a stack of (its class name, stack count, duration),
--   2. the definition of each effect once (duration type, stacking type, stack limit, what attributes it changes),
--   3. the shield attribute(s) on the player and every change to them,
--   4. which ability or effect class applied what (SetByCaller magnitudes included),
--   5. the map, and where the player stands (so the start platform of a trial can be recognised).
--
-- Runs in the game and in the hidden server copies (the server copy is the one that decides shields: turn on
-- "Also run mods on my servers" on the launcher's Mods page). Each copy writes its own file:
--   <package>\logs\shieldwatch-game.log
--   <package>\logs\shieldwatch-server-<port>.log
-- (or in this mod's own folder, ShieldWatch, when the package folder is not known).
-- Key in the game window: F8 writes a MARK line into shieldwatch-game.log (press it right before you do something,
-- e.g. "now I use the lantern on the platform"), with the time, so it can be matched with the server log.

local VERSION = "ShieldWatch v1"
local SCAN_MS = 250                 -- how often the players' effects and shield are compared (game thread only)
local POS_EVERY = 3                 -- seconds between position lines (only when the player moved)
local INTERESTING = { "hield", "barrier", "absorb", "rock", "skarn", "frost", "wolf", "conserv", "ms_down", "lantern", "galvan" }

---------------------------------------------------------------- where to write
local IsServer = os.getenv("D1147_SERVER") == "1"
local Port = os.getenv("D1147_PORT") or "?"
local Role = IsServer and ("server-" .. Port) or "game"

local function ScriptDir()
    local ok, src = pcall(function() return debug.getinfo(1, "S").source end)
    if ok and type(src) == "string" then
        local d = src:gsub("^@", ""):match("^(.*)[\\/][Ss]cripts[\\/][^\\/]*$")
        if d then return d end
    end
    return nil
end

local LogFile, LogPath = nil, nil
do
    local dirs = {}
    local root = os.getenv("D1147_DIR")
    if root and root ~= "" then dirs[#dirs + 1] = root .. "\\logs" end
    local sd = ScriptDir()
    if sd then dirs[#dirs + 1] = sd end
    for _, d in ipairs(dirs) do
        local p = d .. "\\shieldwatch-" .. Role .. ".log"
        local f = io.open(p, "a")
        if f then LogFile, LogPath = f, p; break end
    end
end

local T0 = os.clock()
local function Stamp()
    local c = os.clock()
    return string.format("%s.%03d", os.date("%H:%M:%S"), math.floor((c - math.floor(c)) * 1000))
end

local LastLine, Repeats = nil, 0
local function Write(s)
    local line = Stamp() .. " " .. s
    if LogFile then LogFile:write(line, "\n"); LogFile:flush() end
    print("[ShieldWatch] " .. s .. "\n")
end
local function Log(fmt, ...)
    local ok, s = pcall(string.format, fmt, ...)
    if not ok then s = fmt end
    if s == LastLine then Repeats = Repeats + 1; return end
    if Repeats > 0 then Write(string.format("   (the line before came %d more time(s))", Repeats)) end
    LastLine, Repeats = s, 0
    Write(s)
end

---------------------------------------------------------------- small helpers
local function Valid(o)
    if o == nil then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
end
local function Live(o)   -- a real object, not a class default ("Default__...")
    if not Valid(o) then return false end
    local ok, n = pcall(function() return o:GetFName():ToString() end)
    return not (ok and n and n:find("^Default__"))
end
local function Get(f) local ok, v = pcall(f); if ok then return v end; return nil end
local function Str(v)
    if v == nil then return "nil" end
    local s = Get(function() return v:ToString() end)
    if s ~= nil then return tostring(s) end
    return tostring(v)
end
local function NameOf(o)
    if not Valid(o) then return "none" end
    return Get(function() return o:GetFName():ToString() end) or "?"
end
local function ClassName(o)
    if not Valid(o) then return "none" end
    return Get(function() return o:GetClass():GetFName():ToString() end) or "?"
end
-- a gameplay effect Def is the class default object (Default__GE_x_C): the class name is the useful one
local function EffectName(def)
    if not Valid(def) then return "none" end
    local n = NameOf(def)
    local c = n:match("^Default__(.+)$")
    if c then return c end
    if ClassName(def) == "BlueprintGeneratedClass" or ClassName(def) == "Class" then return n end
    return ClassName(def)
end
local function Interesting(s)
    s = tostring(s or ""):lower()
    for _, k in ipairs(INTERESTING) do if s:find(k, 1, true) then return true end end
    return false
end
local function Num(v)
    local n = tonumber(v)
    if n == nil then return tostring(v) end
    if n == math.floor(n) then return string.format("%d", n) end
    return string.format("%.2f", n)
end
local function ForEachArray(arr, fn)
    local n = Get(function() return arr:GetArrayNum() end)
    if not n or n <= 0 or n > 4096 then return 0 end
    pcall(function() arr:ForEach(function(i, elem) fn(i, elem:get()) end) end)
    return n
end

---------------------------------------------------------------- players
local PlayerPawns = {}   -- address -> true, refreshed each scan (for the hook filters)
local Players = {}       -- address of the pawn -> state

local CONTROLLERS = { "player_controller_bp_C", "ArchonPlayerController", "PlayerController" }
local ASC_CLASSES = { "ArchonAbilitySystemComponent", "AbilitySystemComponent" }
local AscHow = nil

local function PlayerName(pawn)
    local ps = Get(function() return pawn.PlayerState end)
    if Valid(ps) then
        local n = Get(function() return ps:GetPlayerName():ToString() end)
        if n and n ~= "" then return n end
        n = Get(function() return ps.PlayerNamePrivate:ToString() end)
        if n and n ~= "" then return n end
    end
    return "Slayer"
end

local AscList = nil
local function AscOf(pawn)
    for _, field in ipairs({ "AbilitySystemComponent", "AbilitySystem", "ASC" }) do
        local a = Get(function() return pawn[field] end)
        if Live(a) then
            if AscHow ~= "pawn." .. field then AscHow = "pawn." .. field; Log("ability system found as %s (%s)", AscHow, ClassName(a)) end
            return a
        end
    end
    local ps = Get(function() return pawn.PlayerState end)
    if Valid(ps) then
        local a = Get(function() return ps.AbilitySystemComponent end)
        if Live(a) then
            if AscHow ~= "playerstate" then AscHow = "playerstate"; Log("ability system found on the player state (%s)", ClassName(a)) end
            return a
        end
    end
    -- last resort: every ability system component, matched by its avatar
    local addr = pawn:GetAddress()
    if AscList == nil then
        AscList = {}
        for _, cls in ipairs(ASC_CLASSES) do
            for _, a in ipairs(Get(function() return FindAllOf(cls) end) or {}) do if Live(a) then AscList[#AscList + 1] = a end end
        end
    end
    for _, a in ipairs(AscList) do
        local av = Get(function() return a.AvatarActor end)
        local ow = Get(function() return a.OwnerActor end)
        if (Valid(av) and av:GetAddress() == addr) or (Valid(ow) and ow:GetAddress() == addr) then
            if AscHow ~= "search" then AscHow = "search"; Log("ability system found by search (%s)", ClassName(a)) end
            return a
        end
    end
    return nil
end

local function FindPawns()
    local out, seen = {}, {}
    for _, cls in ipairs(CONTROLLERS) do
        for _, pc in ipairs(Get(function() return FindAllOf(cls) end) or {}) do
            if Live(pc) then
                local pawn = Get(function() return pc.Pawn end)
                if Live(pawn) then
                    local a = pawn:GetAddress()
                    if not seen[a] then seen[a] = true; out[#out + 1] = pawn end
                end
            end
        end
    end
    return out
end

local function MapOf(obj)
    local full = Get(function() return obj:GetFullName() end)
    return full and full:match("%s(/[^%.:]+)") or nil
end

---------------------------------------------------------------- effect definitions (once each)
local DefSeen = {}
local function DescribeDef(def)
    local name = EffectName(def)
    if DefSeen[name] then return end
    DefSeen[name] = true
    local parts = {}
    for _, f in ipairs({ "DurationPolicy", "StackingType", "StackLimitCount", "StackDurationRefreshPolicy",
                         "StackPeriodResetPolicy", "StackExpirationPolicy", "bDenyOverflowApplication", "Period" }) do
        local v = Get(function() return def[f] end)
        if v ~= nil and type(v) ~= "userdata" then parts[#parts + 1] = f .. "=" .. Num(v) end
        if f == "Period" and type(v) == "userdata" then
            local pv = Get(function() return v.Value end)
            if pv ~= nil then parts[#parts + 1] = "Period=" .. Num(pv) end
        end
    end
    local dm = Get(function() return def.DurationMagnitude.ScalableFloatMagnitude.Value end)
    if dm ~= nil then parts[#parts + 1] = "Duration=" .. Num(dm) end
    Log("EFFECT DEF %s: %s", name, table.concat(parts, " "))
    local mods = Get(function() return def.Modifiers end)
    if mods then
        ForEachArray(mods, function(i, m)
            local attr = Get(function() return m.Attribute.AttributeName:ToString() end) or "?"
            local op = Get(function() return m.ModifierOp end)
            local calc = Get(function() return m.ModifierMagnitude.MagnitudeCalculationType end)
            local val = Get(function() return m.ModifierMagnitude.ScalableFloatMagnitude.Value end)
            local sbc = Get(function() return m.ModifierMagnitude.SetByCallerMagnitude.DataTag.TagName:ToString() end)
            local sbn = Get(function() return m.ModifierMagnitude.SetByCallerMagnitude.DataName:ToString() end)
            Log("   modifier %d: %s op=%s calc=%s value=%s%s", i, attr, Num(op), Num(calc), Num(val),
                ((sbc and sbc ~= "" and sbc ~= "None") or (sbn and sbn ~= "" and sbn ~= "None")) and (" setbycaller=" .. tostring(sbc) .. "/" .. tostring(sbn)) or "")
        end)
    end
    local ex = Get(function() return def.Executions end)
    if ex then
        ForEachArray(ex, function(i, e)
            local c = Get(function() return e.CalculationClass end)
            Log("   execution %d: %s", i, NameOf(c))
        end)
    end
    local cge = Get(function() return def.ConditionalGameplayEffects end)
    if cge then
        ForEachArray(cge, function(i, e)
            local c = Get(function() return e.EffectClass end)
            Log("   conditional effect %d: %s", i, NameOf(c))
        end)
    end
end

---------------------------------------------------------------- attributes
-- attribute sets: every FGameplayAttributeData property, by name, found once per set class
local SetProps = {}   -- set class name -> { names }
local function AttributeNames(set)
    local cn = ClassName(set)
    if SetProps[cn] then return SetProps[cn] end
    local names = {}
    pcall(function()
        local cls = set:GetClass()
        local guard = 0
        while Valid(cls) and guard < 8 do
            guard = guard + 1
            cls:ForEachProperty(function(prop)
                local pt = Get(function() return prop:GetClass():GetFName():ToString() end)
                if pt == "StructProperty" then
                    local st = Get(function() return prop:GetStruct():GetFName():ToString() end)
                    if st == nil or st == "GameplayAttributeData" or st:find("AttributeData") then
                        names[#names + 1] = prop:GetFName():ToString()
                    end
                end
            end)
            cls = Get(function() return cls:GetSuperStruct() end)
        end
    end)
    SetProps[cn] = names
    Log("attribute set %s: %s", cn, #names > 0 and table.concat(names, ", ") or "(no attributes found)")
    return names
end

local function ReadAttributes(asc)
    local out = {}
    local sets = Get(function() return asc.SpawnedAttributes end)
    if not sets then return out end
    ForEachArray(sets, function(i, set)
        if Valid(set) then
            for _, n in ipairs(AttributeNames(set)) do
                local d = Get(function() return set[n] end)
                if d then
                    out[n] = { cur = Get(function() return d.CurrentValue end), base = Get(function() return d.BaseValue end) }
                end
            end
        end
    end)
    return out
end

---------------------------------------------------------------- active effects
local function ReadEffects(asc)
    local out, order, count = {}, {}, {}
    local list = Get(function() return asc.ActiveGameplayEffects.GameplayEffects_Internal end)
    if not list then return out, order end
    ForEachArray(list, function(i, e)
        local def = Get(function() return e.Spec.Def end)
        local name = EffectName(def)
        local h = Get(function() return e.Handle.Handle end)
        local key
        if type(h) == "number" then key = name .. "#h" .. h
        else count[name] = (count[name] or 0) + 1; key = name .. "#" .. count[name] end
        if Valid(def) then DescribeDef(def) end
        local item = {
            name = name,
            stacks = Get(function() return e.Spec.StackCount end),
            duration = Get(function() return e.Spec.Duration end),
            level = Get(function() return e.Spec.Level end),
            start = Get(function() return e.StartServerWorldTime end),
            inhibited = Get(function() return e.bIsInhibited end),
        }
        out[key] = item; order[#order + 1] = key
    end)
    return out, order
end

local function EffectText(it)
    return string.format("%s stacks=%s duration=%s level=%s start=%s%s", it.name, Num(it.stacks), Num(it.duration),
        Num(it.level), Num(it.start), it.inhibited == true and " INHIBITED" or "")
end

---------------------------------------------------------------- the scan (game thread)
local MapName = nil
local LastScan = 0
local Scanning = false
local ScanCount = 0

local function AttrWatched(n) return Interesting(n) end

local function ScanPlayer(pawn)
    local addr = pawn:GetAddress()
    local p = Players[addr]
    local who = PlayerName(pawn)
    if not p then
        p = { effects = {}, attrs = {}, pos = nil, posAt = 0, name = who, first = true }
        Players[addr] = p
        Log("PLAYER %s seen (pawn %s, %s)", who, NameOf(pawn), ClassName(pawn))
    end
    local asc = AscOf(pawn)
    if not asc then
        if p.first then Log("PLAYER %s: no ability system component found yet", who) end
        p.first = false
        return
    end

    -- effects
    local now, order = ReadEffects(asc)
    if p.first then
        Log("PLAYER %s: %d effect(s) at first look", who, #order)
        for _, k in ipairs(order) do Log("   have   %s", EffectText(now[k])) end
    else
        for _, k in ipairs(order) do
            local a, b = p.effects[k], now[k]
            if not a then
                Log("%s ADD    %s%s", who, EffectText(b), Interesting(b.name) and "   <--" or "")
            elseif a.stacks ~= b.stacks or a.duration ~= b.duration or a.start ~= b.start or a.inhibited ~= b.inhibited then
                Log("%s CHANGE %s (was stacks=%s duration=%s start=%s)%s", who, EffectText(b), Num(a.stacks), Num(a.duration),
                    Num(a.start), Interesting(b.name) and "   <--" or "")
            end
        end
        for k, a in pairs(p.effects) do
            if not now[k] then Log("%s REMOVE %s", who, EffectText(a)) end
        end
    end
    p.effects = now

    -- attributes: every one is listed once at first look; shield-like ones are followed
    local attrs = ReadAttributes(asc)
    if p.first then
        local names = {}
        for n, v in pairs(attrs) do names[#names + 1] = n end
        table.sort(names)
        for _, n in ipairs(names) do
            Log("   attr   %s = %s (base %s)%s", n, Num(attrs[n].cur), Num(attrs[n].base), AttrWatched(n) and "   <-- followed" or "")
        end
        if #names == 0 then Log("   (no attributes could be read)") end
    else
        for n, v in pairs(attrs) do
            local o = p.attrs[n]
            if AttrWatched(n) and o and (o.cur ~= v.cur or o.base ~= v.base) then
                Log("%s ATTR   %s %s -> %s (base %s -> %s)", who, n, Num(o.cur), Num(v.cur), Num(o.base), Num(v.base))
            end
        end
    end
    p.attrs = attrs

    -- where the player stands
    local t = os.clock()
    if t - p.posAt >= POS_EVERY then
        local loc = Get(function() return pawn:K2_GetActorLocation() end)
        if loc then
            local x, y, z = Get(function() return loc.X end), Get(function() return loc.Y end), Get(function() return loc.Z end)
            if x and (not p.pos or math.abs(x - p.pos[1]) + math.abs(y - p.pos[2]) + math.abs(z - p.pos[3]) > 100) then
                Log("%s POS    %.0f %.0f %.0f", who, x, y, z)
                p.pos = { x, y, z }
            end
        end
        p.posAt = t
    end
    p.first = false
end

local function Scan()
    if Scanning then return end
    Scanning = true
    local ok, err = pcall(function()
        AscList = nil
        local pawns = FindPawns()
        local alive = {}
        for _, pawn in ipairs(pawns) do alive[pawn:GetAddress()] = true end
        PlayerPawns = alive
        -- map change: everything starts over
        local map = pawns[1] and MapOf(pawns[1]) or nil
        if map and map ~= MapName then
            local m = map:lower()
            Log("==== MAP %s%s", map, (m:find("trial") or m:find("gauntlet")) and "   <-- trial?" or "")
            MapName = map
            Players = {}
        end
        for addr, p in pairs(Players) do
            if not alive[addr] then Log("PLAYER %s gone", p.name); Players[addr] = nil end
        end
        for _, pawn in ipairs(pawns) do pcall(ScanPlayer, pawn) end
    end)
    ScanCount = ScanCount + 1
    if not ok then Log("scan failed: %s", tostring(err)) end
    Scanning = false
end

local function Tick()
    local t = os.clock()
    if (t - LastScan) * 1000 >= SCAN_MS then LastScan = t; Scan() end
end

---------------------------------------------------------------- who applied what (hooks, game thread)
local function IsPlayerActor(a)
    if not Valid(a) then return false end
    local addr = Get(function() return a:GetAddress() end)
    if addr and PlayerPawns[addr] then return true end
    local ps = Get(function() return a.PlayerState end)
    return Valid(ps)
end
local function ClassArg(p)
    local c = Get(function() return p:get() end)
    return NameOf(c)
end
local function AbilityAvatar(ab)
    return Get(function() return ab:GetAvatarActorFromActorInfo() end)
end
local function AbilityText(ab)
    local av = AbilityAvatar(ab)
    return string.format("%s (on %s)", ClassName(ab), IsPlayerActor(av) and PlayerName(av) or NameOf(av))
end

local Hooks = {}
local function Hook(path, fn)
    local ok, err = pcall(function()
        RegisterHook(path, function(...)
            local args = { ... }
            pcall(fn, table.unpack(args))
            pcall(Tick)
        end)
    end)
    Hooks[#Hooks + 1] = (ok and "ok   " or "FAIL ") .. path:gsub("^/Script/", "") .. (ok and "" or (" (" .. tostring(err) .. ")"))
end

local GA = "/Script/GameplayAbilities.GameplayAbility:"
local ASCF = "/Script/GameplayAbilities.AbilitySystemComponent:"
local LIB = "/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:"

local function KeepAbility(ab, cls)
    return IsPlayerActor(AbilityAvatar(ab)) or Interesting(cls) or Interesting(ClassName(ab))
end

Hook(GA .. "BP_ApplyGameplayEffectToOwner", function(self, cls, level, stacks)
    local ab, c = self:get(), ClassArg(cls)
    if KeepAbility(ab, c) then
        Log("APPLY  %s -> owner: %s level=%s stacks=%s", AbilityText(ab), c, Num(Get(function() return level:get() end)), Num(Get(function() return stacks:get() end)))
    end
end)
Hook(GA .. "BP_ApplyGameplayEffectToTarget", function(self, target, cls, level, stacks)
    local ab, c = self:get(), ClassArg(cls)
    if KeepAbility(ab, c) then
        Log("APPLY  %s -> target data: %s level=%s stacks=%s", AbilityText(ab), c, Num(Get(function() return level:get() end)), Num(Get(function() return stacks:get() end)))
    end
end)
Hook(GA .. "MakeOutgoingGameplayEffectSpec", function(self, cls, level)
    local ab, c = self:get(), ClassArg(cls)
    if KeepAbility(ab, c) then
        Log("SPEC   %s makes %s level=%s", AbilityText(ab), c, Num(Get(function() return level:get() end)))
    end
end)
Hook(GA .. "K2_ApplyGameplayEffectSpecToOwner", function(self)
    local ab = self:get()
    if KeepAbility(ab, "") then Log("APPLY  %s -> owner: (spec made above)", AbilityText(ab)) end
end)
Hook(GA .. "K2_ApplyGameplayEffectSpecToTarget", function(self)
    local ab = self:get()
    if KeepAbility(ab, "") then Log("APPLY  %s -> target data: (spec made above)", AbilityText(ab)) end
end)
local function AscOwnerText(asc)
    local av = Get(function() return asc.AvatarActor end)
    if not Valid(av) then av = Get(function() return asc.OwnerActor end) end
    return (IsPlayerActor(av) and PlayerName(av) or NameOf(av)), IsPlayerActor(av)
end
Hook(ASCF .. "BP_ApplyGameplayEffectToSelf", function(self, cls, level)
    local who, pl = AscOwnerText(self:get()); local c = ClassArg(cls)
    if pl or Interesting(c) then Log("APPLY  ability system of %s -> self: %s level=%s", who, c, Num(Get(function() return level:get() end))) end
end)
Hook(ASCF .. "BP_ApplyGameplayEffectToTarget", function(self, cls, target, level)
    local who, pl = AscOwnerText(self:get()); local c = ClassArg(cls)
    local tw, tpl = "?", false
    local t = Get(function() return target:get() end)
    if Valid(t) then tw, tpl = AscOwnerText(t) end
    if pl or tpl or Interesting(c) then Log("APPLY  ability system of %s -> %s: %s level=%s", who, tw, c, Num(Get(function() return level:get() end))) end
end)
Hook(ASCF .. "MakeOutgoingSpec", function(self, cls, level)
    local who, pl = AscOwnerText(self:get()); local c = ClassArg(cls)
    if pl or Interesting(c) then Log("SPEC   ability system of %s makes %s level=%s", who, c, Num(Get(function() return level:get() end))) end
end)
Hook(ASCF .. "BP_ApplyGameplayEffectSpecToSelf", function(self)
    local who, pl = AscOwnerText(self:get())
    if pl then Log("APPLY  ability system of %s -> self: (spec made above)", who) end
end)
Hook(ASCF .. "BP_ApplyGameplayEffectSpecToTarget", function(self, spec, target)
    local who, pl = AscOwnerText(self:get())
    local tw, tpl = "?", false
    local t = Get(function() return target:get() end)
    if Valid(t) then tw, tpl = AscOwnerText(t) end
    if pl or tpl then Log("APPLY  ability system of %s -> %s: (spec made above)", who, tw) end
end)
Hook(LIB .. "AssignTagSetByCallerMagnitude", function(ctx, spec, tag, mag)
    local tn = Get(function() return tag:get().TagName:ToString() end) or "?"
    local m = Get(function() return mag:get() end)
    if Interesting(tn) or (tonumber(m) and tonumber(m) ~= 0) then Log("SETBYCALLER tag %s = %s", tn, Num(m)) end
end)
Hook(LIB .. "AssignSetByCallerMagnitude", function(ctx, spec, name, mag)
    local n = Get(function() return name:get():ToString() end) or "?"
    Log("SETBYCALLER name %s = %s", n, Num(Get(function() return mag:get() end)))
end)
-- frequent calls on the game thread, only used to run the scan there
for _, f in ipairs({ "/Script/Engine.Character:ServerMovePacked", "/Script/Engine.Character:ServerMove",
                     "/Script/Engine.Character:ServerMoveNoBase", "/Script/Engine.PlayerController:ServerUpdateCamera",
                     "/Script/Engine.Character:ClientAckGoodMove", "/Script/Engine.Character:ClientAdjustPosition" }) do
    Hook(f, function() end)
end

---------------------------------------------------------------- start
Log("==== %s started in the %s (%s), file %s", VERSION, IsServer and "server copy" or "game", Role, tostring(LogPath))
for _, h in ipairs(Hooks) do Log("hook %s", h) end

-- ExecuteInGameThread, if UE4SS can run it here; otherwise the hooks above drive the scan
local GameThreadOk, GameThreadAsked = false, 0
LoopAsync(SCAN_MS, function()
    if GameThreadOk then
        pcall(function() ExecuteInGameThread(function() pcall(Tick) end) end)
        return false
    end
    GameThreadAsked = GameThreadAsked + 1
    if GameThreadAsked <= 20 then
        pcall(function() ExecuteInGameThread(function()
            if not GameThreadOk then GameThreadOk = true; Log("ExecuteInGameThread works: scans every %d ms", SCAN_MS) end
        end) end)
    elseif GameThreadAsked == 21 then
        Log("ExecuteInGameThread did not run: scans only while the movement hooks fire")
    end
    return false
end)

local MarkN = 0
pcall(function()
    RegisterKeyBind(Key.F8, function()
        MarkN = MarkN + 1
        Log("==== MARK %d (F8 pressed in the game)", MarkN)
    end)
end)
