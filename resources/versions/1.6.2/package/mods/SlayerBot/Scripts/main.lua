-- SPDX-License-Identifier: AGPL-3.0-only
-- SlayerBot for Dauntless 1.6.2 (Dauntless Forever / UE4SS): the "eyes" of the bot.
-- Ten times a second it writes what it sees (you, your camera, the behemoths) to slayerbot.json. bot\bot.js reads
-- that file and decides; bot\input.ps1 presses the keys. This script only READS properties, it changes nothing in
-- the game (calling game functions from Lua is not reliable in this setup; see the healthbar mod).
-- Finding the local player and the health attribute sets works the same way as in the healthbar mod.

local TICK_MS, LIST_EVERY, SEARCH_EVERY = 100, 2.0, 3.0

local function log(m) print("[SlayerBot] " .. tostring(m) .. "\n") end
local logged = {}
local function logOnce(k, m) if not logged[k] then logged[k] = true log(m) end end

local function get(o, prop)
    if o == nil then return nil end
    local ok, v = pcall(function() return o[prop] end)
    if ok then return v end
    return nil
end
local function valid(o)
    if not o then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v or false
end
local function nameOf(o)
    local ok, n = pcall(function() return o:GetFullName() end)
    return ok and n or nil
end
local function pathOf(full) return full and full:match("^%S+%s+(.+)$") end
local function num(v) return type(v) == "number" and v == v and math.abs(v) < 1e12 and v or nil end
local function str(v)
    if type(v) == "string" then return v end
    local ok, s = pcall(function() return v:ToString() end)
    return ok and type(s) == "string" and s or nil
end
local function J(s) return '"' .. tostring(s or ""):gsub('[%c"\\]', "") .. '"' end
local function N(v) return v and string.format("%.2f", v) or "null" end

local Dir = os.getenv("DF_METER_DIR")
    or (os.getenv("LOCALAPPDATA") and (os.getenv("LOCALAPPDATA") .. "\\DauntlessOffline")) or nil
local OutFile = Dir and (Dir .. "\\slayerbot.json")
local KeyFile = Dir and (Dir .. "\\slayerbot-keys.json")

---------------------------------------------------------------- the local player (hidden server copies have none)
local pcCache, lastSearch = nil, -100
local function getPC(now)
    if valid(pcCache) then return pcCache end
    pcCache = nil
    if now - lastSearch < SEARCH_EVERY then return nil end
    lastSearch = now
    for _, cls in ipairs({ "player_controller_bp_C", "ArchonPlayerController", "PlayerController" }) do
        for _, pc in ipairs(FindAllOf(cls) or {}) do
            local n = valid(pc) and nameOf(pc)
            if n and not n:find("Default__", 1, true) then
                local pl = get(pc, "Player")
                local pn = valid(pl) and nameOf(pl)
                if pn and pn:lower():gsub("_", ""):find("localplayer", 1, true) then
                    pcCache = pc
                    log("local player found: " .. n)
                    return pc
                end
            end
        end
    end
    return nil
end

---------------------------------------------------------------- health
local attrSets, attrMissAt = {}, {}
-- the health set that belongs to one of these objects (its path starts with the owner's path); the biggest wins
local function healthOf(key, owners, now)
    local a = attrSets[key]
    if not valid(a) then
        a, attrSets[key] = nil, nil
        if attrMissAt[key] and now - attrMissAt[key] < 2 then return nil end
        local best = -1
        local sets = FindAllOf("ArchonHealthAttributeSet") or {}
        for _, owner in ipairs(owners) do
            local prefix = pathOf(nameOf(owner))
            prefix = prefix and (prefix .. ".")
            for _, s in ipairs(prefix and sets or {}) do
                local sp = valid(s) and pathOf(nameOf(s))
                if sp and sp:sub(1, #prefix) == prefix then
                    local m = num(get(s, "MaxHealth")) or 0
                    if m > best then a, best = s, m end
                end
            end
        end
        if not a then attrMissAt[key] = now return nil end
        attrSets[key], attrMissAt[key] = a, nil
    end
    return num(get(a, "CurrentHealth")), num(get(a, "MaxHealth"))
end

local function posOf(actor)
    local root = get(actor, "RootComponent")
    if not valid(root) then return nil end
    local l, r = get(root, "RelativeLocation"), get(root, "RelativeRotation")
    local x, y, z = num(get(l, "X")), num(get(l, "Y")), num(get(l, "Z"))
    if not (x and y and z) then return nil end
    return x, y, z, num(get(r, "Yaw"))
end

---------------------------------------------------------------- behemoths
local bList, lastList = {}, -100
local function behemoths(now)
    if now - lastList >= LIST_EVERY then
        lastList, bList = now, {}
        for _, b in ipairs(FindAllOf("ArchonBehemoth") or {}) do
            local n = valid(b) and nameOf(b)
            if n and not n:find("Default__", 1, true) then bList[#bList + 1] = b end
        end
    end
    return bList
end

---------------------------------------------------------------- key bindings, from the engine's own input settings
local keysDone, keysTryAt = false, -100
local function writeKeys(now)
    if keysDone or not KeyFile or now - keysTryAt < 5 then return end
    keysTryAt = now
    local s = StaticFindObject("/Script/Engine.Default__InputSettings")
    if not valid(s) then return end
    local out = {}
    for _, kind in ipairs({ { "ActionMappings", "ActionName" }, { "AxisMappings", "AxisName" } }) do
        pcall(function()
            get(s, kind[1]):ForEach(function(_, elem)
                local e = elem:get()
                local name, key = str(get(e, kind[2])), str(get(get(e, "Key"), "KeyName"))
                if name and key then
                    out[#out + 1] = string.format('{"name":%s,"key":%s,"scale":%s}', J(name), J(key), N(num(get(e, "Scale"))))
                end
            end)
        end)
    end
    if #out == 0 then logOnce("nokeys", "could not read the key bindings; set them in bot-config.json") return end
    local f = io.open(KeyFile, "w")
    if not f then return end
    f:write("[" .. table.concat(out, ",\n") .. "]") f:close()
    keysDone = true
    log("key bindings written: " .. #out)
end

---------------------------------------------------------------- one pass
local seq = 0
local function tick()
    local now = os.clock()
    local pc = getPC(now)
    if not pc or not OutFile then return end
    writeKeys(now)

    local me, view = "null", "null"
    local pawn = get(pc, "Pawn")
    if valid(pawn) then
        local x, y, z, yaw = posOf(pawn)
        if x then
            local hp, mx = healthOf("me:" .. (nameOf(pawn) or ""), { pawn, get(pc, "PlayerState") }, now)
            me = string.format('{"x":%s,"y":%s,"z":%s,"yaw":%s,"hp":%s,"max":%s}', N(x), N(y), N(z), N(yaw), N(hp), N(mx))
            logOnce("me", "position ok, my health: " .. tostring(hp) .. " / " .. tostring(mx))
        else
            logOnce("nopos", "could not read my position")
        end
    end
    local weapon = num(get(get(pawn, "Weapon"), "WeaponType")) or 0     -- same as in DamageMeter
    local rot = get(pc, "ControlRotation")
    local vy = num(get(rot, "Yaw"))
    if vy then view = string.format('{"yaw":%s,"pitch":%s}', N(vy), N(num(get(rot, "Pitch")))) end

    local list = {}
    for _, b in ipairs(behemoths(now)) do
        local key = valid(b) and nameOf(b)
        local x, y, z, yaw
        if key then x, y, z, yaw = posOf(b) end
        if x then
            local hp, mx = healthOf(key, { b }, now)
            list[#list + 1] = string.format('{"id":%s,"x":%s,"y":%s,"z":%s,"yaw":%s,"hp":%s,"max":%s}',
                J(key), N(x), N(y), N(z), N(yaw), N(hp), N(mx))
        end
    end

    seq = seq + 1
    local f = io.open(OutFile, "w")
    if not f then logOnce("open", "cannot write " .. OutFile) return end
    f:write(string.format('{"v":1,"seq":%d,"weapon":%.0f,"me":%s,"view":%s,"behemoths":[%s]}', seq, weapon, me, view, table.concat(list, ",")))
    f:close()
    logOnce("writing", "writing " .. OutFile)
end

LoopAsync(TICK_MS, function()
    local ok, e = pcall(tick)
    if not ok then logOnce("tick", "ERROR: " .. tostring(e)) end
    return false
end)
log("loaded; will write " .. tostring(OutFile))
