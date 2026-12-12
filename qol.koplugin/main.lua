--[[
QoL (add-on): small extras for KOReader that leave the interface alone,
so it works next to SimpleUI or any other UI plugin.

Where things are
  Settings                → Speed profile
  Settings → Network      → Wi-Fi drop (send books from a computer)
  Settings → Device       → Ask to exit for USB (Kindle)
  Tools                   → Focus & lighting (Lockdown, Incognito, schedule)
  Tools → More tools      → Declutter plugins

Actions (for gestures or SimpleUI quick actions)
  QoL: Wi-Fi drop · QoL: Lockdown 1 hour · QoL: Incognito 2 hours
  QoL: Speed profile on/off

QoL does not patch any screen, bar, menu style or swipe.
]]

local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local DropServer = require("dropserver")
local AutoWifi = require("autowifi")

local QoL = WidgetContainer:extend{
    name = "qol",
    is_doc_only = false,
}

local SETTINGS_KEY = "qol"
local DEFAULTS = {
    port = 8080,
    usb_prompt = true,
    speed_backup = nil, -- set while the speed profile is on
}
local IDLE_STOP_SECONDS = 10 * 60

-- Survives the reader <-> file browser switch (plugins are re-created).
local state = {
    drop = nil, drop_dialog = nil, idle_check = nil,
    usb_dialog = nil,
    usb_asked = false,   -- already asked for this plug-in
    teaching = false,    -- the USB detection test is running
    asleep = false,      -- between Suspend and Resume
    instance = nil,      -- the current QoL plugin instance
}

-- Settings from the plugin's earlier name ("Shelf") are copied over once,
-- including the speed profile's undo data.
local function migrateFromShelf()
    if G_reader_settings:readSetting(SETTINGS_KEY) ~= nil then return end
    local old = G_reader_settings:readSetting("shelf")
    if type(old) ~= "table" then return end
    local copy = {}
    for k, v in pairs(old) do copy[k] = v end
    G_reader_settings:saveSetting(SETTINGS_KEY, copy)
end

local function settings()
    local s = G_reader_settings:readSetting(SETTINGS_KEY) or {}
    for k, v in pairs(DEFAULTS) do
        if s[k] == nil then s[k] = v end
    end
    return s
end

local function saveSettings(s)
    G_reader_settings:saveSetting(SETTINGS_KEY, s)
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

local old_plugin_warned = false

-- The old "Shelf" plugin still installed would add a second set of menu
-- entries; say so once per start.
local function warnOldShelf()
    if old_plugin_warned then return end
    old_plugin_warned = true
    local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
    if disabled["shelf"] then return end
    local DataStorage = require("datastorage")
    for _k, root in ipairs({ "plugins", DataStorage:getDataDir() .. "/plugins" }) do
        if lfs.attributes(root .. "/shelf.koplugin", "mode") == "directory" then
            UIManager:nextTick(function()
                UIManager:show(InfoMessage:new{
                    text = _("QoL by Vai replaces the Shelf plugin.\n\nDelete the shelf.koplugin folder from koreader/plugins (or turn Shelf off in Plugin management) so its menu entries don't show up twice. Your settings have been copied over."),
                })
            end)
            return
        end
    end
end

function QoL:init()
    migrateFromShelf()
    warnOldShelf()
    self:onDispatcherRegisterActions()
    -- A goal-based lockdown from the older QoL plugin can't end here (no reading
    -- goal in the add-on), so don't let it linger.
    local s = settings()
    if s.focus and s.focus.lockdown and s.focus.lockdown.goal then
        s.focus.lockdown = nil
        saveSettings(s)
    end
    state.instance = self
    pcall(self.installIcon, self)
    self.ui.menu:registerToMainMenu(self)
    local ok, err = pcall(function() require("focus").attach(self.ui, settings, saveSettings) end)
    if not ok then logger.err("QoL: focus not attached:", err) end
    AutoWifi.setup{
        settings = settings,
        asleep = function() return state.asleep or Device.screen_saver_mode end,
        notify = function()
            UIManager:show(InfoMessage:new{ text = _("Wi-Fi off: not used for 3 minutes."), timeout = 3 })
        end,
    }
    if not AutoWifi.started then
        -- Once per KOReader start, after the network state has settled.
        UIManager:scheduleIn(5, function() AutoWifi.onStartup() end)
    end
    pcall(QoL.setupUpdater, self)
    if not state.update_cleaned then
        state.update_cleaned = true
        pcall(function() require("updater").cleanup() end)
        UIManager:scheduleIn(20, function() QoL.dailyUpdateCheck() end)
    end
end

function QoL:onDispatcherRegisterActions()
    Dispatcher:registerAction("qol_drop", {
        category = "none", event = "QoLDrop", title = _("QoL: Wi-Fi drop"), general = true,
    })
    Dispatcher:registerAction("qol_lockdown", {
        category = "none", event = "QoLLockdown", title = _("QoL: Lockdown 1 hour"), general = true,
    })
    Dispatcher:registerAction("qol_incognito", {
        category = "none", event = "QoLIncognito", title = _("QoL: Incognito 2 hours"), general = true,
    })
    Dispatcher:registerAction("qol_speed", {
        category = "none", event = "QoLSpeedProfile", title = _("QoL: Speed profile on/off"), general = true,
    })
    Dispatcher:registerAction("qol_menu", {
        category = "none", event = "QoLMenu", title = _("QoL: Open QoL menu"), general = true,
    })
    Dispatcher:registerAction("qol_autowifi", {
        category = "none", event = "QoLAutoWifi", title = _("QoL: Automatic Wi-Fi on/off"), general = true,
    })
    Dispatcher:registerAction("qol_screenshots", {
        category = "none", event = "QoLScreenshots", title = _("QoL: Screenshots"), general = true,
    })
end


-- ZenOS's plugin picker (Controls, Launcher) opens plugins through a
-- method called launch.
function QoL:launch()
    self:showQoLMenu()
end

-- Put the icons where icon pickers (ZenOS's included) look: the user icon
-- folder. qol_by_vai = the heart, qol_wifi_drop = heart with Wi-Fi bars.
-- Rewritten only when the plugin's copy changes.
local ICONS = { ["qol.svg"] = "qol_by_vai.svg", ["qol_wifi.svg"] = "qol_wifi_drop.svg" }

function QoL:installIcon()
    if not self.path then return end
    local dir = require("datastorage"):getFullDataDir() .. "/icons"
    if lfs.attributes(dir, "mode") ~= "directory" and not lfs.mkdir(dir) then return end
    for from, to in pairs(ICONS) do
        local f = io.open(self.path .. "/" .. from, "rb")
        if f then
            local data = f:read("*a"); f:close()
            local dest = dir .. "/" .. to
            local g = io.open(dest, "rb")
            local old = g and g:read("*a"); if g then g:close() end
            if old ~= data then
                local h = io.open(dest, "wb")
                if h then h:write(data); h:close() end
            end
        end
    end
end

function QoL:onQoLMenu()
    self:showQoLMenu()
    return true
end

function QoL:onQoLAutoWifi()
    local s = settings()
    s.auto_wifi = not s.auto_wifi or nil
    saveSettings(s)
    AutoWifi.setEnabled(s.auto_wifi == true)
    UIManager:show(InfoMessage:new{
        text = s.auto_wifi and _("Automatic Wi-Fi on.") or _("Automatic Wi-Fi off."),
        timeout = 2,
    })
    return true
end

function QoL:onQoLScreenshots()
    self:showScreenshots()
    return true
end

function QoL:onQoLLockdown()
    local Focus = require("focus")
    if Focus.lockdownActive() then Focus.confirmEndLockdown() else Focus.startLockdown(60, self) end
    return true
end

function QoL:onQoLIncognito()
    local Focus = require("focus")
    if Focus.incognitoActive() then Focus.endIncognito(self.ui) else Focus.startIncognito(120, self.ui) end
    return true
end

function QoL:onQoLSpeedProfile()
    self:toggleSpeedProfile()
    return true
end

function QoL:onSuspend()
    state.asleep = true
    self.stopDrop()
    pcall(AutoWifi.onSuspend)
    if state.usb_dialog then
        UIManager:close(state.usb_dialog)
        state.usb_dialog = nil
    end
end
function QoL:onExit() self.stopDrop() end

function QoL:onNetworkConnected()
    pcall(function() require("focus").onNetworkConnected() end)
    pcall(AutoWifi.onNetworkConnected)
    UIManager:scheduleIn(15, function() QoL.dailyUpdateCheck() end)
end

function QoL:onNetworkDisconnected()
    pcall(AutoWifi.onNetworkDisconnected)
end

function QoL:onResume()
    state.asleep = false
    pcall(function() require("focus").tick() end)
end

---------------------------------------------------------------------------
-- Menu: entries placed inside KOReader's own sections
---------------------------------------------------------------------------

-- The QoL tab in KOReader's top menu bar. Added to both menu layouts (file
-- browser and reader) once, when this file loads, before any menu is built.
local TAB_ID = "qol"
local VERSION = "1.5"
-- When this KOReader started: a font added before that, but not loaded, was
-- skipped by KOReader (not just waiting for a restart).
local STARTED_AT = os.time()
local TAB_ORDER = {
    "qol_tab_header",
    "----------------------------",
    "qol_tab_drop",
    "qol_tab_shots",
    "qol_tab_autowifi",
    "----------------------------",
    "qol_tab_lockdown",
    "qol_tab_incognito",
    "qol_tab_schedule",
    "----------------------------",
    "qol_tab_speed",
    "qol_tab_usb",
    "qol_tab_declutter",
    "----------------------------",
    "qol_tab_also_in_menus",
    "qol_tab_updates",
    "qol_tab_about",
}

local function installTab()
    for _k, module in ipairs({ "ui/elements/filemanager_menu_order", "ui/elements/reader_menu_order" }) do
        local ok, order = pcall(require, module)
        if ok and type(order) == "table" and type(order["KOMenu:menu_buttons"]) == "table" then
            local buttons = order["KOMenu:menu_buttons"]
            local present = false
            for _j, id in ipairs(buttons) do if id == TAB_ID then present = true end end
            if not present then
                -- just before the last tab (KOReader's main menu)
                table.insert(buttons, math.max(1, #buttons), TAB_ID)
            end
            order[TAB_ID] = TAB_ORDER
        end
    end
end
installTab()

-- Our own tab icon (qol.svg in this plugin's folder). KOReader looks icons
-- up by name relative to its icon folders, so point there from
-- resources/icons/mdlight; fall back to a built-in icon if that fails.
-- KOReader only searches koreader/icons for named icons if that folder
-- existed when it started. Note that now, before installIcon may create it.
local USER_ICONS_AT_START = (function()
    local ok, dir = pcall(function() return require("datastorage"):getDataDir() .. "/icons" end)
    return ok and lfs.attributes(dir, "mode") == "directory"
end)()

local function tabIcon(plugin_path)
    -- Installed as a named icon (see installIcon): load it like any built-in
    -- icon, so menus and UI plugins size and place it the normal way.
    local named = USER_ICONS_AT_START and pcall(function()
        local dir = require("datastorage"):getDataDir() .. "/icons"
        assert(lfs.attributes(dir .. "/qol_by_vai.svg", "mode") == "file")
    end)
    if named then return "qol_by_vai" end
    local ok, icon = pcall(function()
        if not plugin_path then return nil end
        local base = "resources/icons/mdlight"
        local rel
        if plugin_path:sub(1, 1) == "/" then
            rel = string.rep("../", 16) .. plugin_path:sub(2) .. "/qol"
        else
            rel = "../../../" .. plugin_path .. "/qol"
        end
        if lfs.attributes(base .. "/" .. rel .. ".svg", "mode") == "file" then return rel end
        return nil
    end)
    return (ok and icon) or "star.full"
end

-- Every QoL setting, defined once. Placed in the QoL tab, and (if turned
-- on) also in KOReader's own sections.
-- One line: what QoL is doing right now.
function QoL:statusSummary()
    local Focus = require("focus")
    local parts = {}
    if self:isDropRunning() then parts[#parts + 1] = _("Wi-Fi drop running") end
    if Focus.lockdownActive() then parts[#parts + 1] = Focus.lockdownText() end
    if Focus.incognitoActive() then parts[#parts + 1] = _("Incognito") end
    if self:isSpeedProfileOn() then parts[#parts + 1] = _("Speed profile") end
    local left = AutoWifi.enabled() and AutoWifi.minutesLeft()
    if left then parts[#parts + 1] = T(_("Wi-Fi off in %1 min"), left) end
    if #parts == 0 then return _("all quiet") end
    return table.concat(parts, " · ")
end

local function withStatus(label, status)
    if status and status ~= "" then return label .. "  ·  " .. status end
    return label
end

function QoL:menuDefinitions()
    local defs = {}
    local Focus = require("focus")
    defs.header = {
        text_func = function() return withStatus(_("QoL by Vai"), self:statusSummary()) end,
        font_func = function(size) return require("ui/font"):getFace("tfont", size) end,
        keep_menu_open = true,
        callback = function() self:showAbout() end,
    }
    defs.updates = {
        text_func = function()
            local s = settings()
            if s.update_available and require("updater").compare(s.update_available, VERSION) > 0 then
                return withStatus(_("Updates"), T(_("%1 available"), s.update_available))
            end
            return withStatus(_("Updates"), VERSION)
        end,
        sub_item_table_func = function()
            local Updater = require("updater")
            local backup = Updater.backupVersion()
            return {
                {
                    text = _("Check for updates"),
                    callback = function() QoL.checkForUpdates(true) end,
                },
                {
                    text = _("Check once a day when Wi-Fi is on"),
                    help_text = _("Only when Wi-Fi is already on: QoL never turns Wi-Fi on just to check, and never installs anything without asking."),
                    checked_func = function() return settings().update_auto ~= false end,
                    callback = function()
                        local s = settings()
                        s.update_auto = (s.update_auto == false) and nil or false
                        saveSettings(s)
                    end,
                    separator = true,
                },
                {
                    text = backup and T(_("Go back to %1"), backup) or _("Go back to the previous version"),
                    enabled_func = function() return Updater.backupVersion() ~= nil end,
                    help_text = _("QoL keeps the version before the last update, so you can go back to it. Only these two versions are ever kept."),
                    callback = function() QoL.confirmRollback() end,
                },
            }
        end,
    }
    defs.about = {
        text = _("About QoL by Vai"),
        callback = function() self:showAbout() end,
    }
    defs.speed = {
        text = _("Speed profile"),
        help_text = _("QoL by Vai: makes KOReader feel faster on slow e-readers. Fewer full refreshes, no cover images in the file browser, publisher styles off for new books, and a few rarely used plugins off. Turning it off restores your previous settings.\n\nWith ZenOS or Project: Title, the library view is left to them."),
        checked_func = function() return self:isSpeedProfileOn() end,
        callback = function() self:toggleSpeedProfile() end,
    }
    defs.drop = {
        text_func = function()
            return withStatus(_("Wi-Fi drop: send books"), self:isDropRunning() and _("running") or nil)
        end,
        sub_item_table = {
            {
                text_func = function() return self:isDropRunning() and _("Show address, PIN and QR code") or _("Start Wi-Fi drop") end,
                callback = function() self:onQoLDrop() end,
            },
            {
                text = _("Stop Wi-Fi drop"),
                enabled_func = function() return self:isDropRunning() end,
                callback = function() self.stopDrop() end,
            },
            {
                text_func = function()
                    local n = #(settings().drop_log or {})
                    return n > 0 and T(_("Transfer log (%1)"), n) or _("Transfer log")
                end,
                callback = function() self:showTransferLog() end,
            },
            {
                text = _("Clear transfer log"),
                enabled_func = function() return #(settings().drop_log or {}) > 0 end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local s = settings()
                    s.drop_log = nil
                    saveSettings(s)
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                end,
            },
            {
                text_func = function() return T(_("Port: %1"), settings().port) end,
                keep_menu_open = true,
                callback = function(touchmenu_instance) self:choosePort(touchmenu_instance) end,
            },
        },
    }
    defs.shots = {
        text_func = function()
            local n = #QoL.screenshots()
            return n > 0 and withStatus(_("Screenshots"), tostring(n)) or _("Screenshots")
        end,
        help_text = _("Screenshots taken with KOReader's screenshot gesture (two-finger diagonal swipe) or from the Wi-Fi drop page. Tap one to view it, hold to delete. They can also be downloaded from the Wi-Fi drop page."),
        callback = function() self:showScreenshots() end,
    }
    defs.autowifi = {
        text_func = function()
            local left = AutoWifi.enabled() and AutoWifi.minutesLeft()
            return withStatus(_("Automatic Wi-Fi"), left and T(_("off in %1 min"), left) or nil)
        end,
        help_text = _("QoL by Vai: Wi-Fi stays on only while something needs it, like Verso.\n\n- Wi-Fi drop keeps it on while it runs. When drop stops, Wi-Fi goes off 3 minutes later.\n- Wi-Fi you turn on yourself stays on until the reader sleeps.\n- When the reader sleeps, Wi-Fi goes off.\n- Wi-Fi left on when KOReader starts goes off after 3 minutes if nothing uses it."),
        checked_func = function() return AutoWifi.enabled() end,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            local s = settings()
            s.auto_wifi = not s.auto_wifi or nil
            saveSettings(s)
            AutoWifi.setEnabled(s.auto_wifi == true)
            if touchmenu_instance then touchmenu_instance:updateItems() end
        end,
    }
    defs.usb = {
        text_func = function()
            local st = settings()
            local status = not st.usb_prompt and _("off") or (st.usb_rule and _("learned") or nil)
            return withStatus(_("USB prompt"), status)
        end,
        enabled_func = function() return Device:isKindle() end,
        sub_item_table = {
            {
                text = _("Ask to exit KOReader when plugged into a computer"),
                help_text = _("QoL by Vai, Kindle only. KOReader can't run while the Kindle shows up as a USB drive. When enabled, plugging into a computer asks whether to exit KOReader so you can copy files."),
                checked_func = function() return settings().usb_prompt end,
                callback = function()
                    local s = settings()
                    s.usb_prompt = not s.usb_prompt
                    saveSettings(s)
                end,
            },
            {
                text_func = function()
                    return settings().usb_rule and _("Teach USB detection again") or _("Teach USB detection (charger vs computer)")
                end,
                help_text = _("If the prompt shows up on a wall charger: plug into a wall charger, then a computer, when asked. QoL compares the two and remembers the difference."),
                callback = function() self:teachUSB() end,
            },
            {
                text = _("Forget learned USB detection"),
                enabled_func = function() return settings().usb_rule ~= nil end,
                callback = function()
                    local s = settings()
                    s.usb_rule = nil
                    saveSettings(s)
                end,
            },
        },
    }
    local focus = self:focusMenu()
    defs.lockdown = focus[1]
    defs.lockdown.text_func = function()
        local f = Focus.lockdownActive() and Focus.lockdownText()
        return withStatus(_("Lockdown"), f and f:gsub("^Lockdown ", "") or nil)
    end
    defs.incognito = focus[2]
    defs.incognito.text_func = function()
        return withStatus(_("Incognito"), Focus.incognitoActive() and _("on") or nil)
    end
    local schedule_items = {}
    for i = 3, #focus do schedule_items[#schedule_items + 1] = focus[i] end
    defs.schedule = {
        text_func = function()
            local sch = Focus.schedule()
            if not sch.enabled then return _("Lighting schedule") end
            return withStatus(_("Lighting schedule"), Focus.periodAt() == "day" and _("day light") or _("evening light"))
        end,
        sub_item_table = schedule_items,
    }
    defs.focus = {
        text = _("Focus & lighting"),
        sub_item_table_func = function() return self:focusMenu() end,
    }
    defs.declutter = {
        text = _("Declutter plugins"),
        callback = function()
            require("declutter"):show(settings, saveSettings)
        end,
    }
    defs.also_in_menus = {
        text = _("Also show these in KOReader's own menus"),
        help_text = _("Adds Speed profile to Settings, Wi-Fi drop to Settings → Network, USB to Settings → Device, Focus & lighting to Tools and Declutter to Tools → More tools. Takes effect next time the menu opens."),
        checked_func = function() return settings().also_in_menus end,
        callback = function()
            local s = settings()
            s.also_in_menus = not s.also_in_menus
            saveSettings(s)
        end,
    }
    return defs
end

local function copyDef(def, extra)
    local t = {}
    for k, v in pairs(def) do t[k] = v end
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

function QoL:addToMainMenu(menu_items)
    local defs = self:menuDefinitions()
    -- The QoL tab
    menu_items[TAB_ID] = { icon = tabIcon(self.path), text = _("QoL by Vai") }
    for _k, id in ipairs(TAB_ORDER) do
        local key = id:match("^qol_tab_(.+)$")
        if key and defs[key] then menu_items[id] = copyDef(defs[key]) end
    end
    -- Optional extra entries in KOReader's own sections
    if settings().also_in_menus then
        menu_items.qol_speed = copyDef(defs.speed, { sorting_hint = "setting" })
        menu_items.qol_drop = copyDef(defs.drop, { sorting_hint = "network" })
        menu_items.qol_usb = copyDef(defs.usb, { sorting_hint = "device" })
        menu_items.qol_focus = copyDef(defs.focus, { sorting_hint = "tools" })
        menu_items.qol_declutter = copyDef(defs.declutter, { sorting_hint = "more_tools" })
    end
end

-- The QoL tab on its own, as a pop-up menu. For the "Open QoL menu" action:
-- works where KOReader's top menu is hidden or replaced (ZenOS, gestures).
function QoL:qolMenuItems()
    local defs = self:menuDefinitions()
    local items = {}
    for _k, id in ipairs(TAB_ORDER) do
        if id:sub(1, 1) == "-" then
            if #items > 0 then items[#items].separator = true end
        else
            local key = id:match("^qol_tab_(.+)$")
            if key and defs[key] then items[#items + 1] = copyDef(defs[key]) end
        end
    end
    items.icon = tabIcon(self.path)
    return items
end

-- Open KOReader's own menu at the QoL tab when it has one: that's the menu
-- every UI plugin (ZenOS included) knows how to show. Otherwise show the QoL
-- items as a menu of their own.
function QoL:showQoLMenu()
    local ok, err = pcall(function()
        local menu = self.ui and self.ui.menu
        if not (menu and menu.onShowMenu) then return error("no main menu") end
        if menu.tab_item_table == nil and menu.setUpdateItemTable then menu:setUpdateItemTable() end
        local index
        for i, tab in ipairs(menu.tab_item_table or {}) do
            if tab.id == TAB_ID then index = i; break end
        end
        if not index then return error("no QoL tab in the main menu") end
        logger.info("QoL: opening the main menu at the QoL tab", index)
        menu:onShowMenu(index)
    end)
    if ok then return end
    logger.info("QoL: main menu not usable (" .. tostring(err) .. "), showing QoL's own menu")
    local ok2, err2 = pcall(self.showOwnQoLMenu, self)
    if not ok2 then
        logger.warn("QoL: could not open the QoL menu:", err2)
        UIManager:show(InfoMessage:new{ text = T(_("Could not open the QoL menu:\n%1"), tostring(err2)) })
    end
end

function QoL:showOwnQoLMenu()
    local CenterContainer = require("ui/widget/container/centercontainer")
    local TouchMenu = require("ui/widget/touchmenu")
    local Screen = Device.screen
    local container = CenterContainer:new{
        covers_header = true,
        ignore = "height",
        dimen = Screen:getSize(),
    }
    container[1] = TouchMenu:new{
        width = Screen:getWidth(),
        tab_item_table = { self:qolMenuItems() },
        show_parent = container,
        close_callback = function()
            UIManager:close(container)
        end,
    }
    UIManager:show(container)
end

-- Full-screen About page with the QoL by Vai logo. Tap to close.
function QoL:showAbout()
    local ok, err = pcall(function()
        local Blitbuffer = require("ffi/blitbuffer")
        local CenterContainer = require("ui/widget/container/centercontainer")
        local Font = require("ui/font")
        local FrameContainer = require("ui/widget/container/framecontainer")
        local Geom = require("ui/geometry")
        local GestureRange = require("ui/gesturerange")
        local ImageWidget = require("ui/widget/imagewidget")
        local InputContainer = require("ui/widget/container/inputcontainer")
        local TextBoxWidget = require("ui/widget/textboxwidget")
        local VerticalGroup = require("ui/widget/verticalgroup")
        local VerticalSpan = require("ui/widget/verticalspan")
        local Screen = Device.screen
        local W, H = Screen:getWidth(), Screen:getHeight()
        local text_w = math.floor(W * 0.8)
        local logo_side = math.floor(math.min(W, H) * 0.45)
        local group = VerticalGroup:new{ align = "center" }
        local logo_file = self.path and (self.path .. "/logo.svg")
        if logo_file and lfs.attributes(logo_file, "mode") == "file" then
            group[#group + 1] = ImageWidget:new{ file = logo_file, width = logo_side, height = logo_side, scale_factor = 0, alpha = true }
            group[#group + 1] = VerticalSpan:new{ width = Screen:scaleBySize(24) }
        else
            group[#group + 1] = TextBoxWidget:new{ text = _("QoL by Vai"), face = Font:getFace("tfont", 32), width = text_w, alignment = "center", bold = true }
        end
        group[#group + 1] = TextBoxWidget:new{
            text = T(_("Version %1"), VERSION),
            face = Font:getFace("smallinfofont", 16), width = text_w, alignment = "center",
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        }
        group[#group + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }
        group[#group + 1] = TextBoxWidget:new{
            text = _("Small quality-of-life extras for KOReader:\nWi-Fi drop, Lockdown, Incognito, lighting schedule, speed profile, USB prompt and plugin declutter."),
            face = Font:getFace("cfont", 18), width = text_w, alignment = "center",
        }
        group[#group + 1] = VerticalSpan:new{ width = Screen:scaleBySize(18) }
        group[#group + 1] = TextBoxWidget:new{
            text = T(_("Right now: %1"), self:statusSummary()),
            face = Font:getFace("cfont", 16), width = text_w, alignment = "center",
        }
        group[#group + 1] = VerticalSpan:new{ width = Screen:scaleBySize(30) }
        group[#group + 1] = TextBoxWidget:new{
            text = _("Tap anywhere to close"),
            face = Font:getFace("smallinfofont", 14), width = text_w, alignment = "center",
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        }
        local About = InputContainer:extend{ covers_fullscreen = true }
        function About:init()
            self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
            self.ges_events = { TapCloseAbout = { GestureRange:new{ ges = "tap", range = self.dimen } } }
            if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
            self[1] = FrameContainer:new{
                width = W, height = H, padding = 0, bordersize = 0, background = Blitbuffer.COLOR_WHITE,
                CenterContainer:new{ dimen = Geom:new{ w = W, h = H }, group },
            }
        end
        function About:onTapCloseAbout() return self:onClose() end
        function About:onClose() UIManager:close(self); return true end
        function About:onShow() UIManager:setDirty(self, "full") end
        UIManager:show(About:new{})
    end)
    if not ok then
        logger.warn("QoL: about screen failed:", err)
        UIManager:show(InfoMessage:new{ text = T(_("QoL by Vai %1\n\n%2"), VERSION, self:statusSummary()) })
    end
end

function QoL:choosePort(touchmenu_instance)
    local SpinWidget = require("ui/widget/spinwidget")
    UIManager:show(SpinWidget:new{
        title_text = _("Wi-Fi drop port"),
        info_text = _("Use a port above 1024. Change it only if 8080 is taken."),
        value = settings().port,
        value_min = 1025,
        value_max = 65535,
        default_value = DEFAULTS.port,
        callback = function(spin)
            local s = settings()
            s.port = spin.value
            saveSettings(s)
            if touchmenu_instance then touchmenu_instance:updateItems() end
        end,
    })
end

---------------------------------------------------------------------------
-- Focus & lighting menu
---------------------------------------------------------------------------

function QoL:focusMenu()
    local Focus = require("focus")
    local ui = self.ui
    local function lockdownItem(minutes, label)
        return {
            text = label,
            enabled_func = function() return not Focus.lockdownActive() end,
            callback = function() Focus.startLockdown(minutes, self) end,
        }
    end
    local function incognitoItem(minutes, label)
        return {
            text = label,
            enabled_func = function() return not Focus.incognitoActive() end,
            callback = function() Focus.startIncognito(minutes, ui) end,
        }
    end
    local function timeItem(key, label)
        return {
            text_func = function()
                local t = Focus.schedule()[key]
                return T("%1: %2", label, string.format("%02d:%02d", t.hour, t.min))
            end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local DateTimeWidget = require("ui/widget/datetimewidget")
                local t = Focus.schedule()[key]
                UIManager:show(DateTimeWidget:new{
                    title_text = label,
                    hour = t.hour,
                    min = t.min,
                    ok_text = _("Set"),
                    callback = function(time)
                        local sch = Focus.schedule()
                        sch[key] = { hour = time.hour, min = time.min }
                        sch.last_period = nil
                        saveSettings(settings())
                        Focus.tick()
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                    end,
                })
            end,
        }
    end
    local function captureItem(which, label)
        return {
            text_func = function()
                local p = Focus.schedule()[which]
                if not p then return T(_("%1: use current light"), label) end
                local parts = {}
                if p.light ~= nil then parts[#parts + 1] = p.light == 0 and _("light off") or T(_("light %1"), p.light) end
                if p.warmth ~= nil then parts[#parts + 1] = T(_("warmth %1"), p.warmth) end
                parts[#parts + 1] = p.night and _("night mode") or _("normal")
                return T("%1: %2", label, table.concat(parts, ", "))
            end,
            keep_menu_open = true,
            help_text = _("Set the light, warmth and night mode the way you want them, then tap this to save them."),
            callback = function(touchmenu_instance)
                Focus.captureCurrent(which)
                if touchmenu_instance then touchmenu_instance:updateItems() end
            end,
        }
    end
    return {
        {
            text_func = function() return Focus.lockdownText() or _("Lockdown: reading only") end,
            help_text = _("Wi-Fi stays off (if anything turns it on, it goes off again) and Wi-Fi drop is blocked until the time is up."),
            sub_item_table = {
                lockdownItem(30, _("30 minutes")),
                lockdownItem(60, _("1 hour")),
                lockdownItem(120, _("2 hours")),
                {
                    text = _("End lockdown early…"),
                    enabled_func = function() return Focus.lockdownActive() end,
                    callback = function() Focus.confirmEndLockdown() end,
                },
            },
        },
        {
            text_func = function()
                return Focus.incognitoActive() and _("Incognito: on") or _("Incognito: no history or stats")
            end,
            sub_item_table = {
                incognitoItem(60, _("1 hour")),
                incognitoItem(120, _("2 hours")),
                incognitoItem(240, _("4 hours")),
                {
                    text = _("Turn off now"),
                    enabled_func = function() return Focus.incognitoActive() end,
                    callback = function() Focus.endIncognito(ui) end,
                },
            },
            separator = true,
        },
        {
            text = _("Lighting schedule"),
            checked_func = function() return Focus.schedule().enabled end,
            callback = function()
                local sch = Focus.schedule()
                sch.enabled = not sch.enabled
                sch.last_period = nil
                saveSettings(settings())
                Focus.tick()
            end,
        },
        timeItem("day_start", _("Day starts")),
        timeItem("evening_start", _("Evening starts")),
        captureItem("day", _("Day")),
        captureItem("evening", _("Evening")),
    }
end

---------------------------------------------------------------------------
-- Wi-Fi drop
---------------------------------------------------------------------------

function QoL:isDropRunning()
    return state.drop ~= nil and state.drop:isRunning()
end

-- Opening a UDP "connection" sends nothing; it only picks the interface.
local function localIp()
    local ok, ip = pcall(function()
        local socket = require("socket")
        local udp = socket.udp()
        udp:setpeername("192.0.2.1", 9) -- TEST-NET address, never contacted
        local addr = udp:getsockname()
        udp:close()
        return addr
    end)
    if ok and ip and ip ~= "0.0.0.0" and ip ~= "127.0.0.1" then return ip end
    return nil
end

local function libraryRoot()
    local home = G_reader_settings:readSetting("home_dir")
    if home and lfs.attributes(home, "mode") == "directory" then return home end
    return require("apps/filemanager/filemanagerutil").getDefaultDir()
end

local function kindleFirewall(action, port)
    if not Device:isKindle() then return end
    os.execute(string.format(
        "iptables -%s INPUT -p tcp --dport %d -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT 2>/dev/null",
        action, port))
    os.execute(string.format(
        "iptables -%s OUTPUT -p tcp --sport %d -m conntrack --ctstate ESTABLISHED -j ACCEPT 2>/dev/null",
        action, port))
end

function QoL:onQoLDrop()
    if require("focus").blockedByLockdown() then return true end
    if self:isDropRunning() then
        self:showDropDialog()
        return true
    end
    AutoWifi.expectConnection()
    NetworkMgr:runWhenOnline(function() self:startDrop() end)
    return true
end

function QoL:startDrop()
    if self:isDropRunning() then return self:showDropDialog() end
    local s = settings()
    local root = libraryRoot()
    local server = DropServer.new{
        root = root,
        lfs = lfs,
        port = s.port,
        page = require("webpage"),
        device = Device.model or "KOReader",
        diskFree = function(path)
            local usage = util.diskUsage(path)
            return usage and usage.available
        end,
        onChange = function(event, path, info) self:onDropChange(event, path, info) end,
        getLog = function() return QoL.transferLogForPage() end,
        icon = (function()
            local f = self.path and io.open(self.path .. "/qol.svg", "r")
            if not f then return nil end
            local svg = f:read("*a"); f:close()
            return svg
        end)(),
        shotSources = function() return QoL.shotSources() end,
        takeShot = function(delay) return QoL.takeShot(delay) end,
        fonts = {
            dir = function() return require("fonts").dir() end,
            ensureDir = function() return require("fonts").ensureDir() end,
            catalog = function() return QoL.fontCatalog() end,
            installZip = function(path, keep_all) return require("fonts").installZip(path, keep_all) end,
            path = function(name) return require("fonts").path(name) end,
            isKnown = function(path) return QoL.isKnownFont(path) end,
            zipFamily = function(source, name) return QoL.zipFontFamily(source, name) end,
            restart = function()
                UIManager:askForRestart(_("Fonts were added or removed over Wi-Fi. Restart KOReader to use them?"))
            end,
        },
        update = {
            version = VERSION,
            tempDir = function() return require("updater").tempDir() end,
            installZip = function(path)
                local res, err = require("updater").installZip(path)
                if res then QoL.afterUpdate(res) end
                return res, err
            end,
        },
        wallpapers = {
            info = function() return QoL.wallpaperInfo() end,
            setup = function(what) return QoL.setupWallpapers(what) end,
            set = function(key, value, set) return QoL.setWallpaperSetting(key, value, set) end,
        },
        log = function(...) logger.dbg(...) end,
    }
    kindleFirewall("A", s.port)
    local ok, err = server:start()
    if not ok then
        kindleFirewall("D", s.port)
        AutoWifi.check()
        UIManager:show(InfoMessage:new{
            text = T(_("Could not start Wi-Fi drop on port %1:\n%2\n\nTry another port in Settings → Network → Wi-Fi drop."), s.port, tostring(err)),
        })
        return
    end
    state.drop = server
    AutoWifi.hold("drop")
    UIManager:insertZMQ(server)
    state.idle_check = function()
        if not state.drop then return end
        if state.drop:idleSeconds() >= IDLE_STOP_SECONDS then
            QoL.stopDrop()
            UIManager:show(InfoMessage:new{ text = _("Wi-Fi drop stopped after 10 minutes without activity."), timeout = 4 })
        else
            UIManager:scheduleIn(60, state.idle_check)
        end
    end
    UIManager:scheduleIn(60, state.idle_check)
    self:showDropDialog()
end

function QoL.stopDrop()
    if state.ip_wait then UIManager:unschedule(state.ip_wait); state.ip_wait = nil end
    if state.idle_check then
        UIManager:unschedule(state.idle_check)
        state.idle_check = nil
    end
    if state.drop_dialog then
        UIManager:close(state.drop_dialog)
        state.drop_dialog = nil
    end
    if state.drop then
        local port = state.drop.port
        UIManager:removeZMQ(state.drop)
        state.drop:stop()
        state.drop = nil
        kindleFirewall("D", port)
        AutoWifi.release("drop")
    end
end

function QoL:showDropDialog(tries)
    if not state.drop then return end
    local ip = localIp()
    if state.ip_wait then UIManager:unschedule(state.ip_wait); state.ip_wait = nil end
    if not ip then
        -- Wi-Fi has just come on and has no address yet: check again every
        -- second for up to 20 s, then redraw this window with the QR code.
        self:waitForIp(tries or 0)
    end
    local address = ip and string.format("http://%s:%d", ip, state.drop.port)
        or _("(getting the address, one moment…)")
    if state.drop_dialog then UIManager:close(state.drop_dialog) end
    state.drop_dialog = ConfirmBox:new{
        text = T(_("Wi-Fi drop is on.\n\nOn a computer or phone on the same Wi-Fi, open:\n%1\n\nPIN: %2\n\nBooks go to: %3\nIt stops by itself after 10 minutes without activity.%4"),
            address, state.drop.pin, state.drop.root,
            AutoWifi.enabled() and _("\nWi-Fi goes off 3 minutes after it stops.") or ""),
        ok_text = _("Stop"),
        cancel_text = _("Keep running"),
        ok_callback = function()
            state.drop_dialog = nil
            QoL.stopDrop()
        end,
        cancel_callback = function() state.drop_dialog = nil end,
        other_buttons_first = true,
        other_buttons = ip and {
            {
                {
                    text = _("Show QR code"),
                    callback = function()
                        state.drop_dialog = nil -- ConfirmBox closes itself
                        self:showDropQR(ip)
                    end,
                },
            },
        } or nil,
    }
    UIManager:show(state.drop_dialog)
end

-- The address with the PIN after "#": a phone that scans it signs in by
-- itself. Browsers never send the part after "#" over the network, and
-- the page removes it from the address bar after signing in.
function QoL:waitForIp(tries)
    if tries >= 20 then return end
    state.ip_wait = function()
        state.ip_wait = nil
        if not (state.drop and state.drop_dialog) then return end
        if localIp() then self:showDropDialog(tries + 1) else self:waitForIp(tries + 1) end
    end
    UIManager:scheduleIn(1, state.ip_wait)
end

function QoL.dropQRText(ip, port, pin)
    return string.format("http://%s:%d/#pin=%s", ip, port, pin)
end

-- A full-screen QR code, drawn at a fixed large size (some KOReader
-- versions draw their QR pop-up very small). Tap anywhere to close.
function QoL:showDropQR(ip)
    logger.info("QoL: showing the Wi-Fi drop QR code, drop running:", state.drop ~= nil, "ip:", ip)
    if not state.drop then return end
    local text = QoL.dropQRText(ip, state.drop.port, state.drop.pin)
    local title = T(_("Scan to open Wi-Fi drop (PIN %1 included)"), state.drop.pin)
    local function back()
        if state.drop then UIManager:nextTick(function() self:showDropDialog() end) end
    end
    local ok, err = pcall(function()
        local Blitbuffer = require("ffi/blitbuffer")
        local CenterContainer = require("ui/widget/container/centercontainer")
        local Font = require("ui/font")
        local FrameContainer = require("ui/widget/container/framecontainer")
        local Geom = require("ui/geometry")
        local GestureRange = require("ui/gesturerange")
        local InputContainer = require("ui/widget/container/inputcontainer")
        local QRWidget = require("ui/widget/qrwidget")
        local TextBoxWidget = require("ui/widget/textboxwidget")
        local VerticalGroup = require("ui/widget/verticalgroup")
        local VerticalSpan = require("ui/widget/verticalspan")
        local Screen = Device.screen
        local W, H = Screen:getWidth(), Screen:getHeight()
        local side = math.floor(math.min(W, H) * 0.8)
        local text_w = math.floor(W * 0.9)
        local gap = Screen:scaleBySize(16)
        local qr = QRWidget:new{ text = text, width = side, height = side }
        if not qr.image then error("QR encoding failed") end
        local QRScreen = InputContainer:extend{ covers_fullscreen = true }
        function QRScreen:init()
            self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
            self.ges_events = { TapCloseQR = { GestureRange:new{ ges = "tap", range = self.dimen } } }
            if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
            self[1] = FrameContainer:new{
                width = W, height = H, padding = 0, bordersize = 0,
                background = Blitbuffer.COLOR_WHITE,
                CenterContainer:new{
                    dimen = Geom:new{ w = W, h = H },
                    VerticalGroup:new{
                        align = "center",
                        TextBoxWidget:new{ text = title, face = Font:getFace("tfont", 20), width = text_w, alignment = "center", bold = true },
                        VerticalSpan:new{ width = gap },
                        qr,
                        VerticalSpan:new{ width = gap },
                        TextBoxWidget:new{ text = text:gsub("#.*$", ""), face = Font:getFace("cfont", 18), width = text_w, alignment = "center" },
                        VerticalSpan:new{ width = gap / 2 },
                        TextBoxWidget:new{ text = _("Tap anywhere to close"), face = Font:getFace("smallinfofont", 15), width = text_w, alignment = "center", fgcolor = Blitbuffer.COLOR_DARK_GRAY },
                    },
                },
            }
        end
        function QRScreen:onTapCloseQR() self:onClose(); return true end
        function QRScreen:onClose()
            UIManager:close(self)
            back()
            return true
        end
        function QRScreen:onShow() UIManager:setDirty(self, "full") end
        UIManager:show(QRScreen:new{})
    end)
    if not ok then
        -- Fall back to KOReader's own QR pop-up
        logger.warn("QoL: own QR screen failed, using KOReader's:", err)
        local QRMessage = require("ui/widget/qrmessage")
        UIManager:show(QRMessage:new{ title = title, text = text, dismiss_callback = back })
    end
end

---------------------------------------------------------------------------
-- Transfer log: the last 30 books added or removed over Wi-Fi drop
---------------------------------------------------------------------------

local LOG_MAX = 30

local function logWhen(t)
    if os.date("%Y-%m-%d", t) == os.date("%Y-%m-%d") then return os.date("%H:%M", t) end
    return os.date("%d %b %H:%M", t):gsub("^0", "")
end

local function formatSize(n)
    if not n then return "" end
    if n >= 1024 * 1024 then return string.format("%.1f MB", n / (1024 * 1024)) end
    if n >= 1024 then return string.format("%d KB", math.floor(n / 1024 + 0.5)) end
    return string.format("%d B", n)
end

function QoL.recordTransfer(event, path, info, root)
    local s = settings()
    local log = s.drop_log or {}
    local folder = ""
    if root and path:sub(1, #root + 1) == root .. "/" then
        folder = path:sub(#root + 2):match("^(.*)/[^/]+$") or ""
    end
    table.insert(log, 1, {
        t = os.time(),
        event = event,
        name = path:match("([^/]+)$") or path,
        folder = folder,
        path = path,
        size = info and info.size or nil,
    })
    while #log > LOG_MAX do table.remove(log) end
    s.drop_log = log
    saveSettings(s)
end

-- For the web page: newest first, with the device's own time text.
function QoL.transferLogForPage()
    local out = {}
    for _k, e in ipairs(settings().drop_log or {}) do
        out[#out + 1] = { event = e.event, name = e.name, folder = e.folder, size = e.size, when = logWhen(e.t) }
    end
    return out
end

function QoL:showTransferLog()
    local Menu = require("ui/widget/menu")
    local log = settings().drop_log or {}
    local items = {}
    for _k, e in ipairs(log) do
        local exists = e.event == "added" and e.path and lfs.attributes(e.path, "mode") == "file"
        items[#items + 1] = {
            text = (e.event == "added" and "+ " or "− ") .. e.name .. (e.size and ("  · " .. formatSize(e.size)) or ""),
            mandatory = logWhen(e.t),
            entry = e,
            exists = exists,
        }
    end
    if #items == 0 then
        items[1] = { text = _("Nothing sent or removed over Wi-Fi yet."), select_enabled = false, dim = true }
    end
    local menu
    menu = Menu:new{
        title = T(_("Wi-Fi drop log (last %1)"), LOG_MAX),
        item_table = items,
        width = Device.screen:getWidth(),
        height = Device.screen:getHeight(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        single_line = true,
        onMenuChoice = function(_self, item)
            if not item.entry then return true end
            local e = item.entry
            if item.exists then
                UIManager:close(menu)
                require("apps/filemanager/filemanagerutil").openFile(self.ui, e.path)
            else
                UIManager:show(InfoMessage:new{
                    text = T(_("%1\n%2 %3\nFolder: %4\nSize: %5%6"),
                        e.name,
                        e.event == "added" and _("Added") or _("Removed"),
                        os.date("%Y-%m-%d %H:%M", e.t),
                        e.folder ~= "" and e.folder or _("(top folder)"),
                        formatSize(e.size),
                        e.event == "added" and ("\n\n" .. _("No longer on the device.")) or ""),
                })
            end
            return true
        end,
    }
    UIManager:show(menu)
end

function QoL:onDropChange(event, path, info)
    pcall(QoL.recordTransfer, event, path, info, state.drop and state.drop.root)
    if event == "deleted" then
        pcall(function() require("readhistory"):fileDeleted(path) end)
    end
    local FileManager = require("apps/filemanager/filemanager")
    local fm = FileManager.instance
    if fm and fm.file_chooser then
        pcall(function() fm.file_chooser:refreshPath() end)
    end
end

---------------------------------------------------------------------------
-- Speed profile
---------------------------------------------------------------------------

local SPEED_FULL_REFRESH = 8

-- Plugins that run their own library view. With one of these active, the
-- speed profile leaves the library view alone.
local LIBRARY_PLUGINS = {
    zenos = "ZenOS",
    projecttitle = "Project: Title",
}

-- Name of an installed, enabled library plugin, or nil.
function QoL.libraryPlugin()
    local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
    local DataStorage = require("datastorage")
    local roots = { "plugins", DataStorage:getDataDir() .. "/plugins" }
    for id, label in pairs(LIBRARY_PLUGINS) do
        if not disabled[id] then
            for _k, root in ipairs(roots) do
                if lfs.attributes(root .. "/" .. id .. ".koplugin", "mode") == "directory" then
                    return label
                end
            end
        end
    end
    return nil
end
local SPEED_DISABLE_PLUGINS = { "newsdownloader", "wallabag", "japanese", "perceptionexpander", "autoturn" }

function QoL:isSpeedProfileOn()
    return settings().speed_backup ~= nil
end

function QoL:toggleSpeedProfile()
    local s = settings()
    local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
    local bim = package.loaded["bookinfomanager"] -- Cover browser, if on
    local library_plugin = QoL.libraryPlugin()
    if library_plugin then bim = nil end -- their library, their view

    if not s.speed_backup then
        local backup = {
            full_refresh_count = G_reader_settings:readSetting("full_refresh_count"),
            night_full_refresh_count = G_reader_settings:readSetting("night_full_refresh_count"),
            copt_embedded_css = G_reader_settings:readSetting("copt_embedded_css"),
            fm_display_mode = bim and bim:getSetting("filemanager_display_mode") or false,
            had_bim = bim ~= nil,
            plugins_we_disabled = {},
        }
        UIManager:setRefreshRate(SPEED_FULL_REFRESH, SPEED_FULL_REFRESH)
        G_reader_settings:saveSetting("copt_embedded_css", 0)
        if bim then bim:saveSetting("filemanager_display_mode", "list_only_meta") end
        for _k, name in ipairs(SPEED_DISABLE_PLUGINS) do
            if not disabled[name] then
                disabled[name] = true
                table.insert(backup.plugins_we_disabled, name)
            end
        end
        G_reader_settings:saveSetting("plugins_disabled", disabled)
        s.speed_backup = backup
        saveSettings(s)
        UIManager:askForRestart(library_plugin
            and T(_("Speed profile is on. Your library view was left as it is, since %1 manages it.\n\nRestart KOReader to apply everything?"), library_plugin)
            or _("Speed profile is on. Restart KOReader to apply everything?"))
    else
        local b = s.speed_backup
        local function restore(key, value)
            if value == nil then G_reader_settings:delSetting(key) else G_reader_settings:saveSetting(key, value) end
        end
        restore("full_refresh_count", b.full_refresh_count)
        restore("night_full_refresh_count", b.night_full_refresh_count)
        -- Apply the old rate now; setRefreshRate() saves both values, so put
        -- the backed-up ones back afterwards.
        local rate, night = UIManager:getRefreshRate()
        UIManager:setRefreshRate(rate, night)
        restore("full_refresh_count", b.full_refresh_count)
        restore("night_full_refresh_count", b.night_full_refresh_count)
        restore("copt_embedded_css", b.copt_embedded_css)
        if bim and b.had_bim then
            bim:saveSetting("filemanager_display_mode", b.fm_display_mode or nil)
        end
        for _k, name in ipairs(b.plugins_we_disabled or {}) do
            disabled[name] = nil
        end
        G_reader_settings:saveSetting("plugins_disabled", disabled)
        s.speed_backup = nil
        saveSettings(s)
        UIManager:askForRestart(_("Speed profile is off and your previous settings are back. Restart KOReader to apply everything?"))
    end
end

---------------------------------------------------------------------------
-- Screenshots
---------------------------------------------------------------------------

local SHOT_EXT = { png = true, jpg = true, jpeg = true, bmp = true }

-- The same folder KOReader's own screenshot gesture saves to.
function QoL.screenshotDir()
    local dir = G_reader_settings:readSetting("screenshot_dir")
    if dir and util.makePath(dir) then return (dir:gsub("/$", "")) end
    dir = require("datastorage"):getFullDataDir() .. "/screenshots"
    util.makePath(dir)
    return dir
end

-- Folders the drop page lists. On a Kindle, the native screenshot (tap two
-- opposite corners) lands in the root of the drive as screenshot_*.png.
function QoL.shotSources()
    local list = {
        { key = "ko", dir = QoL.screenshotDir(), label = "KOReader" },
    }
    if Device:isKindle() and lfs.attributes("/mnt/us", "mode") == "directory" and list[1].dir ~= "/mnt/us" then
        list[#list + 1] = {
            key = "kindle", dir = "/mnt/us", label = "Kindle",
            match = function(name) return name:lower():match("^screenshot.*%.png$") ~= nil end,
        }
    end
    return list
end

-- All screenshots, newest first: { path, name, size, modified }.
function QoL.screenshots()
    local out = {}
    for _k, src in ipairs(QoL.shotSources()) do
        local ok, iter, st = pcall(lfs.dir, src.dir)
        if ok then
            for name in iter, st do
                local ext = name:match("%.(%w+)$")
                if name:sub(1, 1) ~= "." and ext and SHOT_EXT[ext:lower()] and (not src.match or src.match(name)) then
                    local path = src.dir .. "/" .. name
                    local attr = lfs.attributes(path)
                    if attr and attr.mode == "file" then
                        out[#out + 1] = { path = path, name = name, size = attr.size, modified = attr.modification }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.modified or 0) > (b.modified or 0) end)
    return out
end

---------------------------------------------------------------------------
-- Fonts: everything KOReader can use, grouped by family
---------------------------------------------------------------------------

-- { families = { {name, source, styles = {...}, files = {added file names}} },
--   pending = {file names added since KOReader started} }
-- source: "added" (with QoL, can be deleted), "koreader" (ships with it),
-- "device" (the reader's own fonts).
function QoL.fontCatalog()
    local Fonts = require("fonts")
    local qol_dir = Fonts.dir() .. "/"
    local ok, FontList = pcall(require, "fontlist")
    local families, by_key, known = {}, {}, {}
    local function styleName(face)
        if face.bold and face.italic then return "Bold Italic" end
        if face.bold then return "Bold" end
        if face.italic then return "Italic" end
        return "Regular"
    end
    local cwd = lfs.currentdir()
    local ko_dir = Fonts.dir():match("^(.*)/[^/]+$") .. "/"
    local function absolute(path)
        if path:sub(1, 2) == "./" then return cwd .. path:sub(2) end
        if path:sub(1, 1) ~= "/" then return cwd .. "/" .. path end
        return path
    end
    local function sourceOf(path)
        path = absolute(path)
        if path:sub(1, #qol_dir) == qol_dir then return "added" end
        if path:sub(1, #ko_dir) == ko_dir then return "koreader" end
        return "device"
    end
    if ok and type(FontList) == "table" then
        pcall(function() FontList:getFontList() end)
        for path, faces in pairs(FontList.fontinfo or {}) do
            if type(faces) == "table" then
                for _i, face in ipairs(faces) do
                    if type(face) == "table" and type(face.name) == "string" then
                        local src = sourceOf(path)
                        local key = src .. "\0" .. face.name
                        local fam = by_key[key]
                        if not fam then
                            fam = { name = face.name, source = src, styles = {}, files = {}, paths = {}, _seen = {} }
                            by_key[key] = fam
                            families[#families + 1] = fam
                        end
                        local st = styleName(face)
                        if not fam._seen[st] then fam._seen[st] = true; fam.styles[#fam.styles + 1] = st end
                        local abs = absolute(path)
                        if not fam._seen["p:" .. abs] then
                            fam._seen["p:" .. abs] = true
                            fam.paths[#fam.paths + 1] = abs
                        end
                        local file = path:match("([^/]+)$")
                        if src == "added" and file and not fam._seen["f:" .. file] then
                            fam._seen["f:" .. file] = true
                            fam.files[#fam.files + 1] = file
                        end
                        if src == "added" and file then known[file] = true end
                    end
                end
            end
        end
    end
    local order = { Regular = 1, Italic = 2, Bold = 3, ["Bold Italic"] = 4 }
    for _i, fam in ipairs(families) do
        fam._seen = nil
        table.sort(fam.styles, function(a, b) return (order[a] or 9) < (order[b] or 9) end)
    end
    local src_order = { added = 1, device = 2, koreader = 3 }
    table.sort(families, function(a, b)
        if a.source ~= b.source then return src_order[a.source] < src_order[b.source] end
        return a.name:lower() < b.name:lower()
    end)
    -- Fonts added since KOReader started aren't scanned yet.
    local pending = {}
    for _i, f in ipairs(Fonts.list()) do
        if not known[f.name] then
            pending[#pending + 1] = { name = f.name, size = f.size,
                not_loaded = (f.modified or 0) < STARTED_AT - 5 }
        end
    end
    return { families = families, pending = pending, folder = Fonts.dir() }
end

-- Is this one of the font files KOReader has found? (Only those can be
-- downloaded from the drop page.)
function QoL.isKnownFont(path)
    if type(path) ~= "string" or path == "" then return false end
    for _i, fam in ipairs(QoL.fontCatalog().families) do
        for _j, p in ipairs(fam.paths or {}) do
            if p == path then return true end
        end
    end
    return false
end

-- Zip one family's files for download. Returns temp path, file name.
function QoL.zipFontFamily(source, name)
    local fam
    for _i, f in ipairs(QoL.fontCatalog().families) do
        if f.source == source and f.name == name then fam = f; break end
    end
    if not fam or #(fam.paths or {}) == 0 then return nil, "No such font family" end
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok or not Archiver.Writer then return nil, "This KOReader can't make zip files" end
    local tmp = require("datastorage"):getFullDataDir() .. "/.qol-font-export.zip"
    os.remove(tmp)
    local w = Archiver.Writer:new()
    if not w:open(tmp, "zip") then return nil, "Couldn't make the zip" end
    pcall(function() w:setZipCompression("deflate") end)
    local used = {}
    for _i, p in ipairs(fam.paths) do
        local base = p:match("([^/]+)$")
        if base and not used[base] then
            used[base] = true
            w:addPath(base, p)
        end
    end
    w:close()
    local zname = (name:gsub('[^%w%-_ ]', ""):gsub("%s+", "-")) .. "-fonts.zip"
    return tmp, zname
end

---------------------------------------------------------------------------
-- Updates over Wi-Fi
---------------------------------------------------------------------------

-- GET a URL, following redirects (GitHub's downloads redirect to its file
-- host). Returns code, headers, body.
local function httpGet(url, binary, quick)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socket = require("socket")
    local socketutil = require("socketutil")
    for _hop = 1, 6 do
        local chunks = {}
        if quick then socketutil:set_timeout(5, 15)
        else socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT) end
        local code, headers = socket.skip(1, http.request{
            url = url,
            method = "GET",
            redirect = false,
            headers = {
                ["User-Agent"] = (socketutil.USER_AGENT or "KOReader") .. " QoL-by-Vai/" .. VERSION,
                ["Accept"] = binary and "application/octet-stream" or "application/vnd.github+json",
            },
            sink = ltn12.sink.table(chunks),
        })
        socketutil:reset_timeout()
        local location = headers and (headers.location or headers.Location)
        if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and location then
            url = location
        else
            return code, headers, table.concat(chunks)
        end
    end
    return nil, nil, nil
end

function QoL:setupUpdater()
    local Updater = require("updater")
    local json_decode
    local okr, rapidjson = pcall(require, "rapidjson")
    if okr and rapidjson.decode then json_decode = rapidjson.decode
    else json_decode = require("json").decode end
    local oks, sha2 = pcall(require, "ffi/sha2")
    Updater.setup{
        plugin_path = self.path,
        version = VERSION,
        http = function(url, binary) return httpGet(url, binary, state.quick_http) end,
        Archiver = require("ffi/archiver"),
        sha256 = oks and sha2.sha256 or nil,
        json_decode = json_decode,
    }
end

function QoL.afterUpdate(res)
    local s = settings()
    s.update_available = nil
    saveSettings(s)
    UIManager:nextTick(function()
        UIManager:askForRestart(T(_("QoL by Vai %1 is installed (you had %2). Restart KOReader to use it?"), res.version, res.from or VERSION))
    end)
end

local function busy(text)
    local msg = InfoMessage:new{ text = text }
    UIManager:show(msg)
    UIManager:forceRePaint()
    return msg
end

function QoL.installRelease(rel)
    local Updater = require("updater")
    AutoWifi.hold("update")
    local msg = busy(T(_("Downloading QoL by Vai %1…"), rel.version))
    local zip = Updater.tempDir() .. "/.qol-update-download.zip"
    local ok, err = Updater.download(rel.url, zip, rel.size)
    if ok then ok, err = Updater.checkDigest(zip, rel.digest) end
    local res
    if ok then
        UIManager:close(msg)
        msg = busy(_("Installing…"))
        res, err = Updater.installZip(zip)
    end
    os.remove(zip)
    UIManager:close(msg)
    AutoWifi.release("update")
    if res then
        QoL.afterUpdate(res)
    else
        UIManager:show(InfoMessage:new{ text = T(_("The update didn't install. Your current version is unchanged.\n\n%1"), tostring(err)) })
    end
end

function QoL.checkForUpdates(interactive)
    local Updater = require("updater")
    local function check()
        AutoWifi.hold("update")
        local msg = interactive and busy(_("Checking for updates…"))
        state.quick_http = not interactive
        local rel, err = Updater.latest()
        state.quick_http = nil
        if msg then UIManager:close(msg) end
        AutoWifi.release("update")
        local s = settings()
        s.update_last_check = os.time()
        if rel and Updater.compare(rel.version, VERSION) > 0 then
            s.update_available = rel.version
            saveSettings(s)
            if interactive then
                UIManager:show(ConfirmBox:new{
                    text = T(_("QoL by Vai %1 is available. You have %2.\n\n%3"), rel.version, VERSION, Updater.shortNotes(rel.notes)),
                    ok_text = _("Update"),
                    cancel_text = _("Later"),
                    ok_callback = function() QoL.installRelease(rel) end,
                })
            elseif s.update_told ~= rel.version then
                s.update_told = rel.version
                saveSettings(s)
                UIManager:show(InfoMessage:new{
                    text = T(_("QoL by Vai %1 is available.\nUpdate it from the QoL tab → Updates."), rel.version),
                    timeout = 6,
                })
            end
            return
        end
        s.update_available = nil
        saveSettings(s)
        if interactive then
            UIManager:show(InfoMessage:new{
                text = rel and T(_("You have the latest version (%1)."), VERSION) or T(_("Couldn't check for updates.\n\n%1"), tostring(err)),
            })
        end
    end
    if interactive then
        NetworkMgr:runWhenOnline(check)
    else
        check()
    end
end

-- At most once a day, only when Wi-Fi is already on and nobody's asleep.
function QoL.dailyUpdateCheck()
    local s = settings()
    if s.update_auto == false or state.asleep or Device.screen_saver_mode then return end
    if os.time() - (s.update_last_check or 0) < 24 * 3600 then return end
    local ok, online = pcall(function() return NetworkMgr:isOnline() end)
    if not (ok and online) then return end
    local okf, Focus = pcall(require, "focus")
    if okf and Focus.lockdownActive and Focus.lockdownActive() then return end
    pcall(QoL.checkForUpdates, false)
end

function QoL.confirmRollback()
    local Updater = require("updater")
    local target = Updater.backupVersion()
    if not target then return end
    UIManager:show(ConfirmBox:new{
        text = T(_("Go back to QoL by Vai %1?\n\nYou're on %2. It stays as the backup, so you can switch back the same way."), target, VERSION),
        ok_text = _("Go back"),
        ok_callback = function()
            local res, err = Updater.rollback()
            if res then
                UIManager:askForRestart(T(_("QoL by Vai %1 is back in place. Restart KOReader to use it?"), res.version))
            else
                UIManager:show(InfoMessage:new{ text = T(_("Couldn't go back:\n%1"), tostring(err)) })
            end
        end,
    })
end

-- Sleep screen images: KOReader's "random image from folder" sleep screen.
-- The folder is the one chosen under Sleep screen → Custom images → Choose
-- random image folder, so it's right on every device.
function QoL.wallpaperInfo()
    local dir = G_reader_settings:readSetting("screensaver_dir")
    if type(dir) == "string" then dir = dir:gsub("/+$", "") end
    if dir == "" then dir = nil end
    local fit = "fit"
    if G_reader_settings:isTrue("screensaver_images_crop_to_fit") then fit = "crop"
    elseif G_reader_settings:isTrue("screensaver_stretch_images") then fit = "stretch" end
    return {
        dir = dir,
        active = G_reader_settings:readSetting("screensaver_type") == "random_image",
        screen = string.format("%d×%d", Device.screen:getWidth(), Device.screen:getHeight()),
        wallpapers = QoL.wallpaperTarget(),
        settings = {
            background = G_reader_settings:readSetting("screensaver_img_background") or "black",
            fit = fit,
            rotate = G_reader_settings:isTrue("screensaver_rotate_auto_for_best_fit"),
            order = G_reader_settings:isTrue("screensaver_cycle_images_alphabetically") and "order" or "random",
            numbered = settings().wall_numbered == true,
            prefix = settings().wall_prefix or "",
            -- the Wallpapers tab: numbered as wall_001… unless changed
            wall_numbered = settings().wp_numbered ~= false,
            wall_prefix = settings().wp_prefix or "wall_",
        },
    }
end

-- Where the UI plugin in use keeps its wallpapers, so the Wallpapers tab
-- never touches the sleep screen folder. nil when no such plugin is enabled.
--   ZenOS:    <KOReader>/resources/wallpapers   (JPG, PNG)
--   SimpleUI: <KOReader>/settings/simpleui/sui_wallpapers   (JPG, PNG, BMP, GIF, WebP)
function QoL.wallpaperTarget()
    local inst = state.instance
    local plugins = inst and inst.path and inst.path:match("^(.*)/[^/]+$")
    if not plugins then return nil end
    local disabled = G_reader_settings:readSetting("plugins_disabled") or {}
    local function on(folder, name)
        return lfs.attributes(plugins .. "/" .. folder, "mode") == "directory" and not disabled[name]
    end
    local DataStorage = require("datastorage")
    local function abs(p) -- the settings dir is "./settings" on Kindles
        if p:sub(1, 1) == "/" then return p end
        return lfs.currentdir() .. "/" .. p:gsub("^%./", "")
    end
    if on("zen_ui.koplugin", "zen_ui") or on("zenos.koplugin", "zenos") then
        return { ui = "ZenOS", dir = abs(DataStorage:getFullDataDir() .. "/resources/wallpapers"),
                 exts = { "jpg", "jpeg", "png" } }
    end
    if on("simpleui.koplugin", "simpleui") then
        return { ui = "SimpleUI", dir = abs(DataStorage:getSettingsDir() .. "/simpleui/sui_wallpapers"),
                 exts = { "jpg", "jpeg", "png", "bmp", "gif", "webp" } }
    end
    return nil
end

-- KOReader's own sleep screen image settings (the same ones as in its
-- Sleep screen menu), plus QoL's numbered names. Only known values.
local WALL_SETTINGS = {
    background = { black = true, white = true, none = true },
    fit = { fit = true, stretch = true, crop = true },
    rotate = { ["1"] = true, ["0"] = true },
    order = { random = true, order = true },
    numbered = { ["1"] = true, ["0"] = true },
    prefix = true, -- checked below
}
function QoL.setWallpaperSetting(key, value, set)
    local wall = set == "wall"
    if key == "prefix" then
        if type(value) ~= "string" or #value > 20 or not value:match("^[%w _%-]*$") then
            return nil, "A prefix can use letters, digits, spaces, _ and -, up to 20 characters"
        end
        local s = settings()
        if wall then s.wp_prefix = value -- "" = no prefix (the default here is wall_)
        else s.wall_prefix = value ~= "" and value or nil end
        saveSettings(s)
        return true
    end
    if wall then
        -- Only naming applies to wallpapers: they're never on the sleep screen.
        if key ~= "numbered" or (value ~= "1" and value ~= "0") then return nil, "Not a wallpaper setting" end
        local s = settings()
        s.wp_numbered = value == "1"
        saveSettings(s)
        return true
    end
    if not (WALL_SETTINGS[key] and WALL_SETTINGS[key][value]) then return nil, "Unknown setting" end
    if key == "background" then
        G_reader_settings:saveSetting("screensaver_img_background", value)
    elseif key == "fit" then
        if value == "crop" then
            G_reader_settings:makeTrue("screensaver_images_crop_to_fit")
            G_reader_settings:makeFalse("screensaver_stretch_images")
        elseif value == "stretch" then
            G_reader_settings:makeTrue("screensaver_stretch_images")
            G_reader_settings:delSetting("screensaver_stretch_limit_percentage") -- stretch fully
            G_reader_settings:makeFalse("screensaver_images_crop_to_fit")
        else
            G_reader_settings:makeFalse("screensaver_stretch_images")
            G_reader_settings:makeFalse("screensaver_images_crop_to_fit")
        end
    elseif key == "rotate" then
        G_reader_settings:saveSetting("screensaver_rotate_auto_for_best_fit", value == "1")
    elseif key == "order" then
        G_reader_settings:saveSetting("screensaver_cycle_images_alphabetically", value == "order")
        G_reader_settings:delSetting("screensaver_cycle_index") -- start from the first image
    elseif key == "numbered" then
        local s = settings()
        s.wall_numbered = value == "1" or nil
        saveSettings(s)
    end
    G_reader_settings:flush()
    return true
end

-- Only ever run from a button on the drop page.
--   folder:   create <KOReader folder>/screensavers and choose it
--   activate: show a random image from that folder on the sleep screen
function QoL.setupWallpapers(what)
    if what == "folder" then
        local dir = require("datastorage"):getFullDataDir() .. "/screensavers"
        if not util.makePath(dir) and lfs.attributes(dir, "mode") ~= "directory" then
            return nil, _("Could not create the folder.")
        end
        G_reader_settings:saveSetting("screensaver_dir", dir)
    elseif what == "activate" then
        G_reader_settings:saveSetting("screensaver_type", "random_image")
    else
        return nil, "unknown step"
    end
    G_reader_settings:flush()
    logger.info("QoL: sleep screen setup from the drop page:", what)
    return true
end

-- Named like KOReader's own: Screenshot[_<book>_p<page>]_<date>_<time>.png
local function shotFileName()
    local prefix = "Screenshot"
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local reader = ok and ReaderUI.instance
    if reader and reader.document and reader.document.file then
        local page = "?"
        pcall(function() page = tostring(reader:getCurrentPage()) end)
        local book = reader.document.file:match("([^/]+)$") or "book"
        prefix = prefix .. "_" .. book .. "_p" .. page
    end
    return os.date(prefix .. "_%Y-%m-%d_%H%M%S.png")
end

local function captureNow()
    local name = shotFileName()
    local path = QoL.screenshotDir() .. "/" .. name
    if lfs.attributes(path) then -- two in the same second
        name = name:gsub("%.png$", "_" .. tostring(math.random(100, 999)) .. ".png")
        path = QoL.screenshotDir() .. "/" .. name
    end
    local ok, res, err = pcall(Device.screen.shot, Device.screen, path)
    -- Some KOReader versions return nothing on success: trust the file.
    local size = lfs.attributes(path, "size")
    if size and size > 0 then return name end
    if not ok then return nil, tostring(res) end
    return nil, err or (res ~= nil and res ~= true and tostring(res)) or nil
end

-- Called by the drop page. Draws nothing on the reader, so the capture
-- shows exactly what was on screen.
function QoL.takeShot(delay)
    if state.asleep or Device.screen_saver_mode or Device.screen_saver_lock then
        return nil, _("The reader is on its sleep screen.")
    end
    delay = delay or 0
    if delay <= 0 then
        local name, err = captureNow()
        if not name then return nil, err or _("Screenshot failed") end
        return { name = name }
    end
    if state.shot_pending then UIManager:unschedule(state.shot_pending) end
    state.shot_pending = function()
        state.shot_pending = nil
        if state.asleep or Device.screen_saver_mode then return end
        local name, err = captureNow()
        if not name then logger.warn("QoL: screenshot failed:", err) end
    end
    UIManager:scheduleIn(delay, state.shot_pending)
    return { pending = true, delay = delay }
end

function QoL:showScreenshots()
    local Menu = require("ui/widget/menu")
    local Screen = Device.screen
    local menu
    local function items()
        local t = {}
        for _k, shot in ipairs(QoL.screenshots()) do
            t[#t + 1] = {
                text = shot.name:gsub("^Screenshot_", ""):gsub("%.png$", ""),
                mandatory = formatSize(shot.size),
                path = shot.path,
            }
        end
        if #t == 0 then
            t[1] = { text = _("No screenshots yet. Swipe diagonally with two fingers, or use the Wi-Fi drop page."), dim = true }
        end
        return t
    end
    menu = Menu:new{
        title = _("Screenshots"),
        subtitle = QoL.screenshotDir(),
        item_table = items(),
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        is_borderless = true,
        is_popout = false,
        covers_fullscreen = true,
        onMenuSelect = function(_menu, item)
            if not item.path then return end
            UIManager:show(require("ui/widget/imageviewer"):new{
                file = item.path, modal = true, with_title_bar = false, buttons_visible = true,
            })
        end,
        onMenuHold = function(_menu, item)
            if not item.path then return end
            UIManager:show(ConfirmBox:new{
                text = T(_("Delete this screenshot?\n\n%1"), item.path:match("([^/]+)$")),
                ok_text = _("Delete"),
                ok_callback = function()
                    os.remove(item.path)
                    menu:switchItemTable(nil, items())
                end,
            })
            return true
        end,
    }
    UIManager:show(menu)
end

---------------------------------------------------------------------------
-- USB: offer to exit KOReader so the Kindle can become a USB drive
---------------------------------------------------------------------------

-- Quit KOReader completely, so the Kindle can become a USB drive.
-- KOReader quits once no screen is left open. UI plugins can keep screens
-- of their own open (ZenOS's Home, for one), so:
--   1. with ZenOS, exit the way its own Exit button does: close its screens
--      first, then send Exit;
--   2. otherwise send Exit as usual;
--   3. if KOReader is somehow still running 2 s later, quit it directly
--      (settings were already saved when the file browser/reader closed).
function QoL.exitKOReader(ui)
    local zen_plugin = rawget(_G, "__ZEN_UI_PLUGIN")
    local zen_shutdown = package.loaded["common/shutdown"]
    local done = false
    if zen_plugin and type(zen_shutdown) == "table" and type(zen_shutdown.broadcastExit) == "function" then
        logger.info("QoL: exiting for USB through ZenOS's exit")
        done = pcall(zen_shutdown.broadcastExit, zen_plugin)
    end
    if not done then
        logger.info("QoL: exiting for USB")
        if ui then ui:handleEvent(Event:new("Exit")) else UIManager:broadcastEvent(Event:new("Exit")) end
    end
    UIManager:scheduleIn(2, function()
        logger.info("QoL: KOReader still running 2 s after Exit for USB, quitting directly")
        UIManager:quit()
    end)
end

-- "computer", "charger" or nil (unknown), from the USB controller's state.
local function usbPeer()
    return require("usbdetect").peer(settings().usb_rule)
end

-- Never draw anything while the device is asleep or on its sleep screen:
-- Kindles send charging events during sleep too (e.g. when a full battery
-- pauses and resumes charging), and a dialog would wake the screen.
local function sleeping()
    return state.asleep or Device.screen_saver_mode or Device.screen_saver_lock
end

function QoL:onCharging()
    if not Device:isKindle() or not settings().usb_prompt then return end
    if sleeping() or state.usb_asked or state.teaching then return end
    UIManager:scheduleIn(2, function()
        if state.usb_dialog or state.usb_asked or state.teaching or sleeping() then return end
        if usbPeer() == "charger" then return end
        state.usb_asked = true -- once per plug-in
        state.usb_dialog = ConfirmBox:new{
            text = _("Plugged into a computer?\n\nExit KOReader to use the Kindle as a USB drive. Your place in the book is saved."),
            ok_text = _("Exit for USB"),
            cancel_text = _("Keep reading"),
            ok_callback = function()
                state.usb_dialog = nil
                self.stopDrop()
                QoL.exitKOReader(self.ui)
            end,
            cancel_callback = function() state.usb_dialog = nil end,
        }
        UIManager:show(state.usb_dialog)
    end)
end

-- Two steps: snapshot on a wall charger, then on a computer; remember the
-- difference. A report is saved to koreader/qol-usb-test.txt either way.
function QoL:teachUSB()
    local USB = require("usbdetect")
    local DataStorage = require("datastorage")
    state.teaching = true
    local charger_snap
    local function finish(rule, computer_snap)
        state.teaching = false
        local report_path = DataStorage:getDataDir() .. "/qol-usb-test.txt"
        pcall(function()
            local f = io.open(report_path, "w")
            if f then f:write(USB.report(charger_snap, computer_snap, rule)); f:close() end
        end)
        if rule then
            local s = settings()
            s.usb_rule = rule
            s.usb_asked = nil
            saveSettings(s)
            state.usb_asked = true -- don't ask about this plug-in
        end
        UIManager:show(InfoMessage:new{
            text = rule and _("Learned it. From now on QoL can tell a wall charger from a computer.")
                or T(_("Couldn't find a difference between the wall charger and the computer on this device, so QoL will keep asking.\n\nThe readings were saved to %1. Share that file with the developer to add support."), report_path),
        })
    end
    UIManager:show(ConfirmBox:new{
        text = _("USB detection, step 1 of 2\n\nPlug the Kindle into a WALL CHARGER now. Wait about 5 seconds, then tap Next."),
        ok_text = _("Next"),
        cancel_callback = function() state.teaching = false end,
        ok_callback = function()
            charger_snap = USB.snapshot()
            UIManager:show(ConfirmBox:new{
                text = _("Step 2 of 2\n\nNow plug it into a COMPUTER. Wait about 5 seconds, then tap Next."),
                ok_text = _("Next"),
                cancel_callback = function() state.teaching = false end,
                ok_callback = function()
                    local computer_snap = USB.snapshot()
                    finish(USB.learn(charger_snap, computer_snap), computer_snap)
                end,
            })
        end,
    })
end

function QoL:onNotCharging()
    -- Only a real unplug resets "asked": a full battery also reports
    -- NotCharging while still plugged in, so check the cable when possible.
    local still_plugged = false
    pcall(function() still_plugged = Device:getPowerDevice():isCharged() end)
    if not still_plugged then state.usb_asked = false end
    if state.usb_dialog then
        UIManager:close(state.usb_dialog)
        state.usb_dialog = nil
    end
end

return QoL
