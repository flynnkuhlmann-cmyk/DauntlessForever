-- SPDX-License-Identifier: AGPL-3.0-only
-- HeroicEscalationPicker: pick which Heroic Escalation you play in Dauntless 1.14.7 (Dauntless Forever / UE4SS)
-- Licence: AGPL-3.0-only. Keep this notice.
--
-- Changes the same thing as the Game Rule "Heroic Escalation", in game and without restarting. Your pick is written to
-- pick.txt in this mod's folder; the Dauntless Forever backend reads it each time you start a Heroic Escalation and
-- sends you to the Heroic you picked instead of this week's. While this mod is on, its pick wins over the Game Rule.
--
--   F9    next Heroic      (This week's -> Blaze -> Shock -> Umbral -> Terra -> Frost -> Radiant -> This week's)
--   F10   previous Heroic
--
-- How to use: pick with F9, then start the Heroic Escalation the game offers this week. The Escalation screen still
-- shows this week's name and art. Easy and Hard escalations are not changed.
-- Each change is a [HeroicEscalationPicker] line in UE4SS.log (Ctrl+O shows UE4SS's window).
-- Only the PC that runs the game's backend counts: solo, or the host of a LAN / Online game (the host's pick is
-- everyone's). Not used in Infinite (Forever) worlds or in games open to everyone.

local NAMES = { [0] = "This week's Heroic", "Blaze", "Shock", "Umbral", "Terra", "Frost", "Radiant" }
local COUNT = 6

local function log(m) print("[HeroicEscalationPicker] " .. tostring(m) .. "\n") end

local function fileExists(p)
    local f = io.open(p, "r")
    if f then f:close() return true end
    return false
end

-- this mod's own folder (the one that holds Scripts\)
local function modFolder()
    local function scriptsParent(p)
        if not p then return nil end
        p = p:gsub("^@", "")
        local dir = p:match("^(.*)[/\\][Ss][Cc][Rr][Ii][Pp][Tt][Ss][/\\][^/\\]*$")
        if dir and dir:match("^%a:[/\\]") then return dir end
        return nil
    end
    local ok, info = pcall(function() return debug.getinfo(1, "S") end)
    if ok and info then
        local d = scriptsParent(info.source)
        if d then return d end
    end
    -- UE4SS puts every mod's Scripts folder on package.path: take this mod's
    for entry in tostring(package.path):gmatch("[^;]+") do
        local dir = entry:match("^(.*[/\\]HeroicEscalationPicker)[/\\][Ss][Cc][Rr][Ii][Pp][Tt][Ss][/\\]%?%.lua$")
        if dir and dir:match("^%a:[/\\]") and fileExists(dir .. "\\Scripts\\main.lua") then return dir end
    end
    return nil
end

local Dir = modFolder()
local PickFile = Dir and (Dir .. "\\pick.txt")
if not PickFile then log("could not find this mod's folder: picks cannot be saved") end

local function readPick()
    if not PickFile then return 0 end
    local f = io.open(PickFile, "r")
    if not f then return 0 end
    local t = f:read("*a") or ""
    f:close()
    local n = tonumber(t:match("%d+"))
    if n and n >= 0 and n <= COUNT then return math.floor(n) end
    return 0
end

local Pick = readPick()

local function writePick(n)
    if not PickFile then log("no folder to save the pick in") return end
    local f = io.open(PickFile, "w")
    if not f then log("could not write " .. PickFile) return end
    f:write(tostring(n) .. "\r\n")
    f:close()
end

local function setPick(n)
    Pick = n % (COUNT + 1)
    writePick(Pick)
    log("Heroic Escalation: " .. NAMES[Pick] .. " (" .. Pick .. "/" .. COUNT .. ")" ..
        (Pick == 0 and "" or ". Start this week's Heroic Escalation to play it."))
end

RegisterKeyBind(Key.F9, function() setPick(Pick + 1) end)
RegisterKeyBind(Key.F10, function() setPick(Pick - 1) end)

if PickFile and not fileExists(PickFile) then writePick(Pick) end
log("loaded. Heroic Escalation: " .. NAMES[Pick] .. ". F9 next, F10 previous.")
