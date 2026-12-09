--[[
QoL widget for the ZenOS Home page (ZenOS's documented plugin API:
__ZENOS_REGISTER_HOME_ITEM). Does nothing without ZenOS.

  [heart]  QoL by Vai
           Wi-Fi drop running · Wi-Fi off in 2 min

Tap: opens the QoL menu. Users switch it on under
Zen Settings → Home → Widgets (new widgets start off).
]]

local M = {
    ID = "qol_by_vai.status",
}

local provider -- function() -> QoL instance (the current one)

local function registerFn()
    return rawget(_G, "__ZENOS_REGISTER_HOME_ITEM") or rawget(_G, "__ZEN_UI_REGISTER_HOME_ITEM")
end

function M.available()
    return registerFn() ~= nil
end

local function statusLine(qol)
    local ok, s = pcall(function() return qol:statusSummary() end)
    if not ok or not s or s == "" or s == "all quiet" then
        return "All quiet · tap to open"
    end
    return s
end

function M.build(ctx, qol)
    local Device = require("device")
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local TextWidget = require("ui/widget/textwidget")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local Screen = Device.screen

    local width = math.floor(tonumber(ctx.width) or Screen:getWidth())
    local height = math.floor(tonumber(ctx.height) or Screen:scaleBySize(80))
    local pad = Screen:scaleBySize(12)
    local gap = Screen:scaleBySize(10)
    local icon_size = math.max(16, math.min(math.floor(height * 0.62), Screen:scaleBySize(56)))

    local row = HorizontalGroup:new{ align = "center" }
    local icon_path = qol and qol.path and (qol.path .. "/qol.svg")
    local has_icon = icon_path and require("libs/libkoreader-lfs").attributes(icon_path, "mode") == "file"
    if has_icon then
        local ImageWidget = require("ui/widget/imagewidget")
        table.insert(row, ImageWidget:new{
            file = icon_path, width = icon_size, height = icon_size,
            scale_factor = 0, alpha = true,
        })
        table.insert(row, HorizontalSpan:new{ width = gap })
    end
    local text_w = math.max(40, width - 2 * pad - (has_icon and (icon_size + gap) or 0))
    -- Two lines must fit the row: size the fonts from its height, not from
    -- ZenOS's faces (those are for bigger widgets). Font:getFace scales the
    -- size it's given, so work in unscaled units. Line height ~1.4 x size.
    local scale = Screen:scaleBySize(100) / 100
    local usable = math.max(20, height - Screen:scaleBySize(8))
    local title_size = math.max(9, math.min(20, math.floor(usable * 0.52 / 1.4 / scale)))
    local status_size = math.max(8, math.min(15, math.floor(title_size * 0.78)))
    local title = TextWidget:new{
        text = "QoL by Vai",
        face = Font:getFace("smallinfofont", title_size),
        bold = true,
        max_width = text_w,
    }
    local status = TextWidget:new{
        text = statusLine(qol),
        face = Font:getFace("smallinfofont", status_size),
        max_width = text_w,
    }
    table.insert(row, VerticalGroup:new{
        align = "left",
        title,
        VerticalSpan:new{ width = Screen:scaleBySize(2) },
        status,
    })

    local tap = InputContainer:new{
        dimen = Geom:new{ w = width, h = height },
        ges_events = {
            TapQoLWidget = {
                GestureRange:new{ ges = "tap", range = Geom:new{
                    x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight(),
                } },
            },
        },
    }
    -- Same pattern as ZenOS's own widgets: the range is the whole screen and
    -- the handler checks that the tap landed on this widget.
    tap.onTapQoLWidget = function(tap_self, _arg, ges)
        if not (tap_self.dimen and ges and ges.pos and tap_self.dimen:contains(ges.pos)) then
            return false
        end
        if ctx.openTopMenu and ctx.openTopMenu(ges) then return true end
        if ctx.editMode then return false end
        local current = provider and provider() or qol
        require("logger").info("QoL: ZenOS widget tapped")
        if current then current:showQoLMenu() end
        return true
    end
    tap[1] = LeftContainer:new{
        dimen = Geom:new{ w = width, h = height },
        HorizontalGroup:new{ align = "center", HorizontalSpan:new{ width = pad }, row },
    }
    return tap
end

-- Register (or re-register, which makes ZenOS redraw it). Safe to call
-- often and without ZenOS.
function M.register(get_qol)
    if get_qol then provider = get_qol end
    local register = registerFn()
    if not register or not provider then return false end
    local ok, res = pcall(register, M.ID, function(ctx)
        return M.build(ctx, provider())
    end, { label = "QoL by Vai", size = "xs" })
    return ok and res ~= false
end

-- Status changed: redraw the widget if ZenOS is there.
function M.refresh()
    if provider and M.available() then M.register() end
end

return M
