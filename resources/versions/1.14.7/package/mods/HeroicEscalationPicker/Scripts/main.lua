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
-- server files read pick.txt every time a Heroic Escalation starts. Server files from before this mod do not: the
-- first time the game starts with this mod, it updates them itself (see "the server files" below), and your pick
-- works from the next Play. Needs Modded mode on in the launcher.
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

---------------------------------------------------------------- the server files (Lua only, no installer)
-- The pick only counts when the Dauntless Forever 1.14.7 server files read pick.txt. When they do not yet, and this mod
-- folder carries the updated ones (server\ with hashes.txt), the mod puts them in place itself:
--  - only into the folder the launcher gives the game in D1147_DIR (Modded mode), and only when it is ...\versions\1.14.7
--    (never an Infinite / Forever world);
--  - only over files that are exactly the 2026-11-30 originals (or an earlier picker version), checked by SHA-256, so a
--    newer launcher update is never overwritten; each original is saved next to it as <name>.before-heroic-picker;
--  - the launcher's file list (.package-files.json) gets the new hashes, so the launcher does not "repair" them back.
-- The server is already running when the game starts, so it counts from the NEXT Play.
-- Undo: in the launcher, More > Repair the launcher files (or rename the .before-heroic-picker files back).

-- SHA-256 (Lua 5.3+ integers), upper-case hex
local function sha256(msg)
    local k = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2 }
    local M = 0xffffffff
    local function rotr(x, n) return ((x >> n) | (x << (32 - n))) & M end
    local h = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
    local len = #msg
    msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
    local w = {}
    for chunk = 1, #msg, 64 do
        for t = 0, 15 do w[t] = string.unpack(">I4", msg, chunk + t * 4) end
        for t = 16, 63 do
            local a, b = w[t - 15], w[t - 2]
            local s0 = rotr(a, 7) ~ rotr(a, 18) ~ (a >> 3)
            local s1 = rotr(b, 17) ~ rotr(b, 19) ~ (b >> 10)
            w[t] = (w[t - 16] + s0 + w[t - 7] + s1) & M
        end
        local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
        for t = 0, 63 do
            local S1 = rotr(e, 6) ~ rotr(e, 11) ~ rotr(e, 25)
            local ch = (e & f) ~ ((~e) & g)
            local t1 = (hh + S1 + ch + k[t + 1] + w[t]) & M
            local S0 = rotr(a, 2) ~ rotr(a, 13) ~ rotr(a, 22)
            local maj = (a & b) ~ (a & c) ~ (b & c)
            local t2 = (S0 + maj) & M
            hh, g, f, e, d, c, b, a = g, f, e, (d + t1) & M, c, b, a, (t1 + t2) & M
        end
        h[1], h[2], h[3], h[4] = (h[1] + a) & M, (h[2] + b) & M, (h[3] + c) & M, (h[4] + d) & M
        h[5], h[6], h[7], h[8] = (h[5] + e) & M, (h[6] + f) & M, (h[7] + g) & M, (h[8] + hh) & M
    end
    local out = {}
    for i = 1, 8 do out[i] = string.format("%08X", h[i]) end
    return table.concat(out)
end

local function readBin(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local t = f:read("a")
    f:close()
    return t
end

local function writeBin(p, t)
    local f = io.open(p, "wb")
    if not f then return false end
    f:write(t)
    f:close()
    return true
end

-- .package-files.json: set the size and sha256 of one entry ("rel": { "size": n, "sha256": "..." })
local function setManifestEntry(text, rel, size, hash)
    local at = text:find('"' .. rel .. '"', 1, true)
    if not at then return text, false end
    local close = text:find("}", at, true)
    if not close then return text, false end
    local entry = text:sub(at, close)
    entry = entry:gsub('("size"%s*:%s*)%d+', "%1" .. size, 1)
    entry = entry:gsub('("sha256"%s*:%s*")%x*(")', "%1" .. hash .. "%2", 1)
    return text:sub(1, at - 1) .. entry .. text:sub(close + 1), true
end

local function serverFiles()
    local root = os.getenv("D1147_DIR")
    if not root or root == "" then
        return "server files: not checked (no D1147_DIR: start the game from the launcher with Modded mode on)"
    end
    root = root:gsub("[/\\]+$", "")
    if not root:lower():match("[/\\]versions[/\\]1%.14%.7$") then
        return "server files: not touched (" .. root .. " is not the 1.14.7 folder, e.g. an Infinite world)"
    end
    local current = readFile(root .. "\\backend\\modes1147.js") or ""
    if current:find("HeroicEscalationPicker", 1, true) then return "server files: ready (" .. root .. ")" end

    local list = readFile(Dir .. "\\server\\hashes.txt")
    if not list then
        return "server files: NOT UPDATED (" .. root .. ") and this mod folder has no server\\ folder to update them with. " ..
            "Your pick is ignored: get the full HeroicEscalationPicker download."
    end
    -- check every file before changing any
    local todo = {}
    for line in list:gmatch("[^\r\n]+") do
        local parts = {}
        for x in line:gmatch("%S+") do parts[#parts + 1] = x end
        if #parts >= 3 then
            local rel = parts[1]
            local win = rel:gsub("/", "\\")
            local new = readBin(Dir .. "\\server\\" .. win)
            if not new or sha256(new) ~= parts[3] then return "server files: this mod's server\\" .. win .. " is damaged; download the mod again" end
            local have = readBin(root .. "\\" .. win)
            local hh = have and sha256(have) or "missing"
            local known = (hh == parts[2])
            for i = 4, #parts do if hh == parts[i] then known = true end end
            if hh ~= parts[3] then
                if not known then
                    return "server files: NOT UPDATED. " .. win .. " is not the 2026-11-30 version (a newer launcher update?), so nothing was changed. " ..
                        "Your pick is ignored until the launcher's own update has the Heroic Escalation rule."
                end
                todo[#todo + 1] = { rel = rel, win = win, new = new, old = have }
            end
        end
    end
    if #todo == 0 then return "server files: ready (" .. root .. ")" end
    local manifest = readFile(root .. "\\.package-files.json")
    for _, f in ipairs(todo) do
        local bak = root .. "\\" .. f.win .. ".before-heroic-picker"
        if not readBin(bak) then
            if not writeBin(bak, f.old) then return "server files: could not save a backup of " .. f.win .. "; nothing more changed" end
        end
        if not writeBin(root .. "\\" .. f.win, f.new) or sha256(readBin(root .. "\\" .. f.win) or "") ~= sha256(f.new) then
            return "server files: could not write " .. f.win .. " (an antivirus holding it?). The originals are saved next to them as *.before-heroic-picker"
        end
        if manifest then manifest = setManifestEntry(manifest, f.rel, #f.new, sha256(f.new)) end
    end
    if manifest then
        writeBin(root .. "\\.package-files.json.heroic-picker-old", readBin(root .. "\\.package-files.json") or "")
        writeBin(root .. "\\.package-files.json", manifest)
    end
    return "server files: UPDATED (" .. #todo .. " files in " .. root .. "). Close the game and press Play again once: " ..
        "from then on your pick works. The originals are saved next to them as *.before-heroic-picker."
end

local function serverFilesCheck()
    local ok, r = pcall(serverFiles)
    if ok then return r end
    return "server files: check failed (" .. tostring(r) .. ")"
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
