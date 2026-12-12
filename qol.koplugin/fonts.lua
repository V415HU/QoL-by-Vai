--[[
Fonts added over Wi-Fi drop.

They go into a folder of their own, <KOReader>/fonts/qol. KOReader scans its
fonts folder including subfolders, so it picks them up after a restart, and
nothing here can touch the fonts KOReader ships with.

Google Fonts zips ("Get font → Download all") hold:
  Family[wght].ttf, Family-Italic[wght].ttf   variable fonts
  static/Family-Regular.ttf, -Bold, -Italic …   one file per style
  OFL.txt, README.txt
We keep the static files and, unless asked for all weights, only the four
styles that make one clean entry in KOReader's font menu: Regular, Italic,
Bold, Bold Italic.
]]

local lfs = require("libs/libkoreader-lfs")

local Fonts = {
    EXTS = { ttf = true, otf = true, ttc = true },
    MAX_ZIP_TOTAL = 200 * 1024 * 1024, -- uncompressed fonts per zip
    MAX_ZIP_FILES = 300,
}

local CORE_STYLES = { regular = true, italic = true, bold = true, bolditalic = true }

local function extOf(name)
    local ext = name:match("%.([%w]+)$")
    return ext and ext:lower() or nil
end

local function basename(path)
    return path:match("([^/\\]+)$") or path
end

function Fonts.dir()
    local base = lfs.currentdir() .. "/fonts"
    local ok, FontList = pcall(require, "fontlist")
    if ok and type(FontList) == "table" and type(FontList.fontdir) == "string" then
        local d = FontList.fontdir
        base = d:sub(1, 1) == "/" and d or (lfs.currentdir() .. "/" .. d:gsub("^%./", ""))
    end
    return (base:gsub("/+$", "")) .. "/qol"
end

function Fonts.ensureDir()
    local dir = Fonts.dir()
    if lfs.attributes(dir, "mode") ~= "directory" then
        local parent = dir:match("^(.*)/[^/]+$")
        if parent and lfs.attributes(parent, "mode") ~= "directory" then lfs.mkdir(parent) end
        lfs.mkdir(dir)
    end
    return lfs.attributes(dir, "mode") == "directory" and dir or nil
end

function Fonts.list()
    local dir, out = Fonts.dir(), {}
    if lfs.attributes(dir, "mode") ~= "directory" then return out end
    for name in lfs.dir(dir) do
        if name:sub(1, 1) ~= "." and Fonts.EXTS[extOf(name) or ""] then
            local attr = lfs.attributes(dir .. "/" .. name)
            if attr and attr.mode == "file" then
                out[#out + 1] = { name = name, size = attr.size, modified = attr.modification }
            end
        end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

-- The style part of a Google-style file name: "Lora-BoldItalic.ttf" -> "bolditalic"
local function styleOf(name)
    local style = basename(name):match("%-([%a]+)%.[%w]+$")
    return style and style:lower() or nil
end

-- Pick the font files worth keeping from a zip's entries ({path, mode, size}).
-- Returns a list of entries.
function Fonts.pick(entries, keep_all)
    local fonts, static = {}, {}
    for _i, e in ipairs(entries) do
        local p = e.path or ""
        local b = basename(p)
        if e.mode == "file" and b:sub(1, 1) ~= "." and not p:find("__MACOSX", 1, true)
                and Fonts.EXTS[extOf(b) or ""] then
            fonts[#fonts + 1] = e
            if p:find("^static/") or p:find("/static/") then static[#static + 1] = e end
        end
    end
    local pool = #static > 0 and static or fonts
    if not keep_all then
        local core = {}
        for _i, e in ipairs(pool) do
            if CORE_STYLES[styleOf(e.path) or ""] then core[#core + 1] = e end
        end
        if #core > 0 then pool = core end
    end
    return pool, #fonts
end

-- Unpack the chosen fonts from a zip into the fonts folder.
-- Returns { added = {names}, skipped = n } or nil, error.
function Fonts.installZip(zip_path, keep_all)
    local ok_arc, Archiver = pcall(require, "ffi/archiver")
    if not ok_arc then return nil, "This KOReader can't open zip files. Unzip it and send the .ttf files instead." end
    local dir = Fonts.ensureDir()
    if not dir then return nil, "Could not create the fonts folder" end
    local arc = Archiver.Reader:new()
    if not arc:open(zip_path) then return nil, "Not a zip file I can read: " .. tostring(arc.err) end
    local entries = {}
    for e in arc:iterate() do
        entries[#entries + 1] = { path = e.path, mode = e.mode, size = e.size }
        if #entries > 5000 then break end
    end
    local chosen, total_fonts = Fonts.pick(entries, keep_all)
    if #chosen == 0 then
        arc:close()
        return nil, "No .ttf or .otf fonts in this zip"
    end
    if #chosen > Fonts.MAX_ZIP_FILES then
        arc:close()
        return nil, "Too many fonts in one zip"
    end
    local sum = 0
    for _i, e in ipairs(chosen) do sum = sum + (tonumber(e.size) or 0) end
    if sum > Fonts.MAX_ZIP_TOTAL then
        arc:close()
        return nil, "The fonts in this zip are too large together"
    end
    local added = {}
    for _i, e in ipairs(chosen) do
        local name = basename(e.path):gsub("[%c]", ""):gsub('[<>:"|%?%*]', "_")
        if name ~= "" and name:sub(1, 1) ~= "." then
            local dest = dir .. "/" .. name
            local part = dir .. "/." .. name .. ".part"
            if arc:extractToPath(e.path, part) and lfs.attributes(part, "mode") == "file" then
                os.remove(dest) -- a newer copy of the same font replaces the old one
                if os.rename(part, dest) then added[#added + 1] = name else os.remove(part) end
            else
                os.remove(part)
            end
        end
    end
    arc:close()
    return { added = added, skipped = total_fonts - #added }
end

function Fonts.path(name)
    if type(name) ~= "string" or name == "" or #name > 255 then return nil end
    if name:find("[/\\%c]") or name:sub(1, 1) == "." then return nil end
    if not Fonts.EXTS[extOf(name) or ""] then return nil end
    local full = Fonts.dir() .. "/" .. name
    if lfs.attributes(full, "mode") ~= "file" then return nil end
    return full
end

Fonts._styleOf = styleOf
return Fonts
