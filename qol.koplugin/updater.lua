--[[
QoL updates over Wi-Fi.

At most two copies of QoL are ever on the device:
  plugins/qol.koplugin                the one KOReader runs
  plugins/.qol-backup/qol.koplugin    the previous version, for "Roll back"
KOReader only loads folders directly in plugins/ whose names end in
.koplugin, so the backup (inside a hidden folder) is never loaded. Keeping it
in plugins/ also keeps it on the same storage, so swapping is a rename.

An update:
  1. asks GitHub for the latest release of V415HU/QoL-by-Vai
  2. downloads its QoL-by-Vai-*.zip, checks size and GitHub's SHA-256
  3. checks the zip really holds a QoL plugin, and reads its version
  4. unpacks it into plugins/.qol-update
  5. replaces the old backup with the running version, and puts the new one
     in its place; if the second step fails, the running version goes back.
]]

local lfs = require("libs/libkoreader-lfs")

local Updater = {
    REPO = "V415HU/QoL-by-Vai",
    ASSET_PATTERN = "^QoL%-by%-Vai%-.*%.zip$",
    MAX_ZIP = 20 * 1024 * 1024,
    MAX_ENTRIES = 500,
}

local deps = {}
-- plugin_path, version, http (function(url, binary?) -> code, headers, body),
-- Archiver, sha256 (function(data) -> hex), json_decode
-- KOReader gives plugins a path relative to its own folder ("plugins/qol.koplugin").
local function absolute(path)
    if type(path) ~= "string" or path:sub(1, 1) == "/" then return path end
    return lfs.currentdir() .. "/" .. path:gsub("^%./", "")
end
Updater._absolute = absolute

function Updater.setup(d)
    for k, v in pairs(d) do deps[k] = v end
    deps.plugin_path = absolute(deps.plugin_path)
end

local function pluginsDir() return deps.plugin_path:match("^(.*)/[^/]+$") end
function Updater.backupRoot() return pluginsDir() .. "/.qol-backup" end
function Updater.backupPath() return Updater.backupRoot() .. "/qol.koplugin" end
local function stagingDir() return pluginsDir() .. "/.qol-update" end
local function rollbackTmp() return pluginsDir() .. "/.qol-rollback" end
function Updater.tempDir() return pluginsDir() end

local function exists(p) return lfs.attributes(p, "mode") ~= nil end

local function removeTree(path, depth)
    depth = depth or 0
    if depth > 12 then return end
    local attr = lfs.attributes(path)
    if not attr then return end
    if attr.mode == "directory" then
        for name in lfs.dir(path) do
            if name ~= "." and name ~= ".." then removeTree(path .. "/" .. name, depth + 1) end
        end
        lfs.rmdir(path)
    else
        os.remove(path)
    end
end
Updater._removeTree = removeTree

local function makePath(path)
    local acc = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        if not exists(acc) then lfs.mkdir(acc) end
    end
    return lfs.attributes(path, "mode") == "directory"
end

-- "1.10" > "1.9", "1.3.1" > "1.3", "v1.4" == "1.4"
function Updater.compare(a, b)
    local function parts(v)
        local t = {}
        for n in tostring(v or ""):gsub("^[vV]", ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
        return t
    end
    local pa, pb = parts(a), parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x < y and -1 or 1 end
    end
    return 0
end

local function versionIn(main_lua)
    return type(main_lua) == "string" and main_lua:match('local VERSION%s*=%s*"([%d%.]+)"') or nil
end

---------------------------------------------------------------------------
-- GitHub
---------------------------------------------------------------------------

-- { version, tag, notes, url, size, digest } or nil, error
function Updater.latest()
    local code, _h, body = deps.http("https://api.github.com/repos/" .. Updater.REPO .. "/releases/latest")
    if code ~= 200 or not body then
        return nil, code == 404 and "No releases found." or ("GitHub didn't answer (" .. tostring(code) .. ").")
    end
    local ok, rel = pcall(deps.json_decode, body)
    if not ok or type(rel) ~= "table" then return nil, "Couldn't read GitHub's answer." end
    local asset
    for _i, a in ipairs(type(rel.assets) == "table" and rel.assets or {}) do
        if type(a) == "table" and type(a.name) == "string" and a.name:match(Updater.ASSET_PATTERN) then
            asset = a
            break
        end
    end
    if not asset or type(asset.browser_download_url) ~= "string" then
        return nil, "The latest release has no QoL-by-Vai zip attached."
    end
    local tag = tostring(rel.tag_name or "")
    local digest = type(asset.digest) == "string" and asset.digest:match("^sha256:(%x+)$") or nil
    return {
        version = tag:gsub("^[vV]", ""),
        tag = tag,
        notes = type(rel.body) == "string" and rel.body or "",
        url = asset.browser_download_url,
        size = tonumber(asset.size),
        digest = digest and digest:lower() or nil,
    }
end

-- The release notes, shortened for a dialog: no markdown marks, ~12 lines.
function Updater.shortNotes(notes, max_lines)
    max_lines = max_lines or 12
    local out = {}
    for line in (notes or ""):gmatch("[^\r\n]+") do
        line = line:gsub("^#+%s*", ""):gsub("%*%*", ""):gsub("`", ""):gsub("^%s*[-*]%s+", "• ")
        if line:match("^Install") then break end -- the install steps aren't news
        if line:match("%S") then out[#out + 1] = line end
        if #out >= max_lines then out[#out + 1] = "…"; break end
    end
    return table.concat(out, "\n")
end

-- Download to dest (deps.http follows redirects; a QoL zip is small enough
-- to hold in memory). Returns true or nil, error.
function Updater.download(url, dest, expected_size)
    local code, _h, body = deps.http(url, true)
    if code ~= 200 or type(body) ~= "string" then
        return nil, "Download failed (" .. tostring(code) .. ")."
    end
    if #body > Updater.MAX_ZIP then return nil, "The download is too large." end
    local f, ferr = io.open(dest, "wb")
    if not f then return nil, tostring(ferr) end
    f:write(body)
    f:close()
    local size = lfs.attributes(dest, "size") or 0
    if size == 0 or size > Updater.MAX_ZIP or (expected_size and size ~= expected_size) then
        os.remove(dest)
        return nil, "The download is incomplete."
    end
    return true
end

function Updater.checkDigest(path, digest)
    if not digest then return true end -- older releases have no checksum
    if not deps.sha256 then return true end
    local f = io.open(path, "rb")
    if not f then return nil, "Can't read the download." end
    local data = f:read("*a")
    f:close()
    local ok, hex = pcall(deps.sha256, data)
    if not ok or type(hex) ~= "string" then return true end
    if hex:lower() ~= digest then return nil, "The download doesn't match GitHub's checksum." end
    return true
end

---------------------------------------------------------------------------
-- The zip
---------------------------------------------------------------------------

-- Check a zip holds a QoL plugin. Returns { version, prefix, entries } or nil, error.
-- Accepts qol.koplugin/ at the top, or inside one top folder.
function Updater.inspect(zip_path)
    local arc = deps.Archiver.Reader:new()
    if not arc:open(zip_path) then return nil, "Not a zip file." end
    local entries = {}
    for e in arc:iterate() do
        entries[#entries + 1] = { path = e.path, mode = e.mode, size = e.size }
        if #entries > Updater.MAX_ENTRIES then
            arc:close()
            return nil, "Too many files in this zip."
        end
    end
    local prefix
    for _i, e in ipairs(entries) do
        local p = e.path
        if p:find("^/") or p:find("%.%.") or p:find("\\", 1, true) then
            arc:close()
            return nil, "This zip has unsafe file names."
        end
        local pre = p:match("^(.-)qol%.koplugin/main%.lua$")
        if pre and (pre == "" or pre:match("^[^/]+/$")) and e.mode == "file" then prefix = pre end
    end
    if not prefix then
        arc:close()
        return nil, "This zip doesn't contain qol.koplugin."
    end
    local has_meta = false
    for _i, e in ipairs(entries) do
        if e.path == prefix .. "qol.koplugin/_meta.lua" then has_meta = true end
    end
    local version = versionIn(arc:extractToMemory(prefix .. "qol.koplugin/main.lua"))
    arc:close()
    if not has_meta or not version then return nil, "This doesn't look like QoL by Vai." end
    return { version = version, prefix = prefix, entries = entries }
end

-- Unpack, then swap in. Returns { version } or nil, error.
function Updater.installZip(zip_path)
    local info, err = Updater.inspect(zip_path)
    if not info then return nil, err end
    local staging = stagingDir()
    removeTree(staging)
    if not makePath(staging .. "/qol.koplugin") then return nil, "Can't write in the plugins folder." end
    local arc = deps.Archiver.Reader:new()
    if not arc:open(zip_path) then return nil, "Not a zip file." end
    local root = info.prefix .. "qol.koplugin/"
    -- KOReader's archiver only knows an entry once iterating has reached it,
    -- so extract while walking the zip rather than looking files up by name.
    for e in arc:iterate() do
        if e.path:sub(1, #root) == root then
            local rel = e.path:sub(#root + 1)
            local dest = staging .. "/qol.koplugin/" .. rel
            if e.mode == "directory" then
                makePath(dest)
            elseif e.mode == "file" and rel ~= "" then
                local parent = dest:match("^(.*)/[^/]+$")
                if parent then makePath(parent) end
                if not arc:extractToPath(e.path, dest) then
                    arc:close()
                    removeTree(staging)
                    return nil, "Couldn't unpack " .. rel .. "."
                end
            end
        end
    end
    arc:close()
    if not exists(staging .. "/qol.koplugin/main.lua") then
        removeTree(staging)
        return nil, "Unpacking failed."
    end
    local ok, serr = Updater.swapIn(staging .. "/qol.koplugin")
    removeTree(staging)
    if not ok then return nil, serr end
    return { version = info.version, from = deps.version }
end

local function writeBackupVersion(v)
    local f = io.open(Updater.backupRoot() .. "/version.txt", "w")
    if f then f:write(tostring(v or "")); f:close() end
end

-- Running version -> backup (replacing the old backup), staged -> running.
-- The old backup is only deleted once the new version is in place, so a
-- failure anywhere leaves both the running version and the backup as they were.
function Updater.swapIn(staged)
    local current, backup = deps.plugin_path, Updater.backupPath()
    local old_backup = Updater.backupRoot() .. "/.old"
    makePath(Updater.backupRoot())
    removeTree(old_backup)
    local had_backup = exists(backup)
    if had_backup then
        local ok, err = os.rename(backup, old_backup)
        if not ok then return nil, "Can't move the old backup aside: " .. tostring(err) end
    end
    local function restoreBackup()
        if had_backup then os.rename(old_backup, backup) end
    end
    local ok, err = os.rename(current, backup)
    if not ok then
        restoreBackup()
        return nil, "Can't move the current version aside: " .. tostring(err)
    end
    ok, err = os.rename(staged, current)
    if not ok then
        os.rename(backup, current) -- put the running version back
        restoreBackup()
        return nil, "Can't put the new version in place: " .. tostring(err)
    end
    removeTree(old_backup)
    writeBackupVersion(deps.version)
    return true
end

-- Version of the backup, or nil if there is none.
function Updater.backupVersion()
    local backup = Updater.backupPath()
    if lfs.attributes(backup .. "/main.lua", "mode") ~= "file" then return nil end
    local f = io.open(Updater.backupRoot() .. "/version.txt", "r")
    local v = f and f:read("*l"); if f then f:close() end
    if v and v:match("^[%d%.]+$") then return v end
    local m = io.open(backup .. "/main.lua", "r")
    local src = m and m:read("*a"); if m then m:close() end
    return versionIn(src) or "?"
end

-- Swap running and backup. Still two copies. Returns { version } or nil, error.
function Updater.rollback()
    local current, backup, tmp = deps.plugin_path, Updater.backupPath(), rollbackTmp()
    local target = Updater.backupVersion()
    if not target then return nil, "There's no previous version to go back to." end
    removeTree(tmp)
    local ok, err = os.rename(current, tmp)
    if not ok then return nil, tostring(err) end
    ok, err = os.rename(backup, current)
    if not ok then
        os.rename(tmp, current)
        return nil, tostring(err)
    end
    ok, err = os.rename(tmp, backup)
    if not ok then return nil, tostring(err) end
    writeBackupVersion(deps.version)
    return { version = target, from = deps.version }
end

-- Leftovers from an update or rollback that didn't finish.
function Updater.cleanup()
    removeTree(stagingDir())
    -- A rollback that stopped before its last step: that copy is the backup.
    if exists(rollbackTmp() .. "/main.lua") and not exists(Updater.backupPath()) then
        makePath(Updater.backupRoot())
        os.rename(rollbackTmp(), Updater.backupPath())
    end
    removeTree(rollbackTmp())
    local root = Updater.backupRoot()
    if exists(root) then
        for name in lfs.dir(root) do
            if name ~= "." and name ~= ".." and name ~= "qol.koplugin" and name ~= "version.txt" then
                removeTree(root .. "/" .. name)
            end
        end
    end
    for name in lfs.dir(pluginsDir()) do
        if name:match("^%.qol%-update%-upload") then os.remove(pluginsDir() .. "/" .. name) end
    end
end

return Updater
