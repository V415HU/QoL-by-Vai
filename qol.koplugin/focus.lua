--[[
QoL focus & lighting.

Lockdown
  Reading only, for a set time or until today's reading goal is met.
  Wi-Fi stays off (if anything turns it on, QoL turns it off again),
  and QoL's own Wi-Fi features refuse to start. Ending early asks first.

Incognito
  Books you open are not added to history and reading statistics pause.
  Ends by itself after the chosen time; your previous statistics setting
  comes back, even if KOReader restarted in between.

Lighting schedule
  A "day" and an "evening" setting (light, warmth, night mode) that
  switch at the times you choose. QoL only changes things at the moment
  of the switch, so adjusting the light in between is never overridden.

State is kept in QoL's settings (key "focus") so it survives restarts.
]]

local Device = require("device")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local Focus = {}

local get_settings, save_settings
local timer = nil
local history_wrapped = false

local function state()
    local s = get_settings()
    s.focus = s.focus or {}
    return s.focus, s
end

local function save()
    local _f, s = state()
    save_settings(s)
end

local function notify(text)
    local ok = pcall(function()
        require("ui/widget/notification"):notify(text)
    end)
    if not ok then logger.info("QoL:", text) end
end

local function clock(ts)
    return os.date("%H:%M", ts)
end

---------------------------------------------------------------------------
-- Lockdown
---------------------------------------------------------------------------

function Focus.lockdownActive()
    local f = state()
    if not f.lockdown then return false end
    if f.lockdown.until_time and os.time() >= f.lockdown.until_time then return false end
    return true
end

function Focus.lockdownText()
    local f = state()
    if not f.lockdown then return nil end
    if f.lockdown.until_time then
        return T(_("Lockdown until %1"), clock(f.lockdown.until_time))
    end
    return _("Lockdown until today's goal is reached")
end

local function wifiOff()
    pcall(function()
        local NetworkMgr = require("ui/network/manager")
        if NetworkMgr:isWifiOn() then NetworkMgr:toggleWifiOff(nil, true) end
    end)
end

-- @param minutes number, or "goal" to end when today's reading goal is met
function Focus.startLockdown(minutes, plugin)
    local f = state()
    if minutes == "goal" then
        f.lockdown = { goal = true, started = os.time() }
    else
        f.lockdown = { until_time = os.time() + minutes * 60, started = os.time() }
    end
    save()
    if plugin and plugin.stopDrop then plugin.stopDrop() end
    wifiOff()
    notify(Focus.lockdownText())
    Focus.tick()
end

function Focus.endLockdown(quiet)
    local f = state()
    if not f.lockdown then return end
    f.lockdown = nil
    save()
    if not quiet then notify(_("Lockdown over. Nice reading!")) end
end

-- Ask before ending early: a little friction is the point.
function Focus.confirmEndLockdown()
    local ConfirmBox = require("ui/widget/confirmbox")
    local f = state()
    local left = ""
    if f.lockdown and f.lockdown.until_time then
        left = T(_("\n\n%1 min left."), math.max(1, math.ceil((f.lockdown.until_time - os.time()) / 60)))
    end
    UIManager:show(ConfirmBox:new{
        text = _("End lockdown early?") .. left,
        ok_text = _("End it"),
        cancel_text = _("Keep going"),
        ok_callback = function() Focus.endLockdown() end,
    })
end

-- Called by QoL's Wi-Fi features. Returns true (and explains) if blocked.
function Focus.blockedByLockdown()
    if not Focus.lockdownActive() then return false end
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{
        text = Focus.lockdownText() .. "\n\n" .. _("Wi-Fi stays off until then."),
        timeout = 3,
    })
    return true
end

-- Wi-Fi came on somehow during lockdown: switch it back off.
function Focus.onNetworkConnected()
    if Focus.lockdownActive() then
        UIManager:nextTick(function()
            wifiOff()
            notify(Focus.lockdownText() .. " · " .. _("Wi-Fi off"))
        end)
    end
end

---------------------------------------------------------------------------
-- Incognito
---------------------------------------------------------------------------

function Focus.incognitoActive()
    local f = state()
    if not f.incognito then return false end
    if f.incognito.until_time and os.time() >= f.incognito.until_time then return false end
    return true
end

-- Hold back history updates while incognito. Installed once.
local function wrapHistory()
    if history_wrapped then return end
    local ok, ReadHistory = pcall(require, "readhistory")
    if not ok or rawget(ReadHistory, "_qol_wrapped") then return end
    history_wrapped = true
    ReadHistory._qol_wrapped = true
    for _k, name in ipairs({ "addItem", "updateLastBookTime" }) do
        local orig = ReadHistory[name]
        if type(orig) == "function" then
            ReadHistory[name] = function(self, ...)
                if Focus.incognitoActive() then return end
                return orig(self, ...)
            end
        end
    end
end

local function statsEnabled(ui)
    return ui and ui.statistics and ui.statistics.settings and ui.statistics.settings.is_enabled
end

local function setStats(ui, on)
    if ui and ui.statistics then
        -- {no_notification, enable}: the Statistics plugin's own switch
        ui:handleEvent(Event:new("ToggleStatistics", { true, on }))
    end
end

function Focus.startIncognito(minutes, ui)
    local f = state()
    f.incognito = {
        until_time = os.time() + minutes * 60,
        stats_were_on = statsEnabled(ui) and true or false,
    }
    save()
    setStats(ui, false)
    notify(T(_("Incognito until %1"), clock(f.incognito.until_time)))
    Focus.tick()
end

function Focus.endIncognito(ui, quiet)
    local f = state()
    if not f.incognito then return end
    local restore = f.incognito.stats_were_on
    f.incognito = nil
    save()
    if restore then setStats(ui, true) end
    if not quiet then notify(_("Incognito off")) end
end

---------------------------------------------------------------------------
-- Lighting schedule
---------------------------------------------------------------------------

Focus.DEFAULT_SCHEDULE = {
    enabled = false,
    day_start = { hour = 7, min = 0 },
    evening_start = { hour = 21, min = 0 },
    day = nil,      -- { light =, warmth =, night = } captured from the device
    evening = nil,
}

function Focus.schedule()
    local f = state()
    if not f.schedule then
        f.schedule = {}
        for k, v in pairs(Focus.DEFAULT_SCHEDULE) do f.schedule[k] = v end
    end
    return f.schedule
end

local function minutesOf(t) return t.hour * 60 + t.min end

-- "day" or "evening" at a given time (default now)
function Focus.periodAt(ts)
    local sch = Focus.schedule()
    local now = os.date("*t", ts or os.time())
    local m = now.hour * 60 + now.min
    local d, e = minutesOf(sch.day_start), minutesOf(sch.evening_start)
    if d < e then
        return (m >= d and m < e) and "day" or "evening"
    else -- evening starts before day (odd, but allowed)
        return (m >= e and m < d) and "evening" or "day"
    end
end

function Focus.captureCurrent(which)
    local powerd = Device:getPowerDevice()
    local profile = { night = G_reader_settings:isTrue("night_mode") }
    if Device:hasFrontlight() then
        profile.light = powerd:isFrontlightOn() and powerd:frontlightIntensity() or 0
    end
    if Device:hasNaturalLight() then profile.warmth = powerd:frontlightWarmth() end
    local sch = Focus.schedule()
    sch[which] = profile
    save()
    return profile
end

function Focus.applyProfile(profile, ui)
    if not profile then return end
    local powerd = Device:getPowerDevice()
    if profile.light ~= nil and Device:hasFrontlight() then
        if profile.light <= (powerd.fl_min or 0) then
            if powerd:isFrontlightOn() then powerd:turnOffFrontlight() end
        else
            if not powerd:isFrontlightOn() then powerd:turnOnFrontlight() end
            powerd:setIntensity(profile.light)
        end
    end
    if profile.warmth ~= nil and Device:hasNaturalLight() then powerd:setWarmth(profile.warmth) end
    if profile.night ~= nil and G_reader_settings:isTrue("night_mode") ~= profile.night and ui then
        ui:handleEvent(Event:new("ToggleNightMode"))
    end
end

-- Apply the schedule only when the period changed since the last time we
-- applied it.
function Focus.checkSchedule(ui)
    local sch = Focus.schedule()
    if not sch.enabled then return end
    local period = Focus.periodAt()
    if sch.last_period == period then return end
    sch.last_period = period
    save()
    Focus.applyProfile(sch[period], ui)
end

---------------------------------------------------------------------------
-- Timer: once a minute, and on wake-up
---------------------------------------------------------------------------

local current_ui = nil

function Focus.tick()
    local f = state()
    if f.lockdown then
        if f.lockdown.until_time and os.time() >= f.lockdown.until_time then
            Focus.endLockdown()
        elseif f.lockdown.goal then
            local ok, reached = pcall(function()
                local plugin = current_ui and current_ui.qol
                return plugin and plugin:readingGoalReached()
            end)
            if ok and reached then Focus.endLockdown() end
        end
    end
    if f.incognito and f.incognito.until_time and os.time() >= f.incognito.until_time then
        Focus.endIncognito(current_ui)
    end
    pcall(Focus.checkSchedule, current_ui)
    if timer then UIManager:unschedule(timer) end
    local need = Focus.lockdownActive() or Focus.incognitoActive() or Focus.schedule().enabled
    if need then
        timer = function() timer = nil; Focus.tick() end
        UIManager:scheduleIn(60 - (os.time() % 60) + 1, timer)
    end
end

-- Called from every QoL instance's init (file browser and reader).
function Focus.attach(ui, settings_func, save_func)
    get_settings, save_settings = settings_func, save_func
    current_ui = ui
    wrapHistory()
    -- Things that expired while KOReader was closed
    local f = state()
    if f.incognito and f.incognito.until_time and os.time() >= f.incognito.until_time then
        Focus.endIncognito(ui, true)
    elseif f.incognito and statsEnabled(ui) then
        setStats(ui, false) -- a new book opened during incognito
    end
    if f.lockdown and f.lockdown.until_time and os.time() >= f.lockdown.until_time then
        Focus.endLockdown(true)
    end
    UIManager:nextTick(Focus.tick)
end

function Focus.init(settings_func, save_func)
    get_settings, save_settings = settings_func, save_func
end

return Focus
