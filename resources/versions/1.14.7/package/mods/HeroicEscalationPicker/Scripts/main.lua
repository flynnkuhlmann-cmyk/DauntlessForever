-- SPDX-License-Identifier: AGPL-3.0-only
-- HeroicEscalationPicker: pick which Heroic Escalation you play in Dauntless 1.14.7 (Dauntless Forever / UE4SS)
-- Licence: AGPL-3.0-only. Keep this notice.
--
-- HOW TO PICK: open settings.txt in this mod's folder (HeroicEscalationPicker\settings.txt), change the line
--     heroic = this week
-- to one of: this week, Blaze, Shock, Umbral, Terra, Frost, Radiant   (for example  heroic = Frost)  and save.
-- The mod notices the change within a few seconds, even while the game is running. Or press in game:
--   F9    next Heroic      (This week's -> Blaze -> Shock -> Umbral -> Terra -> Frost -> Radiant -> This week's)
--   F8    previous Heroic   (not F10: UE4SS's ConsoleEnablerMod uses F10 for its console)
-- (the keys rewrite settings.txt, so the file always shows the current pick).
-- Then start the Heroic Escalation the game offers this week: you go to the one you picked. The Escalation screen still
-- shows this week's name and art. Easy and Hard escalations are not changed.
--
-- How it works: the mod writes the pick as a number to pick.txt next to settings.txt; the Dauntless Forever 1.14.7
-- server files read pick.txt every time a Heroic Escalation starts (they need the Heroic Escalation Picker update).
-- Each change is a [HeroicEscalationPicker] line in UE4SS.log (Ctrl+O shows UE4SS's window).
-- Only the PC that runs the game's backend counts: solo, or the host of a LAN / Online game (the host's pick is
-- everyone's). Not used in Infinite (Forever) worlds or in games open to everyone.

local NAMES = { [0] = "this week", "Blaze", "Shock", "Umbral", "Terra", "Frost", "Radiant" }
local COUNT = 6
local CHECK_EVERY_MS = 2000   -- how often settings.txt is read again

local function log(m) print("[HeroicEscalationPicker] " .. tostring(m) .. "\n") end

local function readFile(p)
    local f = io.open(p, "r")
    if not f then return nil end
    local t = f:read("*a")
    f:close()
    return t
end

local function writeFile(p, t)
    local f = io.open(p, "w")
    if not f then log("could not write " .. p) return false end
    f:write(t)
    f:close()
    return true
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
        if dir and dir:match("^%a:[/\\]") and readFile(dir .. "\\Scripts\\main.lua") then return dir end
    end
    return nil
end

local Dir = modFolder()
if not Dir then log("could not find this mod's folder: settings.txt cannot be read") return end
local SettingsFile = Dir .. "\\settings.txt"
local PickFile = Dir .. "\\pick.txt"

---------------------------------------------------------------- settings.txt
local function settingsText(n)
    return "# Heroic Escalation Picker - pick which Heroic Escalation you play (Dauntless Forever 1.14.7)\r\n" ..
        "#\r\n" ..
        "# Change the last line to one of these and save:\r\n" ..
        "#   this week   Blaze   Shock   Umbral   Terra   Frost   Radiant\r\n" ..
        "# Then start the Heroic Escalation the game offers this week: you go to the one you picked.\r\n" ..
        "# Works while the game is running (read again every few seconds). In game: F9 next, F8 previous.\r\n" ..
        "# Easy and Hard escalations are not changed. When you host, your pick is everyone's.\r\n" ..
        "#\r\n" ..
        "heroic = " .. NAMES[n] .. "\r\n"
end

-- the pick in a settings text: 0..6, or nil when there is no usable "heroic =" line
local function parse(t)
    if not t then return nil end
    for raw in (t .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local line = raw:gsub("#.*", "")
        local v = line:match("^%s*[Hh][Ee][Rr][Oo][Ii][Cc]%s*[=:]%s*(.-)%s*$")
        if v then
            v = (v:lower():gsub("[\"']", ""))
            if v == "" or v == "0" or v == "this week" or v == "thisweek" or v == "this week's" or v == "default" then return 0 end
            local n = tonumber(v)
            if n and n >= 1 and n <= COUNT and n == math.floor(n) then return n end
            for i = 1, COUNT do
                local name = NAMES[i]:lower()
                if v:sub(1, #name) == name then return i end
            end
            log("settings.txt: \"" .. v .. "\" is not a Heroic Escalation; use this week, Blaze, Shock, Umbral, Terra, Frost or Radiant")
            return nil
        end
    end
    return nil
end

local Pick = nil
local LastText = nil

local function apply(n, why)
    if n == Pick then return end
    Pick = n
    writeFile(PickFile, tostring(n) .. "\r\n")
    log("Heroic Escalation: " .. (n == 0 and "this week's" or NAMES[n]) .. " (" .. why .. ")" ..
        (n == 0 and "" or ". Start this week's Heroic Escalation to play it."))
end

local function readSettings(why)
    local t = readFile(SettingsFile)
    if t == nil then
        -- first start: make settings.txt, keeping an earlier pick from pick.txt
        local old = tonumber(((readFile(PickFile) or ""):match("%d+")))
        local n = (old and old >= 0 and old <= COUNT) and old or 0
        t = settingsText(n)
        writeFile(SettingsFile, t)
        log("made " .. SettingsFile)
    end
    if t == LastText then return end
    LastText = t
    local n = parse(t)
    if n ~= nil then apply(n, why) end
end

-- F9 / F8: change the pick and rewrite the "heroic =" line in settings.txt (the comments stay)
local function step(d)
    local n = ((Pick or 0) + d) % (COUNT + 1)
    local t = readFile(SettingsFile) or settingsText(n)
    local done = false
    local out = {}
    for raw in (t .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local line = raw
        if not done and line:gsub("#.*", ""):match("^%s*[Hh][Ee][Rr][Oo][Ii][Cc]%s*[=:]") then
            line = "heroic = " .. NAMES[n]
            done = true
        end
        out[#out + 1] = line
    end
    while #out > 0 and out[#out] == "" do out[#out] = nil end
    if not done then out[#out + 1] = "heroic = " .. NAMES[n] end
    t = table.concat(out, "\r\n") .. "\r\n"
    writeFile(SettingsFile, t)
    LastText = t
    apply(n, d > 0 and "F9" or "F8")
end

-- Are the Dauntless Forever server files new enough to use pick.txt? (they live in the launcher's data folder)
local function serverFilesCheck()
    local tried = {}
    for _, base in ipairs({ os.getenv("LOCALAPPDATA"), os.getenv("USERPROFILE") and (os.getenv("USERPROFILE") .. "\\AppData\\Local") }) do
        if base then
            for _, folder in ipairs({ "DauntlessForever", "DauntlessOffline" }) do
                local f = base .. "\\" .. folder .. "\\versions\\1.14.7\\backend\\modes1147.js"
                local t = readFile(f)
                if t then
                    if t:find("HeroicEscalationPicker", 1, true) then return "server files: ready (" .. f .. ")" end
                    return "server files: NOT UPDATED (" .. f .. "). Your pick is ignored and you get this week's Heroic: " ..
                        "close the game and run INSTALL.bat from HeroicEscalationPicker-portable.zip once."
                end
                tried[#tried + 1] = f
            end
        end
    end
    return "server files: could not check (not found in " .. table.concat(tried, ", ") .. "). If you still get this week's Heroic, run INSTALL.bat."
end

readSettings("settings.txt")
if Pick == nil then apply(0, "no usable heroic line in settings.txt") end

RegisterKeyBind(Key.F9, function() step(1) end)
RegisterKeyBind(Key.F8, function() step(-1) end)
LoopAsync(CHECK_EVERY_MS, function()
    local ok, e = pcall(readSettings, "settings.txt changed")
    if not ok then log("reading settings.txt failed: " .. tostring(e)) end
    return false   -- keep checking
end)

log("loaded. Edit " .. SettingsFile .. " or press F9 (next) / F8 (previous).")
log(serverFilesCheck())
