--[[
QoL USB detection: tell a computer from a wall charger.

KOReader on Kindle treats every power connection as "USB plugged in", and
which system file tells the two apart differs between Kindle models. So:

  1. Built-in checks that work on many devices (Linux's USB controller
     state, and the power-supply type: "Mains"/"USB_DCP" = wall charger).
  2. Learning: snapshot the device's charging/USB files once on a wall
     charger and once on a computer, find a file that differs, and
     remember it. That works on any model, including ones we've never
     seen.

peer() returns "computer", "charger" or nil (unknown).
]]

local lfs = require("libs/libkoreader-lfs")

local USB = {}

-- Folders whose small files describe charging and USB state. Only these
-- are read, one level deep (plus each folder's "uevent" lines).
USB.ROOTS = {
    "/sys/class/udc",
    "/sys/class/power_supply",
    "/sys/devices/platform/fsl-usb2-udc",
    "/sys/devices/platform/charger",
    "/sys/devices/platform/aplite_charger.0",
    "/sys/devices/system/wario_charger/wario_charger0",
    "/sys/devices/system/yoshi_battery/yoshi_battery0",
    "/sys/devices/system/wario_battery/wario_battery0",
}

USB.UDC_DIR = "/sys/class/udc"
USB.PS_DIR = "/sys/class/power_supply"

local MAX_FILES = 400

-- Values that change constantly and would give false differences.
local VOLATILE = { "capacity", "voltage", "current", "temp", "time", "energy", "charge_now",
    "charge_counter", "power_now", "power_avg", "cycle", "health", "uptime", "counter" }
-- Time units only count at the end of a name ("_us" must not match "_usb").
local VOLATILE_SUFFIX = { "_ms$", "_us$", "_ns$" }

local function isVolatile(path)
    local name = path:lower()
    for _k, word in ipairs(VOLATILE) do
        if name:find(word, 1, true) then return true end
    end
    for _k, pat in ipairs(VOLATILE_SUFFIX) do
        if name:find(pat) then return true end
    end
    return false
end

local function readSmall(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local ok, data = pcall(f.read, f, 512)
    f:close()
    if not ok or not data then return nil end
    return data
end

local function addFile(snap, path, count)
    local data = readSmall(path)
    if not data then return count end
    if path:match("/uevent$") then
        for line in data:gmatch("[^\n]+") do
            local k, v = line:match("^([%w_]+)=(.*)$")
            if k then
                snap[path .. "#" .. k] = v
                count = count + 1
            end
        end
    else
        local first = data:match("^[^\n]*") or ""
        if #first <= 64 then
            snap[path] = first
            count = count + 1
        end
    end
    return count
end

-- path -> value for every readable small file under ROOTS.
function USB.snapshot()
    local snap, count = {}, 0
    local function scanDir(dir, depth)
        if count >= MAX_FILES or depth > 1 then return end
        local ok, iter, st = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, st do
            if count >= MAX_FILES then return end
            if name ~= "." and name ~= ".." and name ~= "subsystem" and name ~= "device" and name ~= "power" then
                local path = dir .. "/" .. name
                local mode = lfs.attributes(path, "mode")
                if mode == "file" then
                    count = addFile(snap, path, count)
                elseif mode == "directory" then
                    scanDir(path, depth + 1)
                end
            end
        end
    end
    for _k, root in ipairs(USB.ROOTS) do
        if lfs.attributes(root, "mode") == "directory" then scanDir(root, 0) end
    end
    return snap
end

-- How strongly a file name suggests it describes the USB link.
local function score(path)
    local p = path:lower()
    local s = 0
    for word, pts in pairs({ udc = 5, usb = 4, host = 4, ["type"] = 3, online = 3, state = 3,
            connect = 3, gadget = 3, dcp = 3, sdp = 3, configured = 3, charger = 1 }) do
        if p:find(word, 1, true) then s = s + pts end
    end
    return s
end

-- Compare a charger snapshot with a computer snapshot. Returns a rule
-- { path, charger, computer } for the best differing file, or nil.
function USB.learn(charger_snap, computer_snap)
    local best, best_score
    for path, a in pairs(charger_snap) do
        local b = computer_snap[path]
        if b ~= nil and a ~= b and not isVolatile(path) then
            local sc = score(path)
            if not best or sc > best_score or (sc == best_score and path < best.path) then
                best, best_score = { path = path, charger = a, computer = b }, sc
            end
        end
    end
    return best
end

local function readRuleValue(path)
    local file, key = path:match("^(.-)#(.+)$")
    if file then
        local data = readSmall(file)
        if not data then return nil end
        for line in data:gmatch("[^\n]+") do
            local k, v = line:match("^([%w_]+)=(.*)$")
            if k == key then return v end
        end
        return nil
    end
    local data = readSmall(path)
    return data and (data:match("^[^\n]*") or "") or nil
end

-- @param rule optional learned rule
function USB.peer(rule)
    -- 1. What this device taught us
    if rule and rule.path then
        local v = readRuleValue(rule.path)
        if v == rule.computer then return "computer" end
        if v == rule.charger then return "charger" end
    end
    local result
    -- 2. Linux USB controller: "configured" means a computer enumerated us
    pcall(function()
        for name in lfs.dir(USB.UDC_DIR) do
            if name ~= "." and name ~= ".." then
                local st = (readSmall(USB.UDC_DIR .. "/" .. name .. "/state") or ""):lower()
                if st:find("configured") or st:find("addressed") then
                    result = "computer"
                    return
                elseif st:find("not attached") or st:find("default") or st:find("powered") then
                    result = result or "charger"
                end
            end
        end
    end)
    if result then return result end
    -- 3. Power supply type: a dedicated charger or mains adapter
    pcall(function()
        for name in lfs.dir(USB.PS_DIR) do
            if name ~= "." and name ~= ".." then
                local base = USB.PS_DIR .. "/" .. name
                local online = (readSmall(base .. "/online") or ""):match("^%s*1")
                local ptype = (readSmall(base .. "/type") or ""):lower()
                local usb_type = (readSmall(base .. "/usb_type") or ""):lower()
                if online then
                    if ptype:find("mains") or ptype:find("usb_dcp") or usb_type:find("%[dcp%]") then
                        result = "charger"
                        return
                    elseif ptype:find("usb_cdp") or usb_type:find("%[sdp%]") or usb_type:find("%[cdp%]") then
                        result = "computer" -- CDP/SDP ports are on computers and hubs
                        return
                    end
                end
            end
        end
    end)
    return result
end

-- Human-readable report of two snapshots (for troubleshooting).
function USB.report(charger_snap, computer_snap, rule)
    local lines = { "QoL by Vai: USB detection test", os.date("%Y-%m-%d %H:%M"), "" }
    if rule then
        lines[#lines + 1] = string.format("Learned: %s  charger=%q  computer=%q", rule.path, rule.charger, rule.computer)
    else
        lines[#lines + 1] = "No difference found between wall charger and computer."
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "file | wall charger | computer"
    local keys = {}
    for k in pairs(charger_snap) do keys[#keys + 1] = k end
    for k in pairs(computer_snap) do if charger_snap[k] == nil then keys[#keys + 1] = k end end
    table.sort(keys)
    for _k, k in ipairs(keys) do
        local a, b = charger_snap[k], computer_snap[k]
        lines[#lines + 1] = string.format("%s%s | %s | %s", (a ~= b) and "* " or "  ", k, tostring(a), tostring(b))
    end
    return table.concat(lines, "\n")
end

USB._isVolatile = isVolatile

return USB
