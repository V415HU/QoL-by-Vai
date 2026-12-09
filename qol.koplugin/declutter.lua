--[[
QoL declutter: every installed plugin on one screen, with a note on
what it's for, and one tap to switch off the ones you probably don't use.

Uses the same "plugins_disabled" setting as KOReader's own Plugin
management, so anything changed here shows up there too. Changes apply
after a restart.
]]

local Device = require("device")
local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local Declutter = {}

-- Worth keeping with QoL. Shown with the reason, never switched off in bulk.
local KEEP = {
    coverbrowser = _("covers in the file browser"),
    simpleui = _("your interface"),
    zenos = _("your interface"),
    projecttitle = _("your library view"),
    statistics = _("reading stats and goals"),
    gestures = _("needed for gestures"),
    kosync = _("sync your place with your phone"),
    opds = _("browse your Kavita library"),
    autosuspend = _("saves battery"),
    autostandby = _("saves battery"),
}

-- Probably unused. "Switch off suggested" turns these off.
local SUGGEST_OFF = {
    shelf = _("older version of QoL by Vai"),
    newsdownloader = _("RSS news"),
    wallabag = _("Wallabag read-later"),
    calibre = _("Calibre wireless; QoL's Wi-Fi drop does this"),
    japanese = _("Japanese dictionary support"),
    perceptionexpander = _("speed-reading guide lines"),
    autoturn = _("turns pages by itself"),
    httpinspector = _("developer tool"),
    hello = _("developer example"),
    texteditor = _("text file editor"),
    terminal = _("terminal emulator"),
    qrclipboard = _("shows clipboard as a QR code"),
    timesync = _("sets the clock from the internet"),
    systemstat = _("system statistics"),
    batterystat = _("battery statistics"),
    coverimage = _("saves the book cover as an image file"),
    keepalive = _("keeps the device awake"),
    readtimer = _("reading alarm"),
    movetoarchive = _("moves finished books to a folder"),
    externalkeyboard = _("USB/Bluetooth keyboards"),
    hotkeys = _("keyboard shortcuts"),
    docsettingtweak = _("per-folder default settings"),
}

local function suggestions()
    local s = {}
    for k, v in pairs(SUGGEST_OFF) do s[k] = v end
    if not Device:hasNaturalLight() then
        s.autowarmth = _("warm light control; this device has none")
    end
    if not Device:hasKeyboard() then
        s.externalkeyboard = SUGGEST_OFF.externalkeyboard
    end
    return s
end

local function disabledTable()
    return G_reader_settings:readSetting("plugins_disabled") or {}
end

-- name -> { name, fullname, description } for every installed plugin
local function installedPlugins()
    local list = {}
    local ok, err = pcall(function()
        local PluginLoader = require("pluginloader")
        local enabled, disabled = PluginLoader:loadPlugins()
        for _k, group in ipairs({ enabled, disabled }) do
            for _k, p in ipairs(group) do
                if p.name and p.name ~= "qol" then
                    list[#list + 1] = {
                        name = p.name,
                        fullname = p.fullname or p.name,
                        description = p.description,
                    }
                end
            end
        end
    end)
    if not ok then logger.warn("QoL: could not list plugins", err) end
    return list
end

-- Switch off every suggested plugin that is on. Returns how many.
function Declutter.switchOffSuggested(settings)
    local disabled = disabledTable()
    local installed = {}
    for _k, p in ipairs(installedPlugins()) do installed[p.name] = true end
    settings.declutter_disabled = settings.declutter_disabled or {}
    local count = 0
    for name in pairs(suggestions()) do
        if installed[name] and not disabled[name] then
            disabled[name] = true
            settings.declutter_disabled[name] = true
            count = count + 1
        end
    end
    G_reader_settings:saveSetting("plugins_disabled", disabled)
    return count
end

-- Turn back on only what QoL switched off. Returns how many.
function Declutter.undo(settings)
    local disabled = disabledTable()
    local count = 0
    for name in pairs(settings.declutter_disabled or {}) do
        if disabled[name] then
            disabled[name] = nil
            count = count + 1
        end
    end
    settings.declutter_disabled = nil
    G_reader_settings:saveSetting("plugins_disabled", disabled)
    return count
end

function Declutter:show(get_settings, save_settings)
    local changed = false
    local menu

    local function items()
        local disabled = disabledTable()
        local suggest = suggestions()
        local plugins = installedPlugins()
        local settings = get_settings()

        local on_suggested = 0
        for _k, p in ipairs(plugins) do
            if suggest[p.name] and not disabled[p.name] then on_suggested = on_suggested + 1 end
        end

        -- Suggested first, then everything else; alphabetical inside each
        table.sort(plugins, function(a, b)
            local sa, sb = suggest[a.name] and 0 or 1, suggest[b.name] and 0 or 1
            if sa ~= sb then return sa < sb end
            return a.fullname:lower() < b.fullname:lower()
        end)

        local t = {}
        t[#t + 1] = {
            text = T(_("Switch off suggested plugins (%1)"), on_suggested),
            bold = true,
            select_enabled = on_suggested > 0,
            dim = on_suggested == 0,
            callback = function()
                local s = get_settings()
                local n = Declutter.switchOffSuggested(s)
                save_settings(s)
                if n > 0 then changed = true end
            end,
        }
        local undo_count = 0
        for _k in pairs(settings.declutter_disabled or {}) do undo_count = undo_count + 1 end
        if undo_count > 0 then
            t[#t + 1] = {
                text = T(_("Undo: turn back on what QoL switched off (%1)"), undo_count),
                callback = function()
                    local s = get_settings()
                    Declutter.undo(s)
                    save_settings(s)
                    changed = true
                end,
            }
        end
        t[#t + 1] = { text = _("Tap a plugin to switch it on or off. Changes apply after a restart."), select_enabled = false, dim = true }

        for _k, p in ipairs(plugins) do
            local note = suggest[p.name] or (KEEP[p.name] and T(_("keep: %1"), KEEP[p.name]))
            local is_on = not disabled[p.name]
            t[#t + 1] = {
                text = note and T("%1 — %2", p.fullname, note) or p.fullname,
                mandatory = is_on and _("On") or _("Off"),
                dim = not is_on,
                callback = function()
                    local d = disabledTable()
                    if d[p.name] then d[p.name] = nil else d[p.name] = true end
                    G_reader_settings:saveSetting("plugins_disabled", d)
                    changed = true
                end,
            }
        end
        return t
    end

    menu = Menu:new{
        title = _("Plugins"),
        item_table = items(),
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        single_line = true,
        onMenuChoice = function(self_menu, item)
            if item.callback then item.callback() end
            -- Redraw with the new On/Off states, staying on the same page
            self_menu:switchItemTable(nil, items(), -1)
            return true
        end,
        -- Note: Menu calls close_callback after *every* item tap, so the
        -- restart prompt hooks the real close instead.
        onCloseAllMenus = function(self_menu)
            UIManager:close(self_menu)
            if changed then
                UIManager:askForRestart(_("Plugin changes apply after a restart. Restart KOReader now?"))
            end
            return true
        end,
    }
    UIManager:show(menu)
    return menu
end

-- For tests
Declutter._suggestions = suggestions
Declutter._KEEP = KEEP

return Declutter
