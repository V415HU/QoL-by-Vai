--[[
QoL drop server: a tiny PIN-protected HTTP server for adding and removing
books over Wi-Fi.

It only depends on LuaSocket and LuaFileSystem (both bundled with KOReader),
so it can be tested outside KOReader. KOReader polls it through
UIManager:insertZMQ(), which calls :waitEvent() every ~50 ms.

Routes
  GET    /                  the web page
  POST   /api/login         body "pin=1234"; sets the session cookie
  GET    /api/status        free space, device name
  GET    /api/books         list of books under the root folder
  GET    /api/log           recent uploads and deletes
  PUT    /api/books?name=&folder=   raw file body; saved atomically
  DELETE /api/books?path=&sidecar=1 delete a book (and optionally its .sdr)
  GET    /api/shots         list of screenshots (newest first)
  GET    /api/shot?id=      one screenshot (&download=1 to save it)
  POST   /api/shot?delay=N  take a screenshot now or in N seconds
  DELETE /api/shot?id=      delete a screenshot
  GET    /api/wallpapers    sleep screen folder: state and images
  GET    /api/wallpaper?name=   one image (&download=1 to save it)
  PUT    /api/wallpaper?name=[&replace=1]   add an image (raw body)
  DELETE /api/wallpaper?name=   delete an image
  POST   /api/wallpapers/setup?what=folder|activate
  POST   /api/wallpapers/setting?key=&value=   sleep screen image settings
  POST   /api/wallpapers/renumber   rename all to 001, 002… in their order
  POST   /api/wallpapers/move?name=&dir=up|down   swap with the neighbour
  POST   /api/wallpapers/transfer?name=   move to the other tab
  All take &set=sleep (default) or &set=wall: wallpapers go to the UI
  plugin's own wallpaper folder (SimpleUI or ZenOS), never the sleep screen.
  GET    /api/fonts         fonts added with QoL
  PUT    /api/font?name=&all=1  add a .ttf/.otf/.ttc, or a zip of fonts
  DELETE /api/font?name=    delete one
  POST   /api/fonts/restart ask on the reader to restart KOReader
  GET    /api/font-file?path=   download a font KOReader knows
  GET    /api/font-family?source=&name=  download a font family as a zip
  PUT    /api/qol-update    install a QoL release zip

Every write needs the header "X-QoL: 1". Browsers can't add a custom header
to a cross-site request without a CORS preflight, which this server never
grants, so other web pages can't drive it.
]]

local socket = require("socket")

local DropServer = {}
DropServer.__index = DropServer

local BOOK_EXTS = {
    epub = true, pdf = true, mobi = true, azw = true, azw3 = true, fb2 = true,
    cbz = true, cbr = true, cbt = true, djvu = true, djv = true, txt = true,
    md = true, rtf = true, html = true, htm = true, docx = true, doc = true,
    xps = true, chm = true, prc = true, pdb = true, zip = true,
}

-- Image types KOReader shows on the sleep screen (DocumentRegistry.image_ext)
local WALL_TYPES = {
    gif = "image/gif", jpeg = "image/jpeg", jpg = "image/jpeg", png = "image/png",
    svg = "image/svg+xml", tif = "image/tiff", tiff = "image/tiff", webp = "image/webp",
}
local MAX_WALL = 50 * 1024 * 1024
local KO_MAX_WALLS = 256 -- KOReader looks at this many images in the folder

local FONT_EXTS = { ttf = true, otf = true, ttc = true }
local MAX_FONT = 60 * 1024 * 1024
local MAX_FONT_ZIP = 300 * 1024 * 1024
local MAX_QOL_ZIP = 20 * 1024 * 1024

local MAX_UPLOAD = 1024 * 1024 * 1024 -- 1 GiB
local SPACE_MARGIN = 5 * 1024 * 1024  -- keep 5 MiB free
local MAX_HEADER_LINES = 100
local MAX_FAILED_LOGINS = 5
local LOCKOUT_SECONDS = 60
local MAX_LIST = 3000
local MAX_DEPTH = 5
local MAX_SHOTS = 500
local MAX_SHOT_DELAY = 30

local SHOT_TYPES = { png = "image/png", jpg = "image/jpeg", jpeg = "image/jpeg", bmp = "image/bmp" }

local STATUS_TEXT = {
    [200] = "OK", [201] = "Created", [204] = "No Content",
    [400] = "Bad Request", [401] = "Unauthorized", [403] = "Forbidden",
    [404] = "Not Found", [405] = "Method Not Allowed", [409] = "Conflict",
    [411] = "Length Required", [413] = "Payload Too Large",
    [415] = "Unsupported Media Type", [202] = "Accepted", [429] = "Too Many Requests",
    [500] = "Internal Server Error", [507] = "Insufficient Storage",
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function randomBytes(n)
    local f = io.open("/dev/urandom", "rb")
    if f then
        local bytes = f:read(n)
        f:close()
        if bytes and #bytes == n then return bytes end
    end
    -- Fallback (Android without /dev/urandom access, very unlikely)
    math.randomseed(os.time() + math.floor(socket.gettime() * 1000) % 100000)
    local t = {}
    for i = 1, n do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
end

local function randomHex(n_bytes)
    return (randomBytes(n_bytes):gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local function randomPin()
    local b = randomBytes(4)
    local v = 0
    for i = 1, 4 do v = v * 256 + b:byte(i) end
    return string.format("%04d", v % 10000)
end

-- Constant-time-ish string comparison
local function same(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do
        if a:byte(i) ~= b:byte(i) then diff = diff + 1 end
    end
    return diff == 0
end

local function urlDecode(s)
    s = s:gsub("+", " ")
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function parseQuery(q)
    local t = {}
    if not q then return t end
    for pair in q:gmatch("[^&]+") do
        local k, v = pair:match("^([^=]*)=?(.*)$")
        if k and k ~= "" then t[urlDecode(k)] = urlDecode(v or "") end
    end
    return t
end

local function jsonEscape(s)
    return (s:gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"'
        elseif c == "\\" then return "\\\\"
        elseif c == "\n" then return "\\n"
        elseif c == "\r" then return "\\r"
        elseif c == "\t" then return "\\t"
        else return string.format("\\u%04x", c:byte()) end
    end))
end

local function isArray(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    for i = 1, n do if t[i] == nil then return false end end
    return true
end

local function toJson(v)
    local tv = type(v)
    if tv == "nil" then return "null"
    elseif tv == "boolean" then return v and "true" or "false"
    elseif tv == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if v == math.floor(v) then return string.format("%d", v) end
        return tostring(v)
    elseif tv == "string" then return '"' .. jsonEscape(v) .. '"'
    elseif tv == "table" then
        local parts = {}
        if next(v) == nil then return "[]" end
        if isArray(v) then
            for i = 1, #v do parts[i] = toJson(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        for _, k in ipairs(keys) do
            parts[#parts + 1] = '"' .. jsonEscape(k) .. '":' .. toJson(v[k])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "null"
end

local function extOf(name)
    local ext = name:match("%.([%w]+)$")
    return ext and ext:lower() or nil
end

-- A file name we are willing to create: no path parts, no control
-- characters, no leading dot, a known book extension.
local function cleanFileName(name, exts)
    exts = exts or BOOK_EXTS
    if type(name) ~= "string" then return nil end
    name = name:gsub("^.*[/\\]", "")        -- basename only
    name = name:gsub("[%c]", "")
    name = name:gsub('[<>:"|%?%*]', "_")   -- FAT-unsafe characters
    name = name:gsub("^[%.%s]+", "")        -- no hidden files / leading spaces
    name = name:gsub("[%.%s]+$", "")        -- no trailing dots / spaces
    if name == "" or #name > 200 then return nil end
    if not exts[extOf(name) or ""] then return nil end
    return name
end

-- A screenshot file name: a plain name inside its folder, an image type.
local function cleanShotName(name)
    if type(name) ~= "string" or name == "" or #name > 255 then return nil end
    if name:find("[/\\%c]") or name:sub(1, 1) == "." then return nil end
    if not SHOT_TYPES[extOf(name) or ""] then return nil end
    return name
end

-- A relative path inside the root: no "..", no absolute paths, no hidden
-- or .sdr components.
local function cleanRelPath(rel, allow_empty)
    if rel == nil or rel == "" then return allow_empty and "" or nil end
    if type(rel) ~= "string" or #rel > 1000 then return nil end
    rel = rel:gsub("\\", "/"):gsub("/+", "/"):gsub("^/", ""):gsub("/$", "")
    if rel == "" then return allow_empty and "" or nil end
    for part in rel:gmatch("[^/]+") do
        if part == "." or part == ".." or part:sub(1, 1) == "." then return nil end
        if part:match("%.sdr$") or part:match("[%c]") then return nil end
    end
    return rel
end

---------------------------------------------------------------------------
-- Server
---------------------------------------------------------------------------

--[[ opts:
  root       absolute folder that holds the books (required)
  lfs        LuaFileSystem module (required)
  port       TCP port (default 8080)
  page       HTML of the web page (string)
  device     name shown on the page
  diskFree   function(path) -> available bytes or nil
  onChange   function(event, path, info) called after an upload or delete;
             info = { size = bytes }
  getLog     function() -> list of recent transfers, shown on the page
  icon       SVG text served as /favicon.svg
  shotSources function() -> list of { key, dir, label, match = function(name) }
             folders that hold screenshots (match is optional)
  takeShot   function(delay) -> info or nil, error; info = { name, pending }
  fonts      { dir = function() -> folder, catalog = function() -> {families, pending},
               installZip = function(path, keep_all) -> {added, skipped} or nil, err,
               restart = function() }
  update     { version = "x.y", installZip = function(path) -> {version} or nil, err }
  wallpapers { info = function() -> { dir, active, screen = "WxH" },
               setup = function(what) -> true or nil, error }
             the sleep screen image folder (KOReader's screensaver_dir)
  log        function(...) for debug output
]]
function DropServer.new(opts)
    assert(opts and opts.root and opts.lfs, "DropServer.new needs root and lfs")
    local self = setmetatable({}, DropServer)
    self.root = opts.root:gsub("/+$", "")
    self.lfs = opts.lfs
    self.port = opts.port or 8080
    self.page = opts.page or "<!doctype html><title>QoL by Vai</title>"
    self.device = opts.device or "KOReader"
    self.diskFree = opts.diskFree
    self.onChange = opts.onChange
    self.getLog = opts.getLog
    self.icon = opts.icon
    self.shotSources = opts.shotSources
    self.takeShot = opts.takeShot
    self.wallpapers = opts.wallpapers
    self.fonts = opts.fonts
    self.update = opts.update
    self.log = opts.log or function() end
    self.pin = opts.pin or randomPin()
    self.sessions = {}
    self.failed = 0
    self.locked_until = 0
    self.last_activity = socket.gettime()
    return self
end

function DropServer:start()
    local server, err = socket.bind("*", self.port)
    if not server then
        return false, err or "bind failed"
    end
    server:settimeout(0)
    self.server = server
    self.last_activity = socket.gettime()
    return true
end

function DropServer:stop()
    for _, p in ipairs(self.pending or {}) do pcall(p.sock.close, p.sock) end
    self.pending = {}
    if self.server then
        self.server:close()
        self.server = nil
    end
    self.sessions = {}
end

function DropServer:isRunning()
    return self.server ~= nil
end

function DropServer:idleSeconds()
    return socket.gettime() - self.last_activity
end

-- Called by UIManager's event loop. Never blocks on an idle connection:
-- browsers open spare connections early and may send nothing on them for a
-- while (or ever). New connections wait in a queue and are handled only
-- once they have data. Never returns an input event.
local MAX_PENDING = 16
local PENDING_TIMEOUT = 20

function DropServer:waitEvent()
    if not self.server then return nil end
    self.pending = self.pending or {}
    local now = socket.gettime()
    for _ = 1, 4 do
        local client = self.server:accept()
        if not client then break end
        client:settimeout(0)
        table.insert(self.pending, { sock = client, since = now })
    end
    if #self.pending == 0 then return nil end

    local socks = {}
    for i, p in ipairs(self.pending) do socks[i] = p.sock end
    local readable = socket.select(socks, nil, 0) or {}
    local keep = {}
    for _, p in ipairs(self.pending) do
        if readable[p.sock] then
            local ok, err = pcall(self.handleClient, self, p.sock)
            if not ok then
                self.log("QoL: request failed:", err)
                pcall(self.send, self, p.sock, 500, "text/plain", "Internal error")
            end
            pcall(p.sock.close, p.sock)
        elseif now - p.since > PENDING_TIMEOUT then
            pcall(p.sock.close, p.sock) -- never sent anything: close quietly
        else
            keep[#keep + 1] = p
        end
    end
    while #keep > MAX_PENDING do
        local old = table.remove(keep, 1)
        pcall(old.sock.close, old.sock)
    end
    self.pending = keep
    return nil
end

local function headerBlock(status, ctype, length, extra, cache)
    local lines = {
        string.format("HTTP/1.1 %d %s", status, STATUS_TEXT[status] or "Status"),
        "Content-Type: " .. (ctype or "text/plain; charset=utf-8"),
        "Content-Length: " .. length,
        "Connection: close",
        "Cache-Control: " .. (cache or "no-store"),
        "X-Content-Type-Options: nosniff",
        "Referrer-Policy: no-referrer",
    }
    for _, h in ipairs(extra or {}) do lines[#lines + 1] = h end
    return table.concat(lines, "\r\n") .. "\r\n\r\n"
end

function DropServer:send(client, status, ctype, body, extra)
    body = body or ""
    client:settimeout(10)
    client:send(headerBlock(status, ctype, #body, extra) .. body)
end

-- Streams a file in chunks so a big image never sits in memory whole.
function DropServer:sendFile(client, path, ctype, extra, cache)
    local f = io.open(path, "rb")
    if not f then return self:sendJson(client, 404, { error = "Not found" }) end
    local len = f:seek("end")
    f:seek("set", 0)
    client:settimeout(20)
    client:send(headerBlock(200, ctype, len, extra, cache))
    while true do
        local chunk = f:read(65536)
        if not chunk then break end
        local ok = client:send(chunk)
        if not ok then break end
    end
    f:close()
end

function DropServer:sendJson(client, status, value, extra)
    self:send(client, status, "application/json; charset=utf-8", toJson(value), extra)
end

function DropServer:readRequest(client)
    client:settimeout(3)
    local line = client:receive("*l")
    if not line then return nil, false end
    local method, target = line:match("^(%u+)%s+(%S+)%s+HTTP/%d%.%d$")
    if not method then return nil, true end
    local headers = {}
    for _ = 1, MAX_HEADER_LINES do
        local h = client:receive("*l")
        if not h then return nil, true end
        if h == "" then
            local path, query = target:match("^([^?]*)%??(.*)$")
            return {
                method = method,
                path = path,
                query = parseQuery(query),
                headers = headers,
            }
        end
        local k, v = h:match("^([^:]+):%s*(.-)%s*$")
        if k then headers[k:lower()] = v end
    end
    return nil, true -- too many header lines
end

function DropServer:cookie(req, name)
    local c = req.headers["cookie"]
    if not c then return nil end
    for pair in c:gmatch("[^;]+") do
        local k, v = pair:match("^%s*([^=]+)=(.*)$")
        if k == name then return v end
    end
    return nil
end

function DropServer:signedIn(req)
    local token = self:cookie(req, "qol_session")
    if not token then return false end
    for _, s in ipairs(self.sessions) do
        if same(s, token) then return true end
    end
    return false
end

function DropServer:readSmallBody(client, req, limit)
    local len = tonumber(req.headers["content-length"] or "0") or 0
    if len <= 0 then return "" end
    if len > limit then return nil end
    client:settimeout(5)
    local data, _, partial = client:receive(len)
    return data or partial
end

function DropServer:handleClient(client)
    local req, got_line = self:readRequest(client)
    if not req then
        if not got_line then return end -- closed without asking anything
        return self:send(client, 400, "text/plain", "Bad request")
    end
    self.last_activity = socket.gettime()
    local m, p = req.method, req.path

    if m == "GET" and (p == "/" or p == "/index.html") then
        return self:send(client, 200, "text/html; charset=utf-8", self.page,
            { "Content-Security-Policy: default-src 'self'; img-src 'self' blob:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'" })
    end
    if m == "GET" and p == "/favicon.svg" and self.icon then
        return self:send(client, 200, "image/svg+xml", self.icon)
    end
    if m == "GET" and (p == "/favicon.ico" or p == "/favicon.svg") then
        return self:send(client, 204, "text/plain", "")
    end
    if p:sub(1, 5) ~= "/api/" then
        return self:send(client, 404, "text/plain", "Not found")
    end

    local is_write = (m == "POST" or m == "PUT" or m == "DELETE")
    if is_write and req.headers["x-qol"] ~= "1" then
        return self:sendJson(client, 403, { error = "Missing X-QoL header" })
    end

    if m == "POST" and p == "/api/login" then
        return self:login(client, req)
    end
    if not self:signedIn(req) then
        return self:sendJson(client, 401, { error = "signin" })
    end

    if m == "GET" and p == "/api/status" then
        return self:sendJson(client, 200, {
            device = self.device,
            free = self.diskFree and self.diskFree(self.root) or nil,
            qol_version = self.update and self.update.version or nil,
        })
    elseif m == "GET" and p == "/api/log" then
        local ok, log = pcall(function() return self.getLog and self.getLog() or {} end)
        return self:sendJson(client, 200, { log = ok and log or {} })
    elseif m == "GET" and p == "/api/books" then
        return self:sendJson(client, 200, { books = self:listBooks() })
    elseif m == "PUT" and p == "/api/books" then
        return self:upload(client, req)
    elseif m == "DELETE" and p == "/api/books" then
        return self:delete(client, req)
    elseif m == "GET" and p == "/api/shots" then
        return self:sendJson(client, 200, { shots = self:listShots(), can_take = self.takeShot ~= nil })
    elseif m == "GET" and p == "/api/fonts" then
        return self:sendJson(client, 200, self:fontState())
    elseif m == "PUT" and p == "/api/font" then
        return self:uploadFont(client, req)
    elseif m == "DELETE" and p == "/api/font" then
        return self:deleteFont(client, req)
    elseif m == "POST" and p == "/api/fonts/restart" then
        if not (self.fonts and self.fonts.restart) then return self:sendJson(client, 404, { error = "Not available" }) end
        pcall(self.fonts.restart)
        return self:sendJson(client, 200, { asked = true })
    elseif m == "GET" and p == "/api/font-file" then
        return self:serveFontFile(client, req)
    elseif m == "GET" and p == "/api/font-family" then
        return self:serveFontFamily(client, req)
    elseif m == "PUT" and p == "/api/qol-update" then
        return self:uploadUpdate(client, req)
    elseif m == "GET" and p == "/api/wallpapers" then
        return self:sendJson(client, 200, self:wallpaperState(req.query.set))
    elseif m == "GET" and p == "/api/wallpaper" then
        return self:serveWallpaper(client, req)
    elseif m == "PUT" and p == "/api/wallpaper" then
        return self:uploadWallpaper(client, req)
    elseif m == "DELETE" and p == "/api/wallpaper" then
        return self:deleteWallpaper(client, req)
    elseif m == "POST" and p == "/api/wallpapers/setup" then
        return self:setupWallpapers(client, req)
    elseif m == "POST" and p == "/api/wallpapers/setting" then
        return self:wallpaperSetting(client, req)
    elseif m == "POST" and p == "/api/wallpapers/renumber" then
        return self:renumberWallpapers(client, req)
    elseif m == "POST" and p == "/api/wallpapers/move" then
        return self:moveWallpaper(client, req)
    elseif m == "POST" and p == "/api/wallpapers/transfer" then
        return self:transferWallpaper(client, req)
    elseif m == "GET" and p == "/api/shot" then
        return self:serveShot(client, req)
    elseif m == "POST" and p == "/api/shot" then
        return self:shoot(client, req)
    elseif m == "DELETE" and p == "/api/shot" then
        return self:deleteShot(client, req)
    end
    return self:sendJson(client, 404, { error = "Unknown API route" })
end

function DropServer:login(client, req)
    local now = socket.gettime()
    if now < self.locked_until then
        return self:sendJson(client, 429, {
            error = "Too many wrong PINs. Wait a minute.",
            retry = math.ceil(self.locked_until - now),
        })
    end
    local body = self:readSmallBody(client, req, 1024) or ""
    local pin = parseQuery(body).pin or body:match('"pin"%s*:%s*"(%d+)"')
    pin = pin and pin:gsub("%s", "") or ""
    if same(pin, self.pin) then
        self.failed = 0
        local token = randomHex(32)
        table.insert(self.sessions, token)
        while #self.sessions > 8 do table.remove(self.sessions, 1) end
        return self:sendJson(client, 200, { ok = true }, {
            "Set-Cookie: qol_session=" .. token .. "; Path=/; HttpOnly; SameSite=Strict",
        })
    end
    self.failed = self.failed + 1
    if self.failed >= MAX_FAILED_LOGINS then
        self.failed = 0
        self.locked_until = now + LOCKOUT_SECONDS
    end
    return self:sendJson(client, 401, { error = "Wrong PIN" })
end

function DropServer:listBooks()
    local lfs, root = self.lfs, self.root
    local books = {}
    local function walk(dir, rel, depth)
        if depth > MAX_DEPTH or #books >= MAX_LIST then return end
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        local names = {}
        for name in iter, state do
            if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "." then
                names[#names + 1] = name
            end
        end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        for _, name in ipairs(names) do
            local full = dir .. "/" .. name
            local r = rel == "" and name or (rel .. "/" .. name)
            local attr = lfs.attributes(full)
            if attr and attr.mode == "directory" then
                if not name:match("%.sdr$") then walk(full, r, depth + 1) end
            elseif attr and attr.mode == "file" and BOOK_EXTS[extOf(name) or ""] then
                books[#books + 1] = { path = r, size = attr.size, modified = attr.modification }
                if #books >= MAX_LIST then return end
            end
        end
    end
    walk(root, "", 1)
    return books
end

function DropServer:ensureFolder(rel)
    if rel == "" then return self.root end
    local path = self.root
    for part in rel:gmatch("[^/]+") do
        path = path .. "/" .. part
        local attr = self.lfs.attributes(path)
        if not attr then
            local ok, err = self.lfs.mkdir(path)
            if not ok then return nil, err end
        elseif attr.mode ~= "directory" then
            return nil, "not a folder"
        end
    end
    return path
end

function DropServer:uniquePath(dir, name)
    local candidate = dir .. "/" .. name
    if not self.lfs.attributes(candidate) then return candidate, name end
    local stem, ext = name:match("^(.*)(%.[^.]+)$")
    for i = 2, 999 do
        local n = string.format("%s (%d)%s", stem, i, ext)
        candidate = dir .. "/" .. n
        if not self.lfs.attributes(candidate) then return candidate, n end
    end
    return nil
end

-- Stream a request body of len bytes into an open file. The UI is blocked
-- meanwhile, which is fine: the user is at their phone or computer.
function DropServer:receiveBody(client, f, len)
    client:settimeout(20)
    local remaining = len
    while remaining > 0 do
        local want = math.min(65536, remaining)
        local data, err, partial = client:receive(want)
        local chunk = data or partial
        if chunk and #chunk > 0 then
            f:write(chunk)
            remaining = remaining - #chunk
        end
        if not data and (err ~= "timeout" or not chunk or #chunk == 0) then
            return false, remaining
        end
    end
    return true, remaining
end

function DropServer:upload(client, req)
    local name = cleanFileName(req.query.name)
    if not name then
        return self:sendJson(client, 415, { error = "Not a supported book file name" })
    end
    local folder = cleanRelPath(req.query.folder, true)
    if not folder then
        return self:sendJson(client, 400, { error = "Bad folder" })
    end
    local len = tonumber(req.headers["content-length"] or "")
    if not len then
        return self:sendJson(client, 411, { error = "Content-Length required" })
    end
    if len > MAX_UPLOAD then
        return self:sendJson(client, 413, { error = "File too large" })
    end
    if self.diskFree then
        local free = self.diskFree(self.root)
        if free and free < len + SPACE_MARGIN then
            return self:sendJson(client, 507, { error = "Not enough space on the device" })
        end
    end
    local dir, derr = self:ensureFolder(folder)
    if not dir then
        return self:sendJson(client, 500, { error = "Could not create folder: " .. tostring(derr) })
    end
    local dest, final_name = self:uniquePath(dir, name)
    if not dest then
        return self:sendJson(client, 409, { error = "Too many files with that name" })
    end
    local part = dir .. "/." .. final_name .. ".part"
    local f, ferr = io.open(part, "wb")
    if not f then
        return self:sendJson(client, 500, { error = "Could not write: " .. tostring(ferr) })
    end

    local ok, remaining = self:receiveBody(client, f, len)
    f:close()
    if not ok or remaining ~= 0 then
        os.remove(part)
        return self:sendJson(client, 400, { error = "Upload interrupted" })
    end
    local renamed, rerr = os.rename(part, dest)
    if not renamed then
        os.remove(part)
        return self:sendJson(client, 500, { error = "Could not save: " .. tostring(rerr) })
    end
    local rel = (folder == "" and "" or folder .. "/") .. final_name
    self.log("QoL: received", rel, len)
    if self.onChange then pcall(self.onChange, "added", dest, { size = len }) end
    return self:sendJson(client, 201, { saved = rel, size = len })
end

function DropServer:removeTree(path, depth)
    depth = depth or 0
    if depth > 4 then return end
    local attr = self.lfs.attributes(path)
    if not attr then return end
    if attr.mode == "directory" then
        for name in self.lfs.dir(path) do
            if name ~= "." and name ~= ".." then
                self:removeTree(path .. "/" .. name, depth + 1)
            end
        end
        self.lfs.rmdir(path)
    else
        os.remove(path)
    end
end

function DropServer:delete(client, req)
    local rel = cleanRelPath(req.query.path, false)
    if not rel or not BOOK_EXTS[extOf(rel) or ""] then
        return self:sendJson(client, 400, { error = "Bad path" })
    end
    local full = self.root .. "/" .. rel
    local attr = self.lfs.attributes(full)
    if not attr or attr.mode ~= "file" then
        return self:sendJson(client, 404, { error = "No such book" })
    end
    local size = attr.size
    local ok, err = os.remove(full)
    if not ok then
        return self:sendJson(client, 500, { error = "Could not delete: " .. tostring(err) })
    end
    if req.query.sidecar == "1" then
        -- KOReader keeps progress and highlights in "<book without ext>.sdr"
        local sdr = full:gsub("%.[^./]+$", "") .. ".sdr"
        self:removeTree(sdr)
    end
    self.log("QoL: deleted", rel)
    if self.onChange then pcall(self.onChange, "deleted", full, { size = size }) end
    return self:sendJson(client, 200, { deleted = rel })
end

---------------------------------------------------------------------------
-- Screenshots
---------------------------------------------------------------------------

function DropServer:sources()
    if not self.shotSources then return {} end
    local ok, list = pcall(self.shotSources)
    return ok and type(list) == "table" and list or {}
end

function DropServer:listShots()
    local shots = {}
    for _, src in ipairs(self:sources()) do
        local ok, iter, st = pcall(self.lfs.dir, src.dir)
        if ok then
            for name in iter, st do
                if cleanShotName(name) and (not src.match or src.match(name)) then
                    local attr = self.lfs.attributes(src.dir .. "/" .. name)
                    if attr and attr.mode == "file" then
                        shots[#shots + 1] = {
                            id = src.key .. ":" .. name, name = name, source = src.label or src.key,
                            size = attr.size, modified = attr.modification,
                        }
                    end
                end
            end
        end
    end
    table.sort(shots, function(a, b)
        if a.modified ~= b.modified then return (a.modified or 0) > (b.modified or 0) end
        return a.name > b.name
    end)
    while #shots > MAX_SHOTS do table.remove(shots) end
    return shots
end

-- "key:name" -> absolute path, only for a file that is really in that
-- source's folder and passes its filter.
function DropServer:shotPath(id)
    if type(id) ~= "string" then return nil end
    local key, name = id:match("^([%w_]+):(.+)$")
    name = cleanShotName(name)
    if not key or not name then return nil end
    for _, src in ipairs(self:sources()) do
        if src.key == key and (not src.match or src.match(name)) then
            local full = src.dir .. "/" .. name
            if self.lfs.attributes(full, "mode") == "file" then return full, name end
            return nil
        end
    end
    return nil
end

local function contentDisposition(name)
    local ascii = name:gsub('[^%w%._%- ]', "_")
    local encoded = name:gsub("[^%w%._%-]", function(c) return string.format("%%%02X", c:byte()) end)
    return string.format("Content-Disposition: attachment; filename=\"%s\"; filename*=UTF-8''%s", ascii, encoded)
end

function DropServer:serveShot(client, req)
    local full, name = self:shotPath(req.query.id)
    if not full then return self:sendJson(client, 404, { error = "No such screenshot" }) end
    local extra = req.query.download == "1" and { contentDisposition(name) } or nil
    -- Names carry a timestamp, so the browser may keep its copy.
    return self:sendFile(client, full, SHOT_TYPES[extOf(name)], extra, "private, max-age=86400")
end

function DropServer:shoot(client, req)
    if not self.takeShot then
        return self:sendJson(client, 404, { error = "Screenshots are not available here" })
    end
    local delay = math.floor(tonumber(req.query.delay or "0") or 0)
    if delay < 0 or delay > MAX_SHOT_DELAY then
        return self:sendJson(client, 400, { error = "Delay must be 0 to " .. MAX_SHOT_DELAY .. " seconds" })
    end
    local ok, info, err = pcall(self.takeShot, delay)
    if not ok then info, err = nil, info end
    if not info then
        return self:sendJson(client, 409, { error = tostring(err or "Could not take a screenshot") })
    end
    return self:sendJson(client, info.pending and 202 or 201, info)
end

function DropServer:deleteShot(client, req)
    local full, name = self:shotPath(req.query.id)
    if not full then return self:sendJson(client, 404, { error = "No such screenshot" }) end
    local ok, err = os.remove(full)
    if not ok then
        return self:sendJson(client, 500, { error = "Could not delete: " .. tostring(err) })
    end
    self.log("QoL: deleted screenshot", name)
    return self:sendJson(client, 200, { deleted = name })
end

---------------------------------------------------------------------------
-- Sleep screen images: the folder KOReader picks a random image from
---------------------------------------------------------------------------

-- "img2" < "img10", like KOReader sorts the sleep screen folder.
local function natLess(a, b)
    a, b = a:lower(), b:lower()
    local ia, ib = 1, 1
    while ia <= #a and ib <= #b do
        local da, db = a:match("^%d+", ia), b:match("^%d+", ib)
        if da and db then
            local na, nb = tonumber(da), tonumber(db)
            if na ~= nb then return na < nb end
            if #da ~= #db then return #da < #db end
            ia, ib = ia + #da, ib + #db
        else
            local ca, cb = a:sub(ia, ia), b:sub(ib, ib)
            if ca ~= cb then return ca < cb end
            ia, ib = ia + 1, ib + 1
        end
    end
    return #a - ia < #b - ib
end

local function setOf(v) return v == "wall" and "wall" or "sleep" end
local OTHER_IMAGE_TYPES = { bmp = "image/bmp" }

-- The folder for a tab. "sleep": KOReader's sleep screen folder. "wall": the
-- wallpaper folder of the UI plugin in use (info.wallpapers from the plugin),
-- with that plugin's image types. create: make the wallpaper folder if needed.
function DropServer:wallpaperInfo(set, create)
    if not self.wallpapers then return nil end
    local ok, info = pcall(self.wallpapers.info)
    if not ok or type(info) ~= "table" then return nil end
    info.set = setOf(set)
    info.sleep_dir = info.dir
    info.types = WALL_TYPES
    if info.set == "wall" then
        local wp = type(info.wallpapers) == "table" and info.wallpapers or nil
        info.dir = wp and type(wp.dir) == "string" and wp.dir or nil
        info.missing = nil
        if info.dir then
            if create and self.lfs.attributes(info.dir, "mode") ~= "directory" then
                local acc = info.dir:sub(1, 1) == "/" and "" or "."
                for part in info.dir:gmatch("[^/]+") do
                    acc = acc .. "/" .. part
                    if not self.lfs.attributes(acc) then self.lfs.mkdir(acc) end
                end
            end
            info.types = {}
            for _, e in ipairs(wp.exts or {}) do
                e = tostring(e):lower()
                info.types[e] = WALL_TYPES[e] or OTHER_IMAGE_TYPES[e]
            end
        end
        local st = info.settings or {}
        info.settings = { numbered = st.wall_numbered ~= false, prefix = st.wall_prefix or "wall_" }
        return info
    end
    if info.dir and self.lfs.attributes(info.dir, "mode") ~= "directory" then
        info.missing = true
    end
    return info
end

function DropServer:countImages(dir, types)
    local n = 0
    types = types or WALL_TYPES
    if not dir or self.lfs.attributes(dir, "mode") ~= "directory" then return 0 end
    for name in self.lfs.dir(dir) do
        local ext = extOf(name)
        if name:sub(1, 1) ~= "." and ext and types[ext] and self.lfs.attributes(dir .. "/" .. name, "mode") == "file" then n = n + 1 end
    end
    return n
end

function DropServer:wallpaperState(set)
    local info = self:wallpaperInfo(set)
    if not info then return { available = false } end
    local is_wall = info.set == "wall"
    local wp = type(info.wallpapers) == "table" and info.wallpapers or nil
    local state = {
        available = true,
        set = info.set,
        configured = (is_wall and info.dir ~= nil) or (not is_wall and info.sleep_dir ~= nil and not info.missing),
        missing = info.missing or false,
        folder = info.dir,
        sleep_folder = info.sleep_dir,
        active = info.active or false,
        screen = info.screen,
        settings = info.settings,
        wall_ui = wp and wp.ui or nil,
        wall_types = {},
        next_name = nil,
        max = KO_MAX_WALLS,
        images = {},
        counts = {},
    }
    for e in pairs(is_wall and info.types or {}) do state.wall_types[#state.wall_types + 1] = e end
    table.sort(state.wall_types)
    if not is_wall and info.sleep_dir and not info.missing then
        state.counts.sleep = self:countImages(info.sleep_dir)
    elseif is_wall and info.sleep_dir and self.lfs.attributes(info.sleep_dir, "mode") == "directory" then
        state.counts.sleep = self:countImages(info.sleep_dir)
    end
    if wp and wp.dir then
        local wtypes = {}
        for _, e in ipairs(wp.exts or {}) do wtypes[tostring(e):lower()] = true end
        state.counts.wall = self:countImages(wp.dir, wtypes)
    end
    if state.configured and self.lfs.attributes(info.dir, "mode") == "directory" then
        for name in self.lfs.dir(info.dir) do
            local ext = extOf(name)
            if name:sub(1, 1) ~= "." and ext and info.types[ext] then
                local attr = self.lfs.attributes(info.dir .. "/" .. name)
                if attr and attr.mode == "file" then
                    state.images[#state.images + 1] = { name = name, size = attr.size, modified = attr.modification }
                end
            end
            if #state.images >= MAX_LIST then break end
        end
        table.sort(state.images, function(a, b) return natLess(a.name, b.name) end)
    end
    if state.configured and info.settings and info.settings.numbered then
        local prefix = self:wallPrefix(info)
        state.next_name = string.format("%s%03d", prefix, self:nextWallIndex(info.dir, prefix))
    end
    return state
end

-- name -> absolute path of an existing image directly in the folder
function DropServer:wallpaperPath(name, must_exist, set)
    local info = self:wallpaperInfo(set)
    if not info or not info.dir or info.missing then return nil, "no folder" end
    if type(name) ~= "string" or name == "" or #name > 255 then return nil end
    if name:find("[/\\%c]") or name:sub(1, 1) == "." then return nil end
    if not info.types[extOf(name) or ""] then return nil end
    local full = info.dir .. "/" .. name
    if must_exist and self.lfs.attributes(full, "mode") ~= "file" then return nil end
    return full, name, info.dir
end

-- Images from the internet can be SVGs with scripts in them: never let one
-- run on this page's origin.
local IMAGE_CSP = "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; img-src data:; sandbox"

function DropServer:serveWallpaper(client, req)
    local full, name = self:wallpaperPath(req.query.name, true, req.query.set)
    if not full then return self:sendJson(client, 404, { error = "No such image" }) end
    local extra = { IMAGE_CSP }
    if req.query.download == "1" then extra[#extra + 1] = contentDisposition(name) end
    local ext = extOf(name)
    return self:sendFile(client, full, WALL_TYPES[ext] or OTHER_IMAGE_TYPES[ext] or "application/octet-stream", extra, "private, max-age=60")
end

function DropServer:uploadWallpaper(client, req)
    local info = self:wallpaperInfo(req.query.set, true)
    if not info or not info.dir or info.missing then
        return self:sendJson(client, 409, { error = info and info.set == "wall"
            and "Wallpapers need SimpleUI or ZenOS" or "Set up a sleep screen folder first" })
    end
    local name = cleanFileName(req.query.name, info.types)
    if not name then
        local list = {}
        for e in pairs(info.types) do list[#list + 1] = e end
        table.sort(list)
        return self:sendJson(client, 415, { error = (info.set == "wall" and "Wallpapers can be " or "Not an image KOReader can show (")
            .. table.concat(list, ", ") .. (info.set == "wall" and "" or ")") })
    end
    local len = tonumber(req.headers["content-length"] or "")
    if not len then return self:sendJson(client, 411, { error = "Content-Length required" }) end
    if len > MAX_WALL then return self:sendJson(client, 413, { error = "Image too large (50 MB max)" }) end
    if self.diskFree then
        local free = self.diskFree(info.dir)
        if free and free < len + SPACE_MARGIN then
            return self:sendJson(client, 507, { error = "Not enough space on the device" })
        end
    end
    if info.settings and info.settings.numbered and req.query.replace ~= "1" then
        local prefix = self:wallPrefix(info)
        name = string.format("%s%03d.%s", prefix, self:nextWallIndex(info.dir, prefix), extOf(name) == "jpeg" and "jpg" or extOf(name))
    end
    local dest, final_name
    if req.query.replace == "1" then
        dest, final_name = info.dir .. "/" .. name, name -- a re-cropped image replaces itself
    else
        dest, final_name = self:uniquePath(info.dir, name)
    end
    if not dest then return self:sendJson(client, 409, { error = "Too many files with that name" }) end
    local part = info.dir .. "/." .. final_name .. ".part"
    local f, ferr = io.open(part, "wb")
    if not f then return self:sendJson(client, 500, { error = "Could not write: " .. tostring(ferr) }) end
    local ok, remaining = self:receiveBody(client, f, len)
    f:close()
    if not ok or remaining ~= 0 then
        os.remove(part)
        return self:sendJson(client, 400, { error = "Upload interrupted" })
    end
    if req.query.replace == "1" then os.remove(dest) end
    local renamed, rerr = os.rename(part, dest)
    if not renamed then
        os.remove(part)
        return self:sendJson(client, 500, { error = "Could not save: " .. tostring(rerr) })
    end
    self.log("QoL: sleep screen image added", final_name, len)
    return self:sendJson(client, 201, { saved = final_name, size = len })
end

-- The prefix for numbered names ("" or e.g. "wall_"), re-checked here.
function DropServer:wallPrefix(info)
    local p = info and info.settings and info.settings.prefix or ""
    if type(p) ~= "string" or #p > 20 or not p:match("^[%w _%-]*$") then return "" end
    return p
end

function DropServer:nextWallIndex(dir, prefix)
    local top = 0
    if self.lfs.attributes(dir, "mode") ~= "directory" then return 1 end
    local pat = "^" .. (prefix or ""):gsub("%p", "%%%0") .. "(%d+)%.[%w]+$"
    for name in self.lfs.dir(dir) do
        local n = name:match(pat)
        if n and WALL_TYPES[extOf(name) or ""] then top = math.max(top, tonumber(n)) end
    end
    return top + 1
end

function DropServer:wallpaperSetting(client, req)
    if not (self.wallpapers and self.wallpapers.set) then return self:sendJson(client, 404, { error = "Not available" }) end
    local ok, res, err = pcall(self.wallpapers.set, req.query.key, req.query.value, setOf(req.query.set))
    if not ok or not res then return self:sendJson(client, 400, { error = tostring(ok and err or res) }) end
    return self:sendJson(client, 200, self:wallpaperState(req.query.set))
end

-- Rename every image to 001.ext, 002.ext… in the current order. Two passes
-- through hidden names, so no rename ever lands on another image.
function DropServer:renumberWallpapers(client, req)
    local st = self:wallpaperState(req and req.query.set)
    if not st.configured then return self:sendJson(client, 409, { error = "No sleep screen folder" }) end
    local dir, moves = st.folder, {}
    local prefix = self:wallPrefix(self:wallpaperInfo(st.set))
    for i, img in ipairs(st.images) do
        local ext = extOf(img.name); if ext == "jpeg" then ext = "jpg" end
        moves[#moves + 1] = { from = img.name, tmp = string.format(".qolrn-%04d.%s", i, ext), to = string.format("%s%03d.%s", prefix, i, ext) }
    end
    local done = {}
    for _, m in ipairs(moves) do
        if os.rename(dir .. "/" .. m.from, dir .. "/" .. m.tmp) then done[#done + 1] = m end
    end
    for _, m in ipairs(done) do
        if not os.rename(dir .. "/" .. m.tmp, dir .. "/" .. m.to) then os.rename(dir .. "/" .. m.tmp, dir .. "/" .. m.from) end
    end
    self.log("QoL: sleep screen images renumbered", #done)
    return self:sendJson(client, 200, self:wallpaperState(st.set))
end

-- Swap an image's name with the one before/after it, so it moves in the order.
function DropServer:moveWallpaper(client, req)
    local st = self:wallpaperState(req.query.set)
    if not st.configured then return self:sendJson(client, 409, { error = "No sleep screen folder" }) end
    local idx
    for i, img in ipairs(st.images) do if img.name == req.query.name then idx = i end end
    if not idx then return self:sendJson(client, 404, { error = "No such image" }) end
    local other = req.query.dir == "up" and idx - 1 or idx + 1
    if other < 1 or other > #st.images then return self:sendJson(client, 200, st) end
    local a, b = st.images[idx].name, st.images[other].name
    local sa, sb = a:match("^(.*)%.[%w]+$"), b:match("^(.*)%.[%w]+$")
    local ea, eb = extOf(a), extOf(b)
    local dir = st.folder
    local tmp = dir .. "/.qolmv." .. ea
    local na, nb = sb .. "." .. ea, sa .. "." .. eb -- a takes b's place, b takes a's
    for _, n in ipairs({ na, nb }) do
        if n ~= a and n ~= b and self.lfs.attributes(dir .. "/" .. n) then
            return self:sendJson(client, 409, { error = "Another image already has that number: renumber first" })
        end
    end
    if not os.rename(dir .. "/" .. a, tmp) then return self:sendJson(client, 500, { error = "Could not move" }) end
    if not os.rename(dir .. "/" .. b, dir .. "/" .. nb) then
        os.rename(tmp, dir .. "/" .. a)
        return self:sendJson(client, 500, { error = "Could not move" })
    end
    os.rename(tmp, dir .. "/" .. na)
    return self:sendJson(client, 200, self:wallpaperState(st.set))
end

-- Move an image to the other tab, named the way that tab names images.
function DropServer:transferWallpaper(client, req)
    local from = setOf(req.query.set)
    local to = from == "wall" and "sleep" or "wall"
    local full, name = self:wallpaperPath(req.query.name, true, from)
    if not full then return self:sendJson(client, 404, { error = "No such image" }) end
    local dest_info = self:wallpaperInfo(to, true)
    if not dest_info or not dest_info.dir or self.lfs.attributes(dest_info.dir, "mode") ~= "directory" then
        return self:sendJson(client, 500, { error = "Could not reach the other folder" })
    end
    if not dest_info.types[extOf(name) or ""] then
        return self:sendJson(client, 415, { error = to == "wall" and "This kind of image can't be a wallpaper" or "KOReader can't show this kind of image on the sleep screen" })
    end
    local ext = extOf(name); if ext == "jpeg" then ext = "jpg" end
    local dest, final
    if dest_info.settings and dest_info.settings.numbered then
        local prefix = self:wallPrefix(dest_info)
        final = string.format("%s%03d.%s", prefix, self:nextWallIndex(dest_info.dir, prefix), ext)
        dest = dest_info.dir .. "/" .. final
    else
        dest, final = self:uniquePath(dest_info.dir, name)
    end
    if not dest or self.lfs.attributes(dest) then return self:sendJson(client, 409, { error = "Name already taken" }) end
    if not os.rename(full, dest) then
        -- different storage: copy, then remove the original
        local src, dst = io.open(full, "rb"), io.open(dest .. ".part", "wb")
        local copied = false
        if src and dst then
            while true do
                local chunk = src:read(65536)
                if not chunk then break end
                dst:write(chunk)
            end
            copied = true
        end
        if src then src:close() end
        if dst then dst:close() end
        if not copied or not os.rename(dest .. ".part", dest) then
            os.remove(dest .. ".part")
            return self:sendJson(client, 500, { error = "Could not move" })
        end
        os.remove(full)
    end
    local st = self:wallpaperState(from)
    st.moved_to = final
    return self:sendJson(client, 200, st)
end

function DropServer:deleteWallpaper(client, req)
    local full, name = self:wallpaperPath(req.query.name, true, req.query.set)
    if not full then return self:sendJson(client, 404, { error = "No such image" }) end
    local ok, err = os.remove(full)
    if not ok then return self:sendJson(client, 500, { error = "Could not delete: " .. tostring(err) }) end
    self.log("QoL: sleep screen image deleted", name)
    return self:sendJson(client, 200, { deleted = name })
end

function DropServer:setupWallpapers(client, req)
    if not (self.wallpapers and self.wallpapers.setup) then
        return self:sendJson(client, 404, { error = "Not available" })
    end
    local what = req.query.what
    if what ~= "folder" and what ~= "activate" then
        return self:sendJson(client, 400, { error = "Unknown setup step" })
    end
    local ok, res, err = pcall(self.wallpapers.setup, what)
    if not ok or not res then
        return self:sendJson(client, 500, { error = tostring(ok and err or res) })
    end
    return self:sendJson(client, 200, self:wallpaperState(req.query.set))
end

---------------------------------------------------------------------------
-- Fonts and QoL updates: uploads that the plugin unpacks
---------------------------------------------------------------------------

-- Receive a body into a hidden temp file in dir. Returns path or nil, status, error.
function DropServer:receiveToTemp(client, req, dir, tmp_name, max)
    local len = tonumber(req.headers["content-length"] or "")
    if not len then return nil, 411, "Content-Length required" end
    if len > max then return nil, 413, "File too large" end
    if self.diskFree then
        local free = self.diskFree(dir)
        if free and free < len * 2 + SPACE_MARGIN then return nil, 507, "Not enough space on the device" end
    end
    local path = dir .. "/" .. tmp_name
    local f, ferr = io.open(path, "wb")
    if not f then return nil, 500, "Could not write: " .. tostring(ferr) end
    local ok, remaining = self:receiveBody(client, f, len)
    f:close()
    if not ok or remaining ~= 0 then
        os.remove(path)
        return nil, 400, "Upload interrupted"
    end
    return path, len
end

function DropServer:fontState()
    if not self.fonts then return { available = false } end
    local ok, cat = pcall(self.fonts.catalog)
    if not ok or type(cat) ~= "table" then cat = { families = {}, pending = {} } end
    local okd, dir = pcall(self.fonts.dir)
    return { available = true, folder = okd and dir or nil,
             families = cat.families or {}, pending = cat.pending or {},
             restart_needed = self.fonts_changed or false }
end

function DropServer:uploadFont(client, req)
    if not self.fonts then return self:sendJson(client, 404, { error = "Not available" }) end
    local raw = type(req.query.name) == "string" and req.query.name or ""
    local is_zip = extOf(raw) == "zip"
    local name = not is_zip and cleanFileName(raw, FONT_EXTS)
    if not is_zip and not name then
        return self:sendJson(client, 415, { error = "Send a .ttf, .otf or .ttc font, or a .zip of fonts (like a Google Fonts download)" })
    end
    local okd, dir = pcall(self.fonts.ensureDir)
    if not okd or not dir then return self:sendJson(client, 500, { error = "Could not create the fonts folder" }) end
    if is_zip then
        local path, status, err = self:receiveToTemp(client, req, dir, ".qol-fonts-upload.zip", MAX_FONT_ZIP)
        if not path then return self:sendJson(client, status, { error = err }) end
        local ok, res, ierr = pcall(self.fonts.installZip, path, req.query.all == "1")
        os.remove(path)
        if not ok or not res then
            return self:sendJson(client, 422, { error = tostring(ok and ierr or res) })
        end
        if #res.added > 0 then self.fonts_changed = true end
        self.log("QoL: fonts added from zip", #res.added)
        return self:sendJson(client, 201, { added = res.added, skipped = res.skipped })
    end
    local dest = dir .. "/" .. name
    local path, status, err = self:receiveToTemp(client, req, dir, "." .. name .. ".part", MAX_FONT)
    if not path then return self:sendJson(client, status, { error = err }) end
    os.remove(dest) -- same name: the new copy replaces the old one
    if not os.rename(path, dest) then
        os.remove(path)
        return self:sendJson(client, 500, { error = "Could not save the font" })
    end
    self.fonts_changed = true
    self.log("QoL: font added", name)
    return self:sendJson(client, 201, { added = { name }, skipped = 0 })
end

function DropServer:deleteFont(client, req)
    if not self.fonts then return self:sendJson(client, 404, { error = "Not available" }) end
    local ok, full = pcall(self.fonts.path, req.query.name)
    if not ok or not full then return self:sendJson(client, 404, { error = "No such font" }) end
    local removed, err = os.remove(full)
    if not removed then return self:sendJson(client, 500, { error = "Could not delete: " .. tostring(err) }) end
    self.fonts_changed = true
    return self:sendJson(client, 200, { deleted = req.query.name })
end

local FONT_MIME = { ttf = "font/ttf", otf = "font/otf", ttc = "font/collection", otc = "font/collection",
                    woff = "font/woff", woff2 = "font/woff2", cff = "application/octet-stream" }

-- Only fonts KOReader itself has found (fonts.isKnown) can be downloaded.
function DropServer:serveFontFile(client, req)
    if not (self.fonts and self.fonts.isKnown) then return self:sendJson(client, 404, { error = "Not available" }) end
    local path = req.query.path
    local ok, known = pcall(self.fonts.isKnown, path)
    if not ok or not known or self.lfs.attributes(path, "mode") ~= "file" then
        return self:sendJson(client, 404, { error = "No such font" })
    end
    local name = path:match("([^/]+)$")
    return self:sendFile(client, path, FONT_MIME[extOf(name) or ""] or "application/octet-stream",
        { contentDisposition(name) }, "private, max-age=60")
end

function DropServer:serveFontFamily(client, req)
    if not (self.fonts and self.fonts.zipFamily) then return self:sendJson(client, 404, { error = "Not available" }) end
    local ok, zip, zname = pcall(self.fonts.zipFamily, req.query.source, req.query.name)
    if not ok or not zip then return self:sendJson(client, 404, { error = tostring(ok and zname or zip) }) end
    self:sendFile(client, zip, "application/zip", { contentDisposition(zname) })
    os.remove(zip)
end

function DropServer:uploadUpdate(client, req)
    if not (self.update and self.update.installZip and self.update.tempDir) then
        return self:sendJson(client, 404, { error = "Not available" })
    end
    local okd, dir = pcall(self.update.tempDir)
    if not okd or not dir then return self:sendJson(client, 500, { error = "No place to put the update" }) end
    local path, status, err = self:receiveToTemp(client, req, dir, ".qol-update-upload.zip", MAX_QOL_ZIP)
    if not path then return self:sendJson(client, status, { error = err }) end
    local ok, res, ierr = pcall(self.update.installZip, path)
    os.remove(path)
    if not ok or not res then return self:sendJson(client, 422, { error = tostring(ok and ierr or res) }) end
    self.log("QoL: update installed from the drop page", res.version)
    return self:sendJson(client, 201, res)
end

-- Exposed for tests
DropServer._cleanShotName = cleanShotName
DropServer._cleanFileName = cleanFileName
DropServer._cleanRelPath = cleanRelPath
DropServer._toJson = toJson

return DropServer
