--[[
Automatic Wi-Fi, after Verso's: Wi-Fi stays on only while something needs it.

  - Wi-Fi drop holds Wi-Fi while it runs.
  - Wi-Fi you turn on yourself (KOReader's menu, a gesture, an OPDS prompt)
    is a hold of its own until the reader sleeps.
  - Once nothing holds it, Wi-Fi goes off after GRACE (3 minutes). A new
    hold in the meantime cancels that.
  - When the reader sleeps, Wi-Fi goes off at once and your own hold ends.
  - Wi-Fi already on when KOReader starts goes off after GRACE if nothing
    takes it.

State lives in this module, so it survives the file browser <-> reader
switch (plugins are re-created, modules are not).
]]

local AutoWifi = {
    GRACE = 180,
    holds = {},        -- name -> true ("drop")
    manual = false,    -- the user turned Wi-Fi on themselves
    expecting = nil,   -- time until which a connection is ours, not the user's
    off_at = nil,      -- os.time() when Wi-Fi goes off
    timer = nil,
    started = false,
}

local deps = {}
-- settings(): QoL settings table; others are KOReader modules (or test stubs)
function AutoWifi.setup(d)
    for k, v in pairs(d) do deps[k] = v end
end

local function NetworkMgr() return deps.NetworkMgr or require("ui/network/manager") end
local function UIManager() return deps.UIManager or require("ui/uimanager") end
local function now() return (deps.time or os.time)() end

function AutoWifi.enabled()
    return deps.settings and deps.settings().auto_wifi == true
end

local function wifiOn()
    local ok, on = pcall(function() return NetworkMgr():isWifiOn() end)
    return ok and on
end

local function held()
    return AutoWifi.manual or next(AutoWifi.holds) ~= nil
end

local function changed()
    if deps.changed then pcall(deps.changed) end
end

local function cancel()
    local had = AutoWifi.timer ~= nil
    if AutoWifi.timer then UIManager():unschedule(AutoWifi.timer) end
    AutoWifi.timer, AutoWifi.off_at = nil, nil
    if had then changed() end
end

local function turnOff(quiet)
    cancel()
    if not wifiOn() then return end
    -- interactive = true: KOReader won't turn it back on at the next wake
    NetworkMgr():disableWifi(nil, true)
    if not quiet and deps.notify then deps.notify() end
end

-- Start the grace if nothing holds Wi-Fi; otherwise make sure none runs.
function AutoWifi.check()
    if not AutoWifi.enabled() or held() or not wifiOn() then
        return cancel()
    end
    if AutoWifi.timer then return end
    AutoWifi.off_at = now() + AutoWifi.GRACE
    AutoWifi.timer = function()
        AutoWifi.timer, AutoWifi.off_at = nil, nil
        if AutoWifi.enabled() and not held() and not (deps.asleep and deps.asleep()) then
            turnOff(false)
        end
        changed()
    end
    UIManager():scheduleIn(AutoWifi.GRACE, AutoWifi.timer)
    changed()
end

function AutoWifi.hold(name)
    AutoWifi.holds[name] = true
    cancel()
end

function AutoWifi.release(name)
    AutoWifi.holds[name] = nil
    AutoWifi.check()
end

-- QoL is about to turn Wi-Fi on for itself: the next connection isn't a
-- manual one.
function AutoWifi.expectConnection()
    if not wifiOn() then AutoWifi.expecting = now() + 90 end
end

function AutoWifi.onStartup()
    if AutoWifi.started then return end
    AutoWifi.started = true
    AutoWifi.check()
end

function AutoWifi.onNetworkConnected()
    if AutoWifi.expecting and now() <= AutoWifi.expecting then
        AutoWifi.expecting = nil
    else
        AutoWifi.expecting = nil
        AutoWifi.manual = true
    end
    AutoWifi.check()
end

function AutoWifi.onNetworkDisconnected()
    if wifiOn() then return end -- only a dropped link; Wi-Fi itself is still on
    AutoWifi.manual = false
    cancel()
end

function AutoWifi.onSuspend()
    AutoWifi.manual = false
    AutoWifi.expecting = nil
    if AutoWifi.enabled() then turnOff(true) else cancel() end
end

function AutoWifi.setEnabled(on)
    if not on then
        cancel()
    else
        -- Wi-Fi on right now counts as yours until the next sleep.
        if wifiOn() and not next(AutoWifi.holds) then AutoWifi.manual = true end
        AutoWifi.check()
    end
end

-- Minutes until Wi-Fi goes off, or nil.
function AutoWifi.minutesLeft()
    if not AutoWifi.off_at then return nil end
    return math.max(1, math.ceil((AutoWifi.off_at - now()) / 60))
end

function AutoWifi._reset()
    cancel()
    AutoWifi.holds, AutoWifi.manual, AutoWifi.expecting, AutoWifi.started = {}, false, nil, false
end

return AutoWifi
