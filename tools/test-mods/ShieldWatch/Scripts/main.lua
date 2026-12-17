-- Dauntless Forever - Dauntless 1.14.7 package
-- Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
-- ShieldWatch for Dauntless 1.14.7 (UE4SS Lua mod) - version 10 - TEST BUILD, LOG ONLY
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
-- No keys to press: every line has the time, and the platform shows up in the position lines.

local VERSION = "ShieldWatch v10"
local SCAN_MS = 500                 -- how often the players' effects and shield are compared (game thread only)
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

-- v6: hunt servers failed to start with this mod in them (Dec 17). In a server copy it now does nothing at all;
-- the game sees its own player's effects, stacks and shield too.
-- v10: in a server copy only the shield component's own functions are hooked (script hooks on one blueprint, like the
-- player tick other mods hook in servers); none of the v5 hooks, no scans. v6-v9 did nothing in server copies.

local T0 = os.clock()
local function Stamp()
    local c = os.clock()
    return string.format("%s.%03d", os.date("%H:%M:%S"), math.floor((c - math.floor(c)) * 1000))
end

local LastLine, Repeats = nil, 0
local function Write(s)
    local line = Stamp() .. " " .. s
    if LogFile then LogFile:write(line, "\n") end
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

local AscList, AscSearchAt = nil, nil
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
    if AscList == nil or os.clock() - AscSearchAt >= 10 then   -- the search walks every object: at most every 10 s
        AscSearchAt = os.clock()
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

-- v4: the player characters tell us themselves (their tick hook passes them in), so nothing is searched for.
local Ticking = {}   -- address -> { obj, at }
local function SawPawn(pawn)
    local a = Get(function() return pawn:GetAddress() end)
    if not a then return end
    local e = Ticking[a]
    if e then e.at = os.clock() else Ticking[a] = { obj = pawn, at = os.clock() } end
end
local function FindPawns()
    local out, now = {}, os.clock()
    for a, e in pairs(Ticking) do
        if now - e.at > 2 or not Live(e.obj) then Ticking[a] = nil else out[#out + 1] = e.obj end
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
local AttrDiag = false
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

local function ReadAttributes(asc, onlyFollowed)
    local out = {}
    local sets = Get(function() return asc.SpawnedAttributes end)
    if not AttrDiag then
        AttrDiag = true
        Log("attributes: SpawnedAttributes %s, %s set(s)", sets and "readable" or "NOT readable",
            tostring(sets and Get(function() return sets:GetArrayNum() end)))
    end
    if not sets then return out end
    ForEachArray(sets, function(i, set)
        if Valid(set) then
            for _, n in ipairs(AttributeNames(set)) do
                if onlyFollowed and not Interesting(n) then goto continue end
                local d = Get(function() return set[n] end)
                if d then
                    out[n] = { cur = Get(function() return d.CurrentValue end), base = Get(function() return d.BaseValue end) }
                end
                ::continue::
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
local MapName, MapAt = nil, nil
local LastScan = 0
local Scanning = false
local ScanCount = 0

local function AttrWatched(n) return Interesting(n) end

---------------------------------------------------------------- v7: shield values on the character itself
-- Dec 17 run: no shield effect showed up at all, so the shield is probably kept outside the effect list (a component
-- or a plain number on the character). Once per player every property of the character (and of its components) whose
-- name sounds like a shield is listed; the numbers among them are then followed.
local ClassProps = {}   -- class name -> { {name, type} } (whole chain, once)
local function PropsOf(obj)
    local cn = ClassName(obj)
    if ClassProps[cn] then return ClassProps[cn] end
    local list = {}
    pcall(function()
        local cls, guard = obj:GetClass(), 0
        while Valid(cls) and guard < 12 do
            guard = guard + 1
            cls:ForEachProperty(function(prop)
                list[#list + 1] = { name = prop:GetFName():ToString(), type = Get(function() return prop:GetClass():GetFName():ToString() end) or "?" }
            end)
            cls = Get(function() return cls:GetSuperStruct() end)
        end
    end)
    ClassProps[cn] = list
    return list
end
local function ValueText(v)
    if type(v) == "number" or type(v) == "boolean" then return tostring(v) end
    if v == nil then return "nil" end
    local n = Get(function() return v:GetFName():ToString() end)
    if n then return n .. " (" .. ClassName(v) .. ")" end
    return type(v)
end
-- v8: the Dec 17 run found the shield: the character's shieldable_bpc component (shieldable_bpc_C), with
-- CachedShieldValue and ShieldActive. Walking every property of the character crashed the game right after that, so
-- only this one component is looked at now: its property names and types are listed once (no values read except
-- numbers and true/false), every number is followed, and every list's length is followed (shield stacks may be a list).
-- v9: what one shield entry holds (ShieldData is a list of blueprint structs) and what the component can do
local function StructFields(c, arrName)
    local fields = {}
    pcall(function()
        local cls, guard = c:GetClass(), 0
        while Valid(cls) and guard < 12 and #fields == 0 do
            guard = guard + 1
            cls:ForEachProperty(function(prop)
                if prop:GetFName():ToString() == arrName then
                    local st = prop:GetInner():GetStruct()
                    st:ForEachProperty(function(f)
                        fields[#fields + 1] = { name = f:GetFName():ToString(), type = Get(function() return f:GetClass():GetFName():ToString() end) or "?" }
                    end)
                end
            end)
            cls = Get(function() return cls:GetSuperStruct() end)
        end
    end)
    return fields
end
local function FieldText(v)
    if type(v) == "number" then return Num(v) end
    if type(v) == "boolean" or v == nil then return tostring(v) end
    local tags = Get(function() return v.GameplayTags end)              -- FGameplayTagContainer
    if tags then
        local names = {}
        ForEachArray(tags, function(i, tg) names[#names + 1] = Get(function() return tg.TagName:ToString() end) or "?" end)
        return "{" .. table.concat(names, ",") .. "}"
    end
    local t = Get(function() return v:ToString() end)                    -- FName, FString, FText
    if t ~= nil then return tostring(t) end
    t = Get(function() return v.TagName:ToString() end)                 -- FGameplayTag
    if t ~= nil then return tostring(t) end
    local n = Get(function() return v:GetFName():ToString() end)        -- an object or class
    if n then return n end
    return "?"
end
local function DumpShieldData(c, who, fields)
    local list = Get(function() return c.ShieldData end)
    if not list then return end
    ForEachArray(list, function(i, e)
        local parts = {}
        for _, f in ipairs(fields) do
            local v = Get(function() return e[f.name] end)
            parts[#parts + 1] = (f.name:gsub("_%d+_%x+$", "")) .. "=" .. FieldText(v)
        end
        Log("%s   entry %d: %s", who, i, table.concat(parts, " "))
    end)
end
local function ListFunctions(c)
    pcall(function()
        local cls = c:GetClass()
        local names = {}
        cls:ForEachFunction(function(fn)
            local params = {}
            pcall(function() fn:ForEachProperty(function(pp) params[#params + 1] = pp:GetFName():ToString() end) end)
            names[#names + 1] = fn:GetFName():ToString() .. "(" .. table.concat(params, ", ") .. ")"
        end)
        Log("shield component functions (%d):", #names)
        for _, n in ipairs(names) do Log("   fn %s", n) end
    end)
end

local function FindShieldValues(pawn, who)
    local follow = {}
    local c = Get(function() return pawn.shieldable_bpc end)
    if not Valid(c) then Log("%s: no shieldable_bpc on this character", who); return follow end
    Log("%s: shield component %s (%s)", who, NameOf(c), ClassName(c))
    for _, ip in ipairs(PropsOf(c)) do
        local t = ip.type
        if t == "FloatProperty" or t == "IntProperty" or t == "BoolProperty" or t == "DoubleProperty" or t == "ByteProperty" then
            local iv = Get(function() return c[ip.name] end)
            Log("   shield.%s [%s] = %s", ip.name, t, ValueText(iv))
            if type(iv) == "number" or type(iv) == "boolean" then follow[#follow + 1] = { label = "shield." .. ip.name, obj = c, name = ip.name } end
        elseif t == "ArrayProperty" then
            local n = Get(function() return c[ip.name]:GetArrayNum() end)
            Log("   shield.%s [list] = %s item(s)", ip.name, tostring(n))
            follow[#follow + 1] = { label = "shield." .. ip.name .. " (items)", obj = c, name = ip.name, count = true }
        else
            Log("   shield.%s [%s] (not read)", ip.name, t)
        end
    end
    Log("%s: following %d shield value(s)", who, #follow)
    ListFunctions(c)
    local fields = StructFields(c, "ShieldData")
    local fn = {}
    for _, f in ipairs(fields) do fn[#fn + 1] = f.name .. " [" .. f.type .. "]" end
    Log("shield entry fields: %s", #fn > 0 and table.concat(fn, ", ") or "(could not be read)")
    follow.comp, follow.fields = c, fields
    return follow
end

local function ScanPlayer(pawn)
    local addr = pawn:GetAddress()
    local p = Players[addr]
    local who = PlayerName(pawn)
    if not p then
        p = { effects = {}, attrs = {}, pos = nil, posAt = 0, name = who, first = true }
        Players[addr] = p
        Log("PLAYER %s seen (pawn %s, %s)", who, NameOf(pawn), ClassName(pawn))
    end
    if not p.follow then p.follow = FindShieldValues(pawn, who); p.vals = {} end
    for i, f in ipairs(p.follow) do
        local v
        if f.count then v = Get(function() return f.obj[f.name]:GetArrayNum() end)
        else v = Get(function() return f.obj[f.name] end) end
        if v ~= p.vals[i] then
            if p.vals[i] ~= nil then Log("%s VALUE  %s %s -> %s", who, f.label, Num(p.vals[i]), Num(v)) end
            if f.count and f.name == "ShieldData" and #(p.follow.fields or {}) > 0 then DumpShieldData(p.follow.comp, who, p.follow.fields) end
            p.vals[i] = v
        end
    end

    local asc = p.asc
    if not Live(asc) then asc = AscOf(pawn); p.asc = asc end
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
            elseif a.stacks ~= b.stacks or a.duration ~= b.duration or a.inhibited ~= b.inhibited then   -- v7: a refresh alone is not logged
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
    local attrs = ReadAttributes(asc, not p.first)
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
        local pawns = FindPawns()
        local alive = {}
        for _, pawn in ipairs(pawns) do alive[pawn:GetAddress()] = true end
        PlayerPawns = alive
        -- map change: everything starts over
        local map = nil
        if pawns[1] and os.clock() - (MapAt or -100) >= 2 then MapAt = os.clock(); map = MapOf(pawns[1]) end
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
    if LogFile then pcall(function() LogFile:flush() end) end
    if not ok then Log("scan failed: %s", tostring(err)) end
    Scanning = false
end

local function Tick()
    LastScan = os.clock()
    Scan()
end

---------------------------------------------------------------- who applied what (hooks, game thread)
-- v3: nothing is hooked while the game starts. The hooks below are put in only once a player character is in the
-- world, and they only read: no game functions are called from inside them.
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
-- an ability object lives inside the actor that owns it
local function AbilityOwner(ab)
    local o = Get(function() return ab:GetOuter() end)
    if Valid(o) and not IsPlayerActor(o) then
        local oo = Get(function() return o:GetOuter() end)
        if IsPlayerActor(oo) then return oo end
    end
    return o
end
local function AbilityText(ab)
    local o = AbilityOwner(ab)
    return string.format("%s (on %s)", ClassName(ab), IsPlayerActor(o) and PlayerName(o) or NameOf(o))
end
local function KeepAbility(ab, cls)
    return IsPlayerActor(AbilityOwner(ab)) or Interesting(cls) or Interesting(ClassName(ab))
end
local function AscOwnerText(asc)
    local av = Get(function() return asc.AvatarActor end)
    if not Valid(av) then av = Get(function() return asc.OwnerActor end) end
    if not Valid(av) then av = Get(function() return asc:GetOuter() end) end
    return (IsPlayerActor(av) and PlayerName(av) or NameOf(av)), IsPlayerActor(av)
end

local function Hook(path, fn)
    local ok, err = pcall(function()
        RegisterHook(path, function(...)
            local args = { ... }
            pcall(fn, table.unpack(args))
        end)
    end)
    Log("hook %s %s%s", ok and "ok  " or "FAIL", path:gsub("^/Script/", ""), ok and "" or (" (" .. tostring(err) .. ")"))
    return ok
end

local GA = "/Script/GameplayAbilities.GameplayAbility:"
local ASCF = "/Script/GameplayAbilities.AbilitySystemComponent:"
local LIB = "/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:"

local function EffectHooks()
    Hook(GA .. "BP_ApplyGameplayEffectToOwner", function(self, cls, level, stacks)
        local ab, c = self:get(), ClassArg(cls)
        if KeepAbility(ab, c) then
            Log("APPLY  %s -> owner: %s level=%s stacks=%s", AbilityText(ab), c, Num(Get(function() return level:get() end)), Num(Get(function() return stacks:get() end)))
        end
    end)
    Hook(GA .. "MakeOutgoingGameplayEffectSpec", function(self, cls, level)
        local ab, c = self:get(), ClassArg(cls)
        if KeepAbility(ab, c) then
            Log("SPEC   %s makes %s level=%s", AbilityText(ab), c, Num(Get(function() return level:get() end)))
        end
    end)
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
    Hook(LIB .. "AssignTagSetByCallerMagnitude", function(ctx, spec, tag, mag)
        local tn = Get(function() return tag:get().TagName:ToString() end) or "?"
        if Interesting(tn) then Log("SETBYCALLER tag %s = %s", tn, Num(Get(function() return mag:get() end))) end
    end)
end

---------------------------------------------------------------- start
-- The scan runs from the player character's own tick (the same hook other mods use in this game), so it is always on
-- the game thread. The hook is put in once a player character exists; until then this mod does nothing at all.
---------------------------------------------------------------- v10: who gives shields, and with what
local SHIELD_FNS = { "AddShield", "AddShieldValueToExisingShield", "InternalAdjustShield", "RefreshShieldsWithTags",
                     "TryRemoveShieldsByTagQuery", "TryRemoveShieldByGUID", "InternalRemoveShieldByIndex", "UpdateShieldDataFromAbilitySystem" }
local function ArgText(p)
    local v = Get(function() return p:get() end)
    if v == nil then return "nil" end
    if type(v) ~= "userdata" then return tostring(v) end
    return FieldText(v)
end
local ShieldHooked, ShieldTries = false, 0
local function ShieldHooks()
    if ShieldHooked then return true end
    ShieldTries = ShieldTries + 1
    local obj = Get(function() return FindFirstOf("shieldable_bpc_C") end)   -- the class default is enough here
    if not Valid(obj) then
        if ShieldTries % 15 == 0 then Log("shield component class not loaded yet (try %d)", ShieldTries) end
        return false
    end
    local full = Get(function() return obj:GetClass():GetFullName() end) or ""
    local path = full:match("%s(/%S+)$")
    if not path then Log("shield component class path not readable: %s", full); ShieldHooked = true; return true end
    ShieldHooked = true
    Log("shield component class: %s", path)
    for _, fn in ipairs(SHIELD_FNS) do
        local fpath = path .. ":" .. fn
        -- parameter names, from the function object itself
        local params = {}
        pcall(function()
            local f = StaticFindObject(fpath)
            f:ForEachProperty(function(pp) params[#params + 1] = pp:GetFName():ToString():gsub("_%d+_%x+$", "") end)
        end)
        local ok, err = pcall(function()
            RegisterHook(fpath, function(ctx, ...)
                local args = { ... }
                pcall(function()
                    local comp = ctx:get()
                    local owner = Get(function() return comp:GetOuter() end)
                    local parts = {}
                    for i, a in ipairs(args) do parts[#parts + 1] = (params[i] or ("arg" .. i)) .. "=" .. ArgText(a) end
                    local cv = Get(function() return comp.CachedShieldValue end)
                    Log("SHIELD %s on %s: %s   (shield now %s)", fn, Valid(owner) and PlayerName(owner) or "?", table.concat(parts, " "), Num(cv))
                end)
            end)
        end)
        Log("hook %s %s (%s)%s", ok and "ok  " or "FAIL", fn, #params > 0 and table.concat(params, ", ") or "params not readable", ok and "" or (" " .. tostring(err)))
    end
    return true
end

local TICK = "/Game/Blueprints/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceiveTick"
local Ready, Tries = false, 0

Log("==== %s loaded in the %s (%s), file %s. Waiting for a player character.", VERSION, IsServer and "server copy" or "game", Role, tostring(LogPath))

LoopAsync(2000, function() return ShieldHooks() end)

if IsServer then return end                 -- server copy: the shield hooks above are all

LoopAsync(2000, function()
    if Ready then return true end            -- done: stop this loop
    Tries = Tries + 1
    -- v5: no object lookup here (FindFirstOf can hand back the class default and never a live character); the hook
    -- itself is simply tried until the player character's blueprint is loaded
    local ok, err = pcall(function()
        RegisterHook(TICK, function(self)
            -- every character, every frame: only this check. In the last 150 ms before a scan every ticking
            -- character is noted, so the scan knows all of them.
            local ms = (os.clock() - LastScan) * 1000
            if ms < SCAN_MS - 150 then return end
            pcall(function() SawPawn(self:get()) end)
            if ms >= SCAN_MS then pcall(Tick) end
        end)
    end)
    if not ok then
        if Tries % 15 == 0 then Log("player tick hook not ready yet (try %d): %s", Tries, tostring(err)) end
        return false
    end
    Ready = true
    Log("player tick hooked: scans every %d ms from its tick", SCAN_MS)
    -- v6: the effect hooks are left out (they are where the server trouble most likely was); the scan is enough
    return true
end)
